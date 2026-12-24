import SwiftUI

@main
struct LyricProjectorApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup("Lyric Projector") {
            ContentView(model: model)
        }
        .windowStyle(.hiddenTitleBar)
        .windowBackgroundDragBehavior(.disabled)
        .defaultSize(width: 1280, height: 760)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Playback") {
                Button(model.isPlaying ? "Pause" : "Play") { model.togglePlay() }
                    .keyboardShortcut(.space, modifiers: [])
                Button(model.isMuted ? "Unmute" : "Mute") { model.toggleMute() }
                    .keyboardShortcut("m", modifiers: [])
                Divider()
                Button("Back 5 Seconds") { model.skip(by: -5) }
                    .keyboardShortcut(.leftArrow, modifiers: [])
                Button("Forward 5 Seconds") { model.skip(by: 5) }
                    .keyboardShortcut(.rightArrow, modifiers: [])
                Divider()
                Button("Previous Song") { model.previous() }
                    .keyboardShortcut(.upArrow, modifiers: [])
                Button("Next Song") { model.next() }
                    .keyboardShortcut(.downArrow, modifiers: [])
                Divider()
                ForEach(Array(model.songs.prefix(9).enumerated()), id: \.element.id) { index, song in
                    Button(song.title) { model.select(index) }
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                }
            }
            CommandMenu("Scene") {
                Button(model.showTuner ? "Hide Controls" : "Show Controls") { model.showTuner.toggle() }
                    .keyboardShortcut("t", modifiers: [])
                Button("Reset Controls") { model.tuning = .standard }
            }
        }
    }
}

struct ContentView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        if model.songs.isEmpty {
            EmptyLibrary()
        } else {
            stage
        }
    }

    private var stage: some View {
        let base = model.song.theme.base
        return ZStack {
            Color(red: base[0] / 255, green: base[1] / 255, blue: base[2] / 255)
            StageView(model: model)
            VStack {
                TopControls(model: model)
                    .padding(.leading, 64)
                Spacer()
                BottomControls(model: model)
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 20)
            .opacity(model.idle ? 0 : 1)
            .allowsHitTesting(!model.idle)
            .animation(.easeOut(duration: model.idle ? 0.4 : 0.15), value: model.idle)

            if model.showTuner {
                TuningPanel(model: model)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(.top, 64)
                    .padding(.trailing, 20)
                    .opacity(model.idle ? 0 : 1)
                    .animation(.easeOut(duration: model.idle ? 0.4 : 0.15), value: model.idle)
            }
        }
        .ignoresSafeArea()
        .frame(minWidth: 760, minHeight: 460)
    }
}

struct EmptyLibrary: View {
    var body: some View {
        VStack(spacing: 10) {
            Text("No songs yet")
                .font(.system(size: 22, weight: .semibold))
            Text("Add an audio file and a matching .ttml file to the Songs folder, then build again.")
                .font(.system(size: 13))
                .opacity(0.7)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(red: 7 / 255, green: 11 / 255, blue: 24 / 255))
        .ignoresSafeArea()
        .frame(minWidth: 760, minHeight: 460)
    }
}
