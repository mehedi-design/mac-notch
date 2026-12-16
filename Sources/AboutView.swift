import SwiftUI

/// Credits and contact for the author of NotchAll.
enum Author {
    static let name = "Nirob Islam"
    static let fullName = "Md. Nurunnabi Islam Nirob"
    static let website = URL(string: "https://www.nirobislam.com")!
    static let appPage = URL(string: "https://www.nirobislam.com/notchall")!
    static let email = "nirob@nirobislam.com"

    static let links: [(String, String, URL)] = [
        ("Website", "globe", URL(string: "https://www.nirobislam.com")!),
        ("Email", "envelope.fill", URL(string: "mailto:nirob@nirobislam.com?subject=NotchAll")!),
        ("Facebook", "person.2.fill", URL(string: "https://www.facebook.com/mdnurunnabiislamniroob")!),
        ("YouTube", "play.rectangle.fill", URL(string: "https://www.youtube.com/@mdnurunnabiislamnirob")!),
        ("Instagram", "camera.fill", URL(string: "https://www.instagram.com/niru_bhai_0")!),
        ("LinkedIn", "briefcase.fill", URL(string: "https://www.linkedin.com/in/md-nurunnabi-islam-nirob-941848213")!),
        ("X", "xmark", URL(string: "https://x.com/nirob_islambd")!),
        ("TikTok", "music.note", URL(string: "https://www.tiktok.com/@niru.vai")!),
        ("GitHub", "chevron.left.forwardslash.chevron.right", URL(string: "https://github.com/niruvai")!)
    ]
}

struct AboutView: View {
    var version: String

    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
            VStack(spacing: 4) {
                Text("NotchAll").font(.system(size: 26, weight: .bold))
                Text("Version \(version)").font(.callout).foregroundStyle(.secondary)
                Text("Your MacBook notch, finally useful.").font(.callout).foregroundStyle(.secondary)
            }

            VStack(spacing: 2) {
                Text("Made with love by").font(.caption).foregroundStyle(.secondary)
                Text("\(Author.name)").font(.system(size: 17, weight: .semibold))
                Text("\(Author.fullName) · Bogura, Bangladesh").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.top, 4)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(Author.links.indices, id: \.self) { i in
                    let link = Author.links[i]
                    Link(destination: link.2) {
                        HStack(spacing: 6) {
                            Image(systemName: link.1).font(.system(size: 11)).frame(width: 14)
                            Text(link.0).font(.system(size: 12, weight: .medium))
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 16) {
                Link("NotchAll website", destination: Author.appPage)
                Link("Source code", destination: URL(string: "https://github.com/\(Updater.repo)")!)
                Link("License", destination: URL(string: "https://github.com/\(Updater.repo)/blob/main/LICENSE")!)
            }
            .font(.caption)

            Text("Free to use. Not for sale. © 2026 Nirob Islam.\nIdeas, bug reports and help with new features are always welcome.")
                .font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(width: 440)
    }
}
