import Foundation
import Metal
import simd

/// Which of the renderer's four pipelines draws a frame: the tile rasteriser
/// straight onto the screen's grid; the texel pipeline, which has it draw
/// into cube maps round fixed points and puts their texels on screen; the
/// deferred pipeline, which has it draw unlit surfaces and then lights and
/// outlines every art pixel (see Deferred.swift); or the triangle pipeline,
/// which draws no splats at all: the scene's meshes go through the GPU's own
/// rasteriser, and are lit and outlined by the deferred pipeline's pass (see
/// Triangles.swift).
enum Pipeline: String, CaseIterable {
    case tiles, texels, deferred, triangles
}

/// The texel pipeline's own settings. Everything else about the picture
/// (lighting, the palette, outlines, the sky) is the tile pipeline's, which
/// draws each face of each probe.
struct TexelOptions: Equatable {
    /// Texels along the edge of a probe's face, 64 to 2048. Nil follows the
    /// pixel size: a texel straight ahead on a face's middle is then that
    /// many screen pixels across, up to 1024 texels.
    var probeSize: Int?
    /// The side of a cell of the grid the stable probe stands on, in scene
    /// radii. Nil follows the camera: a tenth of its distance from what it
    /// looks at, in steps of a power of two.
    var cell: Float?
    /// The probe at the eye, which fills in what the grid probe cannot see
    /// from where it stands. Off, those places show the grid probe's cube map
    /// as if it were infinitely far away.
    var eyeProbe = true
    /// How many times finer than the grid probe's the grid is that the eye's
    /// probe stands on, a power of two. Its texels then hold still between
    /// steps too, and it is drawn afresh only at a step; what neither probe
    /// sees is filled from its cube map along each pixel's ray, which is
    /// off by at most the parallax of a step. 0 puts it at the eye exactly,
    /// as Ebert has it, drawn afresh whenever the eye moves at all.
    var eyeSteps = 16
    /// Frames a cross-fade from one grid probe to the next lasts at least;
    /// 0 changes over at once.
    var fadeFrames = 30
    /// Tint every texel by its probe: the eye's red, the grid's green, the
    /// previous grid's blue.
    var showProbes = false

    static let usage = "[--pipeline tiles|texels|deferred|triangles] [--compare PIPELINE] [--probe-size TEXELS] [--probe-cell RADII] [--no-eye-probe] [--eye-steps N] [--probe-fade FRAMES] [--show-probes]"

    /// Handles a command-line flag. Returns false if it is not one of these.
    mutating func parse(_ flag: String, value: () -> String?) throws -> Bool {
        switch flag {
        case "--probe-size":
            guard let v = value().flatMap({ Int($0) }), (64...TexelSplatter.mostSide).contains(v) else {
                throw LoadError("--probe-size expects a number of texels from 64 to \(TexelSplatter.mostSide)")
            }
            probeSize = v
        case "--probe-cell":
            guard let v = Float(value() ?? ""), v > 0, v <= 4 else { throw LoadError("--probe-cell expects a size in scene radii, above 0 and up to 4") }
            cell = v
        case "--no-eye-probe": eyeProbe = false
        case "--eye-steps":
            guard let v = value().flatMap({ Int($0) }), v == 0 || (2...1024).contains(v) && v & (v - 1) == 0 else {
                throw LoadError("--eye-steps expects 0 or a power of two from 2 to 1024")
            }
            eyeSteps = v
        case "--probe-fade":
            guard let v = value().flatMap({ Int($0) }), (0...600).contains(v) else { throw LoadError("--probe-fade expects a number of frames from 0 to 600") }
            fadeFrames = v
        case "--show-probes": showProbes = true
        default: return false
        }
        return true
    }
}

/// Must match `TexelFrame` in TexelSplat.metal.
struct TexelFrame {
    var viewProjection = matrix_identity_float4x4
    var view = matrix_identity_float4x4
    var viewToWorld = matrix_identity_float4x4
    var origins: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>) = (.zero, .zero, .zero)
    var eye = SIMD4<Float>.zero
    var background = SIMD4<Float>.zero
    var masks = SIMD4<UInt32>.zero
    var slots = SIMD4<UInt32>.zero
    var viewport = SIMD2<Float>.zero
    var shift = SIMD2<Float>.zero
    var slope = SIMD2<Float>.zero
    var focal: Float = 1
    var near: Float = 0
    var side: UInt32 = 0
    var capacity: UInt32 = 0
    var fade: Float = 1
    var expansion: Float = 0.5
    var edgeStep: Float = 0
    var eyeBias: Float = 0
    var ditherCell: Float = 1
    var flags: UInt32 = 0
}

