import AppKit
import AquariumCore

/// Bir kez çizilip dokuya dönüşen sabit katmanlar.
enum Scenery {
    private static func rgb(_ hex: Int, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a)
    }

    private static func hills(_ size: CGSize, base: CGFloat, amp: CGFloat, shift: CGFloat) -> CGMutablePath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: -4, y: -4))
        for x in stride(from: CGFloat(-4), through: size.width + 4, by: 3) {
            let u = x / size.width * 6.28
            p.addLine(to: CGPoint(x: x, y: base + sin(u * 0.9 + shift) * amp + sin(u * 2.3 + shift * 2.1) * amp * 0.35))
        }
        p.addLine(to: CGPoint(x: size.width + 4, y: -4))
        p.closeSubpath()
        return p
    }

    static func sandHeight(at x: Double, _ t: Tank) -> Double {
        let u = x / t.width * 6.28
        let amp = t.height * 0.022
        return t.height * 0.125 + sin(u * 0.9 + 0.6) * amp + sin(u * 2.3 + 1.26) * amp * 0.35
    }

    static func water(_ t: Tank, pixelScale: CGFloat) -> CGImage {
        let size = CGSize(width: t.width, height: t.height)
        return Art.draw(width: Int(size.width * pixelScale), height: Int(size.height * pixelScale)) { c in
            c.scaleBy(x: pixelScale, y: pixelScale)
            c.clip(to: CGRect(x: 0, y: 0, width: size.width, height: t.waterline))
            let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [
                rgb(0x8fe3f7, 0.86), rgb(0x46b9e6, 0.92), rgb(0x1f7fc0, 0.97), rgb(0x175a97, 1),
            ] as CFArray, locations: [0, 0.32, 0.74, 1])!
            c.drawLinearGradient(g, start: CGPoint(x: 0, y: t.waterline), end: .zero, options: [])
            // Uzak tepeler ve bitki siluetleri derinlik verir.
            c.addPath(hills(size, base: t.height * 0.25, amp: t.height * 0.05, shift: 3.4))
            c.setFillColor(rgb(0x2f93cd, 0.55)); c.fillPath()
            let items: [(String, CGFloat, CGFloat)] = [
                ("background_seaweed_a", 0.12, 0.42), ("background_seaweed_c", 0.33, 0.30),
                ("background_rock_a", 0.52, 0.26), ("background_seaweed_g", 0.70, 0.38), ("background_seaweed_e", 0.90, 0.34),
            ]
            for (name, x, h) in items {
                let s = size.height * h
                let r = CGRect(x: size.width * x - s / 2, y: t.height * 0.17, width: s, height: s)
                c.saveGState()
                c.setAlpha(0.6)
                c.beginTransparencyLayer(auxiliaryInfo: nil)
                c.draw(Art.image(name), in: r)
                c.setBlendMode(.sourceIn); c.setFillColor(rgb(0x2f93cd)); c.fill(r)
                c.endTransparencyLayer()
                c.restoreGState()
            }
            c.addPath(hills(size, base: t.height * 0.17, amp: t.height * 0.035, shift: 1.9))
            c.setFillColor(rgb(0x2a86bd, 0.9)); c.fillPath()
        }
    }

    static func sand(_ t: Tank, pixelScale: CGFloat) -> CGImage {
        let size = CGSize(width: t.width, height: t.height * 0.3)
        return Art.draw(width: Int(size.width * pixelScale), height: Int(size.height * pixelScale)) { c in
            c.scaleBy(x: pixelScale, y: pixelScale)
            let p = CGMutablePath()
            p.move(to: CGPoint(x: -6, y: -6))
            for x in stride(from: -6.0, through: t.width + 6, by: 2) { p.addLine(to: CGPoint(x: x, y: sandHeight(at: x, t))) }
            p.addLine(to: CGPoint(x: t.width + 6, y: -6)); p.closeSubpath()
            c.saveGState()
            c.addPath(p); c.clip()
            let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                               colors: [rgb(0xf6ebc0), rgb(0xe6d6a0), rgb(0xcdb67c)] as CFArray, locations: [0, 0.45, 1])!
            c.drawLinearGradient(g, start: CGPoint(x: 0, y: t.height * 0.15), end: .zero, options: [.drawsBeforeStartLocation])
            var seed: UInt64 = 11
            for _ in 0..<Int(t.width / 7) {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                let x = Double(seed >> 40 & 0xffff) / 65535 * t.width, y = Double(seed >> 20 & 0xffff) / 65535 * t.height * 0.11
                c.setFillColor(rgb(0xb79f66, 0.45))
                c.fillEllipse(in: CGRect(x: x, y: y, width: 3.2 * t.scale, height: 1.7 * t.scale))
            }
            c.restoreGState()
            c.addPath(p); c.setStrokeColor(rgb(0xb9a268)); c.setLineWidth(2 * t.scale); c.strokePath()
        }
    }

    static func ray(height: Int) -> CGImage {
        Art.draw(width: 128, height: height) { c in
            let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                               colors: [rgb(0xffffff, 0.30), rgb(0xffffff, 0)] as CFArray, locations: [0, 1])!
            c.setShadow(offset: .zero, blur: 0)
            for i in 0..<12 {   // yumuşak kenar: iç içe daralan paralelkenarlar
                let k = CGFloat(i) * 2.4
                c.saveGState()
                c.move(to: CGPoint(x: 58 + k, y: CGFloat(height))); c.addLine(to: CGPoint(x: 120 - k, y: CGFloat(height)))
                c.addLine(to: CGPoint(x: 84 - k, y: 0)); c.addLine(to: CGPoint(x: 2 + k, y: 0)); c.closePath(); c.clip()
                c.setAlpha(0.13)
                c.drawLinearGradient(g, start: CGPoint(x: 0, y: height), end: .zero, options: [])
                c.restoreGState()
            }
        }
    }

    /// Su yüzeyi: yatayda döşenebilen dalga şeridi.
    static func surface(width: CGFloat, pixelScale: CGFloat) -> CGImage {
        Art.draw(width: Int(width * pixelScale), height: Int(14 * pixelScale)) { c in
            c.scaleBy(x: pixelScale, y: pixelScale)
            func wave(_ y: CGFloat) -> CGMutablePath {
                let p = CGMutablePath()
                for x in stride(from: CGFloat(-2), through: width + 2, by: 1) {
                    let pt = CGPoint(x: x, y: y + sin(x / width * 6.2832 * 5) * 1.7 + sin(x / width * 6.2832 * 3) * 1.1)
                    x == -2 ? p.move(to: pt) : p.addLine(to: pt)
                }
                return p
            }
            let body = wave(7)
            body.addLine(to: CGPoint(x: width + 2, y: 0)); body.addLine(to: CGPoint(x: -2, y: 0)); body.closeSubpath()
            c.saveGState()
            c.addPath(body); c.clip()
            let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                               colors: [rgb(0xb9f1fd, 0.95), rgb(0xa9ecfb, 0)] as CFArray, locations: [0, 1])!
            c.drawLinearGradient(g, start: CGPoint(x: 0, y: 8), end: .zero, options: [.drawsBeforeStartLocation])
            c.restoreGState()
            c.addPath(wave(7)); c.setStrokeColor(rgb(0xffffff, 0.95)); c.setLineWidth(1.6); c.strokePath()
        }
    }

    static func hook() -> CGImage {
        Art.draw(width: 104, height: 160) { c in
            c.scaleBy(x: 8, y: 8)
            func curve() {
                c.move(to: CGPoint(x: 6.2, y: 18)); c.addLine(to: CGPoint(x: 6.2, y: 6))
                c.addArc(center: CGPoint(x: 3.9, y: 5.4), radius: 2.4, startAngle: 0.2, endAngle: .pi, clockwise: true)
                c.addLine(to: CGPoint(x: 1.5, y: 8)); c.addLine(to: CGPoint(x: 3, y: 6.8))
            }
            c.setLineCap(.round); c.setLineJoin(.round)
            curve(); c.setStrokeColor(rgb(0x4a5560)); c.setLineWidth(2.4); c.strokePath()
            curve(); c.setStrokeColor(rgb(0xe9eef2)); c.setLineWidth(1.1); c.strokePath()
            c.setFillColor(rgb(0x4a5560)); c.fillEllipse(in: CGRect(x: 4.6, y: 16.4, width: 3.2, height: 3.2))
        }
    }

    /// Cam: kenar ışığı ve köşe parlaması.
    static func glass(_ size: CGSize, radius: CGFloat, pixelScale: CGFloat) -> CGImage {
        Art.draw(width: Int(size.width * pixelScale), height: Int(size.height * pixelScale)) { c in
            c.scaleBy(x: pixelScale, y: pixelScale)
            let rect = CGRect(origin: .zero, size: size)
            func rim(_ inset: CGFloat, _ line: CGFloat, _ colors: [CGColor]) {
                c.saveGState()
                let path = NSBezierPath(roundedRect: rect.insetBy(dx: inset, dy: inset), xRadius: radius - inset, yRadius: radius - inset).cgPath
                c.addPath(path); c.setLineWidth(line); c.replacePathWithStrokedPath(); c.clip()
                let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors as CFArray, locations: nil)!
                c.drawLinearGradient(g, start: CGPoint(x: 0, y: size.height), end: CGPoint(x: size.width * 0.3, y: 0), options: [.drawsAfterEndLocation, .drawsBeforeStartLocation])
                c.restoreGState()
            }
            rim(3, 6, [rgb(0xffffff, 0.30), rgb(0xffffff, 0.05), rgb(0xffffff, 0.16)])
            rim(0.75, 1.5, [rgb(0xffffff, 0.95), rgb(0xffffff, 0.35), rgb(0xffffff, 0.6)])
        }
    }
}
