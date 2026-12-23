import AquariumCore
import Darwin
import Foundation

/// macOS'tan gerçek süreçleri okur. Yalnızca okur; hiçbir sürece sinyal göndermez, sudo istemez.
/// Tek bir kuyruktan çağrılmalı.
public final class LiveSource: ProcessSource {
    private struct Identity { let name: String, group: String }
    private struct Entry { let id: ProcessID, comm: String }

    private var previousCPU: [ProcessID: UInt64] = [:]
    private var previousTime: UInt64 = 0
    private var previousTicks: (busy: UInt64, total: UInt64)?
    private var identities: [ProcessID: Identity] = [:]

    private var language = Language.current

    public init() {}

    public func sample() -> Snapshot {
        if language != .current { language = .current; identities = [:] }  // adların içinde çeviri var
        let entries = Self.ownProcesses()
        // Süre ve CPU aynı birimde (mach tick), oran doğrudan çekirdek kullanımıdır.
        // Bu saat uykuda durduğu için uyanınca sahte bir sıçrama olmaz.
        let now = mach_absolute_time()
        let elapsed = previousTime == 0 ? 0 : now - previousTime
        var cpuNow: [ProcessID: UInt64] = [:]
        var result: [ProcessSample] = []
        for e in entries {
            guard let usage = Self.usage(e.id.pid) else { continue }  // okunamıyor ya da az önce kapandı
            cpuNow[e.id] = usage.cpu
            var percent = 0.0
            if elapsed > 0, let before = previousCPU[e.id], usage.cpu >= before {
                percent = Double(usage.cpu - before) / Double(elapsed) * 100
            }
            let who = identities[e.id] ?? Self.identify(e)
            identities[e.id] = who
            result.append(ProcessSample(id: e.id, name: who.name, group: who.group, cpu: percent, memory: usage.memory))
        }
        previousCPU = cpuNow
        previousTime = now
        identities = identities.filter { cpuNow[$0.key] != nil }
        let memory = Self.memory()
        return Snapshot(processes: result, totalCPU: totalCPU(), usedMemory: memory.used,
                        totalMemory: ProcessInfo.processInfo.physicalMemory,
                        swapUsed: Self.swapUsed(), pressure: Self.pressure())
    }

    // MARK: - Süreçler

    private static func ownProcesses() -> [Entry] {
        let me = geteuid()
        return ProcessTable.all().compactMap { p in
            guard p.kp_proc.p_pid > 0, p.kp_eproc.e_ucred.cr_uid == me, Int32(p.kp_proc.p_stat) != SZOMB else { return nil }
            return Entry(id: ProcessTable.id(p), comm: ProcessTable.command(p))
        }
    }

    private static func usage(_ pid: Int32) -> (cpu: UInt64, memory: UInt64)? {
        var info = rusage_info_v2()
        let ok = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) }
        }
        // phys_footprint: Etkinlik Monitörü'nün "Bellek" sütunuyla aynı ölçü.
        return ok == 0 ? (info.ri_user_time + info.ri_system_time, info.ri_phys_footprint) : nil
    }

    /// Sistem servislerinin hangi uygulama adına çalıştığını söyler (Safari sekmeleri → Safari).
    /// Belgelenmemiş bir çağrı; bulunamazsa servis kendi adıyla görünür.
    private static let responsiblePID: (@convention(c) (Int32) -> Int32)? = {
        guard let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid") else { return nil }
        return unsafeBitCast(f, to: (@convention(c) (Int32) -> Int32).self)
    }()

    private static func identify(_ e: Entry) -> Identity {
        let own = ProcessTable.path(e.id.pid)
        let (name, group) = names(path: own, fallback: e.comm)
        if own.contains(".xpc/"), !own.contains(".app/"), let owner = responsiblePID?(e.id.pid), owner > 0, owner != e.id.pid {
            let ownerPath = ProcessTable.path(owner)
            if ownerPath.contains(".app/") {
                let app = names(path: ownerPath, fallback: name).group
                let part = name.split(separator: ".").last.map(String.init) ?? name
                return Identity(name: "\(app) (\(part == "WebContent" ? L("tab", "sekme") : part))", group: app)
            }
        }
        return Identity(name: name, group: group)
    }

    /// Yoldan görünen ad ve sürü. En dıştaki .app sürüyü belirler; böylece tarayıcı sekmeleri tarayıcıya bağlanır.
    static func names(path: String, fallback: String) -> (name: String, group: String) {
        let parts = path.split(separator: "/").map(String.init)
        guard let exe = parts.last else { return (fallback, fallback) }
        let apps = parts.dropLast().filter { $0.hasSuffix(".app") }.map { String($0.dropLast(4)) }
        if let outer = apps.first { return (apps.count > 1 ? apps.last! : outer, outer) }
        // Bazı araçlar dosyaya sürüm numarası koyar (…/claude/versions/2.1.0); üst klasör daha anlamlı.
        if exe.allSatisfy({ $0.isNumber || $0 == "." }) {
            let better = parts.dropLast().last { $0 != "versions" && !$0.allSatisfy { $0.isNumber || $0 == "." } }
            let name = better ?? fallback
            return (name, name)
        }
        return (exe, exe)
    }

    // MARK: - Makine

    private func totalCPU() -> Double {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count) }
        }
        guard kr == KERN_SUCCESS else { return 0 }
        let t = info.cpu_ticks   // user, system, idle, nice
        let busy = UInt64(t.0) + UInt64(t.1) + UInt64(t.3), total = busy + UInt64(t.2)
        defer { previousTicks = (busy, total) }
        guard let p = previousTicks, total > p.total, busy >= p.busy else { return 0 }
        return Double(busy - p.busy) / Double(total - p.total)
    }

    private static func memory() -> (used: UInt64, compressed: UInt64) {
        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let kr = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(host, HOST_VM_INFO64, $0, &count) }
        }
        guard kr == KERN_SUCCESS else { return (0, 0) }
        let page = UInt64(getpagesize())
        let app = UInt64(vm.internal_page_count) - min(UInt64(vm.purgeable_count), UInt64(vm.internal_page_count))
        let compressed = UInt64(vm.compressor_page_count)
        return ((app + UInt64(vm.wire_count) + compressed) * page, compressed * page)
    }

    private static func swapUsed() -> UInt64 {
        var s = xsw_usage(), size = MemoryLayout<xsw_usage>.size
        return sysctlbyname("vm.swapusage", &s, &size, nil, 0) == 0 ? s.xsu_used : 0
    }

    private static func pressure() -> MemoryPressure {
        var level: Int32 = 1, size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else { return .normal }
        return level >= 4 ? .critical : level >= 2 ? .warning : .normal
    }
}
