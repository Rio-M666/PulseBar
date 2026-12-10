import Foundation
import Darwin
import AppKit

struct ProcessItem: Identifiable, Hashable {
    let id: Int32
    let name: String
    let fullCommand: String
    let memoryBytes: UInt64
    let cpuPercent: Double

    var formattedMemory: String {
        ByteCountFormatter.string(fromByteCount: Int64(memoryBytes), countStyle: .memory)
    }
}

enum ProcessSortMode: String, CaseIterable {
    case memory = "メモリ順"
    case cpu = "CPU順"
}

struct MemoryStats {
    var totalBytes: UInt64 = 0
    var usedBytes: UInt64 = 0
    var activeBytes: UInt64 = 0
    var wiredBytes: UInt64 = 0
    var compressedBytes: UInt64 = 0
    var freeBytes: UInt64 = 0

    var usedFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(max(Double(usedBytes) / Double(totalBytes), 0), 1)
    }

    var usedPercentInt: Int {
        Int((usedFraction * 100).rounded())
    }
}

struct DiskStats {
    var totalBytes: Int64 = 0
    var availableBytes: Int64 = 0
    var usedBytes: Int64 = 0

    var usedFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(max(Double(usedBytes) / Double(totalBytes), 0), 1)
    }

    var availableGB: Double {
        Double(availableBytes) / 1_000_000_000.0
    }

    var shortAvailableLabel: String {
        if availableGB >= 100 {
            return String(format: "%.0fGB", availableGB)
        } else {
            return String(format: "%.1fGB", availableGB)
        }
    }
}

struct NetworkStats {
    var downloadBytesPerSec: Double = 0
    var uploadBytesPerSec: Double = 0
}

@MainActor
final class SystemMonitor: ObservableObject {
    @Published var disk = DiskStats()
    @Published var memory = MemoryStats()
    @Published var cpuUsagePercent: Double = 0
    @Published var cpuHistory: [Double] = Array(repeating: 0, count: 30)
    @Published var network = NetworkStats()
    @Published var topProcesses: [ProcessItem] = []
    @Published var sortMode: ProcessSortMode = .memory {
        didSet {
            applyProcessSort()
        }
    }

    private var timer: Timer?
    private var prevCPUInfo: processor_info_array_t?
    private var prevCPUInfoCount: mach_msg_type_number_t = 0
    private var prevNetIn: UInt64 = 0
    private var prevNetOut: UInt64 = 0
    private var prevNetTimestamp: Date?
    private var allProcessesCache: [ProcessItem] = []
    private var tickCounter: Int = 0
    private let bgQueue = DispatchQueue(label: "com.pulsebar.app.monitor", qos: .utility)

    init() {
        refreshAll()
        startMonitoring()
    }

