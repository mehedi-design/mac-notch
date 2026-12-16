import AppKit
import CoreAudio
import AudioToolbox

/// Watches the volume and the built-in display brightness, and reports
/// changes so the notch can show a small bar (like the iPhone volume HUD).
final class HUDMonitor {
    enum Kind { case volume, mute, brightness }
    var onChange: ((Kind, Double, Bool) -> Void)?   // kind, level 0...1, muted

    private var timer: Timer?
    private var lastVolume: Float?
    private var lastMuted: Bool?
    private var lastBrightness: Float?
    private var started = Date()

    private typealias GetBrightness = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    private var getBrightness: GetBrightness?

    var enabled: Bool { UserDefaults.standard.object(forKey: "notchHUD") as? Bool ?? true }

    init() {
        // DisplayServices is how macOS reads the built-in display's brightness.
        if let h = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY),
           let sym = dlsym(h, "DisplayServicesGetBrightness") {
            getBrightness = unsafeBitCast(sym, to: GetBrightness.self)
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in self?.poll() }
        RunLoop.main.add(timer!, forMode: .common)
    }

    private func poll() {
        guard enabled else { return }
        let warm = Date().timeIntervalSince(started) > 2   // ignore values read at launch

        if let (vol, muted) = Self.volume() {
            if let lv = lastVolume, let lm = lastMuted, warm {
                if muted != lm {
                    onChange?(.mute, Double(vol), muted)
                } else if abs(vol - lv) > 0.004 {
                    onChange?(.volume, Double(vol), muted)
                }
            }
            lastVolume = vol
            lastMuted = muted
        }

        if let b = brightness() {
            if let lb = lastBrightness, warm, abs(b - lb) > 0.004 {
                onChange?(.brightness, Double(b), false)
            }
            lastBrightness = b
        }
    }

    private func brightness() -> Float? {
        guard let fn = getBrightness else { return nil }
        let display = builtInDisplay()
        var value: Float = 0
        return fn(display, &value) == 0 ? value : nil
    }

    private func builtInDisplay() -> CGDirectDisplayID {
        var count: UInt32 = 0
        var ids = [CGDirectDisplayID](repeating: 0, count: 8)
        CGGetActiveDisplayList(8, &ids, &count)
        return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 } ?? CGMainDisplayID()
    }

    /// Volume (0...1) and mute state of the default output device.
    static func volume() -> (Float, Bool)? {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var dev = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &dev) == noErr,
              dev != 0 else { return nil }

        var vAddr = AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                               mScope: kAudioDevicePropertyScopeOutput,
                                               mElement: kAudioObjectPropertyElementMain)
        var vol: Float32 = 0
        var vSize = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectHasProperty(dev, &vAddr),
              AudioObjectGetPropertyData(dev, &vAddr, 0, nil, &vSize, &vol) == noErr else { return nil }

        var mAddr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute,
                                               mScope: kAudioDevicePropertyScopeOutput,
                                               mElement: kAudioObjectPropertyElementMain)
        var mute: UInt32 = 0
        var mSize = UInt32(MemoryLayout<UInt32>.size)
        if AudioObjectHasProperty(dev, &mAddr) {
            _ = AudioObjectGetPropertyData(dev, &mAddr, 0, nil, &mSize, &mute)
        }
        return (vol, mute != 0)
    }
}
