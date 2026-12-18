import Foundation
import simd

struct Pose {
    var rotateX: Double
    var rotateY: Double
    var translate: SIMD3<Double>
    var perspective: Double
}

struct Mat4 {
    var m: [Double]

    static let identity = Mat4(m: [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1])

    static func * (a: Mat4, b: Mat4) -> Mat4 {
        var out = [Double](repeating: 0, count: 16)
        for row in 0..<4 {
            for col in 0..<4 {
                var sum = 0.0
                for k in 0..<4 { sum += a.m[row * 4 + k] * b.m[k * 4 + col] }
                out[row * 4 + col] = sum
            }
        }
        return Mat4(m: out)
    }

    static func translate(_ x: Double, _ y: Double, _ z: Double) -> Mat4 {
        Mat4(m: [1, 0, 0, x, 0, 1, 0, y, 0, 0, 1, z, 0, 0, 0, 1])
    }

    static func perspective(_ distance: Double) -> Mat4 {
        Mat4(m: [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, -1 / distance, 1])
    }

    static func rotateY(_ degrees: Double) -> Mat4 {
        let c = cos(degrees * .pi / 180)
        let s = sin(degrees * .pi / 180)
        return Mat4(m: [c, 0, s, 0, 0, 1, 0, 0, -s, 0, c, 0, 0, 0, 0, 1])
    }

    static func rotateX(_ degrees: Double) -> Mat4 {
        let c = cos(degrees * .pi / 180)
        let s = sin(degrees * .pi / 180)
        return Mat4(m: [1, 0, 0, 0, 0, c, -s, 0, 0, s, c, 0, 0, 0, 0, 1])
    }

    func apply(_ x: Double, _ y: Double) -> SIMD4<Double> {
        SIMD4(
            m[0] * x + m[1] * y + m[3],
            m[4] * x + m[5] * y + m[7],
            m[8] * x + m[9] * y + m[11],
            m[12] * x + m[13] * y + m[15]
        )
    }
}

enum Projection {
    static func poseMatrix(_ pose: Pose, width: Double, height: Double) -> Mat4 {
        let cx = width / 2
        let cy = height / 2
        return Mat4.translate(cx, cy, 0)
            * Mat4.perspective(pose.perspective)
            * Mat4.translate(pose.translate.x, pose.translate.y, pose.translate.z)
            * Mat4.rotateY(pose.rotateY)
            * Mat4.rotateX(pose.rotateX)
            * Mat4.translate(-cx, -cy, 0)
    }

    static func uvRows(_ matrix: Mat4, width: Double, height: Double) -> (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>) {
        let m = matrix.m
        let h = invert3([m[0], m[1], m[3], m[4], m[5], m[7], m[12], m[13], m[15]])
        let row0 = SIMD4<Float>(Float(h[0]), Float(h[1] * height / width), Float(h[2] / width), 0)
        let row1 = SIMD4<Float>(Float(h[3] * width / height), Float(h[4]), Float(h[5] / height), 0)
        let row2 = SIMD4<Float>(Float(h[6] * width), Float(h[7] * height), Float(h[8]), 0)
        return (row0, row1, row2)
    }

    static func quad(_ matrix: Mat4, width: Double, height: Double) -> [QuadVertex] {
        let corners: [(Double, Double, SIMD2<Float>)] = [
            (0, 0, SIMD2(0, 0)),
            (width, 0, SIMD2(1, 0)),
            (0, height, SIMD2(0, 1)),
            (width, height, SIMD2(1, 1)),
        ]
        return corners.map { x, y, uv in
            let p = matrix.apply(x, y)
            let w = max(p.w, 0.0001)
            let ndcX = 2 * (p.x / w) / width - 1
            let ndcY = 1 - 2 * (p.y / w) / height
            return QuadVertex(position: SIMD4(Float(ndcX * w), Float(ndcY * w), 0, Float(w)), uv: uv)
        }
    }

    private static func invert3(_ m: [Double]) -> [Double] {
        let (a, b, c, d, e, f, g, h, i) = (m[0], m[1], m[2], m[3], m[4], m[5], m[6], m[7], m[8])
        let A = e * i - f * h
        let B = -(d * i - f * g)
        let C = d * h - e * g
        let det = a * A + b * B + c * C
        let inv = 1 / (abs(det) < 1e-12 ? 1e-12 : det)
        return [
            A * inv, -(b * i - c * h) * inv, (b * f - c * e) * inv,
            B * inv, (a * i - c * g) * inv, -(a * f - c * d) * inv,
            C * inv, -(a * h - b * g) * inv, (a * e - b * d) * inv,
        ]
    }
}

struct QuadVertex {
    var position: SIMD4<Float>
    var uv: SIMD2<Float>
}
