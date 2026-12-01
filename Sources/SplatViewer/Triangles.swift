import Foundation
import Metal
import simd

/// Must match `TriangleCorner` in Triangles.metal.
struct TriangleCorner {
    var point: UInt32
    var color: UInt32
    var uv: SIMD2<Float>
    var face: UInt32
    var glow: Float
    var sheen: Float
    var bounce: UInt32
}

/// Must match `TriangleBounce` in Triangles.metal.
struct TriangleBounce {
    var toWorld: simd_float4x4
    var origin: SIMD4<Float>
    var sun: SIMD4<Float>
    var side: UInt32
    var triangles: UInt32
    var step: UInt32
    var add: UInt32
}

/// Must match `TriangleFrame` in Triangles.metal.
struct TriangleFrame {
    var viewToWorld = matrix_identity_float4x4
    var light = SIMD4<Float>.zero
    var background = SIMD4<Float>.zero
    var size = SIMD2<Float>.zero
    var shift = SIMD2<Float>.zero
    var focal: Float = 1
    var stretch: Float = 1
    var ortho: Float = 0
    var near: Float = 0.01
    var far: Float = 1
    var time: Float = 0
    var depthNear: Float = 0
    var depthFar: Float = 1
    var show: UInt32 = 0
    var flags: UInt32 = 0          // 1: sheen (TRIANGLE_SHEEN); 2: the backdrop is the sky (TRIANGLE_SKY)
}

/// Must match `TriangleInstance` in Triangles.metal.
struct TriangleInstance {
    var modelView: simd_float4x4
    var normal0 = SIMD4<Float>(1, 0, 0, 0)
    var normal1 = SIMD4<Float>(0, 1, 0, 0)
    var normal2 = SIMD4<Float>(0, 0, 1, 0)
    var flags: UInt32 = 0          // 1: smooth normals (TRIANGLE_SMOOTH)
    var index: UInt32 = 0
    var pad0: UInt32 = 0, pad1: UInt32 = 0
}

/// Must match `TriangleMaterial` in Triangles.metal.
struct TriangleMaterial {
    var cutoff: Float = 0
    var textured: UInt32 = 0
    var blended: UInt32 = 0
    var pad: UInt32 = 0
}

/// A mesh as the triangle pipeline draws it: every face's three corners in
/// one buffer, in runs of faces that are drawn alike.
struct TriangleMesh {
    /// Faces that share a texture and a way of being drawn: one draw call.
    struct Run {
        var first: Int              // its first corner
        var count: Int              // corners: three to a face
        var texture: Int            // which of the mesh's textures, or -1 for none
        var cutoff: Float           // a cut-out texture's alpha threshold, 0 for none
        var blended: Bool           // see-through: drawn after everything solid, mixed over it
        var textureAlpha: Bool      // and its texture's alpha thins it further
        var casts: Bool             // whether it stops light
    }
    var corners: MTLBuffer
    var runs: [Run]
    var textures: [MTLTexture]
    var samplers: [MTLSamplerState]
    var doubleSided: Bool
    var triangles: Int
}

/// The triangle pipeline (`--pipeline triangles`): the scene's meshes drawn
/// by the GPU's rasteriser, with no splats. It fills the art grid with what
/// the deferred pipeline's rasteriser fills it with (each pixel's own colour,
/// depth and normal), and makes the sun's and the lamps' shadow maps from the
/// same triangles, so that everything after it (the pass that lights and
/// outlines the pixels, the sky, fog, the palette, the present) is shared
/// between the two and the pictures differ only in how the surfaces were
/// drawn. See Triangles.metal.
final class TriangleRasteriser {
    /// One instance of one mesh, as posed for this frame.
    struct Draw {
        var mesh: Int
        var positions: MTLBuffer        // the mesh's vertices where the bones have carried them
        var normals: MTLBuffer
        var transform: simd_float4x4    // model to world
        var index: Int                  // its place among the scene's instances
    }

    /// Where a frame is drawn: the art grid's textures, which the passes after this one read.
    struct Targets {
        var color: MTLTexture
        var depth: MTLTexture
        var normal: MTLTexture
        var ids: MTLTexture
        var width: Int                  // the part of them drawn into
        var height: Int
    }

    static let colorFormats: [MTLPixelFormat] = [.rgba16Float, GBuffer.depthFormat, GBuffer.normalFormat, .rgba32Uint]
    static let shadowSide = 1024        // as the splats' map
    static let lampSide = 128           // a lamp's octahedral map, as the splats'
    static let lampFaceSide = 128       // and a face of the cube it is read from
    static let mostLampShadows = 8

