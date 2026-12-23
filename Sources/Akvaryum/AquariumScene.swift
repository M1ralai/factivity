import AppKit
import AquariumCore
import SpriteKit

final class AquariumScene: SKScene {
    static let cornerRadius: CGFloat = 26

    let tank: Tank
    private(set) var last: Snapshot?
    private(set) var problems: [Problem] = []
    private let world = SKNode()
    private let decor = SKNode()
    private var fishNodes: [ProcessID: SKSpriteNode] = [:]
    private var bubbleNodes: [SKSpriteNode] = []
    private var surface: [SKSpriteNode] = []
    private var rays: [SKSpriteNode] = []
    private let murk = SKSpriteNode(color: NSColor(srgbRed: 0.25, green: 0.36, blue: 0.22, alpha: 1), size: .zero)
    private let label = InfoLabel()
    private let pill = Pill()
    private let algae = SKSpriteNode(color: NSColor(srgbRed: 0.62, green: 0.45, blue: 0.10, alpha: 1), size: .zero)
    private var lastTime: TimeInterval?
    var mouse: CGPoint?
    var fishing = false
    /// Balık korumalıysa nedenini söyler.
    var protection: ((ProcessID) -> String?)?
    private var hovered: (id: ProcessID, lock: String?)?
    private var message: (text: String, until: TimeInterval)?
    private let line = SKSpriteNode(color: NSColor(white: 1, alpha: 0.9), size: .zero)
    private let hookNode = SKSpriteNode(texture: SKTexture(cgImage: Scenery.hook()))

    init(tank: Tank) {
        self.tank = tank
        super.init(size: CGSize(width: tank.width, height: tank.height))
        scaleMode = .resizeFill
        backgroundColor = .clear
        addChild(decor); addChild(world); addChild(label); addChild(pill); addChild(line); addChild(hookNode)
        line.zPosition = 50; hookNode.zPosition = 51
        line.anchorPoint = CGPoint(x: 0.5, y: 0); hookNode.anchorPoint = CGPoint(x: 0.36, y: 0.12)
        line.isHidden = true; hookNode.isHidden = true
        label.zPosition = 90; pill.zPosition = 85
        build()
    }
    required init?(coder: NSCoder) { fatalError() }

    func resize(width: Double, height: Double, scale: Double, maxFish: Int) {
        tank.resize(width: width, height: height, scale: scale, maxFish: maxFish)
        size = CGSize(width: width, height: height)
        if let last { tank.apply(last, problems: problems) }
        build()
    }

    func receive(_ snapshot: Snapshot, problems: [Problem], quiet: Bool) {
        last = snapshot
        self.problems = problems
        tank.apply(snapshot, problems: problems, quiet: quiet)
    }

    // MARK: - Dekor

