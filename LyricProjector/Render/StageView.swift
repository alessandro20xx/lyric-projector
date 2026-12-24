import AppKit
import MetalKit
import SwiftUI

final class StageMTKView: MTKView {
    weak var renderer: Renderer?
    private var trackingArea: NSTrackingArea?
    var hdrEnabled = true {
        didSet { applyColorSpace() }
    }

    // Drag the window only from clicks that land on the stage. Letting AppKit do it
    // through isMovableByWindowBackground also moves the window from SwiftUI sliders on macOS 26.
    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.width > 0, bounds.height > 0 else { return }
        renderer?.pointer = SIMD2(
            min(1, max(0, Double(point.x / bounds.width))),
            min(1, max(0, Double(1 - point.y / bounds.height)))
        )
    }

    override func mouseExited(with event: NSEvent) {
        renderer?.pointer = nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.isMovableByWindowBackground = false
        window?.acceptsMouseMovedEvents = true
        applyColorSpace()
    }

    func applyColorSpace() {
        guard let layer = layer as? CAMetalLayer else { return }
        let potential = window?.screen?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 1
        let hdr = hdrEnabled && potential > 1
        colorPixelFormat = hdr ? .rgba16Float : .bgra8Unorm_srgb
        layer.wantsExtendedDynamicRangeContent = hdr
        layer.colorspace = CGColorSpace(name: hdr ? CGColorSpace.extendedLinearSRGB : CGColorSpace.sRGB)
    }
}

struct StageView: NSViewRepresentable {
    @ObservedObject var model: AppModel

    final class Coordinator {
        var renderer: Renderer?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> StageMTKView {
        let view = StageMTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.preferredFramesPerSecond = 120
        view.framebufferOnly = true
        view.autoResizeDrawable = true
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        view.applyColorSpace()
        let renderer = Renderer(view: view, model: model)
        view.delegate = renderer
        view.renderer = renderer
        context.coordinator.renderer = renderer
        return view
    }

    func updateNSView(_ view: StageMTKView, context: Context) {
        let wantsHDR = model.tuning.hdr > 0
        if view.hdrEnabled != wantsHDR { view.hdrEnabled = wantsHDR }
    }
}
