import AppKit
import AquariumCore
import Fishing

/// Tıklamayı, olta hareketini, onay kutusunu ve sinyal akışını birbirine bağlar.
final class FishingController: NSObject {
    /// Her açılışta kapalı başlar; bilerek kaydedilmez.
    var enabled = false {
        didSet {
            if !enabled { cancel() }
            scene.fishing = enabled
        }
    }
    private unowned let scene: AquariumScene
    private unowned let view: NSView
    private let catcher: Catcher
    private let trip: FishingTrip
    private let popover = NSPopover()
    private var timer: Timer?
    private var shown: FishingTrip.Phase = .idle

    init(scene: AquariumScene, view: NSView, catcher: Catcher) {
        self.scene = scene; self.view = view; self.catcher = catcher
        trip = FishingTrip(catcher: catcher)
        super.init()
        popover.behavior = .applicationDefined
        scene.protection = { catcher.protection($0)?.text }
    }

    var openCard: NSView? { popover.isShown ? popover.contentViewController?.view : nil }

    /// Geliştirme yardımcısı: açık karttaki düğmeye basar.
    func press(_ title: String) {
        func find(_ v: NSView) -> NSButton? {
            if let b = v as? NSButton, b.title.hasPrefix(title) { return b }
            return v.subviews.lazy.compactMap(find).first
        }
        if let v = openCard, let b = find(v) { b.performClick(nil) } else { print("düğme yok: \(title)") }
    }

    func click(at p: CGPoint) {
        guard enabled else {
            if scene.tank.fish(at: Vec(p.x, p.y)) != nil { scene.notice(L("Right-click and turn on Fishing to catch", "Yakalamak için sağ tıkla, oltayı aç")) }
            return
        }
        if scene.tank.hook != nil {
            // Boşa tıklamak vazgeçmektir; sinyal gitmişse sonucu beklemeye devam et.
            if case .waiting = trip.phase { return }
            cancel(); return
        }
        guard let f = scene.tank.fish(at: Vec(p.x, p.y)) else { return }
        cast(f.sample)
    }

