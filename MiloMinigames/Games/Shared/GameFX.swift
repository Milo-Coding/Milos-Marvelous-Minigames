import SwiftUI

/// Short-lived visual effects for the action Minigames: particles, hit
/// flashes and screen shake. It only watches what the engines already
/// expose (ids, health, positions) and never changes the game.
///
/// Positions are in the game's own units; the painter maps them to points
/// when drawing, so effects follow a moving camera.
final class GameFX {
    struct Particle {
        enum Look { case dot, spark, smoke, ring, chunk }
        var look: Look
        var x: Double
        var y: Double
        var vx: Double
        var vy: Double
        /// Pull per second², in units (positive falls down the screen).
        var gravity: Double
        var drag: Double
        var age = 0.0
        var life: Double
        var size: Double
        var color: Color
        var spin = 0.0
    }

    /// Something on the field the effects keep an eye on.
    struct Tracked {
        let id: Int
        let x: Double
        let y: Double
        let hp: Double
        /// Body color for the death puff and hit chips.
        let color: Color
        /// Rough radius in units.
        let size: Double
    }

    private(set) var particles: [Particle] = []
    /// Seconds of animation so far, for bobbing and flickers.
    private(set) var time = 0.0
    private var last: Date?
    private var flashes: [Int: Double] = [:]
    /// When each thing last flashed, so steady hits blink instead of staying white.
    private var flashedAt: [Int: Double] = [:]
    private var seen: [Int: Tracked] = [:]
    private var moved: [Int: (dx: Double, dy: Double)] = [:]
    private var shakeLeft = 0.0
    private var shakePower = 0.0
    private var generation: AnyHashable?
    private var rng = SystemRandomNumberGenerator()

    static let flashTime = 0.1
    static let maxParticles = 500

    /// Forgets everything, for a new game or Round.
    func reset() {
        particles.removeAll(keepingCapacity: true)
        flashes.removeAll()
        flashedAt.removeAll()
        seen.removeAll()
        moved.removeAll()
        shakeLeft = 0
    }

    /// Resets when `key` changes, so a fresh battle doesn't read as deaths.
    func begin(_ key: AnyHashable) {
        if generation != key {
            generation = key
            reset()
        }
    }

    /// Moves the clock to `date`. Called once per frame before drawing.
    func advance(to date: Date) {
        let dt = last.map { min(0.1, max(0, date.timeIntervalSince($0))) } ?? 0
        last = date
        guard dt > 0 else { return }
        time += dt
        shakeLeft = max(0, shakeLeft - dt)
        for (id, left) in flashes {
            flashes[id] = left - dt > 0 ? left - dt : nil
        }
        var i = 0
        while i < particles.count {
            particles[i].age += dt
            if particles[i].age >= particles[i].life {
                particles.swapAt(i, particles.count - 1)
                particles.removeLast()
                continue
            }
            let k = max(0, 1 - particles[i].drag * dt)
            particles[i].vx *= k
            particles[i].vy = particles[i].vy * k + particles[i].gravity * dt
            particles[i].x += particles[i].vx * dt
            particles[i].y += particles[i].vy * dt
            particles[i].spin += dt * 6
            i += 1
        }
    }

    // MARK: - Watching

    /// Compares `things` with last frame: health that dropped flashes, and
    /// anything that's gone bursts into a puff. `namespace` keeps different
    /// kinds of things (enemies, pickups) apart when their ids overlap.
    func track(_ namespace: Int, _ things: [Tracked],
               onHit: ((Tracked) -> Void)? = nil, onGone: ((Tracked) -> Void)? = nil,
               onNew: ((Tracked) -> Void)? = nil) {
        let base = namespace << 32
        var now: Set<Int> = []
        for t in things {
            let key = base | (t.id & 0xFFFF_FFFF)
            now.insert(key)
            if let before = seen[key] {
                if t.hp < before.hp - 0.001 {
                    if time - (flashedAt[key] ?? -1) > Self.flashTime * 2.2 {
                        flashes[key] = Self.flashTime
                        flashedAt[key] = time
                    }
                    if let onHit { onHit(t) } else { hitChips(t) }
                }
                let dx = t.x - before.x, dy = t.y - before.y
                if abs(dx) > 0.0001 || abs(dy) > 0.0001 {
                    let m = moved[key] ?? (0, 0)
                    moved[key] = (m.dx * 0.8 + dx * 0.2, m.dy * 0.8 + dy * 0.2)
                } else if let m = moved[key] {
                    moved[key] = (m.dx * 0.8, m.dy * 0.8)
                }
            } else {
                onNew?(t)
            }
            seen[key] = t
        }
        for (key, t) in seen where key >> 32 == namespace && !now.contains(key) {
            seen[key] = nil
            moved[key] = nil
            flashes[key] = nil
            flashedAt[key] = nil
            if let onGone { onGone(t) } else { puff(t) }
        }
    }

