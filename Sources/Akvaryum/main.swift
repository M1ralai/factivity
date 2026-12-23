import AppKit
import AquariumCore
import Fishing
import ProcessReader
import SpriteKit

enum TankSize: Int, CaseIterable {
    case small, medium, large
    var title: String { [L("Small", "Küçük"), L("Medium", "Orta"), L("Large", "Büyük")][rawValue] }
    var size: CGSize { [CGSize(width: 220, height: 220), CGSize(width: 460, height: 260), CGSize(width: 760, height: 430)][rawValue] }
    var scale: Double { [0.72, 1, 1.35][rawValue] }
    var maxFish: Int { [12, 25, 60][rawValue] }
}

/// Sürüklenebilen, fareyi uygulama öne geçmeden izleyen görünüm.
final class TankView: SKView {
    var onMenu: (() -> NSMenu)?
    private var tankScene: AquariumScene? { scene as? AquariumScene }

    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    var onClick: ((CGPoint) -> Void)?
    /// Kıpırdamadan bırakılırsa tıklama, birkaç punto kayarsa pencereyi taşıma.
    override func mouseDown(with event: NSEvent) {
        let start = event.locationInWindow
        while let e = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if e.type == .leftMouseUp { onClick?(convert(start, from: nil)); return }
            if hypot(e.locationInWindow.x - start.x, e.locationInWindow.y - start.y) > 3 { window?.performDrag(with: event); return }
        }
    }
    override func menu(for event: NSEvent) -> NSMenu? { onMenu?() }
    override func rightMouseDown(with event: NSEvent) {
        if let m = onMenu?() { NSMenu.popUpContextMenu(m, with: event, for: self) }
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with event: NSEvent) { tankScene?.mouse = convert(event.locationInWindow, from: nil) }
    override func mouseExited(with event: NSEvent) { tankScene?.mouse = nil }
}

/// Saniyede bir, ayrı kuyrukta okur; çizim okumayı hiç beklemez.
final class Sampler {
    private let queue = DispatchQueue(label: "akvaryum.sampler", qos: .utility)
    private let source: ProcessSource
    private var timer: DispatchSourceTimer?
    private var health = HealthMonitor()
    private var generation = 0
    var onSample: ((Snapshot, [Problem], _ quiet: Bool) -> Void)?

    init(_ source: ProcessSource) { self.source = source }

    func start() {
        guard timer == nil else { return }
        generation += 1
        let mine = generation
        var first = true
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: 1, leeway: .milliseconds(100))
        t.setEventHandler { [weak self] in
            guard let self else { return }
            if first { health.reset() }
            let s = source.sample(), p = health.update(s), quiet = first
            first = false
            DispatchQueue.main.async { if self.generation == mine, self.timer != nil { self.onSample?(s, p, quiet) } }
        }
        timer = t
        t.resume()
    }

    func stop() { timer?.cancel(); timer = nil }
}

