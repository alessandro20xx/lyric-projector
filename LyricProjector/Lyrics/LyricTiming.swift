import Foundation

enum LyricTiming {
    static let maskRevealMs = 400.0
    static let glowBoost = 3.4
    static let floatLeadMs = 400.0
    static let floatStretch = 1.4

    struct Emphasis {
        let amount: Double
        let blur: Double
        let du: Double
    }

    struct GlowFrame {
        let scale: Double
        let offsetX: Double
        let offsetY: Double
        let glowLevel: Double
        let glowRadius: Double
    }

    static func shouldEmphasize(_ text: String, durationMs: Double) -> Bool {
        let count = text.trimmingCharacters(in: .whitespaces).count
        return durationMs >= 1000 && count > 1 && count <= 7
    }

    static func wipeProgress(_ t: Double, start: Double, end: Double) -> Double {
        let maskDur = min(max(1, end - start), maskRevealMs)
        return clamp01((t - start) / maskDur)
    }

    static func wordLift(_ t: Double, start: Double, end: Double, multiplier: Double) -> Double {
        let liftDur = max(1000, max(1, end - start))
        let progress = clamp01((t - start) / liftDur)
        let eased = 1 - pow(1 - progress, 3)
        return -eased * 0.05 * multiplier
    }

    static func emphasis(durationMs: Double, isLastOfLine: Bool, glow: Double, lift: Double) -> Emphasis {
        var amount = durationMs / 2000
        amount = amount > 1 ? amount.squareRoot() : pow(amount, 3)
        var blur = durationMs / 3000
        blur = blur > 1 ? blur.squareRoot() : pow(blur, 3)
        amount *= 0.6
        blur *= 0.5
        var du = max(1000, durationMs)
        if isLastOfLine {
            amount *= 1.6
            blur *= 1.5
            du *= 1.2
        }
        return Emphasis(amount: min(1.2, amount) * lift, blur: min(0.8, blur) * glow, du: du)
    }

    static func glowFrame(_ emphasis: Emphasis, x: Double, charIndex: Int, charCount: Int) -> GlowFrame {
        let eased = emphasisEasing(x)
        return GlowFrame(
            scale: 1 + eased * 0.1 * emphasis.amount,
            offsetX: -eased * 0.03 * emphasis.amount * (Double(charCount) / 2 - Double(charIndex)),
            offsetY: -eased * 0.025 * emphasis.amount,
            glowLevel: min(1, eased * emphasis.blur * glowBoost),
            glowRadius: min(0.55, emphasis.blur * 0.65)
        )
    }

    static func charDelay(wordStart: Double, du: Double, charIndex: Int, charCount: Int) -> Double {
        max(0, wordStart) + (du / 2.5 / Double(charCount)) * Double(charIndex)
    }

    static func charFloat(_ t: Double, delay: Double, du: Double) -> Double {
        let x = clamp01((t - max(0, delay - floatLeadMs)) / (du * floatStretch))
        return -sin(x * .pi) * 0.05
    }

    static func clamp01(_ x: Double) -> Double {
        min(1, max(0, x))
    }

    private static let bezierIn = CubicBezier(x1: 0.2, y1: 0.4, x2: 0.58, y2: 1.0)
    private static let bezierOut = CubicBezier(x1: 0.3, y1: 0.0, x2: 0.58, y2: 1.0)

    private static func emphasisEasing(_ x: Double) -> Double {
        let mid = 0.5
        if x < mid {
            return bezierIn.solve(clamp01(x / mid))
        }
        return 1 - bezierOut.solve(clamp01((x - mid) / (1 - mid)))
    }
}

struct CubicBezier {
    let x1: Double
    let y1: Double
    let x2: Double
    let y2: Double

    func solve(_ x: Double) -> Double {
        if x <= 0 { return 0 }
        if x >= 1 { return 1 }
        var lo = 0.0
        var hi = 1.0
        var t = x
        for _ in 0..<20 {
            let cx = Self.curve(t, x1, x2) - x
            if abs(cx) < 1e-6 { break }
            if cx > 0 { hi = t } else { lo = t }
            t = (lo + hi) / 2
        }
        return Self.curve(t, y1, y2)
    }

    private static func curve(_ t: Double, _ a: Double, _ b: Double) -> Double {
        ((1 - 3 * b + 3 * a) * t + (3 * b - 6 * a)) * t * t + 3 * a * t
    }
}
