import Foundation

public struct Vec: Equatable, Sendable {
    public var x, y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
}

public struct Fish: Identifiable, Sendable {
    public enum State: Equatable, Sendable {
        case dropping      // yeni süreç, yukarıdan suya düşüyor
        case swimming
        case dying         // süreç kapandı, ters dönüp yüzeye çıkıyor
        case hooked        // oltada
        case leaving       // süreç yaşıyor ama artık gösterilmiyor, sessizce solar
    }

    public let id: ProcessID
    public var sample: ProcessSample
    public var look: Look
    public var state: State
    public var position: Vec
    public var velocity: Vec
    /// Yüzdeki yön: 1 sağ, -1 sol; dönerken arada değer alır.
    public var facing: Double
    public var length: Double
    public var speed: Double
    /// Kuyruk çırpma açısı (radyan), hızla birlikte daha çabuk ilerler.
    public var tailPhase: Double
    /// 0 düz, 1 tamamen ters.
    public var bellyUp: Double = 0
    public var opacity: Double
    public var leader: ProcessID?
    /// Sorunlu süreçte 0'dan 1'e çıkar; balık kızarır.
    public var heat: Double = 0
    /// Oltadayken yukarı bakış, 0...1.
    public var pull: Double = 0

    var target: Vec
    var retarget: Double
    var slot: Vec = Vec(0, 0)
    var bubbleIn: Double
}

public struct Hook: Sendable {
    public enum Phase: Equatable, Sendable {
        case casting       // iniyor
        case holding       // balık oltada, onay bekleniyor
        case reeling       // balıkla birlikte sudan çıkıyor
        case releasing     // boş dönüyor
    }
    public var target: ProcessID
    public var position: Vec
    public var phase: Phase
}

public struct Bubble: Sendable {
    public var position: Vec
    public var radius: Double
    public var wobble: Double
    public var age: Double = 0
}

struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9e37_79b9_7f4a_7c15
        var z = state
        z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
        z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
        return z ^ (z >> 31)
    }
}

/// Ekrandan bağımsız akvaryum. Koordinatlar punto, y yukarı doğru artar.
public final class Tank {
    public private(set) var width: Double
    public private(set) var height: Double
    public private(set) var scale: Double
    public private(set) var maxFish: Int
    public private(set) var fish: [Fish] = []
    public private(set) var bubbles: [Bubble] = []
    public private(set) var hook: Hook?
    /// Yumuşatılmış toplam CPU, 0...1.
    public private(set) var load = 0.0
    /// Yumuşatılmış bellek sıkıntısı, 0...1.
    public private(set) var stress = 0.0

    public var waterline: Double { height * 0.9 }
    public var floor: Double { height * 0.17 }

    static let maxBubbles = 140
    /// Yeni açılan bir uygulama birkaç saniye sonra büyüyüp seçilirse de suya düşerek girsin.
    static let newbornTicks = 12
    private var firstSeen: [ProcessID: Int] = [:]
    private var tick = 0
    /// Seçimde kullanılan yumuşatılmış CPU; bir saniyelik sıçramalar balıkları değiştirmesin.
    private var averageCPU: [ProcessID: Double] = [:]
    private var troubled: Set<ProcessID> = []
    private var targetLoad = 0.0
    private var targetStress = 0.0
    private var ambientBubble = 0.0
    private var rng: SeededRandom

    public init(width: Double, height: Double, scale: Double, maxFish: Int, seed: UInt64 = 7) {
        self.width = width; self.height = height
        self.scale = scale; self.maxFish = maxFish
        rng = SeededRandom(state: seed)
    }

    private func random(_ r: ClosedRange<Double>) -> Double { Double.random(in: r, using: &rng) }

    // MARK: - Ölçüm