    private func build() {
        decor.removeAllChildren()
        surface.removeAll(); rays.removeAll()
        let s = CGFloat(tank.scale), px: CGFloat = 2
        func full(_ image: CGImage, z: CGFloat, height: CGFloat? = nil) -> SKSpriteNode {
            let n = SKSpriteNode(texture: SKTexture(cgImage: image), size: CGSize(width: size.width, height: height ?? size.height))
            n.anchorPoint = .zero; n.zPosition = z
            decor.addChild(n)
            return n
        }
        _ = full(Scenery.water(tank, pixelScale: px), z: 0)

        let rayTexture = SKTexture(cgImage: Scenery.ray(height: 256))
        for (i, x) in [0.16, 0.44, 0.78].enumerated() {
            let n = SKSpriteNode(texture: rayTexture, size: CGSize(width: tank.width * (0.26 + 0.05 * Double(i % 2)), height: tank.waterline))
            n.anchorPoint = CGPoint(x: 0.5, y: 1); n.position = CGPoint(x: tank.width * x, y: tank.waterline)
            n.zPosition = 1; n.blendMode = .add
            decor.addChild(n); rays.append(n)
        }

        // (çizim, yatay yer, boy, önde mi)
        let plants: [(String, Double, Double, Bool)] = [
            ("seaweed_pink_a", 0.07, 78, false), ("seaweed_green_a", 0.15, 96, false), ("seaweed_grass_a", 0.24, 46, true),
            ("seaweed_pink_c", 0.36, 62, false), ("seaweed_green_c", 0.57, 74, false), ("seaweed_grass_b", 0.66, 42, true),
            ("seaweed_pink_b", 0.80, 88, false), ("seaweed_green_b", 0.88, 104, false), ("seaweed_pink_d", 0.96, 60, true),
        ]
        for (i, p) in plants.enumerated() where tank.width > 300 || i % 2 == 1 {
            let n = SKSpriteNode(texture: Art.texture(p.0 + "_outline"), size: CGSize(width: p.2 * tank.scale, height: p.2 * tank.scale))
            n.anchorPoint = CGPoint(x: 0.5, y: 0)
            n.position = CGPoint(x: tank.width * p.1, y: Scenery.sandHeight(at: tank.width * p.1, tank) - 5 * tank.scale)
            n.zPosition = p.3 ? 40 : 8
            n.shader = Art.sway
            n.setValue(SKAttributeValue(float: Float(i) * 1.3), forAttribute: "a_phase")
            decor.addChild(n)
        }
        for (name, x, h, z) in [("rock_a", 0.46, 50.0, 7.0), ("rock_b", 0.72, 38.0, 7.0), ("seaweed_orange_a", 0.29, 24.0, 41.0), ("seaweed_orange_b", 0.62, 22.0, 41.0)] {
            let n = SKSpriteNode(texture: Art.texture(name + "_outline"), size: CGSize(width: h * tank.scale, height: h * tank.scale))
            n.anchorPoint = CGPoint(x: 0.5, y: 0)
            let sunk = z > 20 ? 14.0 : 4.0
            n.position = CGPoint(x: tank.width * x, y: Scenery.sandHeight(at: tank.width * x, tank) - sunk * tank.scale)
            n.zPosition = z
            decor.addChild(n)
        }
        _ = full(Scenery.sand(tank, pixelScale: px), z: 10, height: size.height * 0.3)

        let waveTexture = SKTexture(cgImage: Scenery.surface(width: size.width, pixelScale: px))
        for i in 0..<2 {
            let n = SKSpriteNode(texture: waveTexture, size: CGSize(width: size.width + 1, height: 14 * s))
            n.anchorPoint = CGPoint(x: 0, y: 0.5)
            n.position = CGPoint(x: size.width * CGFloat(i), y: tank.waterline)
            n.zPosition = 45
            decor.addChild(n); surface.append(n)
        }
        murk.removeFromParent()
        murk.anchorPoint = .zero; murk.size = CGSize(width: size.width, height: tank.waterline); murk.zPosition = 30
        decor.addChild(murk)
        algae.removeFromParent()
        algae.anchorPoint = .zero; algae.size = murk.size; algae.zPosition = 31
        decor.addChild(algae)
        _ = full(Scenery.glass(size, radius: Self.cornerRadius, pixelScale: px), z: 80)
    }

    // MARK: - Kare

    override func update(_ now: TimeInterval) {
        let dt = min(now - (lastTime ?? now), 0.1)
        lastTime = now
        tank.step(dt)
        syncFish(); syncBubbles(); syncWater(now); syncLabel(); syncPill(now); syncHook()
    }

    private func syncFish() {
        var seen = Set<ProcessID>()
        for f in tank.fish {
            seen.insert(f.id)
            let node = fishNodes[f.id] ?? {
                let n = SKSpriteNode(texture: Art.fishTexture)
                n.shader = Art.swim
                world.addChild(n); fishNodes[f.id] = n
                return n
            }()
            let dead = f.state == .dying
            let side = f.length * (1 + 2 * Art.fishPadding)
            node.size = CGSize(width: side, height: side)
            node.position = CGPoint(x: f.position.x, y: f.position.y)
            node.alpha = max(0, f.opacity)
            // Dönerken incelir ama hiç kaybolmaz.
            let face = abs(f.facing) < 0.18 ? (f.facing < 0 ? -0.18 : 0.18) : f.facing
            node.xScale = face
            node.yScale = 1 - 2 * f.bellyUp
            let tilt = f.state == .dropping ? -1.1 : atan2(f.velocity.y, abs(f.velocity.x) + 14 * tank.scale) * 0.6
            let angle = f.state == .hooked ? Tank.hookedAngle(f) : tilt
            node.zRotation = dead ? 0 : angle * (f.facing < 0 ? -1 : 1)
            node.zPosition = f.state == .hooked ? 49 : 12 + CGFloat(max(0, 100 - f.length)) * 0.12
            let v = hypot(f.velocity.x, f.velocity.y) / tank.scale
            let pulse = f.heat * (0.55 + 0.25 * sin(f.tailPhase * 0.5))
            node.setValue(SKAttributeValue(vectorFloat4: SIMD4(
                Float(f.tailPhase.truncatingRemainder(dividingBy: 2 * .pi)),
                Float(dead ? 0.1 : f.state == .hooked ? 1 : min(1, 0.45 + v / 110)),
                Float(pulse),
                Float(Art.fishCell(f.look, skeleton: dead && f.bellyUp > 0.45)))), forAttribute: "a_fish")
        }
        for (id, n) in fishNodes where !seen.contains(id) {
            n.removeFromParent(); fishNodes[id] = nil
        }
    }

