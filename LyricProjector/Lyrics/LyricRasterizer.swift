import CoreGraphics
import CoreText
import Foundation

struct LyricInk {
    let text: (CGFloat, CGFloat, CGFloat)
    let glow: (CGFloat, CGFloat, CGFloat)

    init(theme: Theme) {
        text = (CGFloat(theme.ink[0] / 255), CGFloat(theme.ink[1] / 255), CGFloat(theme.ink[2] / 255))
        glow = (CGFloat(theme.glow[0] / 255), CGFloat(theme.glow[1] / 255), CGFloat(theme.glow[2] / 255))
    }
}

final class LyricRasterizer {
    static let fadeHeightRatio: CGFloat = 0.5
    static let scrollLeadMs = 260.0
    static let scrollMs = 720.0
    static let anchorRatio: CGFloat = 0.3
    static let cullMargin: CGFloat = 120
    static let topFadeRatio: CGFloat = 0.26

    let pixelWidth: Int
    let pixelHeight: Int
    let scale: CGFloat
    let context: CGContext
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private let ink: (CGFloat, CGFloat, CGFloat)
    private var gradient: CGGradient?
    private var gradientUnsung: CGFloat = -1

    init?(size: CGSize, scale: CGFloat, ink: LyricInk) {
        self.scale = scale
        pixelWidth = max(1, Int((size.width * scale).rounded()))
        pixelHeight = max(1, Int((size.height * scale).rounded()))
        guard let context = CGContext(
            data: nil,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: pixelWidth * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else {
            return nil
        }
        self.context = context
        self.ink = ink.text
        context.translateBy(x: 0, y: CGFloat(pixelHeight))
        context.scaleBy(x: scale, y: -scale)
        context.interpolationQuality = .high
    }

    var bytes: UnsafeMutableRawPointer? { context.data }
    var bytesPerRow: Int { context.bytesPerRow }

    private func prepareGradient(unsung: CGFloat) {
        if gradient != nil, gradientUnsung == unsung { return }
        let (r, g, b) = ink
        gradient = CGGradient(
            colorsSpace: colorSpace,
            colors: [CGColor(srgbRed: r, green: g, blue: b, alpha: 1), CGColor(srgbRed: r, green: g, blue: b, alpha: unsung)] as CFArray,
            locations: [0, 1]
        )
        gradientUnsung = unsung
    }

    func draw(_ layout: LyricLayout, t: Double, glow glowAmount: Double, lift liftAmount: Double, inactiveLines: Double, unsungLetters: Double) {
        prepareGradient(unsung: CGFloat(unsungLetters))
        let viewHeight = layout.size.height
        context.saveGState()
        context.setBlendMode(.copy)
        context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0))
        context.fill(CGRect(origin: .zero, size: layout.size))
        context.restoreGState()

        let camera = Camera(layout: layout, t: t, viewHeight: viewHeight, idle: inactiveLines)
        let fontSize = layout.fontSize

        for word in layout.words {
            let top = word.box.minY - camera.scroll
            if top + word.box.height < -Self.cullMargin || top > viewHeight + Self.cullMargin { continue }
            let fade = min(1, max(0, (top + word.box.height / 2) / (viewHeight * Self.topFadeRatio)))
            let alpha = camera.focus(word.line) * Double(fade * fade * (3 - 2 * fade))
            if alpha <= 0.001 { continue }
            let progress = CGFloat(LyricTiming.wipeProgress(t, start: word.start, end: word.end))
            let lift = CGFloat(LyricTiming.wordLift(t, start: word.start, end: word.end, multiplier: liftAmount)) * fontSize - camera.scroll
            let centerY = word.box.midY + lift

            guard let chars = word.chars else {
                context.saveGState()
                context.setAlpha(CGFloat(alpha))
                context.translateBy(x: word.box.midX, y: centerY)
                fill(word.path, box: word.box, progress: progress) { x in x - word.box.midX }
                context.restoreGState()
                continue
            }

            let emphasis = LyricTiming.emphasis(durationMs: word.end - word.start, isLastOfLine: word.isLastOfLine, glow: glowAmount, lift: liftAmount)
            for (index, char) in chars.enumerated() {
                let delay = LyricTiming.charDelay(wordStart: word.start, du: emphasis.du, charIndex: index, charCount: chars.count)
                let frame = LyricTiming.glowFrame(emphasis, x: LyricTiming.clamp01((t - delay) / emphasis.du), charIndex: index, charCount: chars.count)
                let float = LyricTiming.charFloat(t, delay: delay, du: emphasis.du)
                let frameScale = CGFloat(frame.scale)
                let centerX = char.box.midX + CGFloat(frame.offsetX) * fontSize * frameScale
                let charY = char.box.midY + lift + CGFloat(frame.offsetY * frame.scale + float) * fontSize
                context.saveGState()
                context.setAlpha(CGFloat(alpha))
                context.translateBy(x: centerX, y: charY)
                context.scaleBy(x: frameScale, y: frameScale)
                fill(char.path, box: word.box, progress: progress) { x in (x - centerX) / frameScale }
                context.restoreGState()
            }
        }
    }

    private func fill(_ path: CGPath, box: CGRect, progress: CGFloat, toLocal: (CGFloat) -> CGFloat) {
        let fade = box.height * Self.fadeHeightRatio
        let from = box.minX - fade + progress * (box.width + fade)
        guard let gradient else { return }
        context.saveGState()
        context.addPath(path)
        context.clip()
        context.drawLinearGradient(
            gradient,
            start: CGPoint(x: toLocal(from), y: 0),
            end: CGPoint(x: toLocal(from + fade), y: 0),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
        context.restoreGState()
    }
}

struct Camera {
    let scroll: CGFloat
    private let active: Int
    private let progress: Double
    private let idle: Double

    init(layout: LyricLayout, t: Double, viewHeight: CGFloat, idle: Double) {
        self.idle = idle
        let lines = layout.lines
        var active = 0
        for (index, line) in lines.enumerated() where t >= line.start - LyricRasterizer.scrollLeadMs {
            active = index
        }
        guard !lines.isEmpty else {
            scroll = 0
            self.active = 0
            progress = 1
            return
        }
        let current = lines[active]
        let previous = lines[max(0, active - 1)]
        let raw = LyricTiming.clamp01((t - (current.start - LyricRasterizer.scrollLeadMs)) / LyricRasterizer.scrollMs)
        let progress = active == 0 ? 1 : 1 - pow(1 - raw, 4)
        scroll = previous.top + (current.top - previous.top) * CGFloat(progress) - viewHeight * LyricRasterizer.anchorRatio
        self.active = active
        self.progress = progress
    }

    func focus(_ line: Int) -> Double {
        if line == active { return idle + (1 - idle) * progress }
        if line == active - 1 { return 1 - (1 - idle) * progress }
        return idle
    }
}