    /// `quiet`: ara verdikten sonraki ilk ölçüm. Arada açılıp kapananlar için sahne oynatılmaz.
    public func apply(_ snapshot: Snapshot, problems: [Problem] = [], quiet: Bool = false) {
        tick += 1
        let first = tick == 1
        targetLoad = min(max(snapshot.totalCPU, 0), 1)
        let memoryTrouble = problems.contains { $0.kind != .runaway }
        targetStress = snapshot.pressure == .critical ? 1 : memoryTrouble ? 0.8 : snapshot.pressure == .warning ? 0.25 : 0
        troubled = Set(problems.compactMap(\.culprit))

        let alive = Dictionary(snapshot.processes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        firstSeen = firstSeen.filter { alive[$0.key] != nil }
        for id in alive.keys where firstSeen[id] == nil { firstSeen[id] = first || quiet ? -Self.newbornTicks : tick }
        averageCPU = alive.mapValues { s in
            let old = averageCPU[s.id] ?? s.cpu
            return old + (s.cpu - old) * 0.25
        }
        let chosen = select(snapshot.processes)

        for i in fish.indices where fish[i].state != .dying {
            if let s = alive[fish[i].id] {
                fish[i].sample = s
                if chosen.contains(s.id) {
                    if fish[i].state == .leaving { fish[i].state = .swimming }
                } else {
                    fish[i].state = .leaving
                    fish[i].leader = nil
                }
            } else if fish[i].state == .hooked {
                hook?.phase = .reeling
            } else if quiet || fish[i].state == .leaving {
                fish[i].state = .leaving
                fish[i].leader = nil
            } else {
                fish[i].state = .dying
                fish[i].leader = nil
            }
        }
        let present = Set(fish.map(\.id))
        for s in snapshot.processes where chosen.contains(s.id) && !present.contains(s.id) {
            fish.append(makeFish(s, dropping: tick - firstSeen[s.id]! < Self.newbornTicks, visible: first))
        }
        assignSchools()
    }

    /// CPU ve belleğe göre seçim. Zaten görünenler avantajlı, yoksa sınırdakiler sürekli yer değiştirir.
    private func select(_ all: [ProcessSample]) -> Set<ProcessID> {
        guard all.count > maxFish else { return Set(all.map(\.id)) }
        let shown = Set(fish.filter { $0.state == .swimming || $0.state == .dropping }.map(\.id))
        func score(_ s: ProcessSample) -> Double {
            if troubled.contains(s.id) || hook?.target == s.id { return .infinity }
            let base = min(averageCPU[s.id] ?? s.cpu, 200) / 100 + log2(1 + Double(s.memory) / 67_108_864) / 5
            return shown.contains(s.id) ? base * 1.35 + 0.05 : base
        }
        let ranked = all.map { ($0, score($0)) }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.id.pid < $1.0.id.pid }.map(\.0)
        // Tek bir uygulama (onlarca sekmesiyle) akvaryumun üçte birinden fazlasını kaplamasın.
        let cap = max(3, maxFish / 3)
        var perGroup: [String: Int] = [:], chosen: [ProcessID] = [], spare: [ProcessID] = []
        for s in ranked {
            if perGroup[s.group, default: 0] < cap { perGroup[s.group, default: 0] += 1; chosen.append(s.id) } else { spare.append(s.id) }
            if chosen.count == maxFish { break }
        }
        return Set(chosen + spare.prefix(maxFish - chosen.count))
    }

    private func makeFish(_ s: ProcessSample, dropping: Bool, visible: Bool) -> Fish {
        let length = Mapping.length(sizeClass: Mapping.sizeClass(memory: s.memory)) * scale
        let right = random(0...1) < 0.5
        let x = random(length...max(length, width - length))
        let y = dropping ? height + length : random(yRange(length))
        return Fish(
            id: s.id, sample: s, look: Mapping.look(group: s.group),
            state: dropping ? .dropping : .swimming,
            position: Vec(x, y), velocity: Vec(right ? 8 : -8, 0),
            facing: right ? 1 : -1, length: length,
            speed: Mapping.speed(cpu: s.cpu) * scale,
            tailPhase: random(0...6.28), opacity: dropping || visible ? 1 : 0,
            target: Vec(x, y), retarget: 0, bubbleIn: random(0.5...6))
    }

    private func assignSchools() {
        let members = Dictionary(grouping: fish.indices.filter {
            fish[$0].state == .swimming || fish[$0].state == .dropping
        }) { fish[$0].sample.group }
        for (_, idx) in members {
            let current = idx.first { h in
                fish[h].leader == nil && idx.contains { fish[$0].leader == fish[h].id }
            }
            var head = idx.max {
                let a = fish[$0].sample, b = fish[$1].sample
                return a.memory != b.memory ? a.memory < b.memory : a.id.pid > b.id.pid
            }!
            // Baş, ancak belirgin biçimde büyüğü çıkarsa değişir.
            if let c = current, Double(fish[head].sample.memory) < Double(fish[c].sample.memory) * 1.25 { head = c }
            fish[head].leader = nil
            let followers = idx.filter { $0 != head }.sorted { fish[$0].id.pid < fish[$1].id.pid }
            for (n, i) in followers.enumerated() {
                fish[i].leader = fish[head].id
                // Başın arkasında, iki yana açılan gevşek dizi.
                let row = Double(n / 3), col = Double(n % 3) - 1
                fish[i].slot = Vec(-(0.95 + row * 0.8 + abs(col) * 0.12), col * 0.62 + (row.truncatingRemainder(dividingBy: 2) * 0.25))
            }
        }
    }

