import AquariumCore
import Darwin
import XCTest
import ProcessReader
@testable import Fishing

/// Gerçek sinyal gönderemeyen sahte sistem.
private final class FakeSystem: ProcessSystem {
    var me: Int32 = 500
    var uid: UInt32 = 501
    var table: [Int32: ProcessFacts] = [:]
    var signals: [(signal: Int32, pid: Int32)] = []
    var onFacts: ((Int32) -> Void)?
    init() {
        add(1, parent: 0, uid: 0, path: "/sbin/launchd")
        add(300, parent: 1, path: "/Applications/Bilinmeyen.app/Contents/MacOS/Bilinmeyen")
        add(400, parent: 300, path: "/bin/zsh")
        add(500, parent: 400, path: "/x/Akvaryum.app/Contents/MacOS/Akvaryum")
    }
    @discardableResult
    func add(_ pid: Int32, parent: Int32 = 1, uid: UInt32 = 501, start: UInt64 = 7, path: String) -> ProcessID {
        let id = ProcessID(pid: pid, startTime: start)
        table[pid] = ProcessFacts(id: id, parent: parent, uid: uid, command: String((path as NSString).lastPathComponent.prefix(15)), path: path)
        return id
    }
    func facts(_ pid: Int32) -> ProcessFacts? { onFacts?(pid); return table[pid] }
    func send(_ signal: Int32, to pid: Int32) -> Int32 { signals.append((signal, pid)); return 0 }
}

final class FishingTests: XCTestCase {
    private var system: FakeSystem!
    private var clock = 100.0
    private var killer: Killer!
    override func setUp() {
        Language.current = .tr
        system = FakeSystem(); clock = 100
        killer = Killer(system: system, now: { [unowned self] in clock })
    }

    private func assertUntouchable(_ id: ProcessID, _ why: ProtectionReason, line: UInt = #line) {
        XCTAssertEqual(killer.protection(id), why, line: line)
        XCTAssertEqual(killer.terminate(id), .protected(why), line: line)
        clock += 60
        XCTAssertEqual(killer.forceKill(id), .tooEarly, line: line)
        XCTAssertTrue(system.signals.isEmpty, line: line)
    }
    private func sample(_ id: ProcessID, _ name: String, group: String? = nil, mb: UInt64 = 100) -> ProcessSample {
        ProcessSample(id: id, name: name, group: group, cpu: 0, memory: mb * 1_048_576)
    }

    // MARK: Korunanlar

    func testPidZeroAndOne() {
        assertUntouchable(ProcessID(pid: 1, startTime: 7), .system)
        assertUntouchable(system.add(0, parent: 0, path: "/kernel"), .system)
    }
    func testOtherUsers() { assertUntouchable(system.add(700, uid: 0, path: "/opt/x"), .otherUser) }
    func testAquariumItself() { assertUntouchable(ProcessID(pid: 500, startTime: 7), .aquarium) }
    func testAllAncestors() {
        assertUntouchable(ProcessID(pid: 400, startTime: 7), .ancestor)
        assertUntouchable(ProcessID(pid: 300, startTime: 7), .ancestor)
    }
    func testNamedSystemProcessesWhereverTheyLive() {
        for (i, n) in ["WindowServer", "loginwindow", "Finder", "Dock", "SystemUIServer"].enumerated() {
            assertUntouchable(system.add(Int32(800 + i), path: "/x/\(n).app/Contents/MacOS/\(n)"), .system)
            assertUntouchable(system.add(Int32(820 + i), path: "/x/\(n)"), .system)
        }
    }
    func testSystemFolders() {
        assertUntouchable(system.add(900, path: "/usr/libexec/secd"), .system)
        assertUntouchable(system.add(901, path: "/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter"), .system)
        assertUntouchable(system.add(902, path: "/System/Library/PrivateFrameworks/A.framework/b"), .system)
    }
    func testTerminals() {
        for (i, p) in ["/Applications/Ghostty.app/Contents/MacOS/ghostty", "/System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal",
                       "/Applications/iTerm.app/Contents/MacOS/iTerm2", "/opt/homebrew/bin/tmux"].enumerated() {
            assertUntouchable(system.add(Int32(950 + i), path: p), .terminal)
        }
    }
    func testUnreadablePathIsProtected() { assertUntouchable(system.add(960, path: ""), .unknown) }
    func testOrdinaryAppsCanBeCaught() {
        for (i, p) in ["/Applications/Slack.app/Contents/MacOS/Slack", "/System/Applications/Notes.app/Contents/MacOS/Notes",
                       "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app/Contents/MacOS/Safari",
                       "/System/Volumes/Preboot/Cryptexes/OS/System/Library/Frameworks/WebKit.framework/Versions/A/XPCServices/com.apple.WebKit.WebContent.xpc/Contents/MacOS/com.apple.WebKit.WebContent",
                       "/opt/homebrew/bin/node"].enumerated() {
            XCTAssertNil(killer.protection(system.add(Int32(970 + i), path: p)), p)
        }
    }

