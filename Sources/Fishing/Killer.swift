import AquariumCore
import Darwin
import Foundation
import ProcessReader

/// İşletim sistemiyle temas eden tek yüzey; testlerde sahtesi takılır.
public protocol ProcessSystem {
    var me: Int32 { get }
    var uid: UInt32 { get }
    func facts(_ pid: Int32) -> ProcessFacts?
    /// Başarılıysa 0, değilse errno.
    func send(_ signal: Int32, to pid: Int32) -> Int32
}

public struct RealSystem: ProcessSystem {
    public init() {}
    public var me: Int32 { getpid() }
    public var uid: UInt32 { geteuid() }
    public func facts(_ pid: Int32) -> ProcessFacts? { ProcessTable.facts(pid) }
    public func send(_ signal: Int32, to pid: Int32) -> Int32 { kill(pid, signal) == 0 ? 0 : errno }
}

public enum SignalOutcome: Equatable, Sendable {
    case sent
    case alreadyGone
    /// PID artık başka bir sürece ait; hiçbir şey gönderilmedi.
    case pidReused
    case protected(ProtectionReason)
    /// SIGKILL istendi ama önce SIGTERM gönderilip 5 saniye beklenmemiş.
    case tooEarly
    case failed
}

/// Oltanın sürece dokunan ucu. Demo modunda sahte bir uç kullanılır.
public protocol Catcher: AnyObject {
    func protection(_ id: ProcessID) -> ProtectionReason?
    func isAlive(_ id: ProcessID) -> Bool
    func terminate(_ id: ProcessID) -> SignalOutcome
    func forceKill(_ id: ProcessID) -> SignalOutcome
}

public final class Killer: Catcher {
    public static let patience: TimeInterval = 5
    private let system: ProcessSystem
    private let now: () -> TimeInterval
    private var terminatedAt: [ProcessID: TimeInterval] = [:]

    public init(system: ProcessSystem = RealSystem(), now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.system = system
        self.now = now
    }

    private func ancestors() -> Set<Int32> {
        var found: Set<Int32> = [], pid = system.me
        while let p = system.facts(pid)?.parent, p > 0, found.insert(p).inserted { pid = p }
        return found
    }

    private func reason(_ f: ProcessFacts) -> ProtectionReason? {
        Protection.reason(f, me: system.me, uid: system.uid, ancestors: ancestors())
    }

    public func protection(_ id: ProcessID) -> ProtectionReason? {
        guard let f = system.facts(id.pid), f.id == id else { return .unknown }
        return reason(f)
    }

    public func isAlive(_ id: ProcessID) -> Bool {
        guard let f = system.facts(id.pid) else { return false }
        return f.id == id && !f.isZombie
    }

    public func terminate(_ id: ProcessID) -> SignalOutcome {
        let result = signal(SIGTERM, id)
        if result == .sent, terminatedAt[id] == nil { terminatedAt[id] = now() }
        return result
    }

    public func forceKill(_ id: ProcessID) -> SignalOutcome {
        guard let t = terminatedAt[id], now() - t >= Self.patience else { return .tooEarly }
        return signal(SIGKILL, id)
    }

    private func signal(_ signal: Int32, _ id: ProcessID) -> SignalOutcome {
        // Koruma da kimlik de sinyalden hemen önce, taze bilgiyle sınanır.
        guard let first = system.facts(id.pid), !first.isZombie else { return .alreadyGone }
        guard first.id == id else { return .pidReused }
        if let why = reason(first) { return .protected(why) }
        // Üst süreçleri taramak zaman aldı; son söz yine başlangıç zamanının.
        guard let last = system.facts(id.pid) else { return .alreadyGone }
        guard last.id == id else { return .pidReused }
        switch system.send(signal, to: id.pid) {
        case 0: return .sent
        case ESRCH: return .alreadyGone
        default: return .failed
        }
    }
}

/// Demo modu: hiçbir gerçek sürece bakmaz, sinyal göndermez; yalnızca sahte balığı kaldırır.
public final class DemoCatcher: Catcher {
    private let source: DemoSource
    private let now: () -> TimeInterval
    private var leaving: [ProcessID: TimeInterval] = [:]
    private var gone: Set<ProcessID> = []

    public init(source: DemoSource, now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.source = source
        self.now = now
    }

    public func protection(_ id: ProcessID) -> ProtectionReason? { source.name(of: id) == "Finder" ? .system : nil }
    public func isAlive(_ id: ProcessID) -> Bool {
        if let t = leaving[id], now() >= t { remove(id) }
        return !gone.contains(id)
    }
    public func terminate(_ id: ProcessID) -> SignalOutcome {
        if let why = protection(id) { return .protected(why) }
        // CPU canavarı inat eder; "zorla kapat" sorusu da videoda görünsün.
        if source.name(of: id) != "node" { leaving[id] = now() + 0.7 }
        return .sent
    }
    public func forceKill(_ id: ProcessID) -> SignalOutcome { remove(id); return .sent }
    private func remove(_ id: ProcessID) { gone.insert(id); source.remove(id) }
}
