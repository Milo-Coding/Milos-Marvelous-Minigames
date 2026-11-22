// Draws the 1024x1024 arcade-cabinet app icon.
// Usage: swift tools/make_app_icon.swift MiloMinigames/Assets.xcassets/AppIcon.appiconset/AppIcon.png
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.png"

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
// Work in top-left-origin coordinates.
ctx.translateBy(x: 0, y: CGFloat(size))
ctx.scaleBy(x: 1, y: -1)

func fill(_ path: CGPath, _ color: CGColor) { ctx.addPath(path); ctx.setFillColor(color); ctx.fillPath() }
func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, r: CGFloat = 0) -> CGPath {
    CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r, transform: nil)
}
func poly(_ pts: [(CGFloat, CGFloat)]) -> CGPath {
    let p = CGMutablePath(); p.addLines(between: pts.map { CGPoint(x: $0.0, y: $0.1) }); p.closeSubpath(); return p
}
func glow(_ color: CGColor, blur: CGFloat, _ draw: () -> Void) {
    ctx.saveGState(); ctx.setShadow(offset: .zero, blur: blur, color: color); draw(); ctx.restoreGState()
}

// Background: deep purple gradient with a soft glow behind the cabinet.
let bg = CGGradient(colorsSpace: space, colors: [rgb(0x3A1478), rgb(0x12053A)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 512, y: 0), end: CGPoint(x: 512, y: 1024), options: [])
let halo = CGGradient(colorsSpace: space, colors: [rgb(0xFF3EA5, 0.35), rgb(0xFF3EA5, 0)] as CFArray, locations: [0, 1])!
ctx.drawRadialGradient(halo, startCenter: CGPoint(x: 512, y: 470), startRadius: 0,
                       endCenter: CGPoint(x: 512, y: 470), endRadius: 470, options: [])

let pink = rgb(0xFF3EA5), pinkDark = rgb(0xC4177A), cyan = rgb(0x2EF2FF)
let ink = rgb(0x1A0838), yellow = rgb(0xFFD23F)

// Floor shadow.
ctx.setFillColor(rgb(0x000000, 0.35))
ctx.fillEllipse(in: CGRect(x: 250, y: 900, width: 524, height: 60))

// Cabinet body.
glow(rgb(0xFF3EA5, 0.8), blur: 40) { fill(rect(262, 120, 500, 810, r: 36), pink) }
// Side shading strips.
fill(rect(262, 120, 34, 810, r: 18), pinkDark)
fill(rect(728, 120, 34, 810, r: 18), pinkDark)

// Marquee.
glow(rgb(0x2EF2FF, 0.9), blur: 30) { fill(rect(300, 150, 424, 120, r: 20), cyan) }
// Pixel stars on the marquee.
for (i, x) in [362, 512, 662].enumerated() {
    let s: CGFloat = i == 1 ? 18 : 13
    let cx = CGFloat(x), cy: CGFloat = 210
    fill(rect(cx - s / 2, cy - s * 1.5, s, s * 3), ink)
    fill(rect(cx - s * 1.5, cy - s / 2, s * 3, s), ink)
}

// Screen bezel and screen.
fill(rect(300, 300, 424, 330, r: 28), ink)
let screen = CGRect(x: 330, y: 330, width: 364, height: 270)
let screenGrad = CGGradient(colorsSpace: space, colors: [rgb(0x0E2F55), rgb(0x081A33)] as CFArray, locations: [0, 1])!
ctx.saveGState()
ctx.addPath(rect(screen.minX, screen.minY, screen.width, screen.height, r: 18)); ctx.clip()
ctx.drawLinearGradient(screenGrad, start: CGPoint(x: 512, y: screen.minY), end: CGPoint(x: 512, y: screen.maxY), options: [])
// Scanlines.
ctx.setFillColor(rgb(0xFFFFFF, 0.04))
for y in stride(from: screen.minY, to: screen.maxY, by: 10) { ctx.fill(CGRect(x: screen.minX, y: y, width: screen.width, height: 4)) }
ctx.restoreGState()

// On screen: a tiny 3x3 grid (left) and a gem (right).
glow(rgb(0x2EF2FF, 1), blur: 14) {
    ctx.setStrokeColor(cyan); ctx.setLineWidth(9); ctx.setLineCap(.round)
    let gx: CGFloat = 365, gy: CGFloat = 375, gs: CGFloat = 180
    ctx.stroke(CGRect(x: gx, y: gy, width: gs, height: gs))
    for k in 1...2 {
        let p = CGFloat(k) * gs / 3
        ctx.move(to: CGPoint(x: gx + p, y: gy)); ctx.addLine(to: CGPoint(x: gx + p, y: gy + gs))
        ctx.move(to: CGPoint(x: gx, y: gy + p)); ctx.addLine(to: CGPoint(x: gx + gs, y: gy + p))
    }
    ctx.strokePath()
    // A filled cell.
    fill(rect(gx + 12, gy + 12, gs / 3 - 24, gs / 3 - 24, r: 4), cyan)
}
glow(rgb(0xFF3EA5, 1), blur: 18) {
    let cx: CGFloat = 618, cy: CGFloat = 465
    fill(poly([(cx, cy - 78), (cx + 58, cy - 20), (cx, cy + 78), (cx - 58, cy - 20)]), pink)
    fill(poly([(cx, cy - 78), (cx + 58, cy - 20), (cx, cy - 20)]), rgb(0xFFA3D4))
    fill(poly([(cx - 58, cy - 20), (cx, cy - 20), (cx, cy + 78)]), pinkDark)
}

// Control panel (slants out a bit wider than the body).
fill(poly([(278, 660), (746, 660), (790, 770), (234, 770)]), pinkDark)
fill(poly([(290, 668), (734, 668), (774, 760), (250, 760)]), ink)
// Joystick.
ctx.setFillColor(rgb(0x2A1550)); ctx.fillEllipse(in: CGRect(x: 330, y: 718, width: 90, height: 34))
fill(rect(368, 672, 14, 64, r: 7), rgb(0xD9D9E8))
glow(rgb(0xFF3EA5, 0.9), blur: 16) { ctx.setFillColor(pink); ctx.fillEllipse(in: CGRect(x: 343, y: 640, width: 64, height: 64)) }
// Buttons.
for (i, color) in [cyan, yellow, cyan].enumerated() {
    let x = 520 + CGFloat(i) * 72, y: CGFloat = 690 + (i == 1 ? -10 : 8)
    glow(color, blur: 14) { ctx.setFillColor(color); ctx.fillEllipse(in: CGRect(x: x, y: y, width: 52, height: 40)) }
}

// Lower body: coin door.
fill(rect(432, 810, 160, 92, r: 14), pinkDark)
fill(rect(456, 832, 40, 48, r: 8), ink)
fill(rect(528, 832, 40, 48, r: 8), ink)
glow(yellow, blur: 10) {
    fill(rect(471, 840, 10, 32, r: 5), yellow)
    fill(rect(543, 840, 10, 32, r: 5), yellow)
}

let image = ctx.makeImage()!
let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: out) as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, image, nil)
precondition(CGImageDestinationFinalize(dest), "Could not write \(out)")
print("Wrote \(out)")
