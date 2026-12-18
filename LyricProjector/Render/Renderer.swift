import AppKit
import Metal
import MetalKit
import simd

struct MaskParams {
    var row0: SIMD4<Float>
    var row1: SIMD4<Float>
    var row2: SIMD4<Float>
    var edge: Float
}

struct RimParams {
    var light: SIMD2<Float>
    var sceneTexel: SIMD2<Float>
    var aspect: SIMD2<Float>
    var spotReach: Float
    var spotStroke: Float
}

struct RimBlurParams {
    var direction: SIMD2<Float>
    var texelSize: SIMD2<Float>
}

struct CompositeParams {
    var flareColor: SIMD4<Float>
    var tailColor: SIMD4<Float>
    var paintA: SIMD4<Float>
    var paintB: SIMD4<Float>
    var paintC: SIMD4<Float>
    var paintD: SIMD4<Float>
    var baseColor: SIMD4<Float>
    var light: SIMD2<Float>
    var aspect: SIMD2<Float>
    var center: SIMD2<Float>
    var rimIntensity: Float
    var spread: Float
    var beamIntensity: Float
    var filmGrain: Float
    var smoothness: Float
    var spotFocus: Float
    var scatter: Float
    var rimFill: Float
    var edgeFade: Float
    var maskReach: Float
    var time: Float
    var flicker: Float
    var hdrBoost: Float
    var halo: Float
    var backdrop: Float
    var coverMix: Float
    var frameIndex: UInt32
}

struct ProgressiveBlurParams {
    var direction: SIMD2<Float>
    var topHeight: Float
    var bottomHeight: Float
    var maxSigma: Float
    var curve: Float
}

final class Renderer: NSObject, MTKViewDelegate {
    static let maxFlareWidth = 1920.0
    static let maxLyricScale: CGFloat = 2
    static let maxLyricBackingWidth: CGFloat = 3200
    static let inFlight = 3

    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let model: AppModel
    private let sampler: MTLSamplerState
    private let blueNoise: MTLTexture
    private let maskPipeline: MTLRenderPipelineState
    private let rimPipeline: MTLRenderPipelineState
    private let rimBlurPipeline: MTLRenderPipelineState
    private let compositePipeline: MTLRenderPipelineState
    private let copyPipeline: MTLRenderPipelineState
    private let lyricPipeline: MTLRenderPipelineState
    private let blurPipeline: MTLRenderPipelineState
    private var outputPipelines: [MTLPixelFormat: MTLRenderPipelineState] = [:]
    private let library: MTLLibrary
    private let semaphore = DispatchSemaphore(value: Renderer.inFlight)

    private var flareTargets: (mask: MTLTexture, rim: MTLTexture, rimA: MTLTexture, rimB: MTLTexture, flare: MTLTexture)?
    private var fullTargets: (scene: MTLTexture, blur: MTLTexture)?
    private var lyricTextures: [MTLTexture] = []
    private var backdrops: [String: MTLTexture] = [:]
    private var emptyBackdrop: MTLTexture?
    private var slot = 0

    private var layout: LyricLayout?
    private var rasterizer: LyricRasterizer?
    private var layoutKey: (String, CGSize, CGFloat)?

    static let pointerRestSeconds = 2.5

    var pointer: SIMD2<Double>? {
        didSet { pointerMovedAt = CACurrentMediaTime() }
    }
    private var pointerMovedAt: CFTimeInterval = 0
    private var light = SIMD2<Double>(-0.55, 1.08)
    private var hover = 0.0
    private var dip = 0.0
    private var lastTick: CFTimeInterval = CACurrentMediaTime()
    private var frameIndex: UInt32 = 0
    private let start = CACurrentMediaTime()

