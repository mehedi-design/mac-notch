import AppKit
import CoreAudio
import CoreMediaIO

/// Watches whether any app is using the camera or the microphone.
/// On macOS 14.4+ it also knows which apps are using the microphone.
final class PrivacyMonitor: ObservableObject {
    @Published var cameraOn = false
    @Published var micOn = false
    @Published var micApps: [String] = []

    /// Called when the camera or microphone turns on (camera?, mic?, app names).
    var onStart: ((Bool, Bool, [String]) -> Void)?

    private var timer: Timer?

    init() {
        check(initial: true)
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.check(initial: false)
        }
    }

    private func check(initial: Bool) {
        let cam = Self.cameraInUse()
        let (mic, apps) = Self.micInUse()
        let camStarted = cam && !cameraOn
        let micStarted = mic && !micOn
        if cam != cameraOn { cameraOn = cam }
        if mic != micOn { micOn = mic }
        if apps != micApps { micApps = apps }
        if !initial && (camStarted || micStarted) {
            onStart?(camStarted, micStarted, apps)
        }
    }

    // MARK: Camera (CoreMediaIO)

    static func cameraInUse() -> Bool {
        var addr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == 0, size > 0 else { return false }
        let count = Int(size) / MemoryLayout<CMIOObjectID>.size
        var ids = [CMIOObjectID](repeating: 0, count: count)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(system, &addr, 0, nil, size, &used, &ids) == 0 else { return false }

        for id in ids {
            var a = CMIOObjectPropertyAddress(
                mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeWildcard),
                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementWildcard))
            var running: UInt32 = 0
            var got: UInt32 = 0
            let s = UInt32(MemoryLayout<UInt32>.size)
            if CMIOObjectGetPropertyData(id, &a, 0, nil, s, &got, &running) == 0, running != 0 {
                return true
            }
        }
        return false
    }

    // MARK: Microphone (CoreAudio)

    static func micInUse() -> (Bool, [String]) {
        if #available(macOS 14.4, *) {
            if let apps = micAppsByProcess() { return (!apps.isEmpty, apps) }
        }
        return (inputDeviceRunning(), [])
    }

    private static func objectIDs(_ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
        var addr = AudioObjectPropertyAddress(mSelector: selector,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    private static func uint32(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector,
                               scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> UInt32? {
        var addr = AudioObjectPropertyAddress(mSelector: selector, mScope: scope,
                                              mElement: kAudioObjectPropertyElementMain)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    /// Fallback: is any input-capable device running?
    private static func inputDeviceRunning() -> Bool {
        for dev in objectIDs(kAudioHardwarePropertyDevices) {
            var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                                                  mScope: kAudioObjectPropertyScopeInput,
                                                  mElement: kAudioObjectPropertyElementMain)
            var size: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(dev, &addr, 0, nil, &size) == noErr, size > 0 else { continue }
            if uint32(dev, kAudioDevicePropertyDeviceIsRunningSomewhere) == 1 { return true }
        }
        return false
    }

    /// macOS 14.4+: which apps are recording from the microphone right now.
    @available(macOS 14.4, *)
    private static func micAppsByProcess() -> [String]? {
        let procs = objectIDs(kAudioHardwarePropertyProcessObjectList)
        if procs.isEmpty { return nil }
        let me = ProcessInfo.processInfo.processIdentifier
        var names: [String] = []
        for p in procs {
            guard uint32(p, kAudioProcessPropertyIsRunningInput) == 1 else { continue }
            var addr = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyPID,
                                                  mScope: kAudioObjectPropertyScopeGlobal,
                                                  mElement: kAudioObjectPropertyElementMain)
            var pid: pid_t = 0
            var size = UInt32(MemoryLayout<pid_t>.size)
            guard AudioObjectGetPropertyData(p, &addr, 0, nil, &size, &pid) == noErr, pid != me else { continue }
            if let name = appName(for: pid), !names.contains(name) { names.append(name) }
        }
        return names
    }

    /// Maps a process (or a helper like "Chrome Helper") to its visible app.
    private static func appName(for pid: pid_t) -> String? {
        guard let proc = NSRunningApplication(processIdentifier: pid) else { return nil }
        if proc.activationPolicy == .regular { return proc.localizedName }
        // Helper processes: find the regular app whose bundle id is a prefix.
        if let bid = proc.bundleIdentifier {
            let owner = NSWorkspace.shared.runningApplications.first {
                $0.activationPolicy == .regular && ($0.bundleIdentifier.map { bid.hasPrefix($0) } ?? false)
            }
            if let owner { return owner.localizedName }
        }
        // Background system services (e.g. Siri listening) are ignored.
        return nil
    }
}
