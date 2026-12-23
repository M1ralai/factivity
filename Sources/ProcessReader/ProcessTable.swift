import AquariumCore
import Darwin
import Foundation

/// Bir sürecin o anki, çekirdekten okunmuş kimliği.
public struct ProcessFacts: Equatable, Sendable {
    public var id: ProcessID
    public var parent: Int32
    public var uid: UInt32
    public var command: String
    public var path: String
    public var isZombie: Bool
    public init(id: ProcessID, parent: Int32, uid: UInt32, command: String, path: String, isZombie: Bool = false) {
        self.id = id; self.parent = parent; self.uid = uid
        self.command = command; self.path = path; self.isZombie = isZombie
    }
}

public enum ProcessTable {
    static func all() -> [kinfo_proc] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL]
        let stride = MemoryLayout<kinfo_proc>.stride
        // Liste iki çağrı arasında büyüyebilir; o durumda yeniden dene.
        for _ in 0..<4 {
            var size = 0
            guard sysctl(&mib, 3, nil, &size, nil, 0) == 0 else { return [] }
            var list = [kinfo_proc](repeating: kinfo_proc(), count: size / stride + 32)
            size = list.count * stride
            if sysctl(&mib, 3, &list, &size, nil, 0) == 0 { return Array(list.prefix(size / stride)) }
        }
        return []
    }

    public static func facts(_ pid: Int32) -> ProcessFacts? {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var p = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride
        guard sysctl(&mib, 4, &p, &size, nil, 0) == 0, size > 0, p.kp_proc.p_pid == pid else { return nil }
        return ProcessFacts(id: id(p), parent: p.kp_eproc.e_ppid, uid: p.kp_eproc.e_ucred.cr_uid,
                            command: command(p), path: path(pid), isZombie: Int32(p.kp_proc.p_stat) == SZOMB)
    }

    static func id(_ p: kinfo_proc) -> ProcessID {
        let t = p.kp_proc.p_un.__p_starttime
        return ProcessID(pid: p.kp_proc.p_pid, startTime: UInt64(t.tv_sec) * 1_000_000 + UInt64(t.tv_usec))
    }

    static func command(_ p: kinfo_proc) -> String {
        withUnsafeBytes(of: p.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    static func path(_ pid: Int32) -> String {
        var buffer = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : ""
    }
}