    /// How bright `id`'s hit flash is right now, 0...1.
    func flash(_ namespace: Int, _ id: Int) -> Double {
        (flashes[(namespace << 32) | (id & 0xFFFF_FFFF)] ?? 0) / Self.flashTime
    }

    /// Recent motion of `id`, smoothed, in units per frame.
    func motion(_ namespace: Int, _ id: Int) -> (dx: Double, dy: Double) {
        moved[(namespace << 32) | (id & 0xFFFF_FFFF)] ?? (0, 0)
    }

    // MARK: - Making effects

    /// Reduce Motion: no shaking, and only a few particles.
    private static var isCalm: Bool {
        #if canImport(UIKit)
        UIAccessibility.isReduceMotionEnabled
        #else
        false
        #endif
    }

    func shake(_ power: Double, for seconds: Double = 0.25) {
        guard !Self.isCalm else { return }
        if shakeLeft <= 0 || power >= shakePower { shakePower = power }
        shakeLeft = max(shakeLeft, seconds)
    }

    /// How far to nudge the whole picture this frame, in points.
    var shakeOffset: CGSize {
        guard shakeLeft > 0 else { return .zero }
        let p = shakePower * min(1, shakeLeft / 0.25)
        return CGSize(width: sin(time * 91) * p, height: cos(time * 73) * p)
    }

    func emit(_ p: Particle) {
        if particles.count >= Self.maxParticles { particles.removeFirst(particles.count - Self.maxParticles + 1) }
        particles.append(p)
    }

    func random(_ r: ClosedRange<Double>) -> Double { Double.random(in: r, using: &rng) }

    /// A spray of `count` particles flying out from a point.
    func burst(_ x: Double, _ y: Double, color: Color, count: Int, speed: ClosedRange<Double>,
               size: ClosedRange<Double>, life: ClosedRange<Double>, look: Particle.Look = .dot,
               gravity: Double = 0, drag: Double = 3, upward: Double = 0) {
        for _ in 0..<(Self.isCalm ? min(count, 3) : count) {
            let a = random(0...(2 * .pi)), v = random(speed)
            emit(Particle(look: look, x: x, y: y, vx: cos(a) * v, vy: sin(a) * v - upward,
                          gravity: gravity, drag: drag, life: random(life), size: random(size),
                          color: color, spin: random(0...6)))
        }
    }

    /// A ring that widens and fades.
    func ring(_ x: Double, _ y: Double, radius: Double, color: Color, life: Double = 0.4) {
        emit(Particle(look: .ring, x: x, y: y, vx: 0, vy: 0, gravity: 0, drag: 0, life: life, size: radius, color: color))
    }

    /// The default death: a ring, a cloud of smoke and chunks of body color.
    func puff(_ t: Tracked) {
        let s = t.size
        ring(t.x, t.y, radius: s * 2.2, color: .white.opacity(0.8), life: 0.35)
        burst(t.x, t.y, color: Color(white: 0.92), count: 7, speed: s * 1.5...s * 4, size: s * 0.45...s * 0.8,
              life: 0.45...0.75, look: .smoke, drag: 4, upward: s * 1.5)
        burst(t.x, t.y, color: t.color, count: 8, speed: s * 4...s * 9, size: s * 0.18...s * 0.32,
              life: 0.35...0.6, look: .chunk, gravity: s * 14, drag: 2, upward: s * 4)
        burst(t.x, t.y, color: .yellow, count: 4, speed: s * 6...s * 10, size: s * 0.12...s * 0.2,
              life: 0.15...0.3, look: .spark, drag: 5)
    }

    /// The default hit: a few chips and a spark.
    func hitChips(_ t: Tracked) {
        let s = t.size
        burst(t.x, t.y, color: .white, count: 3, speed: s * 4...s * 7, size: s * 0.1...s * 0.18,
              life: 0.12...0.22, look: .spark, drag: 6)
    }

    // MARK: - Drawing

