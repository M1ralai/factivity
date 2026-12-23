import AquariumCore
import Foundation

/// Bir balık yakalamanın adımları. Her sinyal, kullanıcının ayrı bir onayından sonra gider.
public final class FishingTrip {
    public struct Catch: Equatable, Sendable {
        public var target: ProcessSample
        /// Sürünün başı yakalandıysa kapatılabilecek bütün üyeler (baş dahil), yoksa boş.
        public var school: [ProcessSample]
        /// Sürüde korunduğu için dokunulmayacakların sayısı.
        public var protectedCount: Int
    }
    public enum Phase: Equatable, Sendable {
        case idle
        case asking(Catch)
        case waiting([ProcessSample])
        /// 5 saniyede kapanmayanlar; SIGKILL için ayrıca onay bekler.
        case askingForce([ProcessSample])
        case finished(String)
    }
    public enum Choice { case one, school }

    public private(set) var phase: Phase = .idle
    private let catcher: Catcher
    private let now: () -> TimeInterval
    private var since: TimeInterval = 0
    private var forced = false

    public init(catcher: Catcher, now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.catcher = catcher
        self.now = now
    }

    /// Balık oltaya geldi: henüz hiçbir şey gönderilmez, yalnızca sorulur.
    public func hook(_ target: ProcessSample, among all: [ProcessSample]) {
        forced = false
        if let why = catcher.protection(target.id) { phase = .finished(L("\(target.name) is protected: \(why.text)", "\(target.name) korumalı: \(why.text)")); return }
        let group = all.filter { $0.group == target.group }
        let head = group.max { $0.memory != $1.memory ? $0.memory < $1.memory : $0.id.pid > $1.id.pid }
        guard group.count > 1, head?.id == target.id else {
            phase = .asking(Catch(target: target, school: [], protectedCount: 0)); return
        }
        let free = group.filter { catcher.protection($0.id) == nil }.sorted { $0.memory > $1.memory }
        phase = .asking(Catch(target: target, school: free.count > 1 ? free : [], protectedCount: group.count - free.count))
    }

    public func confirm(_ choice: Choice) {
        guard case .asking(let c) = phase else { return }
        let targets = choice == .school && !c.school.isEmpty ? c.school : [c.target]
        send(targets) { catcher.terminate($0) }
    }

    public func confirmForce() {
        guard case .askingForce(let left) = phase else { return }
        forced = true
        send(left) { catcher.forceKill($0) }
    }

    private func send(_ targets: [ProcessSample], _ action: (ProcessID) -> SignalOutcome) {
        var pending: [ProcessSample] = [], refusal: String?
        for t in targets {
            switch action(t.id) {
            case .sent: pending.append(t)
            case .alreadyGone: break
            case .pidReused: refusal = L("Stopped: PID \(t.id.pid) now belongs to another program", "Vazgeçildi: PID \(t.id.pid) artık başka bir programa ait")
            case .protected(let why): refusal = L("\(t.name) is protected: \(why.text)", "\(t.name) korumalı: \(why.text)")
            case .tooEarly, .failed: refusal = L("Could not close \(t.name)", "\(t.name) kapatılamadı")
            }
        }
        since = now()
        if !pending.isEmpty { phase = .waiting(pending) } else { phase = .finished(refusal ?? L("Already closed", "Zaten kapanmış")) }
    }

    /// Saniyede birkaç kez çağrılır.
    public func tick() {
        switch phase {
        case .asking(let c):
            if !catcher.isAlive(c.target.id) { phase = .finished(L("\(c.target.name) closed on its own", "\(c.target.name) kendiliğinden kapandı")) }
        case .waiting(let list):
            let left = list.filter { catcher.isAlive($0.id) }
            if left.isEmpty {
                phase = .finished(list.count == 1 ? L("\(list[0].name) closed", "\(list[0].name) kapandı") : L("\(list[0].group): \(list.count) processes closed", "\(list[0].group): \(list.count) süreç kapandı"))
            } else if now() - since >= Killer.patience + 0.05 {
                phase = forced ? .finished(L("Could not close \(left[0].name)", "\(left[0].name) kapatılamadı")) : .askingForce(left)
            }
        case .askingForce(let list):
            if !list.contains(where: { catcher.isAlive($0.id) }) { phase = .finished(L("\(list[0].name) closed", "\(list[0].name) kapandı")) }
        case .idle, .finished: break
        }
    }

    public func cancel() { phase = .idle }
}
