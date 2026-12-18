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
        .glassEffect(.regular.interactive(), in: Circle())
        .help(label)
        .accessibilityLabel(label)
    }
}

final class MenuAction: NSObject {
    let handler: () -> Void

    init(_ handler: @escaping () -> Void) {
        self.handler = handler
    }

    @objc func run() {
        handler()
    }
}

struct SongPicker: View {
    @ObservedObject var model: AppModel
    @State private var frame = CGRect.zero

    var body: some View {
        Button(action: showMenu) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.song.title).font(.system(size: 13, weight: .semibold))
                    Text(model.song.artist).font(.system(size: 11)).opacity(0.7)
                }
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .opacity(0.6)
                    .accessibilityHidden(true)
            }
            .padding(.leading, 14)
            .padding(.trailing, 12)
            .frame(height: 36)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .glassEffect(.regular.interactive(), in: Capsule())
        .fixedSize()
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { frame = proxy.frame(in: .global) }
                    .onChange(of: proxy.frame(in: .global)) { _, new in frame = new }
            }
        }
        .accessibilityLabel("Song: \(model.song.title) by \(model.song.artist)")
        .accessibilityHint("Choose another song")
    }

    private func showMenu() {
        guard let view = NSApp.keyWindow?.contentView else { return }
        let menu = NSMenu()
        for (index, song) in model.songs.enumerated() {
            let action = MenuAction { model.select(index) }
            let item = NSMenuItem(title: "\(song.title) — \(song.artist)", action: #selector(MenuAction.run), keyEquivalent: "")
            item.target = action
            item.representedObject = action
            item.state = index == model.songIndex ? .on : .off
            menu.addItem(item)
        }
        let y = view.isFlipped ? frame.maxY + 6 : view.bounds.height - frame.maxY - 6
        menu.popUp(positioning: nil, at: NSPoint(x: frame.minX, y: y), in: view)
    }
}

struct TopControls: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            SongPicker(model: model)

            Spacer()

            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    RoundButton(symbol: model.isPlaying ? "pause.fill" : "play.fill", label: model.isPlaying ? "Pause" : "Play") { model.togglePlay() }
                    RoundButton(symbol: model.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", label: model.isMuted ? "Unmute" : "Mute") { model.toggleMute() }
                    RoundButton(symbol: "slider.horizontal.3", label: "Controls") { model.showTuner.toggle() }
                    RoundButton(symbol: "arrow.up.left.and.arrow.down.right", label: "Full Screen") {
                        NSApp.keyWindow?.toggleFullScreen(nil)
                    }
                }
            }
        }
        .environment(\.colorScheme, .dark)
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
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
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
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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
