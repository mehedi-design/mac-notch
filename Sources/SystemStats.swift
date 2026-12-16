import Foundation
import Darwin

final class SystemStats: ObservableObject {
    @Published var cpu: Double = 0        // 0...1
    @Published var ramUsed: Double = 0    // bytes
    let ramTotal = Double(ProcessInfo.processInfo.physicalMemory)

    private var prevBusy: UInt64 = 0
    private var prevTotal: UInt64 = 0
    private var timer: Timer?

    init() {
        update()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            self?.update()
        }
    }

    func update() {
        // CPU
        var size = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        var info = host_cpu_load_info_data_t()
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &size)
            }
        }
        if r == KERN_SUCCESS {
            let user = UInt64(info.cpu_ticks.0)
            let system = UInt64(info.cpu_ticks.1)
            let idle = UInt64(info.cpu_ticks.2)
            let nice = UInt64(info.cpu_ticks.3)
            let busy = user + system + nice
            let total = busy + idle
            if prevTotal > 0, total > prevTotal, busy >= prevBusy {
                cpu = Double(busy - prevBusy) / Double(total - prevTotal)
            }
            prevBusy = busy
            prevTotal = total
        }

        // RAM (same idea as Activity Monitor "Memory Used")
        var vmSize = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        var vm = vm_statistics64_data_t()
        let r2 = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(vmSize)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &vmSize)
            }
        }
        if r2 == KERN_SUCCESS {
            var pageSize: vm_size_t = 0
            host_page_size(mach_host_self(), &pageSize)
            let appPages = Double(vm.internal_page_count) - Double(vm.purgeable_count)
            let used = (appPages + Double(vm.wire_count) + Double(vm.compressor_page_count)) * Double(pageSize)
            ramUsed = max(0, used)
        }
    }
}
