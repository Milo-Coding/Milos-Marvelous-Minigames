// Makes the sound effects for both apps from scratch, as small mono WAV files.
// Usage, from the repo root: swift tools/make_sounds.swift
import Foundation

let rate = 22050.0
let folders = ["MiloMinigames/Sounds", "web/sounds"]

typealias Wave = [Double]

func seconds(_ s: Double) -> Int { Int(s * rate) }

/// A tone that slides from `f0` to `f1` and dies away. `bright` adds overtones.
func tone(_ f0: Double, to f1: Double? = nil, _ length: Double, bright: Double = 0.2, decay: Double = 5, attack: Double = 0.004) -> Wave {
    var phase = 0.0
    return (0..<seconds(length)).map { i in
        let t = Double(i) / rate, u = t / length
        phase += 2 * .pi * (f0 * pow((f1 ?? f0) / f0, u)) / rate
        let body = sin(phase) + bright * sin(2 * phase) + bright * 0.4 * sin(3 * phase)
        return body * min(1, t / attack) * exp(-decay * u) * min(1, (1 - u) * 20)
    }
}

/// Noise through a low-pass filter whose cutoff slides from `c0` to `c1` Hz.
func noise(_ c0: Double, to c1: Double, _ length: Double, decay: Double = 4, attack: Double = 0.004, seed: UInt64 = 7) -> Wave {
    var s = seed, low = 0.0, low2 = 0.0
    return (0..<seconds(length)).map { i in
        s = s &* 6364136223846793005 &+ 1442695040888963407
        let white = Double(s >> 33) / Double(1 << 30) - 1
        let t = Double(i) / rate, u = t / length
        let k = 1 - exp(-2 * .pi * c0 * pow(c1 / c0, u) / rate)
        low += k * (white - low)
        low2 += k * (low - low2)
        return low2 * min(1, t / attack) * exp(-decay * u) * min(1, (1 - u) * 20)
    }
}

/// Adds waves together, each starting at its own time and volume.
func mix(_ parts: [(at: Double, volume: Double, wave: Wave)]) -> Wave {
    var out = Wave(repeating: 0, count: parts.map { seconds($0.at) + $0.wave.count }.max()!)
    for p in parts { for (i, v) in p.wave.enumerated() { out[seconds(p.at) + i] += v * p.volume } }
    return out
}

func note(_ semitonesAboveC5: Int) -> Double { 523.25 * pow(2, Double(semitonesAboveC5) / 12) }

/// Scales to a peak of `level` (0...1), and writes 16-bit PCM.
func write(_ name: String, level: Double, _ wave: Wave) throws {
    let peak = wave.map(abs).max()!
    var data = Data()
    func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
    let bytes = UInt32(wave.count * 2)
    data.append(contentsOf: Array("RIFF".utf8)); put(36 + bytes)
    data.append(contentsOf: Array("WAVEfmt ".utf8)); put(UInt32(16)); put(UInt16(1)); put(UInt16(1))
    put(UInt32(rate)); put(UInt32(rate) * 2); put(UInt16(2)); put(UInt16(16))
    data.append(contentsOf: Array("data".utf8)); put(bytes)
    for v in wave { put(Int16(v / peak * level * 32767)) }
    for folder in folders {
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try data.write(to: URL(filePath: "\(folder)/\(name).wav"))
    }
}

try write("tap", level: 0.35, mix([(0, 1, tone(880, to: 660, 0.05, decay: 6)), (0, 0.3, noise(4000, to: 1500, 0.02))]))
try write("whoosh", level: 0.4, mix([(0, 1, noise(500, to: 3500, 0.3, decay: 2.5, attack: 0.09)), (0, 0.05, tone(160, to: 320, 0.28, attack: 0.08))]))
try write("bump", level: 0.7, mix([(0, 1, tone(190, to: 70, 0.2, bright: 0.5, decay: 6)), (0, 1.4, noise(2500, to: 300, 0.12, decay: 6))]))
try write("star", level: 0.45, mix([(0, 1, tone(note(12), 0.3)), (0.05, 0.7, tone(note(19), 0.35)), (0.1, 0.4, tone(note(24), 0.4))]))
try write("win", level: 0.55, mix([0, 4, 7, 12].enumerated().map { (Double($0) * 0.1, 1.0, tone(note($1), $0 == 3 ? 0.7 : 0.25, bright: 0.35, decay: 4)) }
    + [(0.3, 0.5, tone(note(4), 0.7)), (0.3, 0.5, tone(note(7), 0.7))]))
try write("lose", level: 0.5, mix([(0, 1, tone(note(-5), 0.25, bright: 0.4)), (0.18, 1, tone(note(-8), 0.25, bright: 0.4)),
                                  (0.36, 1, tone(note(-12), to: note(-14), 0.6, bright: 0.4, decay: 3.5))]))
try write("buy", level: 0.45, mix([(0, 1, tone(note(7), 0.1)), (0.07, 1, tone(note(14), 0.3))]))
// A pour: five glugs, rising as the vial fills.
try write("pour", level: 0.4, mix((0..<5).map { (Double($0) * 0.07, 1.0, tone(260 + 45 * Double($0), to: 420 + 60 * Double($0), 0.09, decay: 4, attack: 0.02)) }
    + [(0, 0.15, noise(900, to: 1800, 0.38, decay: 2, attack: 0.05))]))
for (i, step) in [0, 2, 4, 7, 9, 12].enumerated() {
    try write("pop\(i + 1)", level: 0.45, mix([(0, 1, tone(note(step) * 0.7, to: note(step), 0.14, decay: 4)), (0, 0.25, noise(3000, to: 1200, 0.03))]))
}
