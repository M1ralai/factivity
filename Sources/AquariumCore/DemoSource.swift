import Foundation

/// Gerçek süreçlere hiç dokunmayan sahte kaynak. Her `sample()` çağrısı bir saniye sayılır.
public final class DemoSource: ProcessSource {
    private struct Entry {
        let name: String, group: String, cpu: Double, wobble: Double, memoryMB: Double
        init(_ name: String, group: String? = nil, cpu: Double, wobble: Double = 0.3, mb: Double) {
            self.name = name; self.group = group ?? name
            self.cpu = cpu; self.wobble = wobble; memoryMB = mb
        }
    }

    private let entries: [Entry] = [
        Entry("Google Chrome", cpu: 14, mb: 1300),
        Entry(L("Chrome Tab", "Chrome Sekmesi"), group: "Google Chrome", cpu: 9, mb: 310),
        Entry(L("Chrome Tab", "Chrome Sekmesi"), group: "Google Chrome", cpu: 3, mb: 260),
        Entry(L("Chrome Tab", "Chrome Sekmesi"), group: "Google Chrome", cpu: 6, mb: 190),
        Entry(L("Chrome Tab", "Chrome Sekmesi"), group: "Google Chrome", cpu: 1, mb: 150),
        Entry(L("Chrome Tab", "Chrome Sekmesi"), group: "Google Chrome", cpu: 2, mb: 140),
        Entry(L("Chrome Tab", "Chrome Sekmesi"), group: "Google Chrome", cpu: 1, mb: 120),
        Entry("Chrome GPU", group: "Google Chrome", cpu: 8, mb: 230),
        Entry("Docker", cpu: 5, mb: 9200),
        Entry("node", cpu: 96, wobble: 0.1, mb: 420),
        Entry("Xcode", cpu: 11, mb: 2600),
        Entry("Spotify", cpu: 4, mb: 380),
        Entry("Slack", cpu: 3, mb: 620),
        Entry("Figma", cpu: 18, mb: 900),
        Entry(L("Notes", "Notlar"), cpu: 0, mb: 95),
        Entry("Mail", cpu: 1, mb: 210),
        Entry("postgres", cpu: 2, mb: 70),
        Entry("redis", cpu: 1, mb: 12),
        Entry("zsh", cpu: 0, mb: 6),
        Entry("vim", cpu: 0, mb: 14),
        Entry(L("Calendar", "Takvim"), cpu: 0, mb: 110),
        Entry("Finder", cpu: 1, mb: 160),
        Entry("Telegram", cpu: 2, mb: 340),
    ]

    private let visitors = ["git", "swiftc", L("Preview", "Önizleme"), "python", L("Calculator", "Hesap Makinesi")]
    private var tick = 0
    // Okuma ayrı kuyrukta, olta ana kuyrukta: ortak durum kilitli.
    private let lock = NSLock()
    private var removed: Set<ProcessID> = []
    private var names: [ProcessID: String] = [:]

    public init() {}

    public func remove(_ id: ProcessID) { lock.withLock { _ = removed.insert(id) } }
    public func name(of id: ProcessID) -> String? { lock.withLock { names[id] } }

    public func sample() -> Snapshot {
        defer { tick += 1 }
        let t = Double(tick)
        var list: [ProcessSample] = []
        for (i, e) in entries.enumerated() {
            let wave = sin(t * 0.21 + Double(i) * 1.7) * e.wobble
            list.append(ProcessSample(
                id: ProcessID(pid: Int32(400 + i * 37), startTime: 1),
                name: e.name, group: e.group,
                cpu: max(0, e.cpu * (1 + wave)),
                memory: UInt64(e.memoryMB * 1_048_576)))
        }
        // Kısa ömürlü ziyaretçiler: 6 saniyede bir yenisi açılır, 14 saniye yaşar.
        if tick >= 4 {
            let newest = (tick - 4) / 6
            for n in max(0, newest - 2)...newest where tick - (4 + n * 6) < 14 {
                list.append(ProcessSample(
                    id: ProcessID(pid: Int32(3000 + n), startTime: UInt64(n + 2)),
                    name: visitors[n % visitors.count],
                    cpu: n % 2 == 0 ? 45 : 12,
                    memory: UInt64(90 + (n % 4) * 160) * 1_048_576))
            }
        }
        lock.withLock {
            for p in list { names[p.id] = p.name }
            list.removeAll { removed.contains($0.id) }
        }
        // Dakikada bir swap sahnesi: 40. saniyeden sonra hızla dolar, sonra boşalır.
        let phase = Double(tick % 75)
        let rise = phase < 40 ? 0 : min(1, (phase - 40) / 12)
        let swap = UInt64((0.4 + 1.6 * rise) * 1_073_741_824)
        return Snapshot(processes: list, totalCPU: 0.32 + 0.22 * sin(t * 0.12), usedMemory: 17_800_000_000,
                        totalMemory: 25_769_803_776, swapUsed: swap, pressure: rise > 0.2 ? .warning : .normal)
    }
}