/// The texel pipeline's own half: the probes' cube maps, where the grid
/// probe stands and how it changes places, which faces are out of date, and
/// the passes that put texels on screen (TexelSplat.metal). The renderer
/// draws the faces; see `Renderer.drawTexels`.
final class TexelSplatter {
    /// A probe's six faces: the way each looks and its up. Must match
    /// `faceForward` and `faceUp` in TexelSplat.metal.
    static let faces: [(forward: SIMD3<Float>, up: SIMD3<Float>)] = [
        (SIMD3(1, 0, 0), SIMD3(0, 1, 0)), (SIMD3(-1, 0, 0), SIMD3(0, 1, 0)),
        (SIMD3(0, 1, 0), SIMD3(0, 0, 1)), (SIMD3(0, -1, 0), SIMD3(0, 0, -1)),
        (SIMD3(0, 0, 1), SIMD3(0, 1, 0)), (SIMD3(0, 0, -1), SIMD3(0, 1, 0))]
    static let mostSide = 2048                  // a texel's place in its face is 22 bits of a list entry: TEXEL_BITS
    static let eye = 0, grid = 1, previous = 2  // the probes; must match PROBE_ in TexelSplat.metal
    private static let layers = 18              // three probes of six faces
    /// Texels a quad grows by on a side where its neighbour lies on another surface.
    private static let expansion: Float = 0.5
    /// Neighbouring texels whose depths differ by less than this share, on a
    /// face of 384 texels, lie on one surface; finer faces take less.
    private static let edgeStep: Float = 0.002 * 384
    /// The share of its distance an eye texel is pushed back by. Both probes
    /// see most surfaces, each as flat quads that stray from the surface by
    /// up to a texel's width times its slope, and the grid's texels, the
    /// steady ones, are to win.
    private static let eyeBias: Float = 0.03

    let device: MTLDevice
    private let captureKernel: MTLComputePipelineState
    private let resetKernel: MTLComputePipelineState
    private let cullKernel: MTLComputePipelineState
    private let clampKernel: MTLComputePipelineState
    private let quadPipeline: MTLRenderPipelineState
    private let backdropPipeline: MTLRenderPipelineState
    private let depthState: MTLDepthStencilState
    private let drawArguments: MTLBuffer        // MTLDrawPrimitivesIndirectArguments: the quads to draw, counted on the GPU

    // The probes: per face a layer of finished colour, of depth along the
    // face's axis (infinite where the face shows nothing), and of which
    // instance each texel shows (0 for none).
    private(set) var side = 0
    private(set) var colors: MTLTexture?
    private var depths: MTLTexture?
    private var ids: MTLTexture?
    private var visible: MTLBuffer?             // the texels to draw: probe and face, joined neighbours, place in the face
    private var capacity = 0
    private var screen: (color: MTLTexture, depth: MTLTexture)?

    /// What a face was drawn from. `setup` and `origin` changing means it
    /// holds nothing of use; `moment` changing means the scene has moved on.
    struct Key: Equatable {
        var origin: SIMD3<Float>
        var setup: Setup
        var moment: Moment
    }
    struct Setup: Equatable {
        var options: RenderOptions
        var palette: Int
        var border: Int
        var near: Float
    }
    struct Moment: Equatable {
        var scene: Int
        var clock: Float
    }
    /// A rectangle of a face's texels, from (x0, y0) up to but not including
    /// (x1, y1). Only the part of a face a view can take in is drawn.
    struct Region: Equatable {
        var x0, y0, x1, y1: Int
        var width: Int { x1 - x0 }
        var height: Int { y1 - y0 }
        func contains(_ other: Region) -> Bool { x0 <= other.x0 && y0 <= other.y0 && x1 >= other.x1 && y1 >= other.y1 }
        func grown(by texels: Int, within side: Int) -> Region {
            Region(x0: max(x0 - texels, 0), y0: max(y0 - texels, 0), x1: min(x1 + texels, side), y1: min(y1 + texels, side))
        }
    }
    /// Per layer: what its face was last drawn from, and which part of it was drawn.
    private var captured = [(key: Key, region: Region)?](repeating: nil, count: TexelSplatter.layers)
    /// Which six layers each probe's faces are in. The eye's are always the
    /// first; the grid's and the previous grid's change places when the grid
    /// probe moves, so that what was drawn for the one serves as the other.
    private var slots = [0, 1, 2]

