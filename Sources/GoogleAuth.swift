import AppKit
import CryptoKit
import Network
import Security

struct GoogleCredentials: Codable {
    var clientID: String
    var clientSecret: String
    var refreshToken: String?
}

enum GoogleAuthError: Error {
    case signInAgain, denied, timedOut
    case server(String)
}

/// Google OAuth for a "Desktop app" client: the browser redirects back to a
/// listener on this Mac (loopback + PKCE). Everything secret stays in the Keychain.
@MainActor
final class GoogleAuth {
    private(set) var credentials: GoogleCredentials?
    var isSignedIn: Bool { credentials?.refreshToken != nil }
    private(set) var keychainProblem: String?

    private var token: (value: String, expires: Date)?
    private var listener: NWListener?
    private var pending: CheckedContinuation<String, Error>?

    func restore() async {
        let (status, saved) = await Task.detached { Self.load() }.value
        guard credentials == nil else { return }   // a sign-in got there first
        credentials = saved
        keychainProblem = Self.keychainMessage(status)
    }

    // MARK: Sign in / out

    func signIn(clientID: String, clientSecret: String) async throws {
        finish(.failure(GoogleAuthError.timedOut))   // a second attempt cancels the first
        let verifier = Self.random(), state = Self.random()

        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: params)
        self.listener = listener
        var redirect = ""

