import Foundation

nonisolated struct GarmentColors: Sendable {
    let main: String
    let accent: String?
    let coverage: Double
}

// Keep the boundaries in sync with Android GarmentColors. OKLab scaled to L = 0...100.
nonisolated struct GarmentHistogram {
    private enum Shade: String, CaseIterable {
        case black, white, gray, navy, blue, brown, beige, red, pink, green, yellow, purple, orange

        var isNeutral: Bool { self == .black || self == .white || self == .gray }

        static func classify(_ light: Double, _ a: Double, _ b: Double) -> Self {
            let chroma = hypot(a, b)
            // Ignore slight color casts in neutrals and sensor noise near black.
            if light < 16 || chroma < (light >= 83 ? 3.3 : 2.6) {
                return light < 37 ? .black : light >= 83 ? .white : .gray
            }
            let angle = atan2(b, a) * 180 / Double.pi
            let hue = angle < 0 ? angle + 360 : angle
            if hue >= 335 || hue < 35 {
                if (light >= 68 && chroma < 19) || (hue >= 335 && light >= 53)
                    || (light >= 60 && hue < 18 && chroma < 14) { return .pink }
                if hue >= 24 && hue < 35 && chroma < 10 { return .brown }
                return .red
            }
            if hue < 108 {
                if light >= 65 && chroma < 10 { return .beige }
                if light < 56 || chroma < 9 { return .brown }
                return hue < 78 ? .orange : .yellow
            }
            if hue < 190 { return .green }
            if hue < 285 { return light < 43 && chroma < 17 ? .navy : .blue }
            return .purple
        }
    }

    // Inverse sRGB transfer function, computed once for each possible byte.
    private static let linear = (0...255).map { byte in
        let x = Double(byte) / 255
        return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
    }

    private struct Bin {
        var count = 0
        var hasPatch = false
        var sum = SIMD3<Double>.zero
        var mean: SIMD3<Double> { sum / Double(count) }
    }

    private var bins: [Shade: Bin] = [:]

    // Track 2x2 patches in scan order. A small flower can be below 2% of the
    // garment, but isolated colored pixels on the mask edge should not qualify.
    static let sampleSize = 128
    private var previousRow = Array<Shade?>(repeating: nil, count: sampleSize)
    private var upperLeft: Shade?

    mutating func add(_ red: Int, _ green: Int, _ blue: Int, column: Int? = nil) {
        let r = Self.linear[red], g = Self.linear[green], b = Self.linear[blue]
        let l = cbrt(0.41222147*r + 0.53633254*g + 0.05144599*b)
        let m = cbrt(0.21190350*r + 0.68069955*g + 0.10739696*b)
        let s = cbrt(0.08830246*r + 0.28171884*g + 0.62997870*b)
        let light = 100 * (0.21045426*l + 0.79361779*m - 0.00407205*s)
        let axisA = 100 * (1.97799850*l - 2.42859220*m + 0.45059371*s)
        let axisB = 100 * (0.02590404*l + 0.78277177*m - 0.80867577*s)
        let shade = Shade.classify(light, axisA, axisB)
        if let column { record(shade, at: column) }
        bins[shade, default: Bin()].count += 1
        bins[shade, default: Bin()].sum += SIMD3(light, axisA, axisB)
    }

    mutating func skip(column: Int) { record(nil, at: column) }

    private mutating func record(_ shade: Shade?, at x: Int) {
        if let shade, x > 0, upperLeft == shade, previousRow[x] == shade, previousRow[x - 1] == shade {
            bins[shade, default: Bin()].hasPatch = true
        }
        upperLeft = previousRow[x]
        previousRow[x] = shade
    }

    func result(area: Int, allowAccent: Bool) -> GarmentColors? {
        let total = bins.values.reduce(0) { $0 + $1.count }
        guard total > 0, total * 1000 >= area * 15 else { return nil }
        var main = Shade.black
        for shade in Shade.allCases where (bins[shade]?.count ?? 0) > (bins[main]?.count ?? 0) {
            main = shade
        }
        // A large shaded region can outvote the lit part of the same white fabric.
        if main == .gray, let gray = bins[.gray], gray.mean.x >= 65,
           let white = bins[.white], white.count * 4 >= total, white.mean.x - gray.mean.x < 24 {
            main = .white
        }
        guard let base = bins[main]?.mean else { return nil }
        var accent: Shade?
        var bestScore = 0.0
        var hasColor = false
        for shade in Shade.allCases where allowAccent && shade != main {
            guard let bin = bins[shade] else { continue }
            let mean = bin.mean
            let delta = mean - base
            let chromaDelta = hypot(delta.y, delta.z)
            let chroma = hypot(mean.y, mean.z)
            // Reject neighboring hues (within ~32 degrees) on chromatic fabric.
            let similarHue = mean.y * base.y + mean.z * base.z > 0.85 * chroma * hypot(base.y, base.z)
            let colorful = !shade.isNeutral && chroma >= 4 &&
                (main.isNeutral ? chromaDelta >= 4 : !similarHue && chromaDelta >= 8)
            let smallPatch = colorful && bin.hasPatch && bin.count * 200 >= total
            guard bin.count * 50 >= total || smallPatch else { continue }
            // Prefer a chromatic motif over black outlines. Keep monochrome prints
            // when no qualifying chromatic accent is present.
            guard colorful || (shade.isNeutral && abs(delta.x) >= 48) else { continue }
            if hasColor && !colorful { continue }
            let score = (chromaDelta + abs(delta.x) * 0.2) * sqrt(Double(bin.count))
            if (colorful && !hasColor) || score > bestScore {
                hasColor = colorful
                accent = shade
                bestScore = score
            }
        }
        return GarmentColors(main: main.rawValue, accent: accent?.rawValue, coverage: Double(total) / Double(area))
    }
}