/// Onay kutusundaki Esc çalışsın diye odak alabilir, ama uygulamayı öne geçirmez.
final class TankPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private var panel: NSPanel!
    private var view: TankView!
    private var scene: AquariumScene!
    private var status: NSStatusItem!
    private var sampler: Sampler!
    private var fishing: FishingController!
    private let menu = NSMenu()
    private let demo = CommandLine.arguments.contains("--demo")
    private let defaults = UserDefaults.standard

    private var tankSize: TankSize {
        get { defaults.object(forKey: "size") == nil ? .medium : TankSize(rawValue: defaults.integer(forKey: "size")) ?? .medium }
        set { defaults.set(newValue.rawValue, forKey: "size") }
    }
    /// Varsayılan: masaüstünde, pencerelerin arkasında.
    private var alwaysOnTop: Bool {
        get { defaults.bool(forKey: "alwaysOnTop") }
        set { defaults.set(newValue, forKey: "alwaysOnTop") }
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        let s = tankSize
        scene = AquariumScene(tank: Tank(width: s.size.width, height: s.size.height, scale: s.scale, maxFish: s.maxFish))
        // Demo modunda gerçek okuyucu hiç oluşturulmaz.
        let catcher: Catcher
        if demo {
            let source = DemoSource()
            sampler = Sampler(source); catcher = DemoCatcher(source: source)
        } else {
            sampler = Sampler(LiveSource()); catcher = Killer()
        }
        sampler.onSample = { [weak self] in self?.scene.receive($0, problems: $1, quiet: $2) }
        makePanel(s)
        fishing = FishingController(scene: scene, view: view, catcher: catcher)
        fishing.enabled = CommandLine.arguments.contains("--fishing")
        view.onClick = { [weak self] in self?.fishing.click(at: $0) }
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "fish.fill", accessibilityDescription: "Akvaryum")
        menu.delegate = self
        status.menu = menu
        view.onMenu = { [weak self] in
            guard let self else { return NSMenu() }
            menuNeedsUpdate(menu)
            return menu
        }
        panel.orderFrontRegardless()
        sampler.start()
        // Başka bir alanda açıldıysa değişim bildirimi hiç gelmez; bir kez de biz bakalım.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.syncVisibility() }
        Recorder.runIfAsked(view: view, scene: scene, fishing: fishing)
    }

    private func makePanel(_ s: TankSize) {
        panel = TankPanel(contentRect: CGRect(origin: .zero, size: s.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.becomesKeyOnlyIfNeeded = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.delegate = self

        let frame = CGRect(origin: .zero, size: s.size)
        let glass = NSVisualEffectView(frame: frame)
        glass.material = .hudWindow; glass.blendingMode = .behindWindow; glass.state = .active
        glass.appearance = NSAppearance(named: .vibrantLight)
        // Köşe, maske görseliyle kesilir; gölge de bu biçimi izler.
        let r = AquariumScene.cornerRadius
        let mask = NSImage(size: NSSize(width: r * 2 + 1, height: r * 2 + 1), flipped: false) { rect in
            NSColor.black.setFill(); NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r).fill(); return true
        }
        mask.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r); mask.resizingMode = .stretch
        glass.maskImage = mask

        view = TankView(frame: frame)
        view.autoresizingMask = [.width, .height]
        view.allowsTransparency = true
        view.preferredFramesPerSecond = 30
        view.ignoresSiblingOrder = true
        view.shouldCullNonVisibleNodes = false  // her şey zaten görünür, kontrolü boşa yapma
        view.wantsLayer = true
        view.layer?.cornerRadius = r
        view.layer?.masksToBounds = true
        view.presentScene(scene)
        glass.addSubview(view)
        panel.contentView = glass
        place(s)
        applyLevel()
    }

    private func place(_ s: TankSize) {
        if let saved = defaults.string(forKey: "origin") {
            let r = CGRect(origin: NSPointFromString(saved), size: s.size)
            // Ekran çıkarılmış olabilir; görünmüyorsa varsayılan yere dön.
            if NSScreen.screens.contains(where: { $0.visibleFrame.intersection(r).width > 80 && $0.visibleFrame.intersection(r).height > 80 }) {
                panel.setFrame(r, display: true); return
            }
        }
        let v = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        panel.setFrame(CGRect(x: v.maxX - s.size.width - 24, y: v.minY + 24, width: s.size.width, height: s.size.height), display: true)
    }

    private func applyLevel() {
        // Simgelerin hemen üstü, bütün pencerelerin altı. canJoinAllSpaces yok:
        // yalnızca konduğu masaüstünde durur, tam ekran uygulamaların üstüne çıkmaz.
        panel.level = alwaysOnTop ? .floating : NSWindow.Level(Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        panel.collectionBehavior = alwaysOnTop ? [.managed, .ignoresCycle, .fullScreenNone] : [.stationary, .ignoresCycle, .fullScreenNone]
    }

    func windowDidMove(_ n: Notification) { defaults.set(NSStringFromPoint(panel.frame.origin), forKey: "origin") }
    func windowDidChangeOcclusionState(_ n: Notification) { syncVisibility() }
    private func syncVisibility() {
        // Üstü tamamen kapalıyken ne çiz ne ölç: pil ve CPU boşa gitmesin.
        let visible = panel.occlusionState.contains(.visible) || Recorder.isActive
        view.isPaused = !visible
        if !visible { fishing?.cancel() }  // görünmeyen bir onay kutusu açık kalmasın
        visible ? sampler?.start() : sampler?.stop()
    }

    // MARK: - Menü

    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems()
        let line = scene.last.map { "\($0.processes.count) \(L("processes", "süreç")) · \(AquariumScene.status($0))" } ?? L("Measuring…", "Ölçülüyor…")
        let info = NSMenuItem(title: line, action: nil, keyEquivalent: "")
        info.isEnabled = false
        m.addItem(info)
        for p in scene.problems {
            let i = NSMenuItem(title: "⚠️ " + AquariumScene.text(p, scene.last), action: nil, keyEquivalent: "")
            i.isEnabled = false
            m.addItem(i)
        }
        m.addItem(.separator())
        for s in TankSize.allCases {
            let i = add(m, s.title, #selector(pickSize)); i.tag = s.rawValue; i.state = s == tankSize ? .on : .off
        }
        m.addItem(.separator())
        add(m, L("Fishing (closes programs)", "Olta (program kapatır)"), #selector(toggleFishing)).state = fishing.enabled ? .on : .off
        m.addItem(.separator())
        add(m, L("On the desktop, behind windows", "Masaüstünde, pencerelerin arkasında"), #selector(goDesktop)).state = alwaysOnTop ? .off : .on
        add(m, L("In front of windows", "Pencerelerin önünde"), #selector(goFront)).state = alwaysOnTop ? .on : .off
        m.addItem(.separator())
        _ = add(m, panel.isVisible ? L("Hide", "Gizle") : L("Show", "Göster"), #selector(toggle))
        m.addItem(.separator())
        for l in Language.allCases {
            let i = add(m, l.title, #selector(pickLanguage)); i.representedObject = l.rawValue; i.state = l == .current ? .on : .off
        }
        m.addItem(.separator())
        _ = add(m, L("Quit", "Çıkış"), #selector(quit))
    }

    private func add(_ m: NSMenu, _ title: String, _ action: Selector) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: ""); i.target = self
        m.addItem(i); return i
    }

    @objc private func pickSize(_ i: NSMenuItem) {
        guard let s = TankSize(rawValue: i.tag) else { return }
        fishing.cancel()
        tankSize = s
        let old = panel.frame
        var f = CGRect(x: old.midX - s.size.width / 2, y: old.minY, width: s.size.width, height: s.size.height)
        if let v = (panel.screen ?? NSScreen.main)?.visibleFrame {
            f.origin.x = min(max(f.minX, v.minX), v.maxX - f.width)
            f.origin.y = min(max(f.minY, v.minY), v.maxY - f.height)
        }
        panel.setFrame(f, display: true)
        scene.resize(width: s.size.width, height: s.size.height, scale: s.scale, maxFish: s.maxFish)
        panel.invalidateShadow()
    }
    @objc private func pickLanguage(_ i: NSMenuItem) {
        guard let raw = i.representedObject as? String, let l = Language(rawValue: raw) else { return }
        fishing.cancel()  // açık kart eski dilde kalmasın
        defaults.set(raw, forKey: "language")
        Language.current = l
        scene.languageChanged()
    }
    @objc private func toggleFishing() {
        fishing.enabled.toggle()
        scene.notice(fishing.enabled ? L("Fishing is on: click a fish", "Olta hazır: bir balığa tıkla") : L("Fishing is off, just watching", "Olta kapandı, yalnızca izleme"))
    }
    @objc private func goFront() { alwaysOnTop = true; applyLevel() }
    @objc private func goDesktop() { alwaysOnTop = false; applyLevel() }
    @objc private func toggle() { panel.isVisible ? panel.orderOut(nil) : panel.orderFrontRegardless() }
    @objc private func quit() { NSApp.terminate(nil) }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