    private let device: MTLDevice
    private let library: MTLLibrary
    private var surfacePipelines: [Int: (solid: MTLRenderPipelineState, glass: MTLRenderPipelineState)] = [:]     // by samples to a pixel
    private let shadowPipeline: MTLRenderPipelineState
    private let cutoutShadowPipeline: MTLRenderPipelineState
    private let lampPipeline: MTLRenderPipelineState
    private let shadowResolveKernel: MTLComputePipelineState
    private let lampResolveKernel: MTLComputePipelineState
    private let lampBlurKernel: MTLComputePipelineState
    private let bounceKernel: MTLComputePipelineState
    private let writeDepth: MTLDepthStencilState
    private let testDepth: MTLDepthStencilState
    private let white: MTLTexture
    private let plainSampler: MTLSamplerState

    private(set) var meshes: [TriangleMesh] = []
    /// Triangles drawn onto the grid last frame, over all instances.
    private(set) var trianglesDrawn = 0

    private var depthTexture: MTLTexture?           // the grid's depth buffer
    private var sampled: [MTLTexture] = []          // with several samples to a pixel: the grid's four targets and a depth buffer, holding them all
    /// The scene as drawn with several samples to a pixel, if this frame
    /// drew it so: every sample's colour, depth and normal.
    private(set) var samplesDrawn: (color: MTLTexture, depth: MTLTexture, normal: MTLTexture)?
    // The sun's map: the depth buffer it is drawn into, and the distances read out of it.
    private var shadowDepth: MTLTexture?
    private var shadowBuffer: MTLBuffer?
    private var noGlass: MTLBuffer?                 // a glass map that says there is no glass anywhere
    private var shadowMadeFor: (scene: Int, light: SIMD3<Float>, center: SIMD3<Float>, radius: Float)?
    private var toLight = matrix_identity_float4x4  // the world to the map's space
    private var shadowBias: Float = 0
    // The lamps' maps.
    private var lampFaces: MTLTexture?
    private var lampFaceDepth: MTLTexture?
    private var lampDepths: MTLBuffer?
    private var lampMoments: MTLBuffer?
    private var lampsMadeFor: (scene: Int, places: [SIMD4<Float>])?

    /// The sun's shadow map as the shading passes read it, if this frame has one.
    private(set) var sunMap: (toLight: simd_float4x4, bias: Float, shadow: MTLBuffer, glass: MTLBuffer)?
    /// The lamps' shadow maps, if this frame has them.
    private(set) var lampMaps: (casting: UInt32, side: UInt32, moments: MTLBuffer)?
    /// The bounce-light probes, if this frame has them.
    private(set) var bounce: (origin: SIMD4<Float>, side: UInt32, probes: MTLBuffer)?
    private var probeBuffer: MTLBuffer?
    private var bounceMadeFor: (scene: Int, light: SIMD3<Float>, origin: SIMD4<Float>)?

    init(device: MTLDevice, library: MTLLibrary) throws {
        self.device = device
        self.library = library
        func function(_ name: String) throws -> MTLFunction {
            guard let function = library.makeFunction(name: name) else { throw LoadError("Shader function \(name) is missing.") }
            return function
        }
        func shadow(cutout: Bool) throws -> MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = try function("triangleShadowVertex")
            descriptor.fragmentFunction = cutout ? try function("triangleShadowFragment") : nil
            descriptor.depthAttachmentPixelFormat = .depth32Float
            return try device.makeRenderPipelineState(descriptor: descriptor)
        }
        shadowPipeline = try shadow(cutout: false)
        cutoutShadowPipeline = try shadow(cutout: true)
        let lamp = MTLRenderPipelineDescriptor()
        lamp.vertexFunction = try function("triangleLampVertex")
        lamp.fragmentFunction = try function("triangleLampFragment")
        lamp.colorAttachments[0].pixelFormat = .r32Float
        lamp.depthAttachmentPixelFormat = .depth32Float
        lamp.inputPrimitiveTopology = .triangle         // each instance of a draw goes to a layer of its own
        lampPipeline = try device.makeRenderPipelineState(descriptor: lamp)
        shadowResolveKernel = try device.makeComputePipelineState(function: function("triangleShadowResolve"))
        lampResolveKernel = try device.makeComputePipelineState(function: function("triangleLampResolve"))
        lampBlurKernel = try device.makeComputePipelineState(function: function("lampShadowBlur"))
        bounceKernel = try device.makeComputePipelineState(function: function("triangleBounce"))

