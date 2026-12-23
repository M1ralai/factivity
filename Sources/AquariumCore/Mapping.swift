import Foundation

public enum Species: Int, CaseIterable, Sendable {
    case blue, green, orange, pink, red, puffer, minnow
}

public struct Look: Hashable, Sendable {
    public var species: Species
    /// Çizimin renk çemberinde kaç derece kaydırılacağı.
    public var hue: Int
    public init(_ species: Species, hue: Int = 0) {
        self.species = species
        self.hue = hue
    }
}

public enum Mapping {
    public static let sizeClassCount = 6

    /// Bellek → 0...5 boy sınıfı, logaritmik.
    public static func sizeClass(memory: UInt64) -> Int {
        let mb = Double(memory) / 1_048_576
        let limits: [Double] = [32, 128, 512, 2048, 6144]
        return limits.firstIndex { mb < $0 } ?? limits.count
    }

    /// Balığın 1.0 ölçekli akvaryumdaki uzunluğu (punto).
    public static func length(sizeClass: Int) -> Double {
        [22, 29, 38, 50, 64, 88][min(max(sizeClass, 0), 5)]
    }

    /// CPU → saniyedeki punto (1.0 ölçekte). Boşta süzülür, bir çekirdeği dolduran fırlar.
    public static func speed(cpu: Double) -> Double {
        9 + 125 * pow(min(max(cpu, 0), 150) / 100, 0.75)
    }

    /// Bilinen uygulamalar elle seçilmiş görünüm alır, gerisi adından türetilir.
    public static func look(group: String) -> Look {
        if let known = known[group] { return known }
        let h = fnv1a(group)
        // Balon balığı ağır durduğu için rastgele dağıtıma girmez.
        let pool: [Species] = [.blue, .green, .orange, .pink, .red, .minnow]
        return Look(pool[Int(h % UInt64(pool.count))], hue: hues[Int((h >> 16) % 5)])
    }

    public static let hues = [-48, -24, 0, 24, 48]

    private static let known: [String: Look] = [
        "Google Chrome": Look(.orange), "Docker": Look(.puffer), "node": Look(.red),
        "Xcode": Look(.blue), "Spotify": Look(.green), "Slack": Look(.pink),
    ]

    /// Açılıştan açılışa değişmeyen özet (Swift'in `Hasher`'ı her açılışta değişir).
    static func fnv1a(_ s: String) -> UInt64 {
        s.utf8.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x0000_0100_0000_01b3 }
    }
}
