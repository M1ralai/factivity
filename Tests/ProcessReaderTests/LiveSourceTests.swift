import AquariumCore
import XCTest
@testable import ProcessReader

final class LiveSourceTests: XCTestCase {
    /// Yalnızca testin kendi başlattığı süreci kapatır.
    private func spawn(_ path: String, _ args: [String]) throws -> Process {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path); p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        try p.run()
        addTeardownBlock { if p.isRunning { p.terminate(); p.waitUntilExit() } }
        return p
    }

    func testBusyAndIdleChildrenAreMeasured() throws {
        let busy = try spawn("/usr/bin/yes", []), idle = try spawn("/bin/sleep", ["30"])
        let s = LiveSource()
        let first = s.sample()
        XCTAssertEqual(first.processes.first { $0.id.pid == busy.processIdentifier }?.cpu, 0, "ilk ölçümde fark yok")
        Thread.sleep(forTimeInterval: 1.5)
        let second = s.sample()
        let b = try XCTUnwrap(second.processes.first { $0.id.pid == busy.processIdentifier })
        let i = try XCTUnwrap(second.processes.first { $0.id.pid == idle.processIdentifier })
        XCTAssertGreaterThan(b.cpu, 50); XCTAssertLessThan(b.cpu, 110)
        XCTAssertLessThan(i.cpu, 2)
        XCTAssertEqual(b.name, "yes")
        XCTAssertGreaterThan(i.memory, 0)
    }

    func testExitedProcessDisappears() throws {
        let p = try spawn("/bin/sleep", ["30"])
        let s = LiveSource()
        XCTAssertTrue(s.sample().processes.contains { $0.id.pid == p.processIdentifier })
        p.terminate(); p.waitUntilExit()
        XCTAssertFalse(s.sample().processes.contains { $0.id.pid == p.processIdentifier })
    }

    func testMachineTotalsAreSane() {
        let s = LiveSource()
        _ = s.sample(); Thread.sleep(forTimeInterval: 0.5)
        let r = s.sample()
        XCTAssertTrue((0...1).contains(r.totalCPU))
        XCTAssertGreaterThan(r.usedMemory, r.totalMemory / 20)
        XCTAssertLessThanOrEqual(r.usedMemory, r.totalMemory)
        XCTAssertTrue(r.processes.allSatisfy { $0.cpu >= 0 && $0.cpu.isFinite && !$0.name.isEmpty })
    }

    func testNames() {
        let helper = "/Applications/Google Chrome.app/Contents/Frameworks/X.framework/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)"
        XCTAssertEqual(LiveSource.names(path: helper, fallback: "x").group, "Google Chrome")
        XCTAssertEqual(LiveSource.names(path: helper, fallback: "x").name, "Google Chrome Helper (Renderer)")
        XCTAssertEqual(LiveSource.names(path: "/bin/zsh", fallback: "x").name, "zsh")
        XCTAssertEqual(LiveSource.names(path: "/u/share/claude/versions/2.1.0", fallback: "x").name, "claude")
        XCTAssertEqual(LiveSource.names(path: "", fallback: "comm").name, "comm")
    }
}