    private func yRange(_ length: Double) -> ClosedRange<Double> {
        let lo = floor + length * 0.42, hi = waterline - length * 0.5
        return lo < hi ? lo...hi : (lo + hi) / 2...(lo + hi) / 2
    }

    // MARK: - Olta

    public func cast(at id: ProcessID) {
        guard hook == nil, let f = fish.first(where: { $0.id == id && $0.state == .swimming }) else { return }
        hook = Hook(target: id, position: Vec(f.position.x, height + 20 * scale), phase: .casting)
    }

    /// Balığı bırakır; olta boş döner.
    public func release() {
        guard let h = hook, h.phase == .casting || h.phase == .holding else { return }
        if let i = fish.firstIndex(where: { $0.id == h.target && $0.state == .hooked }) {
            fish[i].state = .swimming
            fish[i].retarget = 0
            fish[i].velocity = Vec(fish[i].facing * 60 * scale, -50 * scale)
        }
        hook?.phase = .releasing
    }

    private func stepHook(_ dt: Double) {
        guard var h = hook else { return }
        let i = fish.firstIndex { $0.id == h.target && ($0.state == .swimming || $0.state == .hooked) }
        switch h.phase {
        case .casting:
            guard let i else { h.phase = .releasing; break }
            let mouth = Vec(fish[i].position.x + fish[i].facing * fish[i].length * 0.48, fish[i].position.y)
            h.position.x += (mouth.x - h.position.x) * ease(9, dt)
            let dy = mouth.y - h.position.y
            h.position.y += max(-300 * scale * dt, min(dy, 300 * scale * dt))
            if abs(dy) < 5 * scale, abs(mouth.x - h.position.x) < 12 * scale {
                h.phase = .holding
                fish[i].state = .hooked
                fish[i].leader = nil
                fish[i].facing = fish[i].facing < 0 ? -1 : 1
                for _ in 0..<5 { addBubble(at: Vec(mouth.x + random(-6...6), mouth.y + random(-4...8)), radius: random(1.2...2.6)) }
            }
        case .holding:
            guard let i else { h.phase = .releasing; break }
            let y = max(floor + fish[i].length, waterline - fish[i].length * 0.35)
            h.position.y += (min(y, waterline - 6 * scale) - h.position.y) * ease(1.6, dt)
        case .reeling:
            h.position.y += 260 * scale * dt
            if let i, h.position.y > height + fish[i].length * 1.1 { fish.remove(at: i); h.phase = .releasing }
            else if i == nil { h.phase = .releasing }
        case .releasing:
            h.position.y += 380 * scale * dt
        }
        hook = h.phase == .releasing && h.position.y > height + 20 * scale ? nil : h
    }

    // MARK: - Hareket

    public func step(_ rawDt: Double) {
        let dt = min(max(rawDt, 0), 0.1)
        load += (targetLoad - load) * ease(0.6, dt)
        stress += (targetStress - stress) * ease(0.5, dt)
        stepHook(dt)
        let index = Dictionary(uniqueKeysWithValues: fish.indices.map { (fish[$0].id, $0) })
        for i in fish.indices { move(i, index, dt) }
        fish.removeAll { $0.opacity <= 0 && ($0.state == .dying || $0.state == .leaving) }
        stepBubbles(dt)
    }

    /// Kare hızından bağımsız yumuşatma katsayısı.
    private func ease(_ rate: Double, _ dt: Double) -> Double { 1 - exp(-rate * dt) }

