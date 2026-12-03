import Darwin
import Foundation
import SystemConfiguration

protocol SystemStatsServicing: Sendable {
    func sample() async -> SystemStatsSnapshot?
}

actor SystemStatsService: SystemStatsServicing {
    func sample() async -> SystemStatsSnapshot? {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }

        return SystemStatsSnapshot(
            date: .now, uptime: ProcessInfo.processInfo.systemUptime,
            cpu: Self.readCPU(host: host), memory: Self.readMemory(host: host),
            network: Self.readNetwork()
        )
    }

    private static func readCPU(host: host_t) -> [CPUTicks] {
        var cores: natural_t = 0
        var buffer: processor_info_array_t?
        var count: mach_msg_type_number_t = 0
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &cores, &buffer, &count) == KERN_SUCCESS,
              let buffer else { return [] }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: buffer)),
                          vm_size_t(Int(count) * MemoryLayout<integer_t>.stride))
        }

        let stride = Int(CPU_STATE_MAX)
        guard Int(cores) <= Int(count) / stride else { return [] }
        return (0..<Int(cores)).map { core in
            let offset = core * stride
            return CPUTicks(
                user: UInt32(bitPattern: buffer[offset + Int(CPU_STATE_USER)]),
                system: UInt32(bitPattern: buffer[offset + Int(CPU_STATE_SYSTEM)]),
                nice: UInt32(bitPattern: buffer[offset + Int(CPU_STATE_NICE)]),
                idle: UInt32(bitPattern: buffer[offset + Int(CPU_STATE_IDLE)])
            )
        }
    }

    private static func readMemory(host: host_t) -> MemoryUsage? {
        var vm = vm_statistics64_data_t()
        var pageSize: vm_size_t = 0
        let capacity = MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride
        var count = mach_msg_type_number_t(capacity)
        guard host_page_size(host, &pageSize) == KERN_SUCCESS else { return nil }
        let result = withUnsafeMutablePointer(to: &vm) { stats in
            stats.withMemoryRebound(to: integer_t.self, capacity: capacity) { buffer in
                host_statistics64(host, HOST_VM_INFO64, buffer, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        return MemoryUsage(
            active: UInt64(vm.active_count), wired: UInt64(vm.wire_count),
            compressed: UInt64(vm.compressor_page_count), pageSize: UInt64(pageSize),
            totalBytes: ProcessInfo.processInfo.physicalMemory
        )
    }

    private static func readNetwork() -> NetworkCounters? {
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let interfaces else { return nil }
        defer { freeifaddrs(interfaces) }

        var counters: [String: NetworkCounters] = [:]
        var addressed: Set<String> = []
        var current: UnsafeMutablePointer<ifaddrs>? = interfaces
        while let node = current {
            let item = node.pointee
            current = item.ifa_next
            guard let namePointer = item.ifa_name, let address = item.ifa_addr,
                  item.ifa_flags & UInt32(IFF_UP | IFF_RUNNING) == UInt32(IFF_UP | IFF_RUNNING),
                  item.ifa_flags & UInt32(IFF_LOOPBACK) == 0 else { continue }
            let name = String(cString: namePointer)

            switch Int32(address.pointee.sa_family) {
            case AF_LINK:
                guard let data = item.ifa_data?.assumingMemoryBound(to: if_data.self).pointee else { continue }
                counters[name] = NetworkCounters(interface: name, received: data.ifi_ibytes, sent: data.ifi_obytes)
            case AF_INET, AF_INET6:
                addressed.insert(name)
            default:
                break
            }
        }

        for family in ["IPv4", "IPv6"] {
            let key = "State:/Network/Global/\(family)" as CFString
            if let state = SCDynamicStoreCopyValue(nil, key) as? [String: Any],
               let primary = state[kSCDynamicStorePropNetPrimaryInterface as String] as? String,
               let measurement = counters[primary] {
                return measurement
            }
        }

        // Without a default route, only use an addressed Ethernet/Wi-Fi link.
        return addressed.sorted().filter { $0.hasPrefix("en") }.compactMap { counters[$0] }.first
    }
}

actor MockSystemStatsService: SystemStatsServicing {
    private var snapshots: ArraySlice<SystemStatsSnapshot>

    init(snapshots: [SystemStatsSnapshot]) { self.snapshots = snapshots[...] }

    func sample() async -> SystemStatsSnapshot? { snapshots.popFirst() }
}
