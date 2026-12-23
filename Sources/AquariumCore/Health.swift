import Foundation

public struct Problem: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// Bir süreç uzun süredir en az bir çekirdeği dolduruyor.
        case runaway
        /// Swap hızla büyüyor; değer son bir dakikadaki artış (bayt).
        case swapGrowing(UInt64)
        case memoryCritical
    }
    public var kind: Kind
    /// Sorunun en olası kaynağı.
    public var culprit: ProcessID?
    public var culpritName: String
}

/// Anlık dalgalanmalara değil, süren sorunlara bakar. Saniyede bir ölçüm bekler.
public struct HealthMonitor {
    static let runawayCPU = 90.0, calmCPU = 60.0
    static let runawaySeconds = 30
    static let swapWindow = 60
    static let swapGrowth: UInt64 = 400 * 1_048_576
    static let holdSeconds = 12

    private var hot: [ProcessID: Int] = [:]
    private var swap: [UInt64] = []
    private var held: (problem: Problem, left: Int)?

    public init() {}

    public mutating func reset() { self = HealthMonitor() }

    public mutating func update(_ s: Snapshot) -> [Problem] {
        var problems: [Problem] = []
        if let m = memoryProblem(s) {
            held = (m, Self.holdSeconds)
            problems.append(m)
        } else if let h = held, h.left > 0 {
            // Eşikte gidip gelirken uyarı yanıp sönmesin.
            held = (h.problem, h.left - 1)
            problems.append(h.problem)
        }

        var next: [ProcessID: Int] = [:]
        for p in s.processes {
            let n = hot[p.id] ?? 0
            if p.cpu >= Self.runawayCPU { next[p.id] = n + 1 }
            else if n >= Self.runawaySeconds, p.cpu >= Self.calmCPU { next[p.id] = n }
            else if n > 1 { next[p.id] = min(n, Self.runawaySeconds + 5) - 6 }  // birkaç saniyelik düşüş sayacı hemen silmez
        }
        hot = next.filter { $0.value > 0 }
        problems += s.processes.filter { hot[$0.id, default: 0] >= Self.runawaySeconds }
            .sorted { $0.cpu > $1.cpu }
            .map { Problem(kind: .runaway, culprit: $0.id, culpritName: $0.name) }
        return problems
    }

    private mutating func memoryProblem(_ s: Snapshot) -> Problem? {
        swap.append(s.swapUsed)
        if swap.count > Self.swapWindow { swap.removeFirst() }
        let low = swap.min() ?? s.swapUsed
        let grown = s.swapUsed - min(low, s.swapUsed)
        // Dolu ama sabit swap macOS'ta olağan; sorun olan büyümesi ya da kritik baskı.
        let kind: Problem.Kind
        if s.pressure == .critical { kind = .memoryCritical }
        else if grown >= Self.swapGrowth { kind = .swapGrowing(grown) }
        else { return nil }
        let groups = Dictionary(grouping: s.processes, by: \.group)
        let worst = groups.max { a, b in
            let x = a.value.reduce(0) { $0 + $1.memory }, y = b.value.reduce(0) { $0 + $1.memory }
            return x != y ? x < y : a.key < b.key
        }
        let head = worst?.value.max { $0.memory < $1.memory }
        return Problem(kind: kind, culprit: head?.id, culpritName: worst?.key ?? "")
    }
}