    private func move(_ i: Int, _ index: [ProcessID: Int], _ dt: Double) {
        var f = fish[i]
        defer { fish[i] = f }
        let wantLength = Mapping.length(sizeClass: Mapping.sizeClass(memory: f.sample.memory)) * scale
        f.length += (wantLength - f.length) * ease(1.2, dt)
        f.speed += (Mapping.speed(cpu: f.sample.cpu) * scale - f.speed) * ease(1.5, dt)

        f.heat += ((troubled.contains(f.id) && f.state != .dying ? 1 : 0) - f.heat) * ease(1.2, dt)

        f.pull += ((f.state == .hooked ? 1 : 0) - f.pull) * ease(5, dt)

        switch f.state {
        case .hooked:
            guard let h = hook else { f.state = .swimming; return }
            f.tailPhase += dt * 17
            let a = Self.hookedAngle(f)
            f.position = Vec(h.position.x - f.facing * cos(a) * f.length * 0.43, h.position.y - sin(a) * f.length * 0.43)
            f.velocity = Vec(0, 0)
            return
        case .dropping:
            f.velocity.y -= 620 * scale * dt
            f.position.y += f.velocity.y * dt
            if f.position.y < waterline - f.length * 0.2 {
                f.state = .swimming
                f.velocity.y *= 0.45
                f.retarget = 0
                for _ in 0..<9 { addBubble(at: Vec(f.position.x + random(-0.5...0.5) * f.length, waterline - random(4...26) * scale), radius: random(1.2...3.6)) }
            }
            return
        case .dying:
            f.bellyUp += (1 - f.bellyUp) * ease(3, dt)
            f.velocity.x *= 1 - ease(1.5, dt)
            f.velocity.y += (26 * scale - f.velocity.y) * ease(1.5, dt)
            f.position.x += f.velocity.x * dt
            let top = waterline - f.length * 0.18
            f.position.y = min(f.position.y + f.velocity.y * dt, max(top, f.position.y))
            f.tailPhase += dt * 0.8
            if f.position.y >= top - 0.5 { f.opacity -= dt / 1.6 }
            clampX(&f)
            return
        case .leaving:
            f.opacity -= dt / 1.2
        case .swimming:
            f.opacity = min(1, f.opacity + dt / 1.2)
        }

        var speed = f.speed
        if let l = f.leader, let li = index[l] {
            let head = fish[li]
            let gap = head.length * 0.62
            f.target = Vec(head.position.x + f.slot.x * gap * head.facing + sin(f.tailPhase * 0.13) * 4,
                           head.position.y + f.slot.y * gap + cos(f.tailPhase * 0.11) * 4)
            let far = hypot(f.target.x - f.position.x, f.target.y - f.position.y)
            // Başın hızına uy; geride kaldıkça hızlan.
            speed = max(hypot(head.velocity.x, head.velocity.y), f.speed * 0.5) + far * 0.9
        } else {
            f.retarget -= dt
            let d = hypot(f.target.x - f.position.x, f.target.y - f.position.y)
            if f.retarget <= 0 || d < max(14 * scale, f.speed * 0.25) { pickTarget(&f) }
        }

        let dx = f.target.x - f.position.x, dy = f.target.y - f.position.y
        let d = max(hypot(dx, dy), 0.001)
        let k = f.leader == nil ? 1 : min(1, d / (10 * scale))
        let turn = ease(1.4 + speed / (45 * scale), dt)
        f.velocity.x += (dx / d * speed * k - f.velocity.x) * turn
        f.velocity.y += (dy / d * speed * 0.75 * k - f.velocity.y) * turn
        separate(&f, i, dt)

        f.position.x += f.velocity.x * dt
        f.position.y += f.velocity.y * dt
        clampX(&f)
        let ys = yRange(f.length)
        if f.position.y < ys.lowerBound { f.position.y += (ys.lowerBound - f.position.y) * ease(8, dt); f.velocity.y = max(0, f.velocity.y) }
        if f.position.y > ys.upperBound { f.position.y += (ys.upperBound - f.position.y) * ease(4, dt); f.velocity.y = min(0, f.velocity.y) }

        // Yön yalnızca belirgin yatay hızda değişir, yoksa yavaş balıklar titrer.
        if abs(f.velocity.x) > 3.5 * scale {
            f.facing += ((f.velocity.x > 0 ? 1 : -1) - f.facing) * ease(7, dt)
        } else if abs(f.facing) < 0.98 {
            f.facing += ((f.facing >= 0 ? 1 : -1) - f.facing) * ease(7, dt)
        }
        let actual = hypot(f.velocity.x, f.velocity.y) / scale
        f.tailPhase += dt * (3.2 + actual * 0.16)

        f.bubbleIn -= dt * (0.6 + load * 1.6 + min(f.sample.cpu, 120) / 45)
        if f.bubbleIn <= 0 {
            f.bubbleIn = random(3...8)
            let mouth = Vec(f.position.x + f.facing * f.length * 0.5, f.position.y + f.length * 0.02)
            for n in 0..<Int(random(1...3.99)) {
                addBubble(at: Vec(mouth.x + random(-2...2), mouth.y + Double(n) * 5 * scale), radius: random(1.1...2.2) + f.length / scale * 0.018)
            }
        }
    }

