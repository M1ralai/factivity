import XCTest
@testable import AquariumCore

final class TankTests: XCTestCase {
    private func proc(_ pid: Int32, _ name: String = "a", group: String? = nil, cpu: Double = 0, mb: UInt64 = 100, start: UInt64 = 1) -> ProcessSample {
        ProcessSample(id: ProcessID(pid: pid, startTime: start), name: name, group: group, cpu: cpu, memory: mb * 1_048_576)
    }
    private func snap(_ p: [ProcessSample], cpu: Double = 0.2) -> Snapshot { Snapshot(processes: p, totalCPU: cpu, usedMemory: 0) }
    private func tank(max: Int = 25) -> Tank { Tank(width: 460, height: 260, scale: 1, maxFish: max) }
    private func run(_ t: Tank, _ seconds: Double) { for _ in 0..<Int(seconds * 30) { t.step(1.0 / 30) } }

    func testSizeIsLogarithmicWithSixClasses() {
        let mb: [UInt64] = [6, 100, 400, 1500, 4000, 9000]
        XCTAssertEqual(mb.map { Mapping.sizeClass(memory: $0 * 1_048_576) }, [0, 1, 2, 3, 4, 5])
    }

    func testLookIsStable() {
        // Sabit değer: özet değişirse herkesin balığı değişir.
        XCTAssertEqual(Mapping.fnv1a("a"), 0xaf63_dc4c_8601_ec8c)
        XCTAssertEqual(Mapping.look(group: "zsh"), Mapping.look(group: "zsh"))
    }

    func testBusyFishTravelsFurther() {
        let t = tank()
        t.apply(snap([proc(1, "idle"), proc(2, "busy", cpu: 100)]))
        var dist: [Int32: Double] = [:]
        for _ in 0..<600 {
            let before = Dictionary(uniqueKeysWithValues: t.fish.map { ($0.id.pid, $0.position) })
            t.step(1.0 / 30)
            for f in t.fish { dist[f.id.pid, default: 0] += hypot(f.position.x - before[f.id.pid]!.x, f.position.y - before[f.id.pid]!.y) }
        }
        XCTAssertGreaterThan(dist[2]!, dist[1]! * 4)
    }

    func testSpeedAndSizeChangeSmoothly() {
        let t = tank()
        t.apply(snap([proc(1, mb: 10)])); run(t, 1)
        t.apply(snap([proc(1, cpu: 150, mb: 9000)]))
        for _ in 0..<150 {
            let a = t.fish[0]; t.step(1.0 / 30); let b = t.fish[0]
            XCTAssertLessThan(abs(b.length - a.length), 4)
            XCTAssertLessThan(abs(b.speed - a.speed), 12)
        }
        XCTAssertEqual(t.fish[0].length, 88, accuracy: 2)
    }

    func testNewProcessDropsAndClosedProcessFloatsUp() {
        let t = tank()
        t.apply(snap([proc(1)]))
        XCTAssertEqual(t.fish[0].state, .swimming)
        t.apply(snap([proc(1), proc(2)]))
        XCTAssertEqual(t.fish[1].state, .dropping)
        XCTAssertGreaterThan(t.fish[1].position.y, t.height)
        run(t, 3)
        XCTAssertEqual(t.fish[1].state, .swimming)
        t.apply(snap([proc(1)])); run(t, 1.5)
        XCTAssertEqual(t.fish[1].state, .dying)
        XCTAssertGreaterThan(t.fish[1].bellyUp, 0.9)
        run(t, 20)
        XCTAssertEqual(t.fish.map(\.id.pid), [1])
    }

    func testReusedPidIsADifferentFish() {
        let t = tank()
        t.apply(snap([proc(1, start: 1)]))
        t.apply(snap([proc(1, start: 2)]))
        XCTAssertEqual(t.fish.map(\.state), [.dying, .dropping])
    }

