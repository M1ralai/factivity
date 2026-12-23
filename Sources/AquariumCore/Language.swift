import Foundation

public enum Language: String, CaseIterable, Sendable {
    case en, tr

    public var title: String { self == .en ? "English" : "Türkçe" }

    /// Menüden seçilen dil; seçilmediyse sistem Türkçe ise Türkçe, değilse İngilizce.
    public static var current: Language = pick(saved: UserDefaults.standard.string(forKey: "language"), system: Locale.preferredLanguages)

    static func pick(saved: String?, system: [String]) -> Language {
        if let saved, let l = Language(rawValue: saved) { return l }
        return system.first?.lowercased().hasPrefix("tr") == true ? .tr : .en
    }

    public var locale: Locale { Locale(identifier: self == .en ? "en_US" : "tr_TR") }
    public func percent(_ value: Double) -> String { self == .en ? "\(Int(value.rounded()))%" : "%\(Int(value.rounded()))" }
}

/// Metnin geçerli dildeki hâli. İki dil yan yana durduğu için çevirisi unutulan metin kalmaz.
public func L(_ en: String, _ tr: String) -> String { Language.current == .en ? en : tr }