        let code: String = try await withCheckedThrowingContinuation { cont in
            pending = cont
            listener.stateUpdateHandler = { [weak self] s in
                MainActor.assumeIsolated {
                    guard let self, self.listener === listener else { return }
                    if case .ready = s, let port = listener.port {
                        redirect = "http://127.0.0.1:\(port.rawValue)"
                        NSWorkspace.shared.open(Self.authURL(clientID: clientID, redirect: redirect,
                                                             state: state, challenge: Self.challenge(for: verifier)))
                    } else if case .failed(let e) = s {
                        self.finish(.failure(GoogleAuthError.server(e.localizedDescription)))
                    }
                }
            }
            listener.newConnectionHandler = { [weak self] conn in
                conn.start(queue: .main)
                conn.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { data, _, _, _ in
                    MainActor.assumeIsolated {
                        let line = data.flatMap { String(data: $0, encoding: .utf8) }?
                            .components(separatedBy: "\r\n").first ?? ""
                        guard let self, self.listener === listener,
                              let result = Self.code(fromRequestLine: line, state: state) else { return conn.cancel() }
                        let page = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nConnection: close\r\n\r\n"
                            + "<p style=\"font:16px -apple-system\">You can close this tab and go back to NotchAll.</p>"
                        conn.send(content: Data(page.utf8), completion: .contentProcessed { _ in conn.cancel() })
                        self.finish(result.mapError { $0 })
                    }
                }
            }
            listener.start(queue: .main)
            DispatchQueue.main.asyncAfter(deadline: .now() + 300) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.listener === listener else { return }
                    self.finish(.failure(GoogleAuthError.timedOut))
                }
            }
        }

        let reply = try await post(["code": code, "client_id": clientID, "client_secret": clientSecret,
                                    "redirect_uri": redirect, "grant_type": "authorization_code",
                                    "code_verifier": verifier])
        guard let refresh = reply.refresh_token else { throw GoogleAuthError.server("Google sent no refresh token") }
        credentials = GoogleCredentials(clientID: clientID, clientSecret: clientSecret, refreshToken: refresh)
        token = (reply.access_token, Date().addingTimeInterval(reply.expires_in))
        save()
    }

    func signOut() async {
        if let refresh = credentials?.refreshToken {
            var req = URLRequest(url: URL(string: "https://oauth2.googleapis.com/revoke")!)
            req.httpMethod = "POST"
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.httpBody = Self.form(["token": refresh])
            _ = try? await URLSession.shared.data(for: req)
        }
        forgetToken()
    }

    func accessToken() async throws -> String {
        if let t = token, t.expires.timeIntervalSinceNow > 60 { return t.value }
        guard let c = credentials, let refresh = c.refreshToken else { throw GoogleAuthError.signInAgain }
        do {
            let reply = try await post(["client_id": c.clientID, "client_secret": c.clientSecret,
                                        "refresh_token": refresh, "grant_type": "refresh_token"])
            // Signed out (or in again) while waiting: don't bring the old session back.
            guard credentials?.refreshToken == refresh else { throw GoogleAuthError.signInAgain }
            token = (reply.access_token, Date().addingTimeInterval(reply.expires_in))
            return reply.access_token
        } catch GoogleAuthError.signInAgain {
            if credentials?.refreshToken == refresh { forgetToken() }
            throw GoogleAuthError.signInAgain
        }
    }

    func expireAccessToken() { token = nil }

    private func finish(_ result: Result<String, Error>) {
        listener?.cancel()
        listener = nil
        pending?.resume(with: result)
        pending = nil
    }

    private func forgetToken() {
        token = nil
        credentials?.refreshToken = nil
        save()
    }

    private struct TokenReply: Decodable {
        let access_token: String
        let expires_in: Double
        let refresh_token: String?
    }

    private func post(_ fields: [String: String]) async throws -> TokenReply {
        var req = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = Self.form(fields)
        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw Self.tokenError(status: status, body: data) }
        return try JSONDecoder().decode(TokenReply.self, from: data)
    }

    // MARK: Pure helpers (covered by scripts/test.sh)

    nonisolated static func challenge(for verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    nonisolated static func authURL(clientID: String, redirect: String, state: String, challenge: String) -> URL {
        var c = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        c.queryItems = ["client_id": clientID, "redirect_uri": redirect, "response_type": "code",
                        "scope": "https://www.googleapis.com/auth/calendar.readonly",
                        "code_challenge": challenge, "code_challenge_method": "S256",
                        "state": state, "access_type": "offline", "prompt": "consent"]
            .map { URLQueryItem(name: $0.key, value: $0.value) }
        return c.url!
    }

    /// `nil` = not the answer to our request (favicon, wrong state): keep listening.
    nonisolated static func code(fromRequestLine line: String, state: String) -> Result<String, GoogleAuthError>? {
        let parts = line.split(separator: " ")
        guard parts.count >= 2, parts[0] == "GET",
              let c = URLComponents(string: "http://127.0.0.1" + parts[1]) else { return nil }
        let query = Dictionary((c.queryItems ?? []).map { ($0.name, $0.value ?? "") }) { a, _ in a }
        guard query["state"] == state else { return nil }
        if let code = query["code"], !code.isEmpty { return .success(code) }
        return .failure(.denied)
    }

    nonisolated static func tokenError(status: Int, body: Data) -> GoogleAuthError {
        let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
        let error = json?["error"] as? String
        if error == "invalid_grant" { return .signInAgain }
        return .server((json?["error_description"] as? String) ?? error ?? "Google error \(status)")
    }

    nonisolated private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    nonisolated private static func random() -> String {
        var rng = SystemRandomNumberGenerator()   // cryptographically secure on Apple platforms
        return base64URL(Data((0..<32).map { _ in UInt8.random(in: 0...255, using: &rng) }))
    }

    nonisolated private static func form(_ fields: [String: String]) -> Data {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        return Data(fields.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }
            .joined(separator: "&").utf8)
    }

    // MARK: Keychain

    nonisolated private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.nirobislam.notchall.google"]
    }

    nonisolated static func keychainMessage(_ status: OSStatus) -> String? {
        if status == errSecSuccess || status == errSecItemNotFound { return nil }
        return "Keychain access failed. Restart NotchAll and choose Always Allow (error \(status))"
    }

    nonisolated private static func load() -> (OSStatus, GoogleCredentials?) {
        var q = query
        q[kSecReturnData as String] = true
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        let saved = (out as? Data).flatMap { try? JSONDecoder().decode(GoogleCredentials.self, from: $0) }
        return (status, saved)
    }

    private func save() {
        guard let credentials, let data = try? JSONEncoder().encode(credentials) else { return }
        SecItemDelete(Self.query as CFDictionary)
        var q = Self.query
        q[kSecValueData as String] = data
        keychainProblem = Self.keychainMessage(SecItemAdd(q as CFDictionary, nil))
    }
}