        let depth = MTLDepthStencilDescriptor()
        depth.depthCompareFunction = .less
        depth.isDepthWriteEnabled = true
        let test = MTLDepthStencilDescriptor()
        test.depthCompareFunction = .less
        test.isDepthWriteEnabled = false
        let pixel = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        let sampler = MTLSamplerDescriptor()
        guard let writeDepth = device.makeDepthStencilState(descriptor: depth), let testDepth = device.makeDepthStencilState(descriptor: test),
              let white = device.makeTexture(descriptor: pixel), let plainSampler = device.makeSamplerState(descriptor: sampler) else {
            throw LoadError("Could not set up the triangle pipeline.")
        }
        var texel: [UInt8] = [255, 255, 255, 255]
        white.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &texel, bytesPerRow: 4)
        (self.writeDepth, self.testDepth, self.white, self.plainSampler) = (writeDepth, testDepth, white, plainSampler)
    }

    /// The pipelines that draw onto the grid, for a number of samples to a
    /// pixel: four targets and a depth buffer. See-through faces are mixed
    /// over the colour and leave the rest as the solid ones made it.
    private func surfacePipelines(samples: Int) -> (solid: MTLRenderPipelineState, glass: MTLRenderPipelineState)? {
        if let made = surfacePipelines[samples] { return made }
        func surface(glass: Bool) -> MTLRenderPipelineState? {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "triangleVertex")
            descriptor.fragmentFunction = library.makeFunction(name: "triangleFragment")
            for (index, format) in TriangleRasteriser.colorFormats.enumerated() {
                descriptor.colorAttachments[index].pixelFormat = format
                if glass && index > 0 { descriptor.colorAttachments[index].writeMask = [] }
            }
            if glass, let color = descriptor.colorAttachments[0] {
                color.isBlendingEnabled = true
                (color.sourceRGBBlendFactor, color.destinationRGBBlendFactor) = (.sourceAlpha, .oneMinusSourceAlpha)
                (color.sourceAlphaBlendFactor, color.destinationAlphaBlendFactor) = (.one, .oneMinusSourceAlpha)
            }
            descriptor.depthAttachmentPixelFormat = .depth32Float
            descriptor.rasterSampleCount = samples
            return try? device.makeRenderPipelineState(descriptor: descriptor)
        }
        guard let solid = surface(glass: false), let glass = surface(glass: true) else { return nil }
        surfacePipelines[samples] = (solid, glass)
        return (solid, glass)
    }

    // MARK: The meshes

    /// Takes the scene's meshes: uploads each as corners in runs, and its textures.
    func setMeshes(_ models: [(mesh: SkinnedMesh, doubleSided: Bool)]) throws {
        meshes = try models.map { try upload($0.mesh, doubleSided: $0.doubleSided) }
        shadowMadeFor = nil
        lampsMadeFor = nil
        bounceMadeFor = nil
    }

    private func upload(_ mesh: SkinnedMesh, doubleSided: Bool) throws -> TriangleMesh {
        // How each face is drawn, and the faces sorted so that those drawn
        // alike are together: solid ones first, see-through ones last.
        struct Kind: Hashable, Comparable {
            var blended: Bool
            var texture: Int
            var cutoff: Float
            var textureAlpha: Bool
            var casts: Bool
            var order: [Float] { [blended ? 1 : 0, Float(texture), cutoff, textureAlpha ? 1 : 0, casts ? 1 : 0] }
            static func < (a: Kind, b: Kind) -> Bool { a.order.lexicographicallyPrecedes(b.order) }
        }
        func kind(of face: Int) -> Kind {
            let triangle = mesh.triangles[face]
            let which = face < mesh.faceTextures.count ? Int(mesh.faceTextures[face]) : -1
            let textured = mesh.textures.indices.contains(which) && Int(triangle.max()) < mesh.uvs.count
            let opacity = face < mesh.opacities.count ? mesh.opacities[face] : 1
            var kind = Kind(blended: opacity < 0.999, texture: textured ? which : -1, cutoff: 0, textureAlpha: false, casts: opacity >= 0.4)
            if textured {
                switch mesh.textures[which].alpha {
                case .opaque: break
                case .mask(let cutoff): kind.cutoff = cutoff
                case .blend: (kind.blended, kind.textureAlpha) = (true, true)
                }
            }
            return kind
        }
        // A face's colour as a whole, for the light it throws back: its
        // corners' average, times its texture's (the one texel of the
        // texture's last mipmap).
        func whole(_ face: Int, _ kind: Kind) -> UInt32 {
            let triangle = mesh.triangles[face]
            var rgb = simd_clamp((mesh.colors[Int(triangle.x)] + mesh.colors[Int(triangle.y)] + mesh.colors[Int(triangle.z)]) / 3, .zero, SIMD3(repeating: 1))
            var alpha = min(max(face < mesh.opacities.count ? mesh.opacities[face] : 1, 0), 1)
            if kind.texture >= 0, let texel = mesh.textures[kind.texture].levels.last?.texels, texel.count >= 4 {
                rgb = SRGB.encode(SRGB.decode(rgb) * SIMD3(SRGB.decodeTable[Int(texel[0])], SRGB.decodeTable[Int(texel[1])], SRGB.decodeTable[Int(texel[2])]))
                if kind.textureAlpha || kind.cutoff > 0 { alpha *= Float(texel[3]) / 255 }
            }
            let bytes = SIMD4<UInt32>(SIMD4<Float>(rgb, alpha) * 255 + 0.5)
            return bytes.x | bytes.y << 8 | bytes.z << 16 | bytes.w << 24
        }
        let kinds = mesh.triangles.indices.map(kind)
        let order = mesh.triangles.indices.sorted { kinds[$0] != kinds[$1] ? kinds[$0] < kinds[$1] : $0 < $1 }
        var corners: [TriangleCorner] = []
        corners.reserveCapacity(order.count * 3)
        var runs: [TriangleMesh.Run] = []
        var last: Kind?
        for face in order {
            let kind = kinds[face], triangle = mesh.triangles[face]
            if kind != last {
                runs.append(TriangleMesh.Run(first: corners.count, count: 0, texture: kind.texture, cutoff: kind.cutoff,
                                             blended: kind.blended, textureAlpha: kind.textureAlpha, casts: kind.casts))
                last = kind
            }
            let opacity = min(max(face < mesh.opacities.count ? mesh.opacities[face] : 1, 0), 1)
            let glow = min(max(face < mesh.glows.count ? mesh.glows[face] : 0, 0), 1)
            let sheen = min(max(face < mesh.sheens.count ? mesh.sheens[face] : 0, 0), 1)
            let bounce = whole(face, kind)
            for vertex in [triangle.x, triangle.y, triangle.z] {
                let rgb = simd_clamp(mesh.colors[Int(vertex)], .zero, SIMD3(repeating: 1))
                let bytes = SIMD4<UInt32>(SIMD4<Float>(rgb, opacity) * 255 + 0.5)
                corners.append(TriangleCorner(point: vertex, color: bytes.x | bytes.y << 8 | bytes.z << 16 | bytes.w << 24,
                                              uv: Int(vertex) < mesh.uvs.count ? mesh.uvs[Int(vertex)] : .zero,
                                              face: UInt32(face), glow: glow, sheen: sheen, bounce: bounce))
            }
            runs[runs.count - 1].count += 3
        }
        // The faces that close its gaps (see `SkinnedMesh.backing`): solid
        // and plain, their vertices after the mesh's own. They go with the
        // first run if that is solid and plain too, which it is unless
        // every face of the mesh is textured or see-through.
        let backing = mesh.backing
        if !backing.triangles.isEmpty {
            let plain = Kind(blended: false, texture: -1, cutoff: 0, textureAlpha: false, casts: true)
            var added: [TriangleCorner] = []
            for (index, triangle) in backing.triangles.enumerated() {
                for vertex in [triangle.x, triangle.y, triangle.z] {
                    let rgb = simd_clamp(backing.colors[Int(vertex)], .zero, SIMD3(repeating: 1))
                    let bytes = SIMD4<UInt32>(SIMD4<Float>(rgb, 1) * 255 + 0.5)
                    let color = bytes.x | bytes.y << 8 | bytes.z << 16 | bytes.w << 24
                    // (They throw back no light: the surface over them does that.)
                    added.append(TriangleCorner(point: UInt32(mesh.positions.count) + vertex, color: color, uv: .zero,
                                                face: UInt32(mesh.triangles.count + index), glow: 0, sheen: 0, bounce: 0))
                }
            }
            if let first = order.first, kinds[first] == plain {
                corners.insert(contentsOf: added, at: 0)
                for index in runs.indices { runs[index].first += added.count }
                (runs[0].first, runs[0].count) = (0, runs[0].count + added.count)
            } else {
                runs.insert(TriangleMesh.Run(first: 0, count: added.count, texture: -1, cutoff: 0, blended: false, textureAlpha: false, casts: true), at: 0)
                corners.insert(contentsOf: added, at: 0)
                for index in runs.indices.dropFirst() { runs[index].first += added.count }
            }
        }
        guard !corners.isEmpty, let buffer = corners.withUnsafeBytes({
            device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared)
        }) else { throw LoadError("Could not allocate GPU memory for a mesh's triangles.") }

        // Its textures, with the mipmaps the mesh already carries (averaged
        // as light), stored as sRGB so that a sample comes back as light.
        var textures: [MTLTexture] = [], samplers: [MTLSamplerState] = []
        for image in mesh.textures {
            guard let base = image.levels.first else { throw LoadError("A mesh's texture is empty.") }
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm_srgb, width: base.width, height: base.height, mipmapped: false)
            descriptor.mipmapLevelCount = image.levels.count
            let sampler = MTLSamplerDescriptor()
            (sampler.minFilter, sampler.magFilter, sampler.mipFilter) = (.linear, .linear, .linear)
            func mode(_ wrap: MeshTexture.Wrap) -> MTLSamplerAddressMode {
                switch wrap {
                case .repeat: return .repeat
                case .clamp: return .clampToEdge
                case .mirror: return .mirrorRepeat
                }
            }
            (sampler.sAddressMode, sampler.tAddressMode) = (mode(image.wrap.s), mode(image.wrap.t))
            guard let texture = device.makeTexture(descriptor: descriptor), let state = device.makeSamplerState(descriptor: sampler) else {
                throw LoadError("Could not allocate GPU memory for a mesh's texture.")
            }
            for (level, pixels) in image.levels.enumerated() {
                pixels.texels.withUnsafeBytes {
                    texture.replace(region: MTLRegionMake2D(0, 0, pixels.width, pixels.height), mipmapLevel: level,
                                    withBytes: $0.baseAddress!, bytesPerRow: pixels.width * 4)
                }
            }
            textures.append(texture)
            samplers.append(state)
        }
        return TriangleMesh(corners: buffer, runs: runs, textures: textures, samplers: samplers, doubleSided: doubleSided, triangles: corners.count / 3)
    }

    // MARK: A frame

    private func texture(_ format: MTLPixelFormat, width: Int, height: Int, layers: Int = 1, samples: Int = 1) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
        if layers > 1 {
            descriptor.textureType = .type2DArray
            descriptor.arrayLength = layers
        }
        if samples > 1 {
            descriptor.textureType = .type2DMultisample
            descriptor.sampleCount = samples
        }
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        return device.makeTexture(descriptor: descriptor)
    }

    /// Binds what a run's fragments read, and draws it.
    private func draw(_ run: TriangleMesh.Run, of mesh: TriangleMesh, with render: MTLRenderCommandEncoder, cutoff: Float? = nil, instances: Int = 1) {
        var material = TriangleMaterial(cutoff: cutoff ?? run.cutoff, textured: run.texture >= 0 ? 1 : 0, blended: run.textureAlpha ? 1 : 0)
        // (In the shadow passes a see-through face with enough to it stops the light like a cut-out.)
        if cutoff != nil && run.blended { material.blended = 1 }
        render.setFragmentBytes(&material, length: MemoryLayout<TriangleMaterial>.stride, index: 5)
        render.setFragmentTexture(run.texture >= 0 ? mesh.textures[run.texture] : white, index: 0)
        render.setFragmentSamplerState(run.texture >= 0 ? mesh.samplers[run.texture] : plainSampler, index: 0)
        render.drawPrimitives(type: .triangle, vertexStart: run.first, vertexCount: run.count, instanceCount: instances)
    }

    /// Encodes the frame's render passes into `commands`: the shadow maps
    /// that are wanted and out of date, then the scene onto the grid.
    /// `sun` is the direction towards the sun and the sphere round the
    /// scene, which its map and the probes have to take in; `shadows` says
    /// whether the sun's map is wanted and `probes` how many bounce-light
    /// probes along each edge of their grid, 0 for none. `lamps` are the
    /// lamps that cast shadows, as places in the world with their ranges.
    /// `uniforms` are the frame's own, for the pass that blurs the lamps' maps.
    /// `samples` is how many samples to a pixel the scene is drawn with a
    /// second time, when that is more than one (see takeNearer).
    func encode(into commands: MTLCommandBuffer, targets: Targets, frame: TriangleFrame, sky: SkyUniforms, view: simd_float4x4,
                draws: [Draw], smooth: Bool, cullBack: Bool, samples: Int, scene: Int,
                sun: (towards: SIMD3<Float>, center: SIMD3<Float>, radius: Float), shadows: Bool, probes: Int,
                lamps: [SIMD4<Float>], uniforms: Uniforms) -> Bool {
        let draws = draws.filter { meshes.indices.contains($0.mesh) }
        sunMap = nil
        lampMaps = nil
        bounce = nil
        if shadows, !encodeSunMap(into: commands, draws: draws, scene: scene, sun: sun, view: view) { return false }
        if probes > 0, !encodeBounce(into: commands, draws: draws, scene: scene, sun: sun, side: probes) { return false }
        if !lamps.isEmpty, !encodeLampMaps(into: commands, draws: draws, scene: scene, lamps: lamps, uniforms: uniforms) { return false }

        // The grid's own depth buffer, the size of its textures. With several
        // samples to a pixel the scene is drawn a second time into textures
        // that hold them all, for the pass that looks among them for what
        // the pixels' centres missed (see takeNearer).
        let samples = device.supportsTextureSampleCount(samples) ? samples : 1
        let width = targets.color.width, height = targets.color.height
        if depthTexture?.width != width || depthTexture?.height != height {
            depthTexture = texture(.depth32Float, width: width, height: height)
            sampled = []
        }
        if samples > 1, sampled.first?.sampleCount != samples {
            sampled = (TriangleRasteriser.colorFormats + [.depth32Float]).compactMap { texture($0, width: width, height: height, samples: samples) }
        }
        guard let depthTexture, samples == 1 || sampled.count == 5 else { return false }
        samplesDrawn = nil
        var frame = frame, sky = sky
        let background = frame.background
        let clears = [MTLClearColor(red: Double(background.x), green: Double(background.y), blue: Double(background.z), alpha: 0),
                      MTLClearColor(red: .infinity, green: 0, blue: 0, alpha: 0),
                      MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0), MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)]
        func drawScene(onto colors: [MTLTexture], depth: MTLTexture, samples: Int) -> Bool {
            guard let pipelines = surfacePipelines(samples: samples) else { return false }
            let pass = MTLRenderPassDescriptor()
            for (index, target) in colors.enumerated() {
                pass.colorAttachments[index].texture = target
                pass.colorAttachments[index].loadAction = .clear
                pass.colorAttachments[index].clearColor = clears[index]
                pass.colorAttachments[index].storeAction = .store
            }
            pass.depthAttachment.texture = depth
            pass.depthAttachment.loadAction = .clear
            pass.depthAttachment.clearDepth = 1
            pass.depthAttachment.storeAction = .dontCare
            guard let render = commands.makeRenderCommandEncoder(descriptor: pass) else { return false }
            render.setViewport(MTLViewport(originX: 0, originY: 0, width: Double(targets.width), height: Double(targets.height), znear: 0, zfar: 1))
            render.setScissorRect(MTLScissorRect(x: 0, y: 0, width: min(targets.width, width), height: min(targets.height, height)))
            render.setFrontFacing(.counterClockwise)
            render.setVertexBytes(&frame, length: MemoryLayout<TriangleFrame>.stride, index: 3)
            render.setFragmentBytes(&frame, length: MemoryLayout<TriangleFrame>.stride, index: 3)
            render.setFragmentBytes(&sky, length: MemoryLayout<SkyUniforms>.stride, index: 6)
            trianglesDrawn = 0
            // Everything solid, then everything see-through over it.
            for glass in [false, true] {
                render.setRenderPipelineState(glass ? pipelines.glass : pipelines.solid)
                render.setDepthStencilState(glass ? testDepth : writeDepth)
                for item in draws {
                    let mesh = meshes[item.mesh]
                    let runs = mesh.runs.filter { $0.blended == glass }
                    if runs.isEmpty { continue }
                    let modelView = view * item.transform
                    // Normals go by the inverse transpose, so that a squashed instance's still stand off its surface.
                    let normal = modelView.linear.inverse.transpose
                    var instance = TriangleInstance(modelView: modelView, normal0: SIMD4(normal.columns.0, 0), normal1: SIMD4(normal.columns.1, 0),
                                                    normal2: SIMD4(normal.columns.2, 0), flags: smooth ? 1 : 0, index: UInt32(item.index))
                    render.setVertexBuffer(mesh.corners, offset: 0, index: 0)
                    render.setVertexBuffer(item.positions, offset: 0, index: 1)
                    render.setVertexBuffer(item.normals, offset: 0, index: 2)
                    render.setVertexBytes(&instance, length: MemoryLayout<TriangleInstance>.stride, index: 4)
                    render.setFragmentBytes(&instance, length: MemoryLayout<TriangleInstance>.stride, index: 4)
                    render.setCullMode(mesh.doubleSided || !cullBack || glass ? .none : .back)
                    for run in runs { draw(run, of: mesh, with: render) }
                    trianglesDrawn += runs.reduce(0) { $0 + $1.count } / 3
                }
            }
            render.endEncoding()
            return true
        }
        guard drawScene(onto: [targets.color, targets.depth, targets.normal, targets.ids], depth: depthTexture, samples: 1) else { return false }
        if samples > 1 {
            guard drawScene(onto: Array(sampled.prefix(4)), depth: sampled[4], samples: samples) else { return false }
            samplesDrawn = (sampled[0], sampled[1], sampled[2])
        }
        return true
    }

    /// The sun's map: the scene's casters drawn from the sun into a depth
    /// buffer, and that read into the buffer of distances the shading passes
    /// look up. It holds nothing of the camera, so it is made again only
    /// when the scene or the sun has moved.
    private func encodeSunMap(into commands: MTLCommandBuffer, draws: [Draw], scene: Int,
                              sun: (towards: SIMD3<Float>, center: SIMD3<Float>, radius: Float), view: simd_float4x4) -> Bool {
        let side = TriangleRasteriser.shadowSide
        if shadowDepth == nil { shadowDepth = texture(.depth32Float, width: side, height: side) }
        if shadowBuffer == nil { shadowBuffer = device.makeBuffer(length: side * side * 4, options: .storageModePrivate) }
        if noGlass == nil {
            noGlass = device.makeBuffer(length: side * side * 4, options: .storageModeShared)
            noGlass.map { memset($0.contents(), 0xff, $0.length) }
        }
        guard let shadowDepth, let shadowBuffer, let noGlass else { return false }
        defer { sunMap = (toLight * view.inverse, shadowBias, shadowBuffer, noGlass) }
        if let made = shadowMadeFor, made.scene == scene, made.light == sun.towards, made.center == sun.center, made.radius == sun.radius { return true }
        shadowMadeFor = (scene, sun.towards, sun.center, sun.radius)
        // Looking along the sunlight at the scene's bounding sphere: x and y
        // in texels across the map, z the distance from the sphere's sunward side.
        let towards = sun.towards, center = sun.center, radius = sun.radius
        let across = simd_normalize(simd_cross(abs(towards.y) > 0.95 ? SIMD3<Float>(1, 0, 0) : SIMD3<Float>(0, 1, 0), towards))
        let up = simd_cross(towards, across)
        let texels = Float(side) / (2 * radius)
        toLight = simd_float4x4(rows: [SIMD4(across * texels, -simd_dot(across, center) * texels + Float(side) / 2),
                                       SIMD4(up * texels, -simd_dot(up, center) * texels + Float(side) / 2),
                                       SIMD4(-towards, simd_dot(towards, center) + radius),
                                       SIMD4(0, 0, 0, 1)])
        shadowBias = 3 / texels

        let pass = MTLRenderPassDescriptor()
        pass.depthAttachment.texture = shadowDepth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 1
        pass.depthAttachment.storeAction = .store
        guard let render = commands.makeRenderCommandEncoder(descriptor: pass) else { return false }
        render.setDepthStencilState(writeDepth)
        render.setCullMode(.none)
        render.setDepthClipMode(.clamp)
        var map = SIMD2<Float>(Float(side), 2 * radius)
        render.setVertexBytes(&map, length: MemoryLayout<SIMD2<Float>>.stride, index: 3)
        for item in draws {
            let mesh = meshes[item.mesh]
            var instance = TriangleInstance(modelView: toLight * item.transform)
            render.setVertexBuffer(mesh.corners, offset: 0, index: 0)
            render.setVertexBuffer(item.positions, offset: 0, index: 1)
            render.setVertexBytes(&instance, length: MemoryLayout<TriangleInstance>.stride, index: 4)
            for run in mesh.runs where run.casts {
                // Faces with holes need their texture read; the rest only their depth.
                let holed = run.cutoff > 0 || run.textureAlpha
                render.setRenderPipelineState(holed ? cutoutShadowPipeline : shadowPipeline)
                if holed {
                    draw(run, of: mesh, with: render, cutoff: run.textureAlpha ? 0.4 : run.cutoff)
                } else {
                    render.drawPrimitives(type: .triangle, vertexStart: run.first, vertexCount: run.count)
                }
            }
        }
        render.endEncoding()
        guard let compute = commands.makeComputeCommandEncoder() else { return false }
        compute.setComputePipelineState(shadowResolveKernel)
        compute.setTexture(shadowDepth, index: 0)
        compute.setBuffer(shadowBuffer, offset: 0, index: 0)
        compute.setBytes(&map, length: MemoryLayout<SIMD2<Float>>.stride, index: 1)
        let width = shadowResolveKernel.threadExecutionWidth
        compute.dispatchThreads(MTLSize(width: side, height: side, depth: 1),
                                threadsPerThreadgroup: MTLSize(width: width, height: shadowResolveKernel.maxTotalThreadsPerThreadgroup / width, depth: 1))
        compute.endEncoding()
        return true
    }

    /// The bounce-light probes: the light the scene's faces throw back,
    /// gathered at each probe of a grid over the scene's sphere. Like the
    /// sun's map they hold nothing of the camera.
    private func encodeBounce(into commands: MTLCommandBuffer, draws: [Draw], scene: Int,
                              sun: (towards: SIMD3<Float>, center: SIMD3<Float>, radius: Float), side: Int) -> Bool {
        let count = side * side * side
        if probeBuffer?.length != count * 9 * 16 { probeBuffer = device.makeBuffer(length: count * 9 * 16, options: .storageModePrivate) }
        guard let probeBuffer else { return false }
        let origin = SIMD4(sun.center - sun.radius, 2 * sun.radius / Float(side))
        defer { bounce = (origin, UInt32(side), probeBuffer) }
        if let made = bounceMadeFor, made.scene == scene, made.light == sun.towards, made.origin == origin { return true }
        bounceMadeFor = (scene, sun.towards, origin)
        guard let compute = commands.makeComputeCommandEncoder() else { return false }
        // About as many patches as the splats' probes sample splats.
        let total = draws.reduce(0) { $0 + meshes[$1.mesh].triangles }
        let step = max(1, total / 65_536)
        compute.setComputePipelineState(bounceKernel)
        compute.setBuffer(probeBuffer, offset: 0, index: 2)
        for (index, item) in draws.enumerated() {
            let mesh = meshes[item.mesh]
            var frame = TriangleBounce(toWorld: item.transform, origin: origin, sun: SIMD4(sun.towards, 0), side: UInt32(side),
                                       triangles: UInt32(mesh.triangles), step: UInt32(step), add: index > 0 ? 1 : 0)
            compute.setBuffer(mesh.corners, offset: 0, index: 0)
            compute.setBuffer(item.positions, offset: 0, index: 1)
            compute.setBytes(&frame, length: MemoryLayout<TriangleBounce>.stride, index: 3)
            compute.dispatchThreadgroups(MTLSize(width: count, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 256, height: 1, depth: 1))
        }
        compute.endEncoding()
        return true
    }

    /// The lamps' maps: the casters drawn onto the six faces of a cube round
    /// each lamp, the cubes read into octahedral maps, and those blurred into
    /// the two moments the shading passes read. Made again only when the
    /// scene or a lamp has moved.
    private func encodeLampMaps(into commands: MTLCommandBuffer, draws: [Draw], scene: Int, lamps: [SIMD4<Float>], uniforms: Uniforms) -> Bool {
        let side = TriangleRasteriser.lampSide, faceSide = TriangleRasteriser.lampFaceSide, most = TriangleRasteriser.mostLampShadows
        let places = Array(lamps.prefix(most)), casting = places.count
        if lampFaces == nil { lampFaces = texture(.r32Float, width: faceSide, height: faceSide, layers: most * 6) }
        if lampFaceDepth == nil { lampFaceDepth = texture(.depth32Float, width: faceSide, height: faceSide, layers: most * 6) }
        if lampDepths == nil { lampDepths = device.makeBuffer(length: most * side * side * 4, options: .storageModePrivate) }
        if lampMoments == nil { lampMoments = device.makeBuffer(length: most * side * side * 8, options: .storageModePrivate) }
        guard let lampFaces, let lampFaceDepth, let lampDepths, let lampMoments else { return false }
        defer { lampMaps = (UInt32(casting), UInt32(side), lampMoments) }
        // (Places come back from view space, so they are compared with a little slack.)
        if let made = lampsMadeFor, made.scene == scene, made.places.count == casting,
           zip(made.places, places).allSatisfy({ simd_distance($0, $1) <= 1e-4 * max($1.w, 1e-6) }) { return true }
        lampsMadeFor = (scene, places)
        guard let placeBuffer = places.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }) else { return false }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = lampFaces
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: .infinity, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        pass.depthAttachment.texture = lampFaceDepth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 1
        pass.depthAttachment.storeAction = .dontCare
        pass.renderTargetArrayLength = most * 6
        guard let render = commands.makeRenderCommandEncoder(descriptor: pass) else { return false }
        render.setRenderPipelineState(lampPipeline)
        render.setDepthStencilState(writeDepth)
        render.setCullMode(.none)
        render.setVertexBuffer(placeBuffer, offset: 0, index: 3)
        for item in draws {
            let mesh = meshes[item.mesh]
            var instance = TriangleInstance(modelView: item.transform)
            render.setVertexBuffer(mesh.corners, offset: 0, index: 0)
            render.setVertexBuffer(item.positions, offset: 0, index: 1)
            render.setVertexBytes(&instance, length: MemoryLayout<TriangleInstance>.stride, index: 4)
            for run in mesh.runs where run.casts {
                draw(run, of: mesh, with: render, cutoff: run.textureAlpha ? 0.4 : run.cutoff, instances: casting * 6)
            }
        }
        render.endEncoding()
        guard let compute = commands.makeComputeCommandEncoder() else { return false }
        var frame = SIMD3<UInt32>(UInt32(casting), UInt32(side), UInt32(faceSide))
        let texels = casting * side * side
        compute.setComputePipelineState(lampResolveKernel)
        compute.setTexture(lampFaces, index: 0)
        compute.setBuffer(lampDepths, offset: 0, index: 0)
        compute.setBytes(&frame, length: MemoryLayout<SIMD3<UInt32>>.stride, index: 1)
        compute.dispatchThreads(MTLSize(width: texels, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 256, height: 1, depth: 1))
        var blur = uniforms
        (blur.lampShadows, blur.lampShadowSize) = (UInt32(casting), UInt32(side))
        compute.setComputePipelineState(lampBlurKernel)
        compute.setBuffer(lampDepths, offset: 0, index: 0)
        compute.setBuffer(lampMoments, offset: 0, index: 1)
        compute.setBytes(&blur, length: MemoryLayout<Uniforms>.stride, index: 2)
        compute.setBuffer(placeBuffer, offset: 0, index: 3)
        compute.dispatchThreads(MTLSize(width: texels, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 256, height: 1, depth: 1))
        compute.endEncoding()
        return true
    }
}
