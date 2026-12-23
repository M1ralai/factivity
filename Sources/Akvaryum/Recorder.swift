import AppKit
import AquariumCore
import SpriteKit

/// README görsellerini üretir; yalnızca `--demo` ile çalışır, ekranı değil kendi sahnesini kaydeder.
///   --record klasör --from 3.5 --to 16 --fps 15   (from == to ise tek kare)
///   --catch Ad@6.5   --press Düğme@11
final class Recorder {
    private static var current: Recorder?
    static let isActive = CommandLine.arguments.contains("--record") && CommandLine.arguments.contains("--demo")

    private let view: SKView, scene: AquariumScene, fishing: FishingController
    private let folder: URL
    private var count = 0
    /// Çizim ve PNG yazımı ana döngüyü bekletmesin, yoksa video hızlanmış çıkar.
    private let work = DispatchQueue(label: "akvaryum.recorder", qos: .userInitiated, attributes: .concurrent)
    private var times: [TimeInterval] = []
    private var card: (view: NSView, image: NSImage)?

    static func runIfAsked(view: SKView, scene: AquariumScene, fishing: FishingController) {
        guard isActive, let folder = values("--record").first else { return }
        let r = Recorder(view: view, scene: scene, fishing: fishing, folder: URL(fileURLWithPath: folder))
        current = r
        r.start()
    }

    private static func values(_ flag: String) -> [String] {
        let a = CommandLine.arguments
        return a.indices.filter { a[$0] == flag && $0 + 1 < a.count }.map { a[$0 + 1] }
    }
    private static func timed(_ flag: String) -> [(String, Double)] {
        values(flag).compactMap { v in
            let p = v.split(separator: "@").map(String.init)
            return p.count == 2 ? Double(p[1]).map { (p[0], $0) } : nil
        }
    }

    private init(view: SKView, scene: AquariumScene, fishing: FishingController, folder: URL) {
        self.view = view; self.scene = scene; self.fishing = fishing; self.folder = folder
    }

    private func after(_ t: Double, _ body: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: body) }

    private func start() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, t) in Self.timed("--catch") {
            after(t) { [self] in
                if let f = scene.tank.fish.first(where: { $0.sample.name == name && $0.state == .swimming }) { fishing.cast(f.sample) }
            }
        }
        for (title, t) in Self.timed("--press") { after(t) { [self] in fishing.press(title) } }
        func number(_ f: String, _ d: Double) -> Double { Self.values(f).first.flatMap(Double.init) ?? d }
        let from = number("--from", 5), to = number("--to", from), fps = number("--fps", 15)
        after(from) { [self] in
            guard to > from else { still(); return }
            let total = Int((to - from) * fps)
            Timer.scheduledTimer(withTimeInterval: 1 / fps, repeats: true) { t in
                self.save()
                if self.count >= total { t.invalidate(); self.finish() }
            }
        }
    }

    /// SpriteKit arada bir boş doku döndürüyor; kare gelene dek birkaç kez dene.
    private func still(_ tries: Int = 20) {
        save()
        if count > 0 || tries == 0 { finish() } else { after(0.2) { [self] in still(tries - 1) } }
    }

    private func finish() {
        work.sync(flags: .barrier) {}
        if let a = times.first, let b = times.last, b > a { print(String(format: "%.2f", Double(times.count - 1) / (b - a))) }  // gerçek kare hızı
        NSApp.terminate(nil)
    }

    private func save() {
        guard let tank = view.texture(from: scene)?.cgImage() else { return }
        let size = scene.size, card = currentCard()
        let file = folder.appendingPathComponent(String(format: "%04d.png", count))
        count += 1
        times.append(ProcessInfo.processInfo.systemUptime)
        work.async { Self.write(tank, size: size, card: card, to: file) }
    }

    private static func write(_ tank: CGImage, size: CGSize, card: (NSImage, CGPoint)?, to file: URL) {
        let w = size.width, h = size.height, side = 48.0, top = 128.0
        let px = 2.0, full = CGSize(width: w + side * 2, height: h + side + top)
        let image = Art.draw(width: Int(full.width * px), height: Int(full.height * px)) { c in
            c.scaleBy(x: px, y: px)
            let wall = NSGradient(colors: [NSColor(srgbRed: 0.98, green: 0.72, blue: 0.55, alpha: 1), NSColor(srgbRed: 0.79, green: 0.52, blue: 0.72, alpha: 1), NSColor(srgbRed: 0.36, green: 0.36, blue: 0.66, alpha: 1)])!
            wall.draw(in: CGRect(origin: .zero, size: full), angle: -65)
            let frame = CGRect(x: side, y: side, width: w, height: h)
            let shape = NSBezierPath(roundedRect: frame, xRadius: AquariumScene.cornerRadius, yRadius: AquariumScene.cornerRadius)
            c.saveGState()
            c.setShadow(offset: CGSize(width: 0, height: -8), blur: 26, color: NSColor(white: 0, alpha: 0.4).cgColor)
            NSColor(srgbRed: 0.93, green: 0.80, blue: 0.80, alpha: 1).setFill(); shape.fill()
            c.restoreGState()
            c.saveGState()
            shape.addClip()
            c.draw(tank, in: frame)
            c.restoreGState()
            if let card { drawCard(c, card.0, hook: card.1, origin: frame.origin, canvas: full) }
        }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: file)
    }

    /// Açık onay kutusunu, gerçek görünümünden alıp oltanın üstüne yerleştirir.
    private func currentCard() -> (NSImage, CGPoint)? {
        guard let v = fishing.openCard, let hook = scene.tank.hook else { card = nil; return nil }
        if card?.view !== v, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
            v.appearance = NSAppearance(named: .darkAqua)
            v.cacheDisplay(in: v.bounds, to: rep)
            let i = NSImage(size: v.bounds.size); i.addRepresentation(rep)
            card = (v, i)
        }
        return card.map { ($0.image, CGPoint(x: hook.position.x, y: hook.position.y)) }
    }

    private static func drawCard(_ c: CGContext, _ image: NSImage, hook: CGPoint, origin: CGPoint, canvas: CGSize) {
        let tip = CGPoint(x: origin.x + hook.x, y: origin.y + hook.y + 8)
        let x = min(max(tip.x - image.size.width / 2, 10), canvas.width - image.size.width - 10)
        let box = CGRect(x: x, y: tip.y + 10, width: image.size.width, height: image.size.height)
        let p = NSBezierPath(roundedRect: box, xRadius: 11, yRadius: 11)
        p.move(to: CGPoint(x: tip.x - 11, y: box.minY)); p.line(to: tip); p.line(to: CGPoint(x: tip.x + 11, y: box.minY)); p.close()
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -4), blur: 16, color: NSColor(white: 0, alpha: 0.45).cgColor)
        NSColor(white: 0.16, alpha: 1).setFill(); p.fill()
        c.restoreGState()
        image.draw(in: box)
    }
}
