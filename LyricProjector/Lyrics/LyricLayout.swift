import CoreGraphics
import CoreText
import Foundation

struct LaidOutGlyphs {
    let text: String
    let path: CGPath
    let width: CGFloat
    let box: CGRect
}

struct LaidOutWord {
    let text: String
    let start: Double
    let end: Double
    let box: CGRect
    let path: CGPath
    let chars: [LaidOutGlyphs]?
    let isLastOfLine: Bool
    let line: Int
}

struct LaidOutLine {
    let top: CGFloat
    let start: Double
}

struct LyricLayout {
    let fontSize: CGFloat
    let ascent: CGFloat
    let descent: CGFloat
    let words: [LaidOutWord]
    let lines: [LaidOutLine]
    let size: CGSize

    static func make(song: Song, size: CGSize) -> LyricLayout {
        let fontSize = max(22, min(size.height * 0.105, size.width * 0.065))
        let side = min(size.height * 0.09, size.width * 0.06)
        let font = LyricFont.make(size: fontSize)
        let kern = -0.01 * fontSize
        let lineHeight = fontSize * 1.25
        let rowGap = 4 * fontSize / 46
        let wordGap = 0.32 * fontSize
        let lineGap = 0.42 * fontSize
        let available = max(fontSize, size.width - side * 2)

        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTKernAttributeName as String): kern,
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
        ]
        let baseline = (CTFontGetAscent(font) - CTFontGetDescent(font)) / 2
        func typeset(_ text: String) -> (CGPath, CGFloat) {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
            let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
            return (GlyphPath.make(line: line, origin: CGPoint(x: -width / 2, y: baseline)), width)
        }

        var words: [LaidOutWord] = []
        var lines: [LaidOutLine] = []
        var y: CGFloat = 0

        for (lineIndex, line) in song.lines.enumerated() {
            var x: CGFloat = 0
            var rowTop = y
            for (wordIndex, word) in line.enumerated() {
                let (glyphs, width) = typeset(word.text)
                if x > 0, x + width > available {
                    x = 0
                    rowTop += lineHeight + rowGap
                }
                let box = CGRect(x: side + x, y: rowTop, width: width, height: lineHeight)
                var chars: [LaidOutGlyphs]?
                if LyricTiming.shouldEmphasize(word.text, durationMs: word.duration) {
                    var charX = box.minX
                    chars = word.text.map { character in
                        let (charPath, charWidth) = typeset(String(character))
                        defer { charX += charWidth }
                        return LaidOutGlyphs(text: String(character), path: charPath, width: charWidth, box: CGRect(x: charX, y: rowTop, width: charWidth, height: lineHeight))
                    }
                }
                words.append(LaidOutWord(
                    text: word.text,
                    start: word.start,
                    end: word.end,
                    box: box,
                    path: glyphs,
                    chars: chars,
                    isLastOfLine: wordIndex == line.count - 1,
                    line: lineIndex
                ))
                x += width + wordGap
            }
            lines.append(LaidOutLine(top: y, start: line.first?.start ?? 0))
            y = rowTop + lineHeight + lineGap
        }

        return LyricLayout(fontSize: fontSize, ascent: CTFontGetAscent(font), descent: CTFontGetDescent(font), words: words, lines: lines, size: size)
    }
}

enum GlyphPath {
    static func make(line: CTLine, origin: CGPoint) -> CGPath {
        let path = CGMutablePath()
        guard let runs = CTLineGetGlyphRuns(line) as? [CTRun] else { return path }
        for run in runs {
            let attributes = CTRunGetAttributes(run) as NSDictionary
            guard let fontValue = attributes[kCTFontAttributeName as String] else { continue }
            let font = fontValue as! CTFont
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
            for index in 0..<count {
                var transform = CGAffineTransform(translationX: origin.x + positions[index].x, y: origin.y).scaledBy(x: 1, y: -1)
                if let glyph = CTFontCreatePathForGlyph(font, glyphs[index], &transform) {
                    path.addPath(glyph)
                }
            }
        }
        return path
    }
}

enum LyricFont {
    private static let descriptor: CTFontDescriptor? = {
        guard
            let url = Bundle.main.resourceURL?.appendingPathComponent("Resources/Fonts/InterVariable.woff2"),
            let data = try? Data(contentsOf: url),
            let descriptors = CTFontManagerCreateFontDescriptorsFromData(data as CFData) as? [CTFontDescriptor]
        else {
            return nil
        }
        return descriptors.first
    }()

    static func make(size: CGFloat) -> CTFont {
        let weight = [NSNumber(value: 0x7767_6874): NSNumber(value: 650)] as CFDictionary
        let variation = CTFontDescriptorCreateWithAttributes([kCTFontVariationAttribute: weight] as CFDictionary)
        if let descriptor {
            let base = CTFontCreateWithFontDescriptor(descriptor, size, nil)
            return CTFontCreateCopyWithAttributes(base, size, nil, variation)
        }
        return CTFontCreateUIFontForLanguage(.system, size, nil) ?? CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil)
    }
}