    init?(view: MTKView, model: AppModel) {
        guard
            let device = view.device ?? MTLCreateSystemDefaultDevice(),
            let queue = device.makeCommandQueue(),
            let library = Self.makeLibrary(device: device)
        else {
            return nil
        }
        self.device = device
        self.queue = queue
        self.model = model
        self.library = library

        let samplerDescriptor = MTLSamplerDescriptor()
        samplerDescriptor.minFilter = .linear
        samplerDescriptor.magFilter = .linear
        samplerDescriptor.sAddressMode = .clampToEdge
        samplerDescriptor.tAddressMode = .clampToEdge
        guard let sampler = device.makeSamplerState(descriptor: samplerDescriptor) else { return nil }
        self.sampler = sampler

        let noiseDescriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: 128, height: 128, mipmapped: false)
        noiseDescriptor.usage = .shaderRead
        guard
            let noise = device.makeTexture(descriptor: noiseDescriptor),
            let noiseURL = Bundle.main.resourceURL?.appendingPathComponent("Resources/blue-noise-128.bin"),
            let noiseData = try? Data(contentsOf: noiseURL), noiseData.count == 128 * 128
        else {
            return nil
        }
        noiseData.withUnsafeBytes { bytes in
            noise.replace(region: MTLRegionMake2D(0, 0, 128, 128), mipmapLevel: 0, withBytes: bytes.baseAddress!, bytesPerRow: 128)
        }
        blueNoise = noise

        func pipeline(_ vertex: String, _ fragment: String, _ format: MTLPixelFormat, blending: Bool = false) -> MTLRenderPipelineState? {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: vertex)
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            descriptor.colorAttachments[0].pixelFormat = format
            if blending {
                let attachment = descriptor.colorAttachments[0]!
                attachment.isBlendingEnabled = true
                attachment.sourceRGBBlendFactor = .one
                attachment.sourceAlphaBlendFactor = .one
                attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
                attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            return try? device.makeRenderPipelineState(descriptor: descriptor)
        }

