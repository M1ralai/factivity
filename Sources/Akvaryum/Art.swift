import AppKit
import AquariumCore
import CoreImage
import SpriteKit

/// SVG çizimleri açılışta bir kez dokuya çevirir.
enum Art {
    static let pixels = 256
    /// Balık dokusunun etrafındaki boşluk; kuyruk dalgalanırken kenardan kesilmesin.
    static let fishPadding = 0.14

    private static var cache: [String: SKTexture] = [:]
    private static let ci = CIContext()

    static func texture(_ name: String, hue: Int = 0, padding: Double = 0) -> SKTexture {
        let key = "\(name)/\(hue)/\(padding)"
        if let t = cache[key] { return t }
        let t = SKTexture(cgImage: image(name, hue: hue, padding: padding))
        t.usesMipmaps = true
        cache[key] = t
        return t
    }

    static func image(_ name: String, hue: Int = 0, padding: Double = 0) -> CGImage {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("Art/\(name).svg"),
              let svg = NSImage(contentsOf: url) else {
            fatalError("Çizim bulunamadı: \(name). Uygulamayı scripts/build.sh ile derleyin.")
        }
        let side = CGFloat(pixels), inset = side * padding / (1 + 2 * padding)
        let cg = draw(width: pixels, height: pixels) { _ in
            svg.draw(in: CGRect(x: inset, y: inset, width: side - 2 * inset, height: side - 2 * inset))
        }
        guard hue != 0 else { return cg }
        let shifted = CIImage(cgImage: cg).applyingFilter("CIHueAdjust", parameters: ["inputAngle": Double(hue) * .pi / 180])
        return ci.createCGImage(shifted, from: CGRect(x: 0, y: 0, width: pixels, height: pixels)) ?? cg
    }

    static func draw(width: Int, height: Int, _ body: (CGContext) -> Void) -> CGImage {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        ctx.interpolationQuality = .high
        body(ctx)
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()!
    }

    // MARK: - Balık atlası (tek doku olunca bütün balıklar tek çizim çağrısına sığar)

    private static let columns = 6
    private static let atlas: (texture: SKTexture, cells: [String: Int]) = {
        var images: [(String, CGImage)] = []
        for (species, name) in colors {
            for hue in species == .puffer ? [0] : Mapping.hues {
                images.append(("\(species)/\(hue)", image("fish_\(name)_outline", hue: hue, padding: fishPadding)))
            }
            if species != .puffer && species != .minnow {
                images.append(("\(species)/bones", image("fish_\(name)_skeleton_outline", padding: fishPadding)))
            }
        }
        precondition(images.count <= columns * columns)
        let sheet = draw(width: columns * pixels, height: columns * pixels) { c in
            for (i, item) in images.enumerated() {
                c.draw(item.1, in: CGRect(x: i % columns * pixels, y: i / columns * pixels, width: pixels, height: pixels))
            }
        }
        let t = SKTexture(cgImage: sheet)
        t.usesMipmaps = true
        return (t, Dictionary(uniqueKeysWithValues: images.enumerated().map { ($1.0, $0) }))
    }()
    private static let colors: [(Species, String)] = [
        (.blue, "blue"), (.green, "green"), (.orange, "orange"), (.pink, "pink"), (.red, "red"), (.puffer, "brown"), (.minnow, "grey"),
    ]
    static var fishTexture: SKTexture { atlas.texture }

    static func fishCell(_ look: Look, skeleton: Bool) -> Int {
        if skeleton, let bones = atlas.cells["\(look.species)/bones"] { return bones }
        return atlas.cells["\(look.species)/\(look.hue)"] ?? 0
    }

    // MARK: - Gölgelendiriciler (bükülme GPU'da yapılır, CPU'ya yük binmez)

    /// Baş sabit, kuyruğa doğru artan dalga + kuyruğun yana savrulurken kısalması.
    /// a_fish: kuyruk açısı, çırpma gücü, kızarma, atlastaki hücre.
    static let swim: SKShader = {
        let s = SKShader(source: """
        void main() {
            vec2 uv = v_tex_coord;
            float phase = a_fish.x;
            float flap = a_fish.y;
            float tail = clamp((0.62 - uv.x) / 0.5, 0.0, 1.0);
            uv.y += sin(phase - tail * 1.9) * 0.055 * flap * tail * tail;
            float squeeze = 1.0 - (0.5 + 0.5 * sin(phase + 0.9)) * 0.30 * flap;
            uv.x = uv.x < 0.42 ? 0.42 - (0.42 - uv.x) / squeeze : uv.x;
            float cell = floor(a_fish.w + 0.5);
            float row = floor(cell / 6.0);
            vec2 at = (vec2(cell - row * 6.0, row) + clamp(uv, 0.01, 0.99)) / 6.0;
            vec4 c = texture2D(u_texture, at) * v_color_mix.a;
            c.rgb = mix(c.rgb, vec3(1.0, 0.16, 0.08) * c.a * (0.55 + c.g * 0.6), a_fish.z);
            gl_FragColor = c;
        }
        """)
        s.attributes = [SKAttribute(name: "a_fish", type: .vectorFloat4)]
        return s
    }()

    /// Kökü sabit, ucu sallanan yosun.
    static let sway: SKShader = {
        let s = SKShader(source: """
        void main() {
            vec2 uv = v_tex_coord;
            float h = uv.y * uv.y;
            uv.x += (sin(u_time * 1.1 + a_phase + uv.y * 2.2) * 0.075 + sin(u_time * 0.47 + a_phase) * 0.04) * h;
            if (uv.x < 0.0 || uv.x > 1.0) { gl_FragColor = vec4(0.0); }
            else { gl_FragColor = texture2D(u_texture, uv) * v_color_mix.a; }
        }
        """)
        s.attributes = [SKAttribute(name: "a_phase", type: .float)]
        return s
    }()
}
