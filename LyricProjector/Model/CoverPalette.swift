import CoreGraphics
import Foundation
import ImageIO

enum CoverPalette {
    private struct Cluster {
        var color: SIMD3<Double>
        var count: Int
    }

    static func theme(from url: URL) -> Theme? {
        guard let pixels = samples(from: url, side: 64), !pixels.isEmpty else { return nil }
        let clusters = kMeans(pixels, k: 16).filter { $0.count > 0 }.sorted { $0.count > $1.count }
        guard !clusters.isEmpty else { return nil }

        let darkest = clusters.min { luma($0.color) < luma($1.color) }!
        let brightest = clusters.max { luma($0.color) < luma($1.color) }!
        let lit = clusters.filter { luma($0.color) > 0.12 }
        let colorful = clusters.max { saturation($0.color) * Double($0.count).squareRoot() < saturation($1.color) * Double($1.count).squareRoot() }!

        var paint = pickDistinct(lit.isEmpty ? clusters : lit, count: 4)
        while paint.count < 4 { paint.append(paint[paint.count % max(1, paint.count)]) }

        let flareTint = relight(brightest.color, brightness: 1...1, saturation: 0...0.5, boost: 1.1)
        let flare = mix(flareTint, SIMD3(1, 1, 1), 0.6)

        return Theme(
            flare: rgb(flare),
            tail: rgb(relight(colorful.color, brightness: 0.5...0.58, saturation: 0.3...0.75, boost: 1.2)),
            base: rgb(relight(darkest.color, brightness: 0.07...0.1, saturation: 0...0.6, boost: 1)),
            paint: paint.map(rgb),
            ink: rgb(mix(flare, SIMD3(1, 1, 1), 0.7)),
            glow: rgb(relight(paint[0], brightness: 1...1, saturation: 0.25...0.55, boost: 1))
        )
    }

    private static func samples(from url: URL, side: Int) -> [SIMD3<Double>]? {
        guard
            let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
            let context = CGContext(
                data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = context.data else { return nil }
        let bytes = data.bindMemory(to: UInt8.self, capacity: side * side * 4)
        return (0..<(side * side)).map { i in
            SIMD3(Double(bytes[i * 4]), Double(bytes[i * 4 + 1]), Double(bytes[i * 4 + 2])) / 255
        }
    }

    private static func kMeans(_ pixels: [SIMD3<Double>], k: Int) -> [Cluster] {
        let ordered = pixels.sorted { luma($0) < luma($1) }
        var centers = (0..<k).map { ordered[min(ordered.count - 1, (2 * $0 + 1) * ordered.count / (2 * k))] }
        var counts = [Int](repeating: 0, count: k)
        for _ in 0..<12 {
            var sums = [SIMD3<Double>](repeating: .zero, count: k)
            counts = [Int](repeating: 0, count: k)
            for pixel in pixels {
                var best = 0
                var bestDistance = Double.infinity
                for (index, center) in centers.enumerated() {
                    let d = pixel - center
                    let distance = (d * d).sum()
                    if distance < bestDistance {
                        bestDistance = distance
                        best = index
                    }
                }
                sums[best] += pixel
                counts[best] += 1
            }
            for index in 0..<k where counts[index] > 0 {
                centers[index] = sums[index] / Double(counts[index])
            }
        }
        return zip(centers, counts).map { Cluster(color: $0, count: $1) }
    }

    private static func weight(_ cluster: Cluster) -> Double {
        Double(cluster.count).squareRoot() * (0.25 + 2 * saturation(cluster.color)) * (0.3 + luma(cluster.color))
    }

    private static func pickDistinct(_ clusters: [Cluster], count: Int) -> [SIMD3<Double>] {
        let candidates = clusters.map { (light: relight($0.color, brightness: 0.72...0.96, saturation: 0.0...0.82, boost: 1.25), weight: weight($0)) }
        var chosen: [SIMD3<Double>] = []
        var remaining = candidates
        while chosen.count < count, !remaining.isEmpty {
            let scored = remaining.enumerated().map { index, candidate -> (Int, Double) in
                let spread = chosen.map { a -> Double in
                    let d = a - candidate.light
                    return (d * d).sum().squareRoot()
                }.min() ?? 1
                return (index, candidate.weight * max(0.04, spread))
            }
            let best = scored.max { $0.1 < $1.1 }!.0
            chosen.append(remaining.remove(at: best).light)
        }
        return chosen
    }

    private static func luma(_ c: SIMD3<Double>) -> Double {
        0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z
    }

    private static func saturation(_ c: SIMD3<Double>) -> Double {
        let high = c.max()
        return high > 0 ? (high - c.min()) / high : 0
    }

    private static func relight(_ c: SIMD3<Double>, brightness: ClosedRange<Double>, saturation range: ClosedRange<Double>, boost: Double) -> SIMD3<Double> {
        let high = c.max()
        guard high > 0.0001 else {
            let v = brightness.lowerBound
            return SIMD3(v, v, v)
        }
        let s = min(range.upperBound, max(range.lowerBound, saturation(c) * boost))
        let v = min(brightness.upperBound, max(brightness.lowerBound, high))
        let hue = c / high
        let grey = SIMD3<Double>(1, 1, 1)
        let current = saturation(c)
        let tint = current > 0.0001 ? grey + (hue - grey) * (s / current) : grey
        return tint * v
    }

    private static func mix(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ t: Double) -> SIMD3<Double> {
        a + (b - a) * t
    }

    private static func rgb(_ c: SIMD3<Double>) -> [Double] {
        [c.x, c.y, c.z].map { (min(1, max(0, $0)) * 255).rounded() }
    }
}