    func cast(_ s: ProcessSample) {
        if let why = catcher.protection(s.id) { scene.notice("🔒 \(s.name): \(why.text)"); return }
        scene.tank.cast(at: s.id)
        guard scene.tank.hook != nil else { return }
        let t = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func cancel() {
        timer?.invalidate(); timer = nil
        popover.close()
        trip.cancel(); shown = .idle
        scene.tank.release()
    }

    private func tick() {
        switch trip.phase {
        case .idle:
            guard let h = scene.tank.hook, h.phase != .releasing else { cancel(); return }
            if h.phase == .holding, let f = scene.tank.fish.first(where: { $0.id == h.target }) {
                trip.hook(f.sample, among: scene.last?.processes ?? [f.sample])
            }
        default: trip.tick()
        }
        refresh()
    }

    private func refresh() {
        guard trip.phase != shown else { return }
        shown = trip.phase
        switch trip.phase {
        case .idle: popover.close()
        case .asking(let c): show(askCard(c))
        case .waiting(let list):
            popover.close()
            scene.notice(list.count == 1 ? L("Closing \(list[0].name)…", "\(list[0].name) kapanıyor…") : L("Closing \(list.count) processes…", "\(list.count) süreç kapanıyor…"), seconds: 6)
        case .askingForce(let list): show(forceCard(list))
        case .finished(let text):
            // Balık, süreç bir sonraki ölçümde kaybolunca kendiliğinden yukarı çekilir.
            popover.close()
            timer?.invalidate(); timer = nil
            scene.notice(text)
            if let h = scene.tank.hook, catcher.isAlive(h.target) { scene.tank.release() }
            trip.cancel(); shown = .idle
        }
    }

    // MARK: - Kartlar

    private func askCard(_ c: FishingTrip.Catch) -> NSView {
        var lines = ["PID \(c.target.id.pid) · \(InfoLabel.memory(c.target.memory))"]
        if !c.school.isEmpty {
            lines.append(L("School: \(c.school.count) processes (PID \(pids(c.school)))", "Sürü: \(c.school.count) süreç (PID \(pids(c.school)))"))
            if c.protectedCount > 0 { lines.append(L("Protected and left alone: \(c.protectedCount)", "Korumalı olduğu için dokunulmayacak: \(c.protectedCount)")) }
        }
        var buttons = [button(L("Let go", "Bırak"), #selector(letGo)), button(c.school.isEmpty ? L("Close", "Kapat") : L("Only this one", "Yalnızca bu"), #selector(takeOne), danger: true)]
        if !c.school.isEmpty { buttons.append(button(L("Whole school (\(c.school.count))", "Bütün sürü (\(c.school.count))"), #selector(takeSchool), danger: true)) }
        return card(L("Close “\(c.target.name)”?", "“\(c.target.name)” kapatılsın mı?"), lines, L("Unsaved work may be lost.", "Kaydedilmemiş işin kaybolabilir."), buttons)
    }

    private func forceCard(_ list: [ProcessSample]) -> NSView {
        let title = list.count == 1 ? L("“\(list[0].name)” did not close", "“\(list[0].name)” kapanmadı") : L("\(list.count) processes did not close", "\(list.count) süreç kapanmadı")
        return card(title, ["PID \(pids(list))", L("Still running after 5 seconds.", "5 saniye geçti, hâlâ çalışıyor.")],
                    L("Force closing loses unsaved work.", "Zorla kapatırsan kaydedilmemiş işin kaybolur."),
                    [button(L("Let go", "Bırak"), #selector(letGo)), button(L("Force close", "Zorla kapat"), #selector(force), danger: true)])
    }

    private func pids(_ list: [ProcessSample]) -> String {
        list.prefix(5).map { String($0.id.pid) }.joined(separator: ", ") + (list.count > 5 ? "…" : "")
    }

    private func button(_ title: String, _ action: Selector, danger: Bool = false) -> NSButton {
        let b = FirstClickButton(title: title, target: self, action: action)
        b.bezelStyle = .rounded
        b.hasDestructiveAction = danger
        if !danger { b.keyEquivalent = "\u{1b}" }   // Esc bırakır; Enter'a yıkıcı bir iş bağlanmaz
        return b
    }

    private func card(_ title: String, _ lines: [String], _ warning: String, _ buttons: [NSButton]) -> NSView {
        func text(_ s: String, _ font: NSFont, _ color: NSColor) -> NSTextField {
            let t = NSTextField(wrappingLabelWithString: s)
            t.font = font; t.textColor = color; t.isSelectable = false
            t.preferredMaxLayoutWidth = 290
            return t
        }
        let row = NSStackView(views: buttons)
        row.spacing = 8
        let stack = NSStackView(views: [text(title, .systemFont(ofSize: 13, weight: .semibold), .labelColor)]
            + lines.map { text($0, .systemFont(ofSize: 11), .secondaryLabelColor) }
            + [text("⚠️ " + warning, .systemFont(ofSize: 11, weight: .medium), .labelColor), row])
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 5
        stack.setCustomSpacing(11, after: stack.views[stack.views.count - 2])
        stack.edgeInsets = NSEdgeInsets(top: 13, left: 15, bottom: 13, right: 15)
        for v in stack.views { stack.widthAnchor.constraint(greaterThanOrEqualTo: v.widthAnchor, constant: 30).isActive = true }
        return stack
    }

    private func show(_ content: NSView) {
        popover.close()
        let c = NSViewController()
        c.view = content
        content.layoutSubtreeIfNeeded()
        popover.contentViewController = c
        popover.contentSize = content.fittingSize
        guard let h = scene.tank.hook, view.window?.isVisible == true else { return }
        let r = CGRect(x: h.position.x - 14, y: h.position.y - 34, width: 28, height: 40).intersection(view.bounds)
        popover.show(relativeTo: r.isNull ? view.bounds : r, of: view, preferredEdge: .maxY)
    }

    @objc private func letGo() { cancel() }
    @objc private func takeOne() { trip.confirm(.one); refresh() }
    @objc private func takeSchool() { trip.confirm(.school); refresh() }
    @objc private func force() { trip.confirmForce(); refresh() }
}

/// Akvaryum arka plandayken de ilk tıklama düğmeye gitsin.
private final class FirstClickButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