    /// Oltadaki balığın burnunun yukarı açısı; çırpınırken sallanır.
    public static func hookedAngle(_ f: Fish) -> Double { f.pull * (1.15 + sin(f.tailPhase * 0.45) * 0.16) }

    private func pickTarget(_ f: inout Fish) {
        let ys = yRange(f.length), margin = f.length * 0.7
        let xs = margin...max(margin, width - margin)
        // Genelde karşı tarafa yüz; dikine gidip gelmek balığa benzemiyor.
        let goRight = f.position.x < width / 2 ? random(0...1) < 0.85 : random(0...1) < 0.15
        let reach = random(0.3...0.85) * width
        let x = min(max(f.position.x + (goRight ? reach : -reach), xs.lowerBound), xs.upperBound)
        let y = f.position.y + random(-0.4...0.4) * (ys.upperBound - ys.lowerBound)
        f.target = Vec(x, y < ys.lowerBound || y > ys.upperBound ? random(ys) : y)
        f.retarget = random(5...14)
    }

    private func separate(_ f: inout Fish, _ i: Int, _ dt: Double) {
        for j in fish.indices where j != i && fish[j].state == .swimming {
            let o = fish[j]
            let dx = f.position.x - o.position.x, dy = f.position.y - o.position.y
            let near = (f.length + o.length) * (f.sample.group == o.sample.group ? 0.3 : 0.42)
            guard abs(dx) < near, abs(dy) < near else { continue }
            let d = max(hypot(dx, dy), 0.5)
            guard d < near else { continue }
            let push = (1 - d / near) * 60 * scale * dt * min(1.5, o.length / f.length)
            f.velocity.y += (dy >= 0 ? 1 : -1) * push
            f.velocity.x += dx / d * push * 0.4
        }
    }

    private func clampX(_ f: inout Fish) {
        let m = f.length * 0.5
        f.position.x = min(max(f.position.x, m), max(m, width - m))
    }

    // MARK: - Baloncuk

    private func addBubble(at p: Vec, radius: Double) {
        guard bubbles.count < Self.maxBubbles else { return }
        bubbles.append(Bubble(position: p, radius: radius * scale, wobble: random(0...6.28)))
    }

    private func stepBubbles(_ dt: Double) {
        ambientBubble -= dt * (0.25 + load * 2.6)
        if ambientBubble <= 0 {
            ambientBubble = random(0.6...1.6)
            addBubble(at: Vec(random(0.05...0.95) * width, floor), radius: random(1.2...3.4))
        }
        for i in bubbles.indices {
            bubbles[i].age += dt
            let r = bubbles[i].radius
            bubbles[i].position.y += (20 * scale + r * 6) * min(1, 0.35 + bubbles[i].age) * dt
            bubbles[i].position.x += sin(bubbles[i].age * 3.2 + bubbles[i].wobble) * 7 * scale * dt
        }
        let top = waterline
        bubbles.removeAll { $0.position.y + $0.radius >= top }
    }

    // MARK: - Sorgu

    /// Verilen noktadaki en öndeki (küçük balık öncelikli) balık.
    public func fish(at p: Vec) -> Fish? {
        fish.filter { f in
            f.state != .leaving && f.state != .dying && f.state != .hooked
                && abs(p.x - f.position.x) < max(f.length * 0.5, 11)
                && abs(p.y - f.position.y) < max(f.length * 0.34, 11)
        }.min { $0.length < $1.length }
    }

    public func resize(width: Double, height: Double, scale: Double, maxFish: Int) {
        let sx = width / self.width, sy = height / self.height, ss = scale / self.scale
        self.width = width; self.height = height; self.scale = scale; self.maxFish = maxFish
        bubbles.removeAll()
        release()
        hook = nil
        for i in fish.indices {
            fish[i].position.x *= sx; fish[i].position.y *= sy
            fish[i].target.x *= sx; fish[i].target.y *= sy
            fish[i].length *= ss; fish[i].speed *= ss
            clampX(&fish[i])
        }
    }
}