    // Where the grid probe stands, where it stood before, and how far the
    // picture has faded from the one to the other.
    private(set) var cell: Float = 0
    private(set) var origin: SIMD3<Float>?
    private(set) var previousOrigin = SIMD3<Float>.zero
    private(set) var fade: Float = 1
    private(set) var blending = false
    private var lastEye: SIMD3<Float>?
    private var lastMoment: Moment?
    private var frames = 0
    /// Faces drawn, whole or in part, in the last frame, for the readout.
    private(set) var facesDrawn = 0

    init(device: MTLDevice, library: MTLLibrary) throws {
        self.device = device
        func function(_ name: String) throws -> MTLFunction {
            guard let function = library.makeFunction(name: name) else { throw LoadError("Shader function \(name) is missing.") }
            return function
        }
        captureKernel = try device.makeComputePipelineState(function: function("captureFace"))
        resetKernel = try device.makeComputePipelineState(function: function("texelReset"))
        cullKernel = try device.makeComputePipelineState(function: function("texelCull"))
        clampKernel = try device.makeComputePipelineState(function: function("texelClamp"))
        func pipeline(_ vertex: String, _ fragment: String) throws -> MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = try function(vertex)
            descriptor.fragmentFunction = try function(fragment)
            descriptor.colorAttachments[0].pixelFormat = Renderer.colorFormat
            descriptor.depthAttachmentPixelFormat = .depth32Float
            return try device.makeRenderPipelineState(descriptor: descriptor)
        }
        quadPipeline = try pipeline("texelVertex", "texelFragment")
        backdropPipeline = try pipeline("backdropVertex", "backdropFragment")
        // Depth is near / distance: nearer is greater, and nothing is too far.
        let depth = MTLDepthStencilDescriptor()
        depth.depthCompareFunction = .greaterEqual
        depth.isDepthWriteEnabled = true
        guard let depthState = device.makeDepthStencilState(descriptor: depth),
              let arguments = device.makeBuffer(length: MemoryLayout<MTLDrawPrimitivesIndirectArguments>.stride, options: .storageModeShared) else {
            throw LoadError("Could not set up the texel pipeline.")
        }
        memset(arguments.contents(), 0, arguments.length)
        self.depthState = depthState
        drawArguments = arguments
    }

    /// Quads drawn in the last frame the GPU finished.
    var texelsDrawn: Int { Int(drawArguments.contents().load(as: MTLDrawPrimitivesIndirectArguments.self).instanceCount) }

    /// The probes' textures at a given size, made afresh when it changes.
    func resize(side wanted: Int) -> Bool {
        if wanted == side, colors != nil { return true }
        func texture(_ format: MTLPixelFormat) -> MTLTexture? {
            let descriptor = MTLTextureDescriptor()
            descriptor.textureType = .type2DArray
            descriptor.pixelFormat = format
            descriptor.width = wanted
            descriptor.height = wanted
            descriptor.arrayLength = TexelSplatter.layers
            descriptor.usage = [.shaderRead, .shaderWrite]
            descriptor.storageMode = .private
            return device.makeTexture(descriptor: descriptor)
        }
        // Room for half of all the texels there are: more than a view takes in.
        let room = TexelSplatter.layers / 2 * wanted * wanted
        guard let colors = texture(.rgba8Unorm), let depths = texture(.r32Float), let ids = texture(.r16Uint),
              let visible = device.makeBuffer(length: room * MemoryLayout<UInt32>.stride, options: .storageModePrivate) else { return false }
        (self.colors, self.depths, self.ids, self.visible) = (colors, depths, ids, visible)
        (side, capacity) = (wanted, room)
        captured = [(key: Key, region: Region)?](repeating: nil, count: TexelSplatter.layers)
        return true
    }

    /// The view matrix of a face of a probe standing at `origin`.
    static func view(face: Int, origin: SIMD3<Float>) -> simd_float4x4 {
        let forward = faces[face].forward, up = faces[face].up, right = simd_cross(forward, up), back = -forward
        return simd_float4x4(SIMD4(right.x, up.x, back.x, 0), SIMD4(right.y, up.y, back.y, 0), SIMD4(right.z, up.z, back.z, 0),
                             SIMD4(-simd_dot(right, origin), -simd_dot(up, origin), -simd_dot(back, origin), 1))
    }

    /// The part of each of a probe's faces that a view can take in, if any.
    /// `rays` are the view's edges as slopes in view space (left, right,
    /// bottom, top); `margin` widens them by an angle, for a probe that does
    /// not stand at the eye and so sees the same things in other directions.
    /// The view is sampled, every sample falling on one face, and each
    /// face's samples are boxed in, with room for what lies between samples.
    static func faceRegions(viewToWorld: simd_float4x4, rays: SIMD4<Float>, margin: Float, side: Int) -> [Region?] {
        func widened(_ low: Float, _ high: Float) -> (Float, Float) {
            let middle = (low + high) / 2, half = (high - low) / 2
            let wider = tan(min(atan(half) + margin, 1.45))
            return (middle - wider, middle + wider)
        }
        let (left, right) = widened(rays.x, rays.y), (bottom, top) = widened(rays.z, rays.w)
        var boxes = [(low: SIMD2<Float>, high: SIMD2<Float>)?](repeating: nil, count: 6)
        let steps = 64
        for j in 0...steps {
            for i in 0...steps {
                let ray = SIMD4(left + (right - left) * Float(i) / Float(steps), bottom + (top - bottom) * Float(j) / Float(steps), -1, 0)
                let world = viewToWorld * ray, d = SIMD3(world.x, world.y, world.z), a = abs(d)
                let face = a.x >= a.y && a.x >= a.z ? (d.x > 0 ? 0 : 1) : a.y >= a.z ? (d.y > 0 ? 2 : 3) : (d.z > 0 ? 4 : 5)
                let forward = faces[face].forward, up = faces[face].up, along = simd_dot(d, forward)
                let at = SIMD2(0.5 + 0.5 * simd_dot(d, simd_cross(forward, up)) / along, 0.5 - 0.5 * simd_dot(d, up) / along)
                boxes[face] = boxes[face].map { (simd_min($0.low, at), simd_max($0.high, at)) } ?? (at, at)
            }
        }
        let room = side / 48 + 2
        return boxes.map { box in
            box.map { Region(x0: Int($0.low.x * Float(side)), y0: Int($0.low.y * Float(side)),
                             x1: Int($0.high.x * Float(side)) + 1, y1: Int($0.high.y * Float(side)) + 1).grown(by: room, within: side) }
        }
    }

    /// Moves the grid probe along with the eye. It stands on the corner of a
    /// grid of `cell` nearest the eye, and stays there until the eye is well
    /// into another cell (six tenths of a cell from it, not five, so that an
    /// eye on a boundary does not send it back and forth). Then the old
    /// probe becomes the previous one and the picture fades over to the new,
    /// in `fadeFrames` frames or as fast as the eye crosses a cell.
    func advance(eye: SIMD3<Float>, cell wanted: Float, fixedCell: Bool, fadeFrames: Int) {
        frames += 1
        var resized = false
        if fixedCell {
            resized = cell != wanted
            cell = wanted
        } else if cell == 0 || abs(log2(wanted / cell)) > 0.75 {
            // A cell that follows the camera's distance changes in steps of two, and only once the distance is well past a step.
            cell = exp2(log2(wanted).rounded())
            resized = true
        }
        let nearest = (eye / cell).rounded(.toNearestOrEven) * cell
        defer { lastEye = eye }
        guard let origin else {
            (origin, fade, blending) = (nearest, 1, false)
            return
        }
        if blending {
            let moved = simd_distance(eye, lastEye ?? eye)
            fade += max(1 / Float(max(fadeFrames, 1)), moved / cell)
            if fade >= 1 { (fade, blending) = (1, false) }
        } else if nearest != origin, resized || simd_reduce_max(abs(eye - origin)) > 0.6 * cell {
            previousOrigin = origin
            self.origin = nearest
            slots.swapAt(TexelSplatter.grid, TexelSplatter.previous)
            (fade, blending) = fadeFrames > 0 ? (0, true) : (1, false)
        }
    }

    /// Part of a face to draw: which probe's, which face, into which layer, from where.
    struct Capture {
        let probe: Int
        let face: Int
        let layer: Int
        let key: Key
        let region: Region
    }

    /// What must be drawn before this frame's texels can be put on screen.
    /// `needed` is, per probe and face, the part of the face the view takes
    /// in. A face whose layer was drawn for another origin or setup, or does
    /// not hold all of that part, is drawn again. One that is only behind
    /// the scene's clock is too, except that while two grid probes are
    /// cross-fading they take turns, frame by frame, as in Ebert's
    /// implementation.
    ///
    /// How much of a face is drawn depends on how long it will serve. A grid
    /// probe's face in a scene that stands still serves until the probe
    /// moves, so it is drawn whole, once: its texels are then never drawn
    /// twice, and two drawings of a texel can differ. The eye probe's, and
    /// every face in a scene that moves, will be drawn again before long, so
    /// only the part in view is, with `slack` more texels all round for the
    /// eye probe's when it stays put while the camera turns a little.
    func plan(needed: [[Region?]], origins: [SIMD3<Float>], setup: Setup, moment: Moment, eyeSlack: Int) -> [Capture] {
        let moving = lastMoment != nil && lastMoment != moment
        lastMoment = moment
        let slack = [eyeSlack, moving ? side / 16 : side, moving ? side / 16 : side]
        var captures: [Capture] = []
        for probe in 0..<3 {
            for face in 0..<6 {
                guard let region = needed[probe][face] else { continue }
                let layer = slots[probe] * 6 + face
                let key = Key(origin: origins[probe], setup: setup, moment: moment)
                if let had = captured[layer], had.region.contains(region) {
                    if had.key == key { continue }
                    if had.key.origin == key.origin, had.key.setup == key.setup, blending, probe != TexelSplatter.eye,
                       (frames % 2 == 0) != (probe == TexelSplatter.grid) { continue }
                }
                captures.append(Capture(probe: probe, face: face, layer: layer, key: key, region: region.grown(by: slack[probe], within: side)))
            }
        }
        facesDrawn = captures.count
        return captures
    }

    func didCapture(_ capture: Capture) { captured[capture.layer] = (capture.key, capture.region) }

    /// Copies part of a face out of the art grid it was finished on into its layer.
    /// `coverage` is the scene's colour before the palette, whose alpha is how much of each texel the scene covers.
    func encodeCapture(_ encoder: MTLComputeCommandEncoder, color: MTLTexture, coverage: MTLTexture, depth: MTLTexture, ids faceIDs: MTLTexture,
                       layer: Int, region: Region, border: Int) {
        var capture = (SIMD4(UInt32(region.x0), UInt32(region.y0), UInt32(region.width), UInt32(region.height)), SIMD4(UInt32(border), UInt32(layer), 0, 0))
        encoder.setComputePipelineState(captureKernel)
        encoder.setTexture(color, index: 0)
        encoder.setTexture(depth, index: 1)
        encoder.setTexture(faceIDs, index: 2)
        encoder.setTexture(colors, index: 3)
        encoder.setTexture(depths, index: 4)
        encoder.setTexture(ids, index: 5)
        encoder.setTexture(coverage, index: 6)
        encoder.setBytes(&capture, length: 2 * MemoryLayout<SIMD4<UInt32>>.stride, index: 0)
        let width = captureKernel.threadExecutionWidth
        encoder.dispatchThreads(MTLSize(width: region.width, height: region.height, depth: 1),
                                threadsPerThreadgroup: MTLSize(width: width, height: captureKernel.maxTotalThreadsPerThreadgroup / width, depth: 1))
    }

    private func screenTextures(width: Int, height: Int) -> (color: MTLTexture, depth: MTLTexture)? {
        if let screen, screen.color.width == width, screen.color.height == height { return screen }
        func texture(_ format: MTLPixelFormat) -> MTLTexture? {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
            descriptor.usage = [.renderTarget, .shaderRead]
            descriptor.storageMode = .private
            return device.makeTexture(descriptor: descriptor)
        }
        guard let color = texture(Renderer.colorFormat), let depth = texture(.depth32Float) else { return nil }
        screen = (color, depth)
        return screen
    }

    /// Encodes the passes that put the probes' texels on `target`: list the
    /// texels in view, draw the backdrop and then a quad for each against a
    /// depth buffer, and copy the picture over. `frame` comes with the
    /// camera's part filled in; `sky` is given when the sky is to be drawn
    /// smooth, for each screen pixel, where the probes show nothing.
    func encodeSplat(into commands: MTLCommandBuffer, frame given: TexelFrame, masks: [UInt32], origins: [SIMD3<Float>],
                     options: TexelOptions, sky: SkyUniforms?, target: MTLTexture) -> Bool {
        guard let colors, let depths, let ids, let visible,
              let screen = screenTextures(width: target.width, height: target.height) else { return false }
        var frame = given
        frame.origins = (SIMD4(origins[0], 0), SIMD4(origins[1], 0), SIMD4(origins[2], 0))
        frame.masks = SIMD4(masks[0], masks[1], masks[2], UInt32(options.eyeProbe ? TexelSplatter.eye : TexelSplatter.grid))
        frame.slots = SIMD4(UInt32(slots[0]), UInt32(slots[1]), UInt32(slots[2]), 0)
        frame.side = UInt32(side)
        frame.capacity = UInt32(capacity)
        frame.fade = blending ? fade : 1
        frame.expansion = TexelSplatter.expansion
        frame.edgeStep = TexelSplatter.edgeStep / Float(side)
        frame.eyeBias = TexelSplatter.eyeBias
        frame.flags = (options.showProbes ? 1 : 0) | (sky != nil ? 2 : 0)
        // Per layer, the part of its face that holds texels: x0, y0, x1, y1.
        var regions = captured.map { $0.map { SIMD4(UInt32($0.region.x0), UInt32($0.region.y0), UInt32($0.region.x1), UInt32($0.region.y1)) } ?? .zero }
        let regionBytes = regions.count * MemoryLayout<SIMD4<UInt32>>.stride
        var sky = sky ?? SkyUniforms()
        let frameBytes = MemoryLayout<TexelFrame>.stride

        guard let compute = commands.makeComputeCommandEncoder() else { return false }
        compute.setComputePipelineState(resetKernel)
        compute.setBuffer(drawArguments, offset: 0, index: 0)
        compute.dispatchThreads(MTLSize(width: 1, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1))
        compute.setComputePipelineState(cullKernel)
        compute.setTexture(depths, index: 0)
        compute.setTexture(ids, index: 1)
        compute.setBuffer(visible, offset: 0, index: 0)
        compute.setBuffer(drawArguments, offset: 0, index: 1)
        compute.setBytes(&frame, length: frameBytes, index: 2)
        compute.setBytes(&regions, length: regionBytes, index: 4)
        let width = cullKernel.threadExecutionWidth
        for probe in 0..<3 {
            for face in 0..<6 where masks[probe] & (1 << UInt32(face)) != 0 {
                guard let region = captured[slots[probe] * 6 + face]?.region else { continue }
                var which = SIMD2(UInt32(probe), UInt32(face))
                compute.setBytes(&which, length: MemoryLayout<SIMD2<UInt32>>.stride, index: 3)
                compute.dispatchThreads(MTLSize(width: region.width, height: region.height, depth: 1),
                                        threadsPerThreadgroup: MTLSize(width: width, height: cullKernel.maxTotalThreadsPerThreadgroup / width, depth: 1))
            }
        }
        compute.setComputePipelineState(clampKernel)
        compute.setBuffer(drawArguments, offset: 0, index: 0)
        compute.setBytes(&frame, length: frameBytes, index: 1)
        compute.dispatchThreads(MTLSize(width: 1, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1))
        compute.endEncoding()

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = screen.color
        pass.colorAttachments[0].loadAction = .dontCare         // the backdrop covers every pixel
        pass.colorAttachments[0].storeAction = .store
        pass.depthAttachment.texture = screen.depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 0
        pass.depthAttachment.storeAction = .dontCare
        guard let render = commands.makeRenderCommandEncoder(descriptor: pass) else { return false }
        render.setDepthStencilState(depthState)
        render.setCullMode(.none)
        render.setFragmentBytes(&frame, length: frameBytes, index: 1)
        render.setFragmentBytes(&sky, length: MemoryLayout<SkyUniforms>.stride, index: 2)
        render.setFragmentBytes(&regions, length: regionBytes, index: 3)
        render.setFragmentTexture(colors, index: 0)
        render.setRenderPipelineState(backdropPipeline)
        render.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        render.setRenderPipelineState(quadPipeline)
        render.setVertexBuffer(visible, offset: 0, index: 0)
        render.setVertexBytes(&frame, length: frameBytes, index: 1)
        render.setVertexTexture(depths, index: 0)
        render.drawPrimitives(type: .triangle, indirectBuffer: drawArguments, indirectBufferOffset: 0)
        render.endEncoding()

        guard let blit = commands.makeBlitCommandEncoder() else { return false }
        blit.copy(from: screen.color, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                  sourceSize: MTLSize(width: target.width, height: target.height, depth: 1),
                  to: target, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
        blit.endEncoding()
        return true
    }
}