    /// Draws every particle. `map` turns units into points and `unit` is
    /// points per unit.
    func draw(in ctx: GraphicsContext, unit: CGFloat, map: (Double, Double) -> CGPoint) {
        for p in particles {
            let t = p.age / p.life
            let c = map(p.x, p.y)
            let r = CGFloat(p.size) * unit
            switch p.look {
            case .dot:
                let rr = r * (1 - 0.5 * t)
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)),
                         with: .color(p.color.opacity(1 - t)))
            case .spark:
                let len = max(r * 2, hypot(p.vx, p.vy) * Double(unit) * 0.03)
                let a = atan2(p.vy, p.vx)
                var line = Path()
                line.move(to: CGPoint(x: c.x - cos(a) * len, y: c.y - sin(a) * len))
                line.addLine(to: c)
                ctx.stroke(line, with: .color(p.color.opacity(1 - t)), style: StrokeStyle(lineWidth: max(1, r), lineCap: .round))
            case .smoke:
                let rr = r * (0.6 + 0.8 * t)
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)),
                         with: .color(p.color.opacity(0.55 * (1 - t))))
            case .ring:
                let rr = r * (0.3 + 0.7 * sqrt(t))
                ctx.stroke(Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)),
                           with: .color(p.color.opacity(1 - t)), lineWidth: max(1, unit * 0.5 * (1 - t) + 1))
            case .chunk:
                var g = ctx
                g.translateBy(x: c.x, y: c.y)
                g.rotate(by: .radians(p.spin))
                let rect = CGRect(x: -r, y: -r * 0.7, width: r * 2, height: r * 1.4)
                g.fill(Path(roundedRect: rect, cornerRadius: r * 0.3), with: .color(p.color.opacity(min(1, 2 * (1 - t)))))
            }
        }
    }
}

// MARK: - Drawing helpers

extension Color {
    func lighter(_ by: Double = 0.3) -> Color { mix(with: .white, by: by) }
    func darker(_ by: Double = 0.3) -> Color { mix(with: .black, by: by) }
}

extension GraphicsContext {
    /// A soft oval shadow on the ground.
    func groundShadow(_ rect: CGRect, opacity: Double = 0.25) {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        var g = self
        g.translateBy(x: c.x, y: c.y)
        g.scaleBy(x: 1, y: rect.height / max(1, rect.width))
        let r = rect.width / 2
        g.fill(Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2)),
               with: .radialGradient(Gradient(colors: [.black.opacity(opacity), .black.opacity(opacity * 0.6), .clear]),
                                     center: .zero, startRadius: 0, endRadius: r))
    }

    /// A ball lit from the top left: `color` in the middle, lighter on top
    /// and darker at the edge.
    func shaded(_ path: Path, in rect: CGRect, _ color: Color, outline: Color? = nil, lineWidth: CGFloat = 1) {
        let light = CGPoint(x: rect.minX + rect.width * 0.35, y: rect.minY + rect.height * 0.3)
        fill(path, with: .radialGradient(Gradient(colors: [color.lighter(0.35), color, color.darker(0.3)]),
                                         center: light, startRadius: 0, endRadius: max(rect.width, rect.height) * 0.85))
        if let outline { stroke(path, with: .color(outline), lineWidth: lineWidth) }
    }

    /// A vertical sheen: lighter at the top, darker at the bottom.
    func sheen(_ path: Path, in rect: CGRect, _ color: Color, outline: Color? = nil, lineWidth: CGFloat = 1) {
        fill(path, with: .linearGradient(Gradient(colors: [color.lighter(0.25), color, color.darker(0.25)]),
                                         startPoint: CGPoint(x: rect.midX, y: rect.minY),
                                         endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
        if let outline { stroke(path, with: .color(outline), lineWidth: lineWidth) }
    }

    /// A rounded health bar with an outline.
    func healthBar(_ rect: CGRect, _ fraction: Double, _ color: Color) {
        let r = rect.height / 2
        fill(Path(roundedRect: rect.insetBy(dx: -1, dy: -1), cornerRadius: r + 1), with: .color(.black.opacity(0.55)))
        var front = rect
        front.size.width *= CGFloat(max(0, min(1, fraction)))
        let c = fraction < 0.3 ? Color.red : color
        fill(Path(roundedRect: front, cornerRadius: r),
             with: .linearGradient(Gradient(colors: [c.lighter(0.35), c, c.darker(0.15)]),
                                   startPoint: CGPoint(x: rect.midX, y: rect.minY), endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
    }
}

/// A point on a regular star or blob, for jagged shapes like pine tops.
func starPath(center c: CGPoint, outer: CGFloat, inner: CGFloat, points n: Int, rotation: Double = -.pi / 2) -> Path {
    var p = Path()
    for k in 0..<(n * 2) {
        let a = rotation + Double(k) * .pi / Double(n)
        let r = k.isMultiple(of: 2) ? outer : inner
        let pt = CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)
        if k == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
    }
    p.closeSubpath()
    return p
}
