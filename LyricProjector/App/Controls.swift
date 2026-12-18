import AppKit
import SwiftUI

struct RoundButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 36, height: 36)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .background(.black.opacity(0.22), in: Circle())
        .overlay(Circle().strokeBorder(.white.opacity(0.18)))
        .help(label)
        .accessibilityLabel(label)
    }
}

struct TopControls: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            Menu {
                ForEach(Array(model.songs.enumerated()), id: \.element.id) { index, song in
                    Button {
                        model.select(index)
                    } label: {
                        if index == model.songIndex {
                            Label("\(song.title) — \(song.artist)", systemImage: "checkmark")
                        } else {
                            Text("\(song.title) — \(song.artist)")
                        }
                    }
                }
            } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.song.title).font(.system(size: 13, weight: .semibold))
                    Text(model.song.artist).font(.system(size: 11)).opacity(0.7)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .frame(height: 36)
                .background(.black.opacity(0.22), in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.18)))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()

            Spacer()

            RoundButton(symbol: model.isPlaying ? "pause.fill" : "play.fill", label: model.isPlaying ? "Pause" : "Play") { model.togglePlay() }
            RoundButton(symbol: model.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", label: model.isMuted ? "Unmute" : "Mute") { model.toggleMute() }
            RoundButton(symbol: "slider.horizontal.3", label: "Controls") { model.showTuner.toggle() }
            RoundButton(symbol: "arrow.up.left.and.arrow.down.right", label: "Full Screen") {
                NSApp.keyWindow?.toggleFullScreen(nil)
            }
        }
        .onHover { model.setHoveringControls($0) }
    }
}

struct BottomControls: View {
    @ObservedObject var model: AppModel

    private func clock(_ ms: Double) -> String {
        let seconds = max(0, Int(ms / 1000))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    var body: some View {
        HStack(spacing: 12) {
                Text(clock(model.displayTimeMs)).monospacedDigit()
                Slider(
                    value: Binding(get: { model.displayTimeMs }, set: { model.seek(to: $0) }),
                    in: 0...max(1, model.song.durationMs - 1)
                ) { editing in
                    editing ? model.beginScrub() : model.endScrub()
                }
                .controlSize(.small)
                .accessibilityLabel("Song position")
                Text(clock(model.song.durationMs)).monospacedDigit()
        }
        .font(.system(size: 11, design: .monospaced))
        .foregroundStyle(.white.opacity(0.85))
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .frame(maxWidth: 720)
        .background(.ultraThinMaterial.opacity(0.9), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .environment(\.colorScheme, .dark)
        .onHover { model.setHoveringControls($0) }
    }
}

struct TuningPanel: View {
    @ObservedObject var model: AppModel
    @State private var offset = CGSize.zero
    @State private var dragStart = CGSize.zero
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Image(systemName: "circle.grid.2x2").font(.system(size: 9)).opacity(0.5)
                Text("Controls").font(.system(size: 12, weight: .semibold))
                Spacer()
                Button(copied ? "Copied" : "Copy") { copy() }.buttonStyle(.plain).opacity(0.7)
                Button("Reset") { model.tuning = .standard }.buttonStyle(.plain).opacity(0.7)
                Button {
                    model.showTuner = false
                } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                }
                .buttonStyle(.plain)
                .opacity(0.7)
            }
            .font(.system(size: 11))
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
            .gesture(
                DragGesture()
                    .onChanged { value in
                        offset = CGSize(width: dragStart.width + value.translation.width, height: dragStart.height + value.translation.height)
                    }
                    .onEnded { _ in dragStart = offset }
            )

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle("Light follows held notes", isOn: Binding(get: { model.holdLight }, set: { model.holdLightOverride = $0 }))
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .font(.system(size: 11))
                    ForEach(TuningSection.all) { section in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(section.title.uppercased())
                                .font(.system(size: 10, weight: .semibold))
                                .tracking(0.5)
                                .opacity(0.55)
                            ForEach(section.fields) { field in
                                TuningRow(field: field, tuning: $model.tuning)
                            }
                        }
                    }
                }
                .padding(12)
            }
            .frame(maxHeight: 520)
        }
        .frame(width: 290)
        .foregroundStyle(.white)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.12)))
        .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
        .environment(\.colorScheme, .dark)
        .offset(offset)
        .onHover { model.setHoveringControls($0) }
    }

    private func copy() {
        let standard = Tuning.standard
        var changed: [String: Double] = [:]
        for section in TuningSection.all {
            for field in section.fields where model.tuning[keyPath: field.keyPath] != standard[keyPath: field.keyPath] {
                let scale = pow(10, Double(field.decimals))
                changed["\(section.title) \(field.label)"] = (model.tuning[keyPath: field.keyPath] * scale).rounded() / scale
            }
        }
        let data = (try? JSONSerialization.data(withJSONObject: changed, options: [.prettyPrinted, .sortedKeys])) ?? Data()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(String(decoding: data, as: UTF8.self), forType: .string)
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied = false }
    }
}

struct TuningRow: View {
    let field: TuningField
    @Binding var tuning: Tuning

    var body: some View {
        let value = tuning[keyPath: field.keyPath]
        let changed = value != Tuning.standard[keyPath: field.keyPath]
        HStack(spacing: 8) {
            Text(field.label)
                .font(.system(size: 11))
                .opacity(0.65)
                .frame(width: 78, alignment: .leading)
            Slider(value: Binding(get: { value }, set: { tuning[keyPath: field.keyPath] = ($0 / field.step).rounded() * field.step }), in: field.range)
                .controlSize(.mini)
                .accessibilityLabel(field.label)
            Text(String(format: "%.\(field.decimals)f", value))
                .font(.system(size: 10, design: .monospaced))
                .monospacedDigit()
                .opacity(changed ? 1 : 0.5)
                .frame(width: 44, alignment: .trailing)
        }
        .onTapGesture(count: 2) { tuning[keyPath: field.keyPath] = Tuning.standard[keyPath: field.keyPath] }
    }
}