    // MARK: Sinyal kuralları

    func testReusedPidIsNeverSignalled() {
        let old = system.add(600, start: 7, path: "/opt/a")
        system.add(600, start: 8, path: "/opt/b")
        XCTAssertEqual(killer.terminate(old), .pidReused)
        XCTAssertTrue(system.signals.isEmpty)
    }
    func testPidReusedDuringTheFinalCheck() {
        let id = system.add(600, start: 7, path: "/opt/a")
        var looks = 0
        system.onFacts = { [unowned self] pid in
            guard pid == 600 else { return }
            looks += 1
            if looks == 2 { system.add(600, start: 9, path: "/opt/b") }
        }
        XCTAssertEqual(killer.terminate(id), .pidReused)
        XCTAssertTrue(system.signals.isEmpty)
    }
    func testPidReusedBeforeForceKill() {
        let id = system.add(600, path: "/opt/a")
        XCTAssertEqual(killer.terminate(id), .sent)
        clock += 6
        system.add(600, start: 9, path: "/opt/b")
        XCTAssertEqual(killer.forceKill(id), .pidReused)
        XCTAssertEqual(system.signals.map(\.signal), [SIGTERM])
    }
    func testForceKillNeedsTermAndFiveSeconds() {
        let id = system.add(600, path: "/opt/a")
        XCTAssertEqual(killer.forceKill(id), .tooEarly)
        _ = killer.terminate(id)
        clock += 4.9
        XCTAssertEqual(killer.forceKill(id), .tooEarly)
        clock += 0.2
        XCTAssertEqual(killer.forceKill(id), .sent)
        XCTAssertEqual(system.signals.map(\.signal), [SIGTERM, SIGKILL])
    }

    // MARK: Onay akışı

    private func trip() -> FishingTrip { FishingTrip(catcher: killer, now: { [unowned self] in clock }) }

    func testNothingIsSentWithoutConfirmation() {
        let id = system.add(600, path: "/opt/a"), t = trip()
        t.hook(sample(id, "a"), among: [sample(id, "a")])
        for _ in 0..<100 { clock += 1; t.tick() }
        t.confirmForce()
        t.cancel()
        t.confirm(.one)
        XCTAssertTrue(system.signals.isEmpty)
    }
    func testKillIsAskedSeparatelyAndNeverAutomatic() {
        let id = system.add(600, path: "/opt/a"), t = trip()
        t.hook(sample(id, "a"), among: [sample(id, "a")])
        t.confirm(.one)
        clock += 4; t.tick()
        XCTAssertEqual(t.phase, .waiting([sample(id, "a")]))
        clock += 2; t.tick()
        XCTAssertEqual(t.phase, .askingForce([sample(id, "a")]))
        for _ in 0..<100 { clock += 1; t.tick() }
        XCTAssertEqual(system.signals.map(\.signal), [SIGTERM])
        t.confirmForce()
        XCTAssertEqual(system.signals.map(\.signal), [SIGTERM, SIGKILL])
    }
    func testSchoolChoice() {
        let head = system.add(600, path: "/opt/a"), kid = system.add(601, path: "/opt/a"), other = system.add(602, path: "/opt/c")
        let foreign = system.add(603, uid: 0, path: "/opt/a")
        let all = [sample(head, "a", group: "g", mb: 900), sample(kid, "b", group: "g"), sample(other, "c"), sample(foreign, "d", group: "g")]
        var t = trip()
        t.hook(all[0], among: all)
        XCTAssertEqual(t.phase, .asking(.init(target: all[0], school: [all[0], all[1]], protectedCount: 1)))
        t.confirm(.one)
        XCTAssertEqual(system.signals.map(\.pid), [600])
        system.signals = []
        t = trip(); t.hook(all[0], among: all); t.confirm(.school)
        XCTAssertEqual(system.signals.map(\.pid), [600, 601], "korunan ve sürü dışı olana dokunulmaz")
        system.signals = []
        t = trip(); t.hook(all[1], among: all)
        XCTAssertEqual(t.phase, .asking(.init(target: all[1], school: [], protectedCount: 0)), "baş olmayana sürü sorulmaz")
    }
    func testProtectedFishNeverReachesConfirmation() {
        let t = trip(), id = ProcessID(pid: 400, startTime: 7)
        t.hook(sample(id, "zsh"), among: [])
        guard case .finished = t.phase else { return XCTFail() }
        t.confirm(.one)
        XCTAssertTrue(system.signals.isEmpty)
    }