    private func syncBubbles() {
        while bubbleNodes.count < tank.bubbles.count {
            let n = SKSpriteNode(texture: Art.texture(["bubble_a", "bubble_c", "bubble_b"][bubbleNodes.count % 3]))
            n.zPosition = 28; n.alpha = 0.85
            world.addChild(n); bubbleNodes.append(n)
        }
        for (i, n) in bubbleNodes.enumerated() {
            guard i < tank.bubbles.count else { n.isHidden = true; continue }
            let b = tank.bubbles[i]
            n.isHidden = false
            n.position = CGPoint(x: b.position.x, y: b.position.y)
            let d = b.radius * 4 * min(1, 0.3 + b.age * 3)
            n.size = CGSize(width: d, height: d)
        }
    }

    private func syncWater(_ now: TimeInterval) {
        let shift = CGFloat(now * 9).truncatingRemainder(dividingBy: size.width)
        for (i, n) in surface.enumerated() { n.position.x = CGFloat(i) * size.width - shift }
        for (i, n) in rays.enumerated() {
            n.alpha = CGFloat((0.55 + 0.35 * sin(now * 0.5 + Double(i) * 2)) * (1 - tank.load * 0.7))
        }
        murk.alpha = CGFloat(max(0, tank.load - 0.25) * 0.55)
        algae.alpha = CGFloat(tank.stress * 0.38)
    }

    private func syncLabel() {
        guard let m = mouse, let f = tank.fish(at: Vec(m.x, m.y)) else { label.isHidden = true; hovered = nil; return }
        // Koruma sorgusu süreç tablosunu okur; balık başına bir kez yeter.
        if hovered?.id != f.id { hovered = (f.id, fishing ? protection?(f.id) : nil) }
        label.show(f, lock: hovered?.lock, in: size)
    }

    private func syncHook() {
        guard let h = tank.hook else { line.isHidden = true; hookNode.isHidden = true; return }
        line.isHidden = false; hookNode.isHidden = false
        let s = CGFloat(tank.scale)
        hookNode.size = CGSize(width: 13 * s, height: 20 * s)
        hookNode.position = CGPoint(x: h.position.x, y: h.position.y)
        line.position = CGPoint(x: h.position.x + 1.5 * s, y: h.position.y + 16 * s)
        line.size = CGSize(width: 1.2, height: max(0, size.height - line.position.y))
    }

    func languageChanged() { message = nil; hovered = nil }

    func notice(_ text: String, seconds: Double = 3) { message = (text, ProcessInfo.processInfo.systemUptime + seconds) }
}

extension AquariumScene {
    /// Sorun varsa hep, yoksa yalnızca fare akvaryumun üstündeyken görünür.
    private func syncPill(_ now: TimeInterval) {
        if let m = message, m.until < ProcessInfo.processInfo.systemUptime { message = nil }
        if let m = message {
            pill.show(m.text, warning: false, in: size)
        } else if let p = problems.first {
            pill.show(Self.text(p, last), warning: true, in: size)
        } else if mouse != nil, let last {
            pill.show(Self.status(last), warning: false, in: size)
        } else {
            pill.isHidden = true
        }
    }

