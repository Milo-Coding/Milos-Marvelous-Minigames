import SwiftUI

// The notebook the pencil-and-paper games are played in.

extension Color {
    /// A color for light mode and one for dark mode.
    init(light: Color, dark: Color) {
        self.init(uiColor: UIColor { UIColor($0.userInterfaceStyle == .dark ? dark : light) })
    }

    static let paper = Color(light: Color(red: 0.99, green: 0.97, blue: 0.91), dark: Color(red: 0.13, green: 0.15, blue: 0.2))
    /// Printed on the page.
    static let print = Color(light: Color(red: 0.17, green: 0.16, blue: 0.2), dark: Color(red: 0.91, green: 0.9, blue: 0.86))
    /// Written by the player.
    static let ink = Color(light: Color(red: 0.13, green: 0.25, blue: 0.68), dark: Color(red: 0.62, green: 0.74, blue: 1))
    static let redInk = Color(light: Color(red: 0.78, green: 0.13, blue: 0.16), dark: Color(red: 1, green: 0.5, blue: 0.48))
    static let highlighter = Color(light: Color(red: 1, green: 0.88, blue: 0.3), dark: Color(red: 0.56, green: 0.45, blue: 0.08))
}

extension Font {
    /// Handwriting.
    static func ink(_ size: CGFloat) -> Font { .custom("Noteworthy-Bold", fixedSize: size) }
}

extension Path {
    /// A line drawn by hand: never quite straight, but always the same for a seed.
    mutating func addInk(from a: CGPoint, to b: CGPoint, seed: Int, wobble: CGFloat = 1.2) {
        let length = hypot(b.x - a.x, b.y - a.y)
        guard length > 0 else { return }
        let normal = CGPoint(x: -(b.y - a.y) / length, y: (b.x - a.x) / length)
        let steps = max(2, Int(length / 40))
        func point(_ i: Int) -> CGPoint {
            let t = CGFloat(i) / CGFloat(steps), off = (i == 0 ? 0.4 : 1) * wobble * inkJitter(seed, i)
            return CGPoint(x: a.x + (b.x - a.x) * t + normal.x * off, y: a.y + (b.y - a.y) * t + normal.y * off)
        }
        move(to: point(0))
        var last = point(0)
        for i in 1...steps {
            let p = point(i)
            addQuadCurve(to: CGPoint(x: (last.x + p.x) / 2, y: (last.y + p.y) / 2), control: last)
            last = p
        }
        addLine(to: last)
    }

    static func ink(from a: CGPoint, to b: CGPoint, seed: Int, wobble: CGFloat = 1.2) -> Path {
        var p = Path()
        p.addInk(from: a, to: b, seed: seed, wobble: wobble)
        return p
    }
}

/// -1...1, the same every time for the same numbers.
func inkJitter(_ seed: Int, _ i: Int) -> CGFloat {
    let x = sin(CGFloat(seed) * 12.9898 + CGFloat(i) * 78.233) * 43758.5453
    return (x - x.rounded(.down)) * 2 - 1
}

/// A page of squared paper with a red margin and punched holes.
struct PaperBackdrop: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.paper))
            let step: CGFloat = 22
            var grid = Path()
            for x in stride(from: step / 2, to: size.width, by: step) {
                grid.move(to: CGPoint(x: x, y: 0)); grid.addLine(to: CGPoint(x: x, y: size.height))
            }
            for y in stride(from: step / 2, to: size.height, by: step) {
                grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: size.width, y: y))
            }
            ctx.stroke(grid, with: .color((dark ? Color.white : .blue).opacity(dark ? 0.055 : 0.13)), lineWidth: 1)
            var margin = Path()
            margin.move(to: CGPoint(x: step * 1.5, y: 0)); margin.addLine(to: CGPoint(x: step * 1.5, y: size.height))
            ctx.stroke(margin, with: .color(.red.opacity(dark ? 0.22 : 0.3)), lineWidth: 1.5)
            for k in [0.14, 0.5, 0.86] {
                let hole = CGRect(x: 7, y: size.height * k, width: 15, height: 15)
                ctx.fill(Path(ellipseIn: hole), with: .color(.black.opacity(dark ? 0.45 : 0.14)))
            }
        }
    }
}
