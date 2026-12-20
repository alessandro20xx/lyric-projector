import AVFoundation
import Foundation

struct LyricWord: Hashable {
    let text: String
    let start: Double
    let duration: Double

    var end: Double { start + duration }
}

struct Theme {
    let flare: [Double]
    let tail: [Double]
    let base: [Double]
    let paint: [[Double]]
    let ink: [Double]
    let glow: [Double]

    static let night = Theme(
        flare: [255, 228, 200],
        tail: [92, 84, 140],
        base: [7, 11, 24],
        paint: [[232, 176, 134], [196, 132, 150], [112, 168, 190], [150, 152, 214]],
        ink: [255, 246, 234],
        glow: [255, 206, 160]
    )
}

struct Song: Identifiable {
    let id: String
    let title: String
    let artist: String
    let audioURL: URL?
    let artworkURL: URL?
    let offsetMs: Double
    let durationMs: Double
    let holdLight: Bool
    var theme: Theme
    let lines: [[LyricWord]]
}

enum Library {
    static let audioExtensions: Set<String> = ["mp3", "m4a", "aac", "wav", "aif", "aiff", "flac", "caf"]
    static let artworkExtensions: Set<String> = ["jpg", "jpeg", "png", "heic"]
    static let tailMs = 3000.0

    static var folder: URL? {
        Bundle.main.resourceURL?.appendingPathComponent("Songs")
    }

    static func load() -> [Song] {
        guard let folder, let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else {
            return []
        }
        let groups = Dictionary(grouping: files) { $0.deletingPathExtension().lastPathComponent }
        return groups.keys
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .compactMap { name in song(named: name, files: groups[name] ?? []) }
    }

    private static func song(named name: String, files: [URL]) -> Song? {
        func file(_ extensions: Set<String>) -> URL? {
            files.first { extensions.contains($0.pathExtension.lowercased()) }
        }
        guard
            let lyricsURL = file(["ttml"]),
            let audioURL = file(audioExtensions),
            let document = TTML.read(lyricsURL)
        else {
            return nil
        }
        let artworkURL = file(artworkExtensions)
        let parts = name.components(separatedBy: " - ")
        let artist = parts.count > 1 ? parts[0] : "Unknown Artist"
        let title = document.title ?? (parts.count > 1 ? parts.dropFirst().joined(separator: " - ") : name)
        let lastWord = document.lines.last?.last?.end ?? 0
        let audioMs = (try? AVAudioPlayer(contentsOf: audioURL)).map { $0.duration * 1000 } ?? 0
        let theme = artworkURL.flatMap { CoverPalette.theme(from: $0) } ?? .night
        return Song(
            id: name,
            title: title,
            artist: artist,
            audioURL: audioURL,
            artworkURL: artworkURL,
            offsetMs: 0,
            durationMs: max(audioMs, lastWord + tailMs),
            holdLight: true,
            theme: theme,
            lines: document.lines
        )
    }
}

extension Array where Element == Double {
    var unitColor: SIMD4<Float> {
        SIMD4(Float(self[0] / 255), Float(self[1] / 255), Float(self[2] / 255), 1)
    }
}