    func testDemoUsesOnlyFakeFish() {
        let source = DemoSource(), demo = DemoCatcher(source: source, now: { [unowned self] in clock })
        let fish = source.sample().processes, node = fish.first { $0.name == "node" }!, mail = fish.first { $0.name == "Mail" }!
        XCTAssertEqual(demo.terminate(mail.id), .sent)
        clock += 1
        XCTAssertFalse(demo.isAlive(mail.id))
        XCTAssertFalse(source.sample().processes.contains { $0.id == mail.id })
        _ = demo.terminate(node.id); clock += 10
        XCTAssertTrue(demo.isAlive(node.id))
        _ = demo.forceKill(node.id)
        XCTAssertFalse(demo.isAlive(node.id))
        XCTAssertNotNil(demo.protection(fish.first { $0.name == "Finder" }!.id))
    }

    // MARK: Gerçek sinyaller — yalnızca testin başlattığı süreçlere

    private func spawn(_ path: String, _ args: [String]) throws -> (Process, ProcessSample) {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: path); p.arguments = args; p.standardOutput = out
        try p.run()
        addTeardownBlock { if p.isRunning { kill(p.processIdentifier, SIGKILL); p.waitUntilExit() } }
        if path == "/bin/sh" { _ = out.fileHandleForReading.readData(ofLength: 1) }  // tuzak kurulana dek bekle
        return (p, sample(try XCTUnwrap(ProcessTable.facts(p.processIdentifier)).id, "çocuk"))
    }
    func testRealChildClosesWithTerm() throws {
        let (p, s) = try spawn("/bin/sleep", ["30"]), t = FishingTrip(catcher: Killer())
        t.hook(s, among: [s]); t.confirm(.one)
        p.waitUntilExit(); t.tick()
        XCTAssertEqual(p.terminationStatus, SIGTERM)
        XCTAssertEqual(t.phase, .finished("çocuk kapandı"))
    }
    func testRealStubbornChildNeedsSecondConfirmation() throws {
        let (p, s) = try spawn("/bin/sh", ["-c", "trap '' TERM; echo x; while :; do sleep 0.2; done"]), t = FishingTrip(catcher: Killer())
        t.hook(s, among: [s]); t.confirm(.one)
        let end = Date().addingTimeInterval(5.6)
        while Date() < end { Thread.sleep(forTimeInterval: 0.2); t.tick() }
        XCTAssertTrue(p.isRunning)
        XCTAssertEqual(t.phase, .askingForce([s]))
        t.confirmForce(); p.waitUntilExit()
        XCTAssertEqual(p.terminationStatus, SIGKILL)
    }
    func testRealAncestorsAndSelfAreProtected() throws {
        let k = Killer()
        XCTAssertEqual(k.protection(try XCTUnwrap(ProcessTable.facts(getpid())).id), .aquarium)
        let parent = try XCTUnwrap(ProcessTable.facts(getppid()))
        XCTAssertNotNil(k.protection(parent.id))
        XCTAssertNotNil(k.protection(try XCTUnwrap(ProcessTable.facts(1)).id))
    }
}
