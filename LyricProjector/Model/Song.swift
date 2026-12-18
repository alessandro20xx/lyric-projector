import Foundation

struct LyricWord: Decodable, Hashable {
    let text: String
    let start: Double
    let duration: Double

    var end: Double { start + duration }
}

struct Theme: Decodable {
    let flare: [Double]
    let tail: [Double]
    let base: [Double]
    let paint: [[Double]]
    let ink: [Double]
    let glow: [Double]
}

struct Song: Decodable, Identifiable {
    let id: String
    let title: String
    let artist: String
    let audio: String
    let offsetMs: Double
    let durationMs: Double
    let holdLight: Bool
    let theme: Theme
    let lines: [[LyricWord]]

    var audioURL: URL? {
        Bundle.main.resourceURL?.appendingPathComponent("Resources/Audio/\(audio)")
    }
}

enum Library {
    static func load() -> [Song] {
        guard
            let url = Bundle.main.resourceURL?.appendingPathComponent("Resources/songs.json"),
            let data = try? Data(contentsOf: url),
            let songs = try? JSONDecoder().decode([Song].self, from: data)
        else {
            return []
        }
        return songs
    }
}

extension Array where Element == Double {
    var unitColor: SIMD4<Float> {
        SIMD4(Float(self[0] / 255), Float(self[1] / 255), Float(self[2] / 255), 1)
    }
}
