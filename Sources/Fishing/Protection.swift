import AquariumCore
import ProcessReader

public enum ProtectionReason: Equatable, Sendable {
    case system, otherUser, aquarium, ancestor, terminal, unknown

    public var text: String {
        switch self {
        case .system: return L("part of macOS", "macOS'un parçası")
        case .otherUser: return L("belongs to another user", "başka kullanıcıya ait")
        case .aquarium: return L("the aquarium itself", "akvaryumun kendisi")
        case .ancestor: return L("runs the aquarium", "akvaryumu çalıştıran program")
        case .terminal: return L("terminal", "terminal")
        case .unknown: return L("not recognized", "tanınamadı")
        }
    }
}

/// Oltaya asla gelmeyecek süreçler. Emin olamadığı her şeyi korur.
public enum Protection {
    static let systemNames: Set<String> = [
        "launchd", "kernel_task", "WindowServer", "loginwindow", "Finder", "Dock", "SystemUIServer",
        "ControlCenter", "Control Center", "NotificationCenter", "Notification Center", "WindowManager",
    ]
    static let terminals: Set<String> = [
        "Terminal", "iTerm", "iTerm2", "Ghostty", "kitty", "Alacritty", "WezTerm", "Warp", "Hyper", "Tabby", "Rio", "tmux", "screen",
    ]
    static let systemFolders = ["/System/", "/usr/libexec/", "/usr/sbin/", "/sbin/", "/Library/Apple/"]

    public static func reason(_ p: ProcessFacts, me: Int32, uid: UInt32, ancestors: Set<Int32>) -> ProtectionReason? {
        if p.id.pid <= 1 { return .system }
        if p.id.pid == me { return .aquarium }
        if ancestors.contains(p.id.pid) { return .ancestor }
        if p.uid != uid { return .otherUser }
        if p.path.isEmpty { return .unknown }

        let parts = p.path.split(separator: "/").map(String.init)
        let apps = parts.filter { $0.hasSuffix(".app") }.map { String($0.dropLast(4)) }
        let names = Set(apps + [parts.last ?? "", p.command])
        if !names.isDisjoint(with: systemNames) { return .system }
        let folded = Set(names.map { $0.lowercased() })
        if terminals.contains(where: { folded.contains($0.lowercased()) }) { return .terminal }

        if systemFolders.contains(where: p.path.hasPrefix) {
            // Apple'ın normal uygulamaları (Notlar, Safari…) ve tarayıcı sekmeleri kapatılabilir.
            let isApp = parts.firstIndex(of: "Applications").map { i in i + 1 < parts.count && parts[(i + 1)...].contains { $0.hasSuffix(".app") } } ?? false
            let isTab = parts.last == "com.apple.WebKit.WebContent"
            if !isApp && !isTab { return .system }
        }
        return nil
    }
}
