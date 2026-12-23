import XCTest
@testable import AquariumCore

final class HealthTests: XCTestCase {
    private func snap(cpu: Double = 0, swapMB: UInt64 = 1000, pressure: MemoryPressure = .normal) -> Snapshot {
        let mb: UInt64 = 1_048_576
        return Snapshot(processes: [
            ProcessSample(id: ProcessID(pid: 1, startTime: 1), name: "node", cpu: cpu, memory: 500 * mb),
            ProcessSample(id: ProcessID(pid: 2, startTime: 1), name: "Chrome", cpu: 0, memory: 300 * mb),
            ProcessSample(id: ProcessID(pid: 3, startTime: 1), name: "Sekme", group: "Chrome", cpu: 0, memory: 290 * mb),
        ], totalCPU: 0.2, usedMemory: 0, swapUsed: swapMB * mb, pressure: pressure)
    }

    func testShortSpikeIsNotAProblemButLongOneIs() {
        var h = HealthMonitor()
        for _ in 0..<20 { XCTAssertTrue(h.update(snap(cpu: 100)).isEmpty) }
        for _ in 0..<20 { XCTAssertTrue(h.update(snap(cpu: 5)).isEmpty) }
        var last: [Problem] = []
        for _ in 0..<31 { last = h.update(snap(cpu: 100)) }
        XCTAssertEqual(last.map(\.kind), [.runaway])
        XCTAssertEqual(last.first?.culpritName, "node")
        XCTAssertFalse(h.update(snap(cpu: 70)).isEmpty, "küçük düşüşte uyarı sönmemeli")
        for _ in 0..<10 { last = h.update(snap(cpu: 5)) }
        XCTAssertTrue(last.isEmpty)
    }

    func testFullButSteadySwapIsNormal() {
        var h = HealthMonitor()
        for _ in 0..<120 { XCTAssertTrue(h.update(snap(swapMB: 6000, pressure: .warning)).isEmpty) }
    }

    func testGrowingSwapBlamesBiggestAppIncludingItsChildren() {
        var h = HealthMonitor()
        _ = h.update(snap(swapMB: 1000))
        let p = h.update(snap(swapMB: 1500))
        XCTAssertEqual(p, [Problem(kind: .swapGrowing(500 * 1_048_576), culprit: ProcessID(pid: 2, startTime: 1), culpritName: "Chrome")])
        var last = p
        for _ in 0..<90 { last = h.update(snap(swapMB: 1500)) }
        XCTAssertTrue(last.isEmpty, "büyüme durunca uyarı kalkmalı")
    }

    func testCriticalPressure() {
        var h = HealthMonitor()
        XCTAssertEqual(h.update(snap(pressure: .critical)).first?.kind, .memoryCritical)
    }
}
