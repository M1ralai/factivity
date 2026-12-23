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
                if self.count >= total { t.invalidate(); NSApp.terminate(nil) }
            }
        }
    }

    /// SpriteKit arada bir boş doku döndürüyor; kare gelene dek birkaç kez dene.
    private func still(_ tries: Int = 20) {
        save()
        if count > 0 || tries == 0 { NSApp.terminate(nil) } else { after(0.2) { [self] in still(tries - 1) } }
    }

    private func save() {
        guard let tank = view.texture(from: scene)?.cgImage() else { return }
        let w = scene.size.width, h = scene.size.height, side = 48.0, top = 128.0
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
            drawCard(c, origin: frame.origin, canvas: full)
        }
        let name = String(format: "%04d.png", count)
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name))
        count += 1
    }

    /// Açık onay kutusunu, gerçek görünümünden alıp oltanın üstüne yerleştirir.
    private func drawCard(_ c: CGContext, origin: CGPoint, canvas: CGSize) {
        guard let v = fishing.openCard, let hook = scene.tank.hook else { card = nil; return }
        if card?.view !== v, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
            v.appearance = NSAppearance(named: .darkAqua)
            v.cacheDisplay(in: v.bounds, to: rep)
            let i = NSImage(size: v.bounds.size); i.addRepresentation(rep)
            card = (v, i)
        }
        guard let image = card?.image else { return }
        let tip = CGPoint(x: origin.x + hook.position.x, y: origin.y + hook.position.y + 8)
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