    func testSchoolFollowsBiggest() {
        let t = tank()
        t.apply(snap([proc(1, group: "g", mb: 100), proc(2, group: "g", mb: 900), proc(3, group: "g", mb: 100), proc(4, "other")]))
        let head = t.fish.first { $0.id.pid == 2 }!
        XCTAssertNil(head.leader)
        XCTAssertEqual(t.fish.filter { $0.leader == head.id }.map(\.id.pid).sorted(), [1, 3])
        run(t, 12)
        var near = 0, total = 0
        for _ in 0..<300 {
            t.step(1.0 / 30)
            let h = t.fish.first { $0.id.pid == 2 }!
            for f in t.fish where f.leader == h.id {
                total += 1
                if hypot(f.position.x - h.position.x, f.position.y - h.position.y) < 110 { near += 1 }
            }
        }
        XCTAssertGreaterThan(Double(near) / Double(total), 0.9)
    }

    func testSelectionCapsAndDoesNotFlicker() {
        let t = tank(max: 5)
        let base = (1...10).map { proc(Int32($0), "p\($0)", cpu: 10) }
        t.apply(snap(base)); run(t, 1)
        let first = Set(t.fish.map(\.id))
        XCTAssertEqual(first.count, 5)
        for n in 0..<20 {
            t.apply(snap(base.map { var s = $0; s.cpu = 10 + Double((Int(s.id.pid) + n) % 4); return s })); run(t, 1)
        }
        XCTAssertEqual(Set(t.fish.map(\.id)), first)
        // Gerçekten meşgul olan yine de yer bulur; yerinden olan ölmüş gibi görünmez.
        var busy = base; busy[9].cpu = 150; busy[8].cpu = 150
        t.apply(snap(busy))
        XCTAssertFalse(t.fish.contains { $0.state == .dying })
        run(t, 3)
        XCTAssertTrue(t.fish.contains { $0.id.pid == 10 })
    }

    func testDemoStaysInsideTankAtEverySize() {
        for (w, h, s, m) in [(220.0, 220.0, 0.72, 12), (460, 260, 1, 25), (760, 430, 1.35, 60)] {
            let source = DemoSource(), t = Tank(width: w, height: h, scale: s, maxFish: m)
            for _ in 0..<90 {
                t.apply(source.sample())
                for _ in 0..<30 {
                    t.step(1.0 / 30)
                    for f in t.fish {
                        XCTAssertTrue(f.position.x.isFinite && f.position.y.isFinite)
                        XCTAssertTrue((0...w).contains(f.position.x), "\(f.sample.name)")
                        XCTAssertGreaterThan(f.position.y, t.floor)
                        if f.state == .swimming { XCTAssertLessThan(f.position.y, t.waterline + 1) }
                    }
                    XCTAssertLessThanOrEqual(t.bubbles.count, Tank.maxBubbles)
                }
                XCTAssertLessThanOrEqual(t.fish.filter { $0.state == .swimming || $0.state == .dropping }.count, m)
            }
        }
    }

    func testResizeKeepsFishInside() {
        let t = Tank(width: 760, height: 430, scale: 1.35, maxFish: 60)
        t.apply(DemoSource().sample()); run(t, 3)
        t.resize(width: 220, height: 220, scale: 0.72, maxFish: 12)
        XCTAssertTrue(t.fish.allSatisfy { (0...220).contains($0.position.x) && (0...220).contains($0.position.y) })
    }

    func testHookCatchesHoldsAndReleases() {
        let t = tank()
        t.apply(snap([proc(1, cpu: 100), proc(2)])); run(t, 1)
        t.cast(at: ProcessID(pid: 1, startTime: 1)); run(t, 6)
        XCTAssertEqual(t.hook?.phase, .holding)
        XCTAssertEqual(t.fish.first { $0.id.pid == 1 }?.state, .hooked)
        t.release(); run(t, 4)
        XCTAssertNil(t.hook)
        XCTAssertEqual(t.fish.first { $0.id.pid == 1 }?.state, .swimming)
    }

    func testCaughtFishIsReeledOutWhenProcessCloses() {
        let t = tank()
        t.apply(snap([proc(1), proc(2)])); run(t, 1)
        t.cast(at: ProcessID(pid: 1, startTime: 1)); run(t, 6)
        t.apply(snap([proc(2)]))
        XCTAssertEqual(t.hook?.phase, .reeling)
        run(t, 4)
        XCTAssertEqual(t.fish.map(\.id.pid), [2])
        XCTAssertNil(t.hook)
    }
}