    static func text(_ p: Problem, _ s: Snapshot?) -> String {
        switch p.kind {
        case .runaway:
            return L("\(p.culpritName) is straining the CPU", "\(p.culpritName) işlemciyi zorluyor")
        case .swapGrowing(let grown):
            return L("Swap growing: +\(InfoLabel.memory(grown)) · biggest: \(p.culpritName)", "Swap artıyor: +\(InfoLabel.memory(grown)) · en büyük: \(p.culpritName)")
        case .memoryCritical:
            return L("Memory critical · biggest: \(p.culpritName)", "Bellek kritik · en büyük: \(p.culpritName)")
        }
    }

    static func status(_ s: Snapshot) -> String {
        "CPU \(Language.current.percent(s.totalCPU * 100)) · RAM \(InfoLabel.memory(s.usedMemory)) / \(InfoLabel.memory(s.totalMemory)) · Swap \(InfoLabel.memory(s.swapUsed))"
    }
}

/// Kumun üstündeki tek satır.
final class Pill: SKNode {
    private let text = SKLabelNode(), box = SKShapeNode()
    private var warning: Bool?

    override init() {
        super.init()
        text.fontName = NSFont.systemFont(ofSize: 11, weight: .medium).fontName; text.fontSize = 11
        text.verticalAlignmentMode = .center; text.zPosition = 1
        box.lineWidth = 1; box.strokeColor = NSColor(white: 1, alpha: 0.25)
        addChild(box); addChild(text)
        isHidden = true
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ s: String, warning w: Bool, in size: CGSize) {
        isHidden = false
        if text.text != s || warning != w {
            text.text = s; warning = w
            box.fillColor = w ? NSColor(srgbRed: 0.80, green: 0.25, blue: 0.12, alpha: 0.92) : NSColor(white: 0.08, alpha: 0.72)
            let width = text.frame.width + 22
            box.path = CGPath(roundedRect: CGRect(x: -width / 2, y: -11, width: width, height: 22), cornerWidth: 11, cornerHeight: 11, transform: nil)
        }
        setScale(min(1, (size.width - 24) / (text.frame.width + 22)))
        position = CGPoint(x: size.width / 2, y: 20)
    }
}

/// Balığın üstüne gelince çıkan bilgi balonu.
final class InfoLabel: SKNode {
    private let title = SKLabelNode(), detail = SKLabelNode()
    private let box = SKShapeNode()
    private var boxSize = CGSize.zero

    override init() {
        super.init()
        box.fillColor = NSColor(white: 0.08, alpha: 0.82); box.strokeColor = NSColor(white: 1, alpha: 0.22); box.lineWidth = 1
        title.fontName = NSFont.systemFont(ofSize: 12, weight: .semibold).fontName; title.fontSize = 12
        detail.fontName = NSFont.systemFont(ofSize: 10.5).fontName; detail.fontSize = 10.5
        detail.fontColor = NSColor(white: 1, alpha: 0.78)
        title.position.y = 4; detail.position.y = -11
        for n in [title, detail] { n.horizontalAlignmentMode = .center; n.zPosition = 1 }
        addChild(box); addChild(title); addChild(detail)
        isHidden = true
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ f: Fish, lock: String?, in size: CGSize) {
        isHidden = false
        let text = "CPU \(Language.current.percent(f.sample.cpu)) · \(Self.memory(f.sample.memory)) · PID \(f.id.pid)" + (lock.map { " · 🔒 \($0)" } ?? "")
        if title.text != f.sample.name || detail.text != text {
            title.text = f.sample.name; detail.text = text
            boxSize = CGSize(width: max(title.frame.width, detail.frame.width) + 22, height: 38)
            box.path = CGPath(roundedRect: CGRect(x: -boxSize.width / 2, y: -19, width: boxSize.width, height: 38), cornerWidth: 11, cornerHeight: 11, transform: nil)
        }
        let fit = min(1, (size.width - 12) / boxSize.width)
        setScale(fit)
        let half = boxSize.width * fit / 2 + 6
        var y = f.position.y + f.length * 0.5 + 22
        if y > size.height - 28 { y = f.position.y - f.length * 0.5 - 22 }
        position = CGPoint(x: min(max(f.position.x, half), max(half, size.width - half)), y: y)
    }

    static func memory(_ bytes: UInt64) -> String {
        let mb = Double(bytes) / 1_048_576
        return mb >= 1024 ? String(format: "%.1f GB", locale: Language.current.locale, mb / 1024) : "\(Int(mb)) MB"
    }
}