        guard
            let mask = pipeline("fullscreenVertex", "maskFragment", .r8Unorm),
            let rim = pipeline("fullscreenVertex", "rimFragment", .r8Unorm),
            let rimBlur = pipeline("fullscreenVertex", "rimBlurFragment", .r8Unorm),
            let composite = pipeline("fullscreenVertex", "compositeFragment", .rgba16Float),
            let copy = pipeline("fullscreenVertex", "copyFragment", .rgba16Float),
            let lyric = pipeline("lyricVertex", "lyricFragment", .rgba16Float, blending: true),
            let blur = pipeline("fullscreenVertex", "progressiveBlurFragment", .rgba16Float)
        else {
            return nil
        }
        maskPipeline = mask
        rimPipeline = rim
        rimBlurPipeline = rimBlur
        compositePipeline = composite
        copyPipeline = copy
        lyricPipeline = lyric
        blurPipeline = blur
        super.init()
    }

    private static func makeLibrary(device: MTLDevice) -> MTLLibrary? {
        guard
            let url = Bundle.main.resourceURL?.appendingPathComponent("Resources/Shaders/Projector.metal"),
            let source = try? String(contentsOf: url, encoding: .utf8)
        else {
            return nil
        }
        let options = MTLCompileOptions()
        options.mathMode = .fast
        do {
            return try device.makeLibrary(source: source, options: options)
        } catch {
            NSLog("Lyric Projector shader compile failed: %@", String(describing: error))
            return nil
        }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        flareTargets = nil
        fullTargets = nil
    }

    private func backdropTexture(for song: Song) -> (texture: MTLTexture?, cover: Bool) {
        if let cached = backdrops[song.id] { return (cached, true) }
        if let url = song.artworkURL, let texture = Backdrop.texture(from: url, device: device) {
            backdrops[song.id] = texture
            return (texture, true)
        }
        if emptyBackdrop == nil {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
            descriptor.usage = .shaderRead
            emptyBackdrop = device.makeTexture(descriptor: descriptor)
            var black: [UInt8] = [0, 0, 0, 255]
            emptyBackdrop?.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &black, bytesPerRow: 4)
        }
        return (emptyBackdrop, false)
    }

    func draw(in view: MTKView) {
        let size = view.bounds.size
        let drawableSize = view.drawableSize
        guard size.width > 1, size.height > 1, drawableSize.width > 1, drawableSize.height > 1 else { return }
        guard semaphore.wait(timeout: .now() + .milliseconds(100)) == .success else { return }

        let now = CACurrentMediaTime()
        let seconds = now - start
        let dt = min(max(now - lastTick, 0), 0.05)
        lastTick = now
        let reducedMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let pointer = now - pointerMovedAt < Self.pointerRestSeconds ? self.pointer : nil
        let song = model.song
        let tuning = model.tuning
        let t = model.lyricTimeMs()

        prepareLyrics(song: song, size: size, backingScale: view.window?.backingScaleFactor ?? 2)
        prepareTargets(drawableSize: drawableSize)
        guard
            let layout, let rasterizer, let flareTargets, let fullTargets,
            let outputPipeline = outputPipeline(for: view.colorPixelFormat),
            let commandBuffer = queue.makeCommandBuffer()
        else {
            semaphore.signal()
            return
        }

        rasterizer.draw(layout, t: t, glow: model.glow, lift: model.lift, inactiveLines: tuning.inactiveLines, unsungLetters: tuning.unsungLetters)
        slot = (slot + 1) % lyricTextures.count
        let lyricTexture = lyricTextures[slot]
        if let bytes = rasterizer.bytes {
            lyricTexture.replace(region: MTLRegionMake2D(0, 0, rasterizer.pixelWidth, rasterizer.pixelHeight), mipmapLevel: 0, withBytes: bytes, bytesPerRow: rasterizer.bytesPerRow)
        }

        let stageScale = max(1, Double(size.height) / Tuning.baseStageHeight)
        var pose = Pose(
            rotateX: tuning.rotateX,
            rotateY: tuning.rotateY,
            translate: SIMD3(tuning.translateX, tuning.translateY, tuning.translateZ) * stageScale,
            perspective: tuning.perspective * stageScale
        )
        if !reducedMotion {
            pose.rotateY += sin(seconds * 0.11) * tuning.poseSway
            pose.rotateX += sin(seconds * 0.08) * tuning.poseSway * 0.6
        }
        let matrix = Projection.poseMatrix(pose, width: Double(size.width), height: Double(size.height))
        let rows = Projection.uvRows(matrix, width: Double(size.width), height: Double(size.height))
        var quad = Projection.quad(matrix, width: Double(size.width), height: Double(size.height))

        let resting = reducedMotion
            ? SIMD2(tuning.projectorX, tuning.projectorY)
            : SIMD2(tuning.projectorX + sin(seconds * 0.21) * tuning.projectorSway, tuning.projectorY + cos(seconds * 0.17) * tuning.projectorSway)
        let hand = pointer == nil && !reducedMotion && model.holdLight ? heldHand(layout: layout, t: t, tuning: tuning) : nil
        var target = resting
        if let pointer {
            target = pointer
        } else if let hand {
            target = resting + (hand.point - resting) * hand.amount
        }
        if reducedMotion {
            light = target
        } else {
            let alpha = 1 - exp(-dt / (pointer == nil && hand == nil ? 1.1 : 0.3))
            light += (target - light) * alpha
        }
        let hoverTarget = pointer != nil ? 1 : (hand?.amount ?? 0)
        hover = reducedMotion ? hoverTarget : hover + (hoverTarget - hover) * (1 - exp(-dt / max(0.01, tuning.hoverEase)))
        let hoverGain = 1 + (tuning.hoverBrightness - 1) * hover
        let flickerGain = reducedMotion ? 1 : projectorGain(seconds: seconds, dt: dt)

        let flareSize = SIMD2(Float(flareTargets.flare.width), Float(flareTargets.flare.height))
        let reference = max(1, min(flareSize.x, flareSize.y))
        let aspect = flareSize / reference
        let lightUV = SIMD2<Float>(Float(light.x), Float(light.y))
        let theme = song.theme
        let backdrop = backdropTexture(for: song)
        let headroom = view.window?.screen?.maximumExtendedDynamicRangeColorComponentValue ?? 1
        let hdrBoost = view.colorPixelFormat == .rgba16Float ? Float(max(0, min(Double(headroom), 4) - 1) * tuning.hdr) : 0

        var maskParams = MaskParams(row0: rows.0, row1: rows.1, row2: rows.2, edge: 1.1)
        var rimParams = RimParams(light: lightUV, sceneTexel: 1 / flareSize, aspect: aspect, spotReach: 1, spotStroke: 0.9)
        var composite = CompositeParams(
            flareColor: theme.flare.unitColor,
            tailColor: theme.tail.unitColor,
            paintA: theme.paint[0].unitColor,
            paintB: theme.paint[1].unitColor,
            paintC: theme.paint[2].unitColor,
            paintD: theme.paint[3].unitColor,
            baseColor: theme.base.unitColor,
            light: lightUV,
            aspect: aspect,
            center: SIMD2(0.5, 0.5),
            rimIntensity: Float(tuning.rimIntensity * hoverGain),
            spread: Float(tuning.spread),
            beamIntensity: Float(tuning.beamIntensity * flickerGain * hoverGain),
            filmGrain: 0.03,
            smoothness: 1,
            spotFocus: 0.08,
            scatter: 1,
            rimFill: 1,
            edgeFade: 0,
            maskReach: Float(tuning.maskReach),
            time: reducedMotion ? 0 : Float(seconds.truncatingRemainder(dividingBy: 1000)),
            flicker: reducedMotion ? 0 : Float(tuning.flicker),
            hdrBoost: hdrBoost,
            halo: Float(tuning.halo),
            backdrop: Float(tuning.backdrop),
            coverMix: backdrop.cover ? 1 : 0,
            frameIndex: frameIndex
        )
        frameIndex &+= 1

        fullscreen(commandBuffer, target: flareTargets.mask, pipeline: maskPipeline) { encoder in
            encoder.setFragmentTexture(lyricTexture, index: 0)
            encoder.setFragmentBytes(&maskParams, length: MemoryLayout<MaskParams>.stride, index: 0)
        }
        fullscreen(commandBuffer, target: flareTargets.rim, pipeline: rimPipeline) { encoder in
            encoder.setFragmentTexture(flareTargets.mask, index: 0)
            encoder.setFragmentBytes(&rimParams, length: MemoryLayout<RimParams>.stride, index: 0)
        }
        let texel = 1 / flareSize
        var horizontal = RimBlurParams(direction: SIMD2(texel.x, 0), texelSize: texel)
        var vertical = RimBlurParams(direction: SIMD2(0, texel.y), texelSize: texel)
        fullscreen(commandBuffer, target: flareTargets.rimA, pipeline: rimBlurPipeline) { encoder in
            encoder.setFragmentTexture(flareTargets.rim, index: 0)
            encoder.setFragmentBytes(&horizontal, length: MemoryLayout<RimBlurParams>.stride, index: 0)
        }
        fullscreen(commandBuffer, target: flareTargets.rimB, pipeline: rimBlurPipeline) { encoder in
            encoder.setFragmentTexture(flareTargets.rimA, index: 0)
            encoder.setFragmentBytes(&vertical, length: MemoryLayout<RimBlurParams>.stride, index: 0)
        }
        fullscreen(commandBuffer, target: flareTargets.flare, pipeline: compositePipeline) { encoder in
            encoder.setFragmentTexture(flareTargets.mask, index: 0)
            encoder.setFragmentTexture(flareTargets.rim, index: 1)
            encoder.setFragmentTexture(flareTargets.rimB, index: 2)
            encoder.setFragmentTexture(self.blueNoise, index: 3)
            if let cover = backdrop.texture { encoder.setFragmentTexture(cover, index: 4) }
            encoder.setFragmentBytes(&composite, length: MemoryLayout<CompositeParams>.stride, index: 0)
        }
        fullscreen(commandBuffer, target: fullTargets.scene, pipeline: copyPipeline) { encoder in
            encoder.setFragmentTexture(flareTargets.flare, index: 0)
            encoder.draw()
            encoder.setRenderPipelineState(self.lyricPipeline)
            encoder.setVertexBytes(&quad, length: MemoryLayout<QuadVertex>.stride * quad.count, index: 0)
            encoder.setFragmentTexture(lyricTexture, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }

        let pixelHeight = Float(drawableSize.height)
        let maxSigma = 14 * pixelHeight / Float(Tuning.baseStageHeight)
        var blurH = ProgressiveBlurParams(direction: SIMD2(1 / Float(drawableSize.width), 0), topHeight: 0.3, bottomHeight: 0.48, maxSigma: maxSigma, curve: 2.2)
        var blurV = ProgressiveBlurParams(direction: SIMD2(0, 1 / pixelHeight), topHeight: 0.3, bottomHeight: 0.48, maxSigma: maxSigma, curve: 2.2)
        fullscreen(commandBuffer, target: fullTargets.blur, pipeline: blurPipeline) { encoder in
            encoder.setFragmentTexture(fullTargets.scene, index: 0)
            encoder.setFragmentBytes(&blurH, length: MemoryLayout<ProgressiveBlurParams>.stride, index: 0)
        }

        if let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
           let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) {
            encoder.setRenderPipelineState(outputPipeline)
            encoder.setFragmentSamplerState(sampler, index: 0)
            encoder.setFragmentTexture(fullTargets.blur, index: 0)
            encoder.setFragmentBytes(&blurV, length: MemoryLayout<ProgressiveBlurParams>.stride, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
            commandBuffer.present(drawable)
        }

        let semaphore = semaphore
        commandBuffer.addCompletedHandler { _ in semaphore.signal() }
        commandBuffer.commit()
    }

    private func fullscreen(_ commandBuffer: MTLCommandBuffer, target: MTLTexture, pipeline: MTLRenderPipelineState, configure: (FullscreenEncoder) -> Void) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentSamplerState(sampler, index: 0)
        let wrapper = FullscreenEncoder(encoder: encoder)
        configure(wrapper)
        if !wrapper.drew { encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3) }
        encoder.endEncoding()
    }

    private func outputPipeline(for format: MTLPixelFormat) -> MTLRenderPipelineState? {
        if let existing = outputPipelines[format] { return existing }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "fullscreenVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "progressiveBlurFragment")
        descriptor.colorAttachments[0].pixelFormat = format
        let state = try? device.makeRenderPipelineState(descriptor: descriptor)
        outputPipelines[format] = state
        return state
    }

    private func prepareLyrics(song: Song, size: CGSize, backingScale: CGFloat) {
        let scale = min(backingScale, Self.maxLyricScale, Self.maxLyricBackingWidth / max(size.width, 1))
        if let key = layoutKey, key.0 == song.id, key.1 == size, key.2 == scale, rasterizer != nil { return }
        layoutKey = (song.id, size, scale)
        layout = LyricLayout.make(song: song, size: size)
        rasterizer = LyricRasterizer(size: size, scale: scale, ink: LyricInk(theme: song.theme))
        guard let rasterizer else { return }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: rasterizer.pixelWidth, height: rasterizer.pixelHeight, mipmapped: false)
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        lyricTextures = (0..<Self.inFlight).compactMap { _ in device.makeTexture(descriptor: descriptor) }
    }

    private func prepareTargets(drawableSize: CGSize) {
        if let flareTargets, let fullTargets,
           fullTargets.scene.width == Int(drawableSize.width), fullTargets.scene.height == Int(drawableSize.height),
           flareTargets.flare.width > 0 {
            return
        }
        let flareScale = min(1, Self.maxFlareWidth / Double(drawableSize.width))
        let flareWidth = max(1, Int(Double(drawableSize.width) * flareScale))
        let flareHeight = max(1, Int(Double(drawableSize.height) * flareScale))
        func texture(_ format: MTLPixelFormat, _ width: Int, _ height: Int) -> MTLTexture? {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
            descriptor.usage = [.renderTarget, .shaderRead]
            descriptor.storageMode = .private
            return device.makeTexture(descriptor: descriptor)
        }
        guard
            let mask = texture(.r8Unorm, flareWidth, flareHeight),
            let rim = texture(.r8Unorm, flareWidth, flareHeight),
            let rimA = texture(.r8Unorm, flareWidth, flareHeight),
            let rimB = texture(.r8Unorm, flareWidth, flareHeight),
            let flare = texture(.rgba16Float, flareWidth, flareHeight),
            let scene = texture(.rgba16Float, Int(drawableSize.width), Int(drawableSize.height)),
            let blur = texture(.rgba16Float, Int(drawableSize.width), Int(drawableSize.height))
        else {
            return
        }
        flareTargets = (mask, rim, rimA, rimB, flare)
        fullTargets = (scene, blur)
    }

    private func projectorGain(seconds: Double, dt: Double) -> Double {
        let frames = dt / (1.0 / 30.0)
        dip = Double.random(in: 0..<1) < 0.04 * frames ? 0.09 + Double.random(in: 0..<0.1) : dip * pow(0.6, frames)
        let hum = sin(seconds * 7.3) * 0.025 + sin(seconds * 13.1 + 1.7) * 0.0175 + sin(seconds * 2.1) * 0.02
        return 1 + hum + (Double.random(in: 0..<1) - 0.5) * 0.04 - dip
    }

    private func heldHand(layout: LyricLayout, t: Double, tuning: Tuning) -> (amount: Double, point: SIMD2<Double>)? {
        var seed = 0.0
        for word in layout.words where word.end - word.start >= tuning.holdMinMs {
            seed += 2.39
            if t < word.start || t > word.end + Tuning.holdReleaseMs { continue }
            let rise = smoothstep(word.start, word.start + Tuning.holdRiseMs, t)
            let release = 1 - smoothstep(word.end - Tuning.holdReleaseMs * 0.3, word.end + Tuning.holdReleaseMs, t)
            let u = (t - word.start) / 1000
            let point = SIMD2(
                tuning.holdCenterX + sin(u * 1.25 + seed) * tuning.holdReachX,
                tuning.holdCenterY + sin(u * 0.85 + seed * 1.7) * tuning.holdReachY
            )
            return (rise * release, point)
        }
        return nil
    }

    private func smoothstep(_ from: Double, _ to: Double, _ x: Double) -> Double {
        let k = min(1, max(0, (x - from) / (to - from)))
        return k * k * (3 - 2 * k)
    }
}

final class FullscreenEncoder {
    let encoder: MTLRenderCommandEncoder
    private(set) var drew = false

    init(encoder: MTLRenderCommandEncoder) {
        self.encoder = encoder
    }

    func setFragmentTexture(_ texture: MTLTexture, index: Int) {
        encoder.setFragmentTexture(texture, index: index)
    }

    func setFragmentBytes(_ bytes: UnsafeRawPointer, length: Int, index: Int) {
        encoder.setFragmentBytes(bytes, length: length, index: index)
    }

    func setVertexBytes(_ bytes: UnsafeRawPointer, length: Int, index: Int) {
        encoder.setVertexBytes(bytes, length: length, index: index)
    }

    func setRenderPipelineState(_ state: MTLRenderPipelineState) {
        encoder.setRenderPipelineState(state)
    }

    func draw() {
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        drew = true
    }

    func drawPrimitives(type: MTLPrimitiveType, vertexStart: Int, vertexCount: Int) {
        encoder.drawPrimitives(type: type, vertexStart: vertexStart, vertexCount: vertexCount)
        drew = true
    }
}
