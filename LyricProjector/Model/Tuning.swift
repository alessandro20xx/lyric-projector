import Foundation

struct Tuning: Equatable, Codable {
    var projectorX = -0.55
    var projectorY = 1.08
    var projectorSway = 0.04
    var rotateX = 10.0
    var rotateY = 22.0
    var translateX = 30.0
    var translateY = 8.0
    var translateZ = -100.0
    var perspective = 740.0
    var poseSway = 2.5
    var spread = 0.24
    var beamIntensity = 0.54
    var rimIntensity = 0.75
    var maskReach = 2.8
    var flicker = 0.74
    var hoverBrightness = 0.32
    var hoverEase = 0.35
    var halo = 0.16
    var inactiveLines = 0.08
    var unsungLetters = 0.1
    var holdMinMs = 1400.0
    var holdCenterX = 0.36
    var holdCenterY = 0.56
    var holdReachX = 0.24
    var holdReachY = 0.2
    var hdr = 0.0
    var backdrop = 0.2

    static let standard = Tuning()

    static let holdRiseMs = 450.0
    static let holdReleaseMs = 700.0
    static let baseStageHeight = 440.0
}

struct TuningField: Identifiable {
    let keyPath: WritableKeyPath<Tuning, Double>
    let label: String
    let range: ClosedRange<Double>
    let step: Double

    var id: String { label + "\(range)" }

    var decimals: Int {
        step >= 1 ? 0 : String(step).split(separator: ".").last.map(\.count) ?? 0
    }
}

struct TuningSection: Identifiable {
    let title: String
    let fields: [TuningField]

    var id: String { title }

    static let all: [TuningSection] = [
        TuningSection(title: "Projector", fields: [
            TuningField(keyPath: \.projectorX, label: "x", range: -1.5...1.5, step: 0.01),
            TuningField(keyPath: \.projectorY, label: "y", range: -0.5...1.8, step: 0.01),
            TuningField(keyPath: \.projectorSway, label: "sway", range: 0...0.2, step: 0.005),
        ]),
        TuningSection(title: "Plane", fields: [
            TuningField(keyPath: \.rotateX, label: "rotateX", range: -45...45, step: 0.5),
            TuningField(keyPath: \.rotateY, label: "rotateY", range: -60...60, step: 0.5),
            TuningField(keyPath: \.translateX, label: "x", range: -300...300, step: 1),
            TuningField(keyPath: \.translateY, label: "y", range: -200...200, step: 1),
            TuningField(keyPath: \.translateZ, label: "z", range: -600...200, step: 1),
            TuningField(keyPath: \.perspective, label: "perspective", range: 200...2000, step: 10),
            TuningField(keyPath: \.poseSway, label: "sway", range: 0...10, step: 0.1),
        ]),
        TuningSection(title: "Light", fields: [
            TuningField(keyPath: \.spread, label: "reach", range: 0...1, step: 0.01),
            TuningField(keyPath: \.beamIntensity, label: "beam", range: 0...3, step: 0.01),
            TuningField(keyPath: \.rimIntensity, label: "rim", range: 0...3, step: 0.01),
            TuningField(keyPath: \.maskReach, label: "mask", range: 0.5...5, step: 0.05),
            TuningField(keyPath: \.flicker, label: "flicker", range: 0...1, step: 0.01),
            TuningField(keyPath: \.hoverBrightness, label: "hover", range: 0...2, step: 0.01),
            TuningField(keyPath: \.hoverEase, label: "hover ease", range: 0.05...2, step: 0.05),
            TuningField(keyPath: \.halo, label: "halo", range: 0...1.5, step: 0.01),
            TuningField(keyPath: \.hdr, label: "HDR", range: 0...2, step: 0.05),
        ]),
        TuningSection(title: "Background", fields: [
            TuningField(keyPath: \.backdrop, label: "cover", range: 0...0.6, step: 0.01),
        ]),
        TuningSection(title: "Text", fields: [
            TuningField(keyPath: \.inactiveLines, label: "inactive lines", range: 0...1, step: 0.01),
            TuningField(keyPath: \.unsungLetters, label: "unsung letters", range: 0...1, step: 0.01),
        ]),
        TuningSection(title: "Held notes", fields: [
            TuningField(keyPath: \.holdMinMs, label: "min ms", range: 400...4000, step: 50),
            TuningField(keyPath: \.holdCenterX, label: "center x", range: 0...1, step: 0.01),
            TuningField(keyPath: \.holdCenterY, label: "center y", range: 0...1, step: 0.01),
            TuningField(keyPath: \.holdReachX, label: "reach x", range: 0...0.5, step: 0.01),
            TuningField(keyPath: \.holdReachY, label: "reach y", range: 0...0.5, step: 0.01),
        ]),
    ]
}