    deinit {
        timer?.invalidate()
        if let prev = prevCPUInfo {
            let size = vm_size_t(MemoryLayout<integer_t>.stride * Int(prevCPUInfoCount))
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: prev), size)
        }
    }

    func startMonitoring() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
        if let timer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    func refreshAll() {
        updateDisk()
        updateMemory()
        updateCPU()
        updateNetwork()
        updateProcesses()
    }

    private func tick() {
        tickCounter += 1
        updateMemory()
        updateCPU()
        updateNetwork()
        if tickCounter % 2 == 0 {
            updateProcesses()
        }
        if tickCounter % 5 == 0 {
            updateDisk()
        }
    }

    func updateDisk() {
        let rootURL = URL(fileURLWithPath: "/")
        let keys: Set<URLResourceKey> = [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey
        ]
        guard let values = try? rootURL.resourceValues(forKeys: keys) else { return }
        let total = Int64(values.volumeTotalCapacity ?? 0)
        let available: Int64
        if let important = values.volumeAvailableCapacityForImportantUsage, important > 0 {
            available = important
        } else {
            available = Int64(values.volumeAvailableCapacity ?? 0)
        }
        let used = max(total - available, 0)
        disk = DiskStats(totalBytes: total, availableBytes: available, usedBytes: used)
    }

    private func updateMemory() {
        let total = ProcessInfo.processInfo.physicalMemory
        var vmStats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)

        let result = withUnsafeMutablePointer(to: &vmStats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }

        guard result == KERN_SUCCESS else { return }

        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)
        let page = UInt64(pageSize)

        let active = UInt64(vmStats.active_count) * page
        let wired = UInt64(vmStats.wire_count) * page
        let compressed = UInt64(vmStats.compressor_page_count) * page
        let speculative = UInt64(vmStats.speculative_count) * page
        let external = UInt64(vmStats.external_page_count) * page
        let purgeable = UInt64(vmStats.purgeable_count) * page
        let internalPages = UInt64(vmStats.internal_page_count) * page

        // Activity Monitor style: App Memory (internal - purgeable) + Wired + Compressed
        let appMemory = internalPages > purgeable ? (internalPages - purgeable) : internalPages
        let used = min(appMemory + wired + compressed, total)
        let free = total > used ? (total - used) : 0
        _ = speculative
        _ = external

        memory = MemoryStats(
            totalBytes: total,
            usedBytes: used,
            activeBytes: active,
            wiredBytes: wired,
            compressedBytes: compressed,
            freeBytes: free
        )
    }

    private func updateCPU() {
        var numCPUs: natural_t = 0
        var cpuInfo: processor_info_array_t?
        var numCPUInfo: mach_msg_type_number_t = 0

        let err = host_processor_info(
            mach_host_self(),
            PROCESSOR_CPU_LOAD_INFO,
            &numCPUs,
            &cpuInfo,
            &numCPUInfo
        )

        guard err == KERN_SUCCESS, let currentInfo = cpuInfo else { return }

        if let prevInfo = prevCPUInfo, prevCPUInfoCount == numCPUInfo {
            var totalUsed: Double = 0
            var totalTicks: Double = 0

            for i in 0..<Int(numCPUs) {
                let base = Int(CPU_STATE_MAX) * i
                let user = Double(currentInfo[base + Int(CPU_STATE_USER)] - prevInfo[base + Int(CPU_STATE_USER)])
                let sys = Double(currentInfo[base + Int(CPU_STATE_SYSTEM)] - prevInfo[base + Int(CPU_STATE_SYSTEM)])
                let nice = Double(currentInfo[base + Int(CPU_STATE_NICE)] - prevInfo[base + Int(CPU_STATE_NICE)])
                let idle = Double(currentInfo[base + Int(CPU_STATE_IDLE)] - prevInfo[base + Int(CPU_STATE_IDLE)])

                let used = max(0, user + sys + nice)
                let all = max(0, used + idle)
                totalUsed += used
                totalTicks += all
            }

            if totalTicks > 0 {
                let pct = min(max((totalUsed / totalTicks) * 100.0, 0), 100)
                cpuUsagePercent = pct
                cpuHistory.append(pct)
                if cpuHistory.count > 30 {
                    cpuHistory.removeFirst(cpuHistory.count - 30)
                }
            }

            let prevSize = vm_size_t(MemoryLayout<integer_t>.stride * Int(prevCPUInfoCount))
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: prevInfo), prevSize)
        }

        prevCPUInfo = currentInfo
        prevCPUInfoCount = numCPUInfo
    }

    private func updateNetwork() {
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let firstAddr = ifaddrPtr else { return }
        defer { freeifaddrs(ifaddrPtr) }

        var totalIn: UInt64 = 0
        var totalOut: UInt64 = 0

        var cursor: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let addr = cursor {
            let flags = Int32(addr.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0

            if isUp && !isLoopback,
               let sa = addr.pointee.ifa_addr,
               sa.pointee.sa_family == UInt8(AF_LINK),
               let namePtr = addr.pointee.ifa_name,
               let dataPtr = addr.pointee.ifa_data {
                let name = String(cString: namePtr)
                if name.hasPrefix("en") || name.hasPrefix("pdp_ip") || name.hasPrefix("utun") {
                    let netData = dataPtr.assumingMemoryBound(to: if_data.self).pointee
                    totalIn &+= UInt64(netData.ifi_ibytes)
                    totalOut &+= UInt64(netData.ifi_obytes)
                }
            }
            cursor = addr.pointee.ifa_next
        }

        let now = Date()
        if let lastTime = prevNetTimestamp {
            let dt = now.timeIntervalSince(lastTime)
            if dt > 0.2 {
                let deltaIn = totalIn >= prevNetIn ? Double(totalIn - prevNetIn) : 0
                let deltaOut = totalOut >= prevNetOut ? Double(totalOut - prevNetOut) : 0
                network = NetworkStats(
                    downloadBytesPerSec: deltaIn / dt,
                    uploadBytesPerSec: deltaOut / dt
                )
            }
        }
        prevNetIn = totalIn
        prevNetOut = totalOut
        prevNetTimestamp = now
    }

    func updateProcesses() {
        bgQueue.async { [weak self] in
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/bin/ps")
            proc.arguments = ["-axo", "pid=,rss=,pcpu=,comm="]

            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = FileHandle.nullDevice

            do {
                try proc.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                proc.waitUntilExit()

                guard let output = String(data: data, encoding: .utf8) else { return }
                var parsed: [ProcessItem] = []

                for line in output.split(separator: "\n") {
                    let trimmed = line.trimmingCharacters(in: .whitespaces)
                    if trimmed.isEmpty { continue }

                    // Parse 3 numeric fields then remainder is comm
                    let scanner = Scanner(string: trimmed)
                    guard let pidVal = scanner.scanInt32(),
                          let rssKB = scanner.scanInt64(),
                          let cpuVal = scanner.scanDouble() else { continue }

                    let restIndex = scanner.currentIndex
                    let comm = String(trimmed[restIndex...]).trimmingCharacters(in: .whitespaces)
                    if comm.isEmpty || pidVal <= 1 { continue }

                    let cleanName = Self.extractDisplayName(from: comm)
                    let bytes = UInt64(max(rssKB, 0)) * 1024
                    parsed.append(ProcessItem(
                        id: pidVal,
                        name: cleanName,
                        fullCommand: comm,
                        memoryBytes: bytes,
                        cpuPercent: cpuVal
                    ))
                }

                Task { @MainActor [weak self] in
                    self?.allProcessesCache = parsed
                    self?.applyProcessSort()
                }
            } catch {
                // Ignore transient errors
            }
        }
    }

    private func applyProcessSort() {
        let sorted: [ProcessItem]
        switch sortMode {
        case .memory:
            sorted = allProcessesCache.sorted { $0.memoryBytes > $1.memoryBytes }
        case .cpu:
            sorted = allProcessesCache.sorted { $0.cpuPercent > $1.cpuPercent }
        }
        topProcesses = Array(sorted.prefix(6))
    }

    nonisolated private static func extractDisplayName(from commandPath: String) -> String {
        if let appRange = commandPath.range(of: ".app/") {
            let prefix = commandPath[..<appRange.lowerBound]
            if let lastSlash = prefix.lastIndex(of: "/") {
                let appName = String(prefix[prefix.index(after: lastSlash)...])
                if !appName.isEmpty {
                    return appName
                }
            }
        }
        let lastComponent = (commandPath as NSString).lastPathComponent
        return lastComponent.isEmpty ? commandPath : lastComponent
    }

    func terminateProcess(_ item: ProcessItem, force: Bool = false) -> Bool {
        let sig = force ? SIGKILL : SIGTERM
        let status = Darwin.kill(item.id, sig)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            self?.updateProcesses()
            self?.updateMemory()
        }
        return status == 0
    }
}

func formatSpeed(_ bytesPerSec: Double) -> String {
    if bytesPerSec >= 1_000_000 {
        return String(format: "%.1f MB/s", bytesPerSec / 1_000_000)
    } else if bytesPerSec >= 1_000 {
        return String(format: "%.0f KB/s", bytesPerSec / 1_000)
    } else {
        return String(format: "%.0f B/s", bytesPerSec)
    }
}

func formatBytes(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

func formatMemoryBytes(_ bytes: UInt64) -> String {
    let gb = Double(bytes) / 1_073_741_824.0
    if gb >= 1.0 {
        return String(format: "%.1f GB", gb)
    }
    let mb = Double(bytes) / 1_048_576.0
    return String(format: "%.0f MB", mb)
}
