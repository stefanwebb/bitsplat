import Foundation
import QuartzCore
import Metal
import simd

/// Must match `Uniforms` in Shaders.metal.
struct Uniforms {
    var viewport: SIMD2<Float>
    var focal: Float
    var near: Float
    var background: SIMD4<Float>
    var light: SIMD4<Float>
    var keyScale: Float
    var count: UInt32
    var minTileSize: UInt32
    var entryCapacity: UInt32
    var flags: UInt32
    var filterVariance: Float
    var maxCut: Float
    var show: UInt32
    var depthNear: Float
    var depthFar: Float
    var instanceCount: UInt32
    var keyMax: UInt32
    var blocks: SIMD2<UInt32> = .zero
    var previousViewport: SIMD2<Float> = .zero
    var previousFocal: Float = 0
    var reach: Float = 0
    var reproject: simd_float4x4 = matrix_identity_float4x4
    var shift: SIMD2<Float> = .zero
    var rampCount: UInt32 = 1
    var rampSteps: UInt32 = 1
    var previousShift: SIMD2<Float> = .zero
    var topK: UInt32 = 0
    var time: Float = 0
    var minSplatPixels: Float = 0
    var shape: UInt32 = 0
    var motion: UInt32 = 0
    var motionSpeed: Float = 1
    var motionAmount: Float = 0
    var detailStrength: Float = 0
    var lampCount: UInt32 = 0
    var sun: Float = 1
    var specular: Float = 0
    var roughness: Float = 0.5
    var metallic: Float = 0
    var clearcoat: Float = 0
    var anisotropy: Float = 0
    var rim: Float = 0
    var stretch: Float = 1
    var ortho: Float = 0
    var rimColor = SIMD4<Float>(1, 1, 1, 1)
    var viewToLight = matrix_identity_float4x4
    var shadowSize: UInt32 = 0
    var shadowBias: Float = 0
    var subsurface: Float = 0
    var subsurfaceDepth: Float = 0
    var viewToWorld = matrix_identity_float4x4
    var probeOrigin = SIMD4<Float>.zero
    var probeSide: UInt32 = 0
    var bounce: Float = 0
    var glassBelow: Float = 0
    var glassDepthScale: Float = 0
    var stableOrder: Float = 0
    var lampShadows: UInt32 = 0, lampShadowSize: UInt32 = 0
    var pad12: Float = 0
    var sunColor = SIMD4<Float>(1, 1, 1, 1)
}

/// Must match `Surface` in Shaders.metal: the plane a visible splat stands for.
struct SplatSurface {
    var plane: (Float, Float, Float)
    var normal: UInt32
    var splat: UInt32
    var instance: UInt32
    var detail: UInt32
}

/// Must match `DitherInstance` in Shaders.metal.
struct DitherInstance {
    var viewToObject: simd_float4x4
    var cell: Float
    var pad: (Float, Float, Float) = (0, 0, 0)
}

/// Textures the rasteriser can fill alongside the image, for an engine to
/// light, shadow or composite with: per pixel, the view-space depth of the
/// surface it shows (infinite where there is none) and that surface's
/// view-space normal (w is 1 where there is a surface).
struct GBuffer {
    static let depthFormat: MTLPixelFormat = .r32Float
    static let normalFormat: MTLPixelFormat = .rgba16Float
    let depth: MTLTexture
    let normal: MTLTexture
}

/// The start of `TileGrid` in Shaders.metal: the tile size the GPU chose. The
/// per-level totals that follow are only used on the GPU.
struct TileGrid {
    var size: UInt32 = 0
    var wide: UInt32 = 0
    var high: UInt32 = 0
    var exact: UInt32 = 0

    static let totalsOffset = 16
    static let byteCount = 16 + 2 * 8 * MemoryLayout<UInt32>.stride
}

/// Must match `SplitRound` in Shaders.metal.
struct SplitRound {
    var shift: UInt32
    var last: UInt32
}

/// Must match `Projected` in Shaders.metal: a visible splat's screen footprint.
struct ProjectedSplat {
    var centre: SIMD2<Float>
    var conic: (Float, Float, Float)    // xx, xy, yy
    var cut: Float                      // r^2 at which the footprint ends
    var color: SIMD4<Float16>
}

/// Renders a scene of splat models with compute kernels only (see
/// Shaders.metal), but for the last step of the texel pipeline, if that is
/// the one chosen (see TexelSplat.swift). A scene is a set of models, uploaded once, and instances
/// that each place a model with a transform; instances can be moved cheaply.
///
/// When the camera or an instance moves, the splats are projected, culled, depth-sorted and
/// split into a list per screen tile. Every frame, each pixel blends its
/// tile's splats front to back and stops once it is opaque.
final class Renderer {
    static let colorFormat: MTLPixelFormat = .bgra8Unorm   // blend in display space, as trained

    let device: MTLDevice
    /// Features that can be switched on and off. Changing them takes effect
    /// on the next frame.
    var options = RenderOptions()
    private let queue: MTLCommandQueue
    private let sorter: RadixSorter
    private let skinKernel: MTLComputePipelineState
    private let rebuildKernel: MTLComputePipelineState
    private let cullKernel: MTLComputePipelineState
    private let gridResetKernel: MTLComputePipelineState
    private let gridChooseKernel: MTLComputePipelineState
    private let splitSeedKernel: MTLComputePipelineState
    private let splitCountKernel: MTLComputePipelineState
    private let splitScanRunsKernel: MTLComputePipelineState
    private let splitScanChildrenKernel: MTLComputePipelineState
    private let splitScanTotalsKernel: MTLComputePipelineState
    private let splitWriteKernel: MTLComputePipelineState
    private let tileClearKernel: MTLComputePipelineState
    private let library: MTLLibrary
    private var rasterKernels: [UInt32: MTLComputePipelineState] = [:]    // by which of its optional parts are compiled in

    /// The rasteriser's optional parts. Each is a compile-time constant of
    /// the kernel, numbered by its bit, so that a part that is off costs
    /// nothing. Must match the function constants in Shaders.metal.
    private struct RasterFeatures: OptionSet {
        let rawValue: UInt32
        static let window = RasterFeatures(rawValue: 1 << 0)        // USE_WINDOW
        static let trackDepth = RasterFeatures(rawValue: 1 << 1)    // TRACK_DEPTH
        static let occlusion = RasterFeatures(rawValue: 1 << 2)     // WRITE_OCCLUSION
        static let hardEdges = RasterFeatures(rawValue: 1 << 3)     // HARD_EDGES
        static let ownerTakesAll = RasterFeatures(rawValue: 1 << 4) // OWNER_TAKES_ALL
        static let squareSplats = RasterFeatures(rawValue: 1 << 5)  // SQUARE_SPLATS
        static let depthTest = RasterFeatures(rawValue: 1 << 6)     // DEPTH_TEST
        static let topK = RasterFeatures(rawValue: 1 << 7)          // TOP_K
        static let coverageEdges = RasterFeatures(rawValue: 1 << 8) // COVERAGE_EDGES
        static let raySpace = RasterFeatures(rawValue: 1 << 9)      // RAY_SPACE
        static let detailTiles = RasterFeatures(rawValue: 1 << 10)  // DETAIL_TILES
        static let glass = RasterFeatures(rawValue: 1 << 11)        // GLASS
        static let count = 12
    }

    private var depthPasses: Int { options.depthBits / 8 }      // the sort takes 8 bits a pass
    private static let tileSide = 256           // most tiles across or down; must match TILE_SIDE
    private static let smallestTile = 4         // pixels; doubled until the tile lists fit
    private static let splitRounds = 4          // each divides a region 4 x 4, so 256 x 256 in all
    private static let splitFan = 16            // must match SPLIT_FAN
    // Capacity for tile entries. A generous budget matters: when the entries
    // do not fit, the GPU falls back to larger tiles, and very large tiles
    // make every pixel walk a very long list.
    private static let entriesPerSplat = 4
    private static let fewestEntries = 1 << 22
    private static let mostEntries = 1 << 24
    private static let mostSplats = 1 << 23     // over all instances

    // The scene: every model's splats in one buffer, and the instances.
    private var splatBuffer: MTLBuffer?
    private var models: [Model] = []
    private var instances: [SplatInstance] = []
    private var count = 0                       // splats over all instances
    private var sceneVersion = 0                // bumped whenever the scene changes
    private var structureVersion = 0            // bumped when the scene is set up or recoloured, but not when it is posed or its instances moved

    // Models bound to a skinned mesh, whose splats are rebuilt on the GPU.
    private var skinned: [Skinned] = []

    private struct Skinned {
        let model: Int                          // index into `models`
        let vertices: MTLBuffer                 // SkinVertex
        let triangles: MTLBuffer                // three vertex indices and a spare word
        let bound: MTLBuffer                    // BoundSplat
        let posed: MTLBuffer                    // the vertices where the bones have carried them
        let posedNormals: MTLBuffer             // and the surface normals there
        var smooth = true                       // whether its splats were last rebuilt with smooth normals
        let vertexCount: Int
        let boneCount: Int
        var pose: [simd_float4x4]               // one matrix per bone
        var given: [simd_float4x4] = []         // the pose as it was set, before its rigid parts were put on the art grid
        var parts: [BoundModel.RigidPart] = []  // the rigid parts, and where each was last put
        var steps: [PartStep] = []
        var stale = true                        // the splat buffer does not match the pose yet
        var unskinned = true                    // nor do the posed vertices, which the triangle pipeline draws
        var whole = true                        // and every splat is to be rebuilt, not only those whose bones have moved
        var rebuiltPose: [simd_float4x4] = []   // the pose the splat buffer was last rebuilt for
    }

    private struct Model {
        var first: Int                          // index of its first splat in the splat buffer
        var count: Int
        var center: SIMD3<Float>                // a sphere containing every splat centre
        var radius: Float
        var margin: Float                       // how far a splat can reach beyond its centre
        var oriented = false                    // its splats' normals point outwards from a closed surface
        var surface = false                     // its splats tile a mesh: an opaque sheet, not a cloud
        /// How far most splats' surfaces stray from their centres in depth.
        /// Per-ray ordering is allowed this much against the order of
        /// centres, and the walk for it goes this far past what it has found.
        var stray: Float = 0
        var poseVersion = 0                     // bumped each time it is re-posed
        // Levels of detail, finest first: each is a run of the model's splats
        // with the spacing between them. A plain model has one, of spacing 0.
        var levels: [(first: Int, count: Int, spacing: Float)] = []
        var largestLevel: Int { levels.map(\.count).max() ?? count }
        var framing: (center: SIMD3<Float>, radius: Float)   // a looser sphere that ignores outliers
        // A mesh-bound model's clusters of nearby triangles, in its rest
        // pose, and per level where each cluster's splats begin in the
        // splat buffer (with one more entry where the last ends). Empty for
        // models loaded from files, which choose one level for the whole.
        var clusters: [BoundModel.Cluster] = []
        var clusterStarts: [[Int]] = []
    }

    /// The farthest a splat with this covariance trace can be drawn from its
    /// centre: out to r^2 = 9, the largest cut-off, along its longest axis.
    private static func reach(covarianceTrace: Float) -> Float { (18 * max(covarianceTrace, 0)).squareRoot() }

    // Occlusion culling: per block of pixels, the depth by which the last
    // frame drawn was opaque there, and what that frame was drawn from.
    private static let occlusionBlock = 16      // must match OCCLUSION_BLOCK
    private var occlusionBuffer: MTLBuffer?
    private var occlusionBlocks = SIMD2<UInt32>.zero
    private var occlusionFrame: OcclusionFrame?

    private struct OcclusionFrame {
        var view: simd_float4x4
        var size: SIMD2<Float>
        var focal: Float
        var shift: SIMD2<Float>
        var transforms: [simd_float4x4]         // per instance
        var poses: [Int]                        // per instance: its model's pose version
    }

    /// Instances drawn and in the scene, as of the last camera move.
    private(set) var instanceCounts = (drawn: 0, total: 0)

    // Visible splats: footprints and their pixel bounding boxes in arbitrary
    // order, then depth keys and (box in tiles, footprint slot) entries as
    // pairs of buffers the sort ping-pongs between.
    private var projectedBuffer: MTLBuffer?
    private var boxBuffer: MTLBuffer?
    private var keyBuffers: [MTLBuffer] = []
    private var seedBuffers: [MTLBuffer] = []
    private var sortedSeeds: MTLBuffer { seedBuffers[depthPasses % 2] }
    private var visibleState: MTLBuffer?        // CountState: visible splats
    private var visibleScratch: RadixSorter.Scratch?

    // Tile lists. The splitting rounds start from the depth-sorted entries
    // and ping-pong between two buffers; the last round leaves the finished
    // lists, slot numbers only, in the first.
    private var entryBuffers: [MTLBuffer] = []
    private var entryCapacity = 0
    private var roundStates: [MTLBuffer] = []   // CountState: entries after each round but the last
    private var entryState: MTLBuffer?          // CountState: finished entries
    private var splitCounts: MTLBuffer?         // per chunk and child number
    private var splitRunTotals: MTLBuffer?
    private var splitChildTotals: MTLBuffer?
    private var splitMasks: MTLBuffer?          // last round, per entry: the children its ellipse reaches
    private let gridBuffer: MTLBuffer           // TileGrid: the tile size in use
    private let rangeBuffer: MTLBuffer          // per tile: a TileRange
    private let presentKernel: MTLComputePipelineState
    private let fillHolesKernel: MTLComputePipelineState
    private let resolveFineKernel: MTLComputePipelineState
    private let ambientOcclusionKernel: MTLComputePipelineState
    /// With supersampling: the scene at twice the art grid's resolution.
    private var fine: (color: MTLTexture, surface: GBuffer, ids: MTLTexture)?

    private func fineTargets(width: Int, height: Int) -> (color: MTLTexture, surface: GBuffer, ids: MTLTexture)? {
        if let fine, fine.color.width >= width, fine.color.height >= height, fine.color.width * fine.color.height <= 4 * width * height { return fine }
        func texture(_ format: MTLPixelFormat) -> MTLTexture? {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
            descriptor.usage = [.shaderWrite, .shaderRead]
            descriptor.storageMode = .private
            return device.makeTexture(descriptor: descriptor)
        }
        guard let color = texture(.rgba16Float), let ids = texture(.rgba32Uint),
              let surface = Renderer.makeGBuffer(device: device, width: width, height: height) else { return nil }
        fine = (color, surface, ids)
        return fine
    }
    private let cleanPixelsKernel: MTLComputePipelineState
    private var art: ArtTargets?                // the art grid's textures, for the size last drawn

    /// The textures the scene is drawn into on its way to the target when the
    /// pixel-art look is on.
    private struct ArtTargets {
        let color: MTLTexture                   // the scene on the art grid
        let styled: MTLTexture                  // after the pass that works on finished art pixels
        let surface: GBuffer                    // depth and normal on the art grid, for outlines
        let chosen: [MTLTexture]                // each pixel's palette entry (a + 64 b for a pair, b = a for one entry), this frame and last, taking turns
        let ids: [MTLTexture]                   // which splat of which instance each pixel shows, and how deep: this frame and last, taking turns
        let spareColor: MTLTexture              // for passes that cannot work in place: a second of each
        let spareSurface: GBuffer
        let spareStyled: MTLTexture
    }

    // Surface history: which of the two id textures the last frame wrote, and
    // how that frame was drawn, so that each pixel can be found in it again.
    private var idTurn = 0
    private var historyFrame: (size: SIMD2<Float>, focal: Float, shift: SIMD2<Float>, modelViews: [simd_float4x4], palette: PixelArtOptions.Palette, colors: Int)?

    /// Ranks of a 64 x 64 blue-noise tile, made on the GPU at start-up.
    static let blueNoiseSide = 64               // must match BLUE_SIDE
    private let blueNoise: MTLBuffer
    private let noIDs: MTLTexture               // bound when no ids are asked for

    // The palette in use, rebuilt when the choice or the scene's colours change.
    private let styliseKernel: MTLComputePipelineState
    private var paletteBuffer: MTLBuffer?
    private var paletteCount = 0
    // Which of the two palette-choice textures last frame wrote, where the
    // scene's anchor was then, and which palette it was for.
    private var paletteHistory: (turn: Int, anchor: SIMD2<Int32>, palette: PixelArtOptions.Palette, size: Int, colors: Int)?
    private var paletteMatch: (chromaWeight: Float, lightnessScale: Float, lightnessOffset: Float) = (1, 1, 0)
    private var paletteFor: (palette: PixelArtOptions.Palette, size: Int, colors: Int, shading: [Float])?
    private var rampShades: [SIMD3<Float>] = []         // every shade of every ramp in use
    private var sceneColors: [SIMD3<Float>] = []        // a sample of the models' own colours
    private var sceneColorsVersion = 0

    /// Must match `PaletteEntry` in Shaders.metal.
    private struct PaletteEntry {
        var rgb: SIMD4<Float>
        var lab: SIMD4<Float>
        var day: SIMD4<Float>
    }

    // Colour ramps: a table of shades per base colour, and each splat's
    // ramp number written into the splat records. Redone when the choice
    // of ramps or the scene's colours change.
    private var rampBuffer: MTLBuffer?
    private var rampsFor: (colors: Int, steps: Int, hueShift: Float, scene: Int)?
    private var rampCount = 1

    /// Makes the ramp table, and every splat's ramp number, match the options.
    private func updateRamps() {
        let pixel = options.pixel
        guard pixel.ramps, let splatBuffer else { return }
        if let rampsFor, rampsFor == (pixel.rampColors, pixel.rampSteps, pixel.hueShift, sceneColorsVersion) { return }
        let bases = PaletteBuilder.fit(sceneColors, count: pixel.rampColors)
        rampShades = bases.flatMap { RampBuilder.shades(of: $0, steps: pixel.rampSteps, hueShift: pixel.hueShift) }
        let table = rampShades.map { SIMD4($0, 1) }
        rampBuffer = table.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }
        rampCount = bases.count

        // Each splat belongs to the ramp whose base colour is nearest its own.
        // Models have few distinct colours, so the answers are remembered.
        let labs = bases.map(OKLab.from(srgb:))
        var known: [UInt32: UInt32] = [:]
        func ramp(for color: UInt32) -> UInt32 {
            let rgb = color & 0xFFFFFF
            if let ramp = known[rgb] { return ramp }
            let lab = OKLab.from(srgb: SIMD3(Float(rgb & 255), Float((rgb >> 8) & 255), Float(rgb >> 16)) / 255)
            let nearest = labs.indices.min { simd_distance_squared(labs[$0], lab) < simd_distance_squared(labs[$1], lab) } ?? 0
            known[rgb] = UInt32(nearest)
            return UInt32(nearest)
        }
        let total = models.reduce(0) { $0 + $1.count }
        let splats = splatBuffer.contents().bindMemory(to: GPUSplat.self, capacity: total)
        for index in 0..<total { splats[index].scale.w = Float16(Float(ramp(for: splats[index].color))) }
        // Mesh-bound splats are rebuilt from their own records, which carry the number too.
        for index in skinned.indices {
            let count = models[skinned[index].model].count
            let bound = skinned[index].bound.contents().bindMemory(to: BoundSplat.self, capacity: count)
            for splat in 0..<count { bound[splat].ramp = ramp(for: bound[splat].color) | bound[splat].ramp & 0xFF00_0000 }
            skinned[index].stale = true
            skinned[index].whole = true
        }
        rampsFor = (pixel.rampColors, pixel.rampSteps, pixel.hueShift, sceneColorsVersion)
        sceneVersion += 1
        structureVersion += 1
    }

    /// The colours of the palette in use, dark to light; empty with none.
    private(set) var paletteColors: [SIMD3<Float>] = []

    /// Makes the palette buffer match the options.
    private func updatePalette() {
        let pixel = options.pixel
        // What shading does to the colours decides what the model palette
        // must hold, so it is part of what the palette was built for.
        var shading: [Float] = pixel.ramps ? [1, Float(pixel.rampColors), Float(pixel.rampSteps), pixel.hueShift, options.shaded ? 1 : 0]
                                           : [0, options.shaded ? 1 : 0]
        // So is the backdrop, which has an entry of its own.
        shading += [options.ambient, options.lightBackdrop ? 1 : 0]
        if let paletteFor, paletteFor == (pixel.palette, pixel.paletteSize, sceneColorsVersion, shading) { return }
        paletteFor = (pixel.palette, pixel.paletteSize, sceneColorsVersion, shading)
        switch pixel.palette {
        case .none: paletteColors = []
        case .model:
            // The background is given an entry of its own, so that it stays as it is.
            let background = SIMD3(options.background.x, options.background.y, options.background.z)
            // Fit the palette to the colours that will be drawn, not only the
            // ones the model was authored with: lighting darkens and
            // brightens them, and a palette without those shades would send
            // a shadowed pink, say, to the nearest dark colour it does have.
            var drawn = sceneColors
            if pixel.ramps {
                drawn = rampShades
            } else if options.shaded {
                // From full shadow to full light, as the cull pass shades.
                let levels: [Float] = [options.ambient, 0.65, 1, options.ambient + (1 - options.ambient) * 1.4]
                drawn = sceneColors.flatMap { color in levels.map { simd_min(color * $0, SIMD3(repeating: 1)) } }
            }
            paletteColors = [background] + PaletteBuilder.fit(drawn, count: pixel.paletteSize - 1)
        default: paletteColors = PaletteBuilder.colors(hex: pixel.palette.hex ?? [])
        }
        paletteCount = paletteColors.count
        let entries = paletteColors.map { PaletteEntry(rgb: SIMD4($0, 1), lab: SIMD4(OKLab.from(srgb: $0), 0), day: SIMD4($0, 1)) }
        // Is the palette a single ramp, its colours lying along one line
        // from dark to light (four greens, say)? Then hues cannot be matched:
        // match by lightness alone, with the usual range of lightness
        // stretched over the ramp's. The test is how much of the colours'
        // spread lies off their main axis.
        let labs = entries.map { SIMD3($0.lab.x, $0.lab.y, $0.lab.z) }
        paletteMatch = (1, 1, 0)
        if labs.count >= 2 {
            let mean = labs.reduce(SIMD3<Float>.zero, +) / Float(labs.count)
            let offsets = labs.map { $0 - mean }
            var axis = SIMD3<Float>(1, 0, 0)
            for _ in 0..<16 {
                let next = offsets.reduce(SIMD3<Float>.zero) { $0 + $1 * simd_dot($1, axis) }
                if simd_length(next) < 1e-12 { break }
                axis = simd_normalize(next)
            }
            let total = offsets.reduce(Float(0)) { $0 + simd_length_squared($1) }
            let along = offsets.reduce(Float(0)) { $0 + simd_dot($1, axis) * simd_dot($1, axis) }
            // Share of the spread is not enough alone: a fox's blacks, oranges
            // and creams run mostly from dark to light too, yet its orange is
            // far from grey. No colour of a true ramp strays visibly from the line.
            let furthest = offsets.map { simd_length($0 - axis * simd_dot($0, axis)) }.max() ?? 0
            if total > 0, (total - along) / total < 0.05, furthest < 0.04, abs(axis.x) > 0.8 {
                let darkest = labs.map(\.x).min()!, lightest = labs.map(\.x).max()!
                // Lightness from 0.15 to 0.95, where most of an image lies, covers the whole ramp.
                let scale = (lightest - darkest) / 0.8
                paletteMatch = (0, scale, darkest - 0.15 * scale)
            }
        }
        paletteByDay = entries
        moodShown = nil
    }

    /// How long a change of mood takes to fade in, in seconds. 0, the
    /// default, changes it at once, as a single rendered image needs; the
    /// viewer sets a duration.
    var moodFade: Double = 0
    private var paletteByDay: [PaletteEntry] = []
    /// How much of each mood is showing: all of one, or part-way from one
    /// (or, if the mood is changed again mid-fade, several) to the next.
    private var moodMix: [Float] = []
    private var moodShown: [Float]?
    private var moodClock = CACurrentMediaTime()

    /// Fills the palette buffer with what the entries show under the mood,
    /// moving a step towards a newly chosen mood. Pixels are matched to the
    /// palette as it is by day (lab) and shown in what the mood makes of the
    /// entry they matched (rgb), so a fade recolours the picture in place.
    private func updateMood() {
        let moods = PixelArtOptions.Mood.allCases
        let target = moods.firstIndex(of: options.pixel.mood)!
        let now = CACurrentMediaTime()
        let step = moodFade > 0 ? Float((now - moodClock) / moodFade) : 1
        moodClock = now
        let rest = moodMix.isEmpty ? 0 : 1 - moodMix[target]
        if moodMix.isEmpty || rest <= step {
            moodMix = moods.indices.map { $0 == target ? 1 : 0 }
        } else {
            // The others give way in proportion, so the fade is even in time.
            moodMix = moodMix.map { $0 * (rest - step) / rest }
            moodMix[target] = 1 - (rest - step)
        }
        if let moodShown, moodShown == moodMix { return }
        moodShown = moodMix
        // A palette with palettes of its own for the moods shows those,
        // entry for entry; any other is shifted by rule.
        let own = moods.map { options.pixel.palette.hex(under: $0).map(PaletteBuilder.colors(hex:)) }
        let entries = paletteByDay.enumerated().map { index, entry -> PaletteEntry in
            let day = SIMD3(entry.rgb.x, entry.rgb.y, entry.rgb.z)
            var shown = SIMD3<Float>.zero
            for (mood, share) in zip(moods.indices, moodMix) where share > 0 {
                if let table = own[mood], table.count == paletteByDay.count { shown += table[index] * share }
                else { shown += moods[mood].shift(day) * share }
            }
            return PaletteEntry(rgb: SIMD4(shown, 1), lab: entry.lab, day: entry.day)
        }
        paletteBuffer = entries.isEmpty ? nil : entries.withUnsafeBytes {
            device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared)
        }
        paletteVersion += 1
    }
    private var paletteVersion = 0              // bumped whenever the palette's colours change
    private var surfaceBuffer: MTLBuffer?       // per visible splat: a SplatSurface
    private var rayBuffer: MTLBuffer?           // per visible splat: a RayGaussian, when splats are evaluated along rays
    private var harmonicsBuffer: MTLBuffer?     // per splat in the splat buffer: its higher SH bands, if any model has them
    private let noGBuffer: GBuffer              // bound when no G-buffer is asked for

    /// The moment the scene is posed for, in seconds: water ripples by it,
    /// clouds drift and procedural motion moves. With stepped animation it
    /// holds each step for a whole frame of the stepped rate.
    var time: Float {
        get { clock }
        set { clock = options.effects.stepped(newValue) }
    }
    private var clock: Float = 0
    /// Direction towards the light, in the model's space.
    static let defaultLightDirection = simd_normalize(SIMD3<Float>(0.45, 0.8, 0.4))

    /// Towards the sun, in world space: fixed, or set by azimuth and
    /// elevation, or travelling its daily track across the sky by the clock.
    var lightDirection: SIMD3<Float> {
        let sun = options.sunPosition
        if sun.dayLength > 0 {
            // Up in the east, high at noon (as high as `elevation` allows),
            // down in the west, then below the horizon for the night.
            let hour = 2 * Float.pi * (time / sun.dayLength).truncatingRemainder(dividingBy: 1)
            let tilt = (90 - sun.elevation) * .pi / 180
            let local = SIMD3(cos(hour), sin(hour) * cos(tilt), sin(hour) * sin(tilt))
            let turn = sun.azimuth * .pi / 180
            return simd_normalize(SIMD3(local.x * cos(turn) - local.z * sin(turn), local.y, local.x * sin(turn) + local.z * cos(turn)))
        }
        guard sun.set else { return Renderer.defaultLightDirection }
        let a = sun.azimuth * .pi / 180, e = sun.elevation * .pi / 180
        return SIMD3(cos(e) * sin(a), sin(e), cos(e) * cos(a))
    }

    /// How much of the sun is up: it fades out as it sinks below the horizon.
    private var sunUp: Float { min(max(lightDirection.y * 8 + 0.4, 0), 1) }

    private var preparedFor: (view: simd_float4x4, size: SIMD2<Float>, options: RenderOptions, scene: Int)?
    /// For `--profile`: when set, a frame runs the camera-dependent passes
    /// only as far as this stage and draws nothing, so that timing frames cut
    /// off at successive stages gives what each stage costs. It counts into
    /// `profileStages`.
    var profileStage: Int?
    static let profileStages = ["skin and rebuild", "shadow map, bounce", "project and cull", "depth sort", "split round 1", "split round 2", "split round 3", "split round 4"]
    private var preparedClock: Float = 0

    init(device: MTLDevice) throws {
        self.device = device
        guard let queue = device.makeCommandQueue() else { throw LoadError("Could not create a Metal command queue.") }
        self.queue = queue

        // Shaders.metal is compiled to default.metallib at build time.
        let library = try device.makeDefaultLibrary(bundle: Bundle.module)
        self.library = library
        func kernel(_ name: String) throws -> MTLComputePipelineState {
            guard let function = library.makeFunction(name: name) else {
                throw LoadError("Shader function \(name) is missing.")
            }
            return try device.makeComputePipelineState(function: function)
        }
        sorter = try RadixSorter(device: device, library: library)
        presentKernel = try kernel("presentArt")
        fillHolesKernel = try kernel("fillHoles")
        resolveFineKernel = try kernel("resolveFine")
        ambientOcclusionKernel = try kernel("ambientOcclusion")
        cleanPixelsKernel = try kernel("cleanPixels")
        styliseKernel = try kernel("styliseArt")
        skinKernel = try kernel("skinVertices")
        rebuildKernel = try kernel("rebuildSplats")
        cullKernel = try kernel("cullSplats")
        gridResetKernel = try kernel("gridReset")
        gridChooseKernel = try kernel("gridChoose")
        splitSeedKernel = try kernel("splitSeed")
        splitCountKernel = try kernel("splitCount")
        splitScanRunsKernel = try kernel("splitScanRuns")
        splitScanChildrenKernel = try kernel("splitScanChildren")
        splitScanTotalsKernel = try kernel("splitScanTotals")
        splitWriteKernel = try kernel("splitWrite")
        tileClearKernel = try kernel("tileClear")
        guard cullKernel.maxTotalThreadsPerThreadgroup >= RadixSorter.group else {
            throw LoadError("This GPU cannot run thread groups of \(RadixSorter.group) for culling.")
        }
        let tiles = Renderer.tileSide * Renderer.tileSide
        guard let grid = device.makeBuffer(length: TileGrid.byteCount, options: .storageModeShared),
              let ranges = device.makeBuffer(length: tiles * MemoryLayout<SIMD2<UInt32>>.stride, options: .storageModeShared) else {
            throw LoadError("Could not allocate GPU memory for the tile grid.")
        }
        memset(grid.contents(), 0, grid.length)
        memset(ranges.contents(), 0, ranges.length)     // empty ranges, for drawing with nothing loaded
        gridBuffer = grid
        rangeBuffer = ranges
        guard let none = Renderer.makeGBuffer(device: device, width: 1, height: 1) else {
            throw LoadError("Could not create the G-buffer textures.")
        }
        noGBuffer = none
        let idDescriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Uint, width: 1, height: 1, mipmapped: false)
        idDescriptor.usage = [.shaderWrite, .shaderRead]
        guard let noIDs = device.makeTexture(descriptor: idDescriptor),
              let blueNoise = device.makeBuffer(length: Renderer.blueNoiseSide * Renderer.blueNoiseSide * 2, options: .storageModeShared) else {
            throw LoadError("Could not create the renderer's textures.")
        }
        self.noIDs = noIDs
        self.blueNoise = blueNoise
        // The blue-noise tile, once: one thread group of 1024 does it all.
        let blueKernel = try kernel("blueNoiseRanks")
        if let commands = queue.makeCommandBuffer(), let encoder = commands.makeComputeCommandEncoder() {
            encoder.setComputePipelineState(blueKernel)
            encoder.setBuffer(blueNoise, offset: 0, index: 0)
            encoder.dispatchThreadgroups(MTLSize(width: 1, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 1024, height: 1, depth: 1))
            encoder.endEncoding()
            commands.commit()
        }
        _ = try rasterKernel([])
    }

    /// The rasteriser compiled with a given set of its optional parts, on
    /// first use, and kept.
    private func rasterKernel(_ features: RasterFeatures) throws -> MTLComputePipelineState {
        if let kernel = rasterKernels[features.rawValue] { return kernel }
        let constants = MTLFunctionConstantValues()
        for bit in 0..<RasterFeatures.count {
            var on = features.rawValue & (1 << bit) != 0
            constants.setConstantValue(&on, type: .bool, index: bit)
        }
        let kernel = try device.makeComputePipelineState(
            function: try library.makeFunction(name: "rasterTiles", constantValues: constants))
        rasterKernels[features.rawValue] = kernel
        return kernel
    }

    /// The art grid's textures at a given size, made afresh when it changes.
    private func artTargets(width: Int, height: Int) -> ArtTargets? {
        // The grid's size changes continuously when pixels are tied to the
        // model and the camera zooms, so textures that are large enough,
        // and not wastefully so, are kept; only part of them is then used.
        if let art, art.color.width >= width, art.color.height >= height,
           art.color.width * art.color.height <= 4 * width * height { return art }
        func texture(_ format: MTLPixelFormat) -> MTLTexture? {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
            descriptor.usage = [.shaderWrite, .shaderRead, .renderTarget]      // the triangle pipeline draws into them
            descriptor.storageMode = .shared
            return device.makeTexture(descriptor: descriptor)
        }
        guard let color = texture(.rgba16Float), let styled = texture(Renderer.colorFormat),
              let surface = Renderer.makeGBuffer(device: device, width: width, height: height),
              let first = texture(.r16Uint), let second = texture(.r16Uint), let ids = texture(.rgba32Uint), let idsBefore = texture(.rgba32Uint),
              let spareColor = texture(.rgba16Float), let spareStyled = texture(Renderer.colorFormat),
              let spareSurface = Renderer.makeGBuffer(device: device, width: width, height: height) else { return nil }
        art = ArtTargets(color: color, styled: styled, surface: surface, chosen: [first, second], ids: [ids, idsBefore],
                         spareColor: spareColor, spareSurface: spareSurface, spareStyled: spareStyled)
        historyFrame = nil
        paletteHistory = nil
        return art
    }

    /// Depth and normal textures the rasteriser can write into.
    static func makeGBuffer(device: MTLDevice, width: Int, height: Int) -> GBuffer? {
        func texture(_ format: MTLPixelFormat) -> MTLTexture? {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: format, width: width, height: height, mipmapped: false)
            descriptor.usage = [.shaderWrite, .shaderRead, .renderTarget]
            descriptor.storageMode = .shared
            return device.makeTexture(descriptor: descriptor)
        }
        guard let depth = texture(GBuffer.depthFormat), let normal = texture(GBuffer.normalFormat) else { return nil }
        return GBuffer(depth: depth, normal: normal)
    }

    private func makeBuffer(_ bytes: Int) throws -> MTLBuffer {
        guard let buffer = device.makeBuffer(length: max(bytes, 16), options: .storageModeShared) else {
            throw LoadError("Could not allocate \(bytes / 1_048_576) MB of GPU memory.")
        }
        return buffer
    }

    /// Shows a single model, placed as it is.
    func setCloud(_ cloud: SplatCloud) throws {
        try setScene(models: [cloud], instances: [SplatInstance(model: 0, transform: matrix_identity_float4x4)])
    }

    /// Replaces the scene. Models are uploaded once each, however many
    /// instances use them. Mesh-bound models are numbered after the plain
    /// ones and start in their rest pose.
    func setScene(models clouds: [SplatCloud], bound: [BoundModel] = [], instances: [SplatInstance]) throws {
        // Room is needed for each instance at its most detailed level.
        let sizes = clouds.map(\.count) + bound.map { $0.levels.map(\.splats.count).max() ?? 0 }
        guard instances.allSatisfy({ sizes.indices.contains($0.model) }) else { throw LoadError("An instance names a model that does not exist.") }
        let total = instances.reduce(0) { $0 + sizes[$1.model] }
        guard total <= Renderer.mostSplats else {
            throw LoadError("The scene has \(total.formatted()) splats; the most supported is \(Renderer.mostSplats.formatted()).")
        }
        let word = MemoryLayout<UInt32>.stride
        // The fallback of one tile for the whole screen must always fit, and
        // it needs an entry per splat (plus rounding).
        let entries = max(min(max(total * Renderer.entriesPerSplat, Renderer.fewestEntries), Renderer.mostEntries), total * 2)
        let chunks = (entries + RadixSorter.group - 1) / RadixSorter.group
        let runs = (chunks + RadixSorter.superSize - 1) / RadixSorter.superSize

        var all: [GPUSplat] = []
        all.reserveCapacity(clouds.reduce(0) { $0 + $1.count * 3 / 2 } + bound.reduce(0) { $0 + $1.splats.count })
        var described: [Model] = []
        for cloud in clouds {
            let framing = cloud.bounds
            let reach = cloud.splats.reduce(Float(1e-6)) { max($0, simd_distance($1.center, framing.center)) }
            let margin = Renderer.reach(covarianceTrace: cloud.splats.reduce(Float(0)) { max($0, $1.covarianceTrace) })
            // The model, then coarser versions of it for when it is small on screen.
            var levels = [(first: all.count, count: cloud.count, spacing: Float(0))]
            all.append(contentsOf: cloud.splats)
            for level in cloud.coarserLevels() {
                // A merged splat blurs what was in its cell, so a cell counts
                // as three times its size: at the default threshold of three
                // pixels a level is used once its cells are a pixel or less.
                levels.append((all.count, level.splats.count, level.cell * 3))
                all.append(contentsOf: level.splats)
            }
            described.append(Model(first: levels[0].first, count: all.count - levels[0].first, center: framing.center, radius: reach,
                                   margin: margin * 2, levels: levels, framing: framing))
            // Nearly all splats, not all: a few huge ones would make every
            // pixel's walk for its nearest surfaces as long as its whole list.
            let step = max(cloud.count / 20_000, 1)
            let sizes = stride(from: 0, to: cloud.count, by: step).map { Renderer.reach(covarianceTrace: cloud.splats[$0].covarianceTrace) }.sorted()
            described[described.count - 1].stray = sizes.isEmpty ? 0 : sizes[min(sizes.count * 95 / 100, sizes.count - 1)] * 0.5
        }
        // A bound model reserves room in the splat buffer; the first pose fills it in.
        var posable: [Skinned] = []
        for model in bound {
            let mesh = model.mesh
            guard mesh.bones.count == mesh.positions.count, mesh.weights.count == mesh.positions.count,
                  mesh.bones.allSatisfy({ $0.max() < UInt32(mesh.boneCount) }),
                  mesh.triangles.allSatisfy({ $0.max() < UInt32(mesh.positions.count) }),
                  !mesh.positions.isEmpty, !model.splats.isEmpty else { throw LoadError("A mesh-bound model is malformed or empty.") }
            let normals = mesh.vertexNormals
            // The mesh's own vertices, then those of the faces only the triangle pipeline draws.
            let backing = mesh.backing
            let vertices = (0..<mesh.positions.count).map {
                SkinVertex(position: SIMD4(mesh.positions[$0], 1), normal: SIMD4(normals[$0], 0),
                           bones: mesh.bones[$0], weights: mesh.weights[$0])
            } + backing.positions.indices.map {
                SkinVertex(position: SIMD4(backing.positions[$0], 1), normal: SIMD4(backing.normals[$0], 0),
                           bones: simd_min(backing.bones[$0], SIMD4(repeating: UInt32(mesh.boneCount - 1))), weights: backing.weights[$0])
            }
            let triangles = mesh.triangles.map { SIMD4($0, 0) }
            func upload<T>(_ values: [T]) throws -> MTLBuffer {
                guard let buffer = values.withUnsafeBytes({
                    device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared)
                }) else { throw LoadError("Could not allocate GPU memory for a mesh-bound model.") }
                return buffer
            }
            posable.append(Skinned(model: described.count,
                                   vertices: try upload(vertices), triangles: try upload(triangles), bound: try upload(model.splats),
                                   posed: try makeBuffer(vertices.count * MemoryLayout<SIMD4<Float>>.stride),
                                   posedNormals: try makeBuffer(vertices.count * MemoryLayout<SIMD4<Float>>.stride),
                                   vertexCount: vertices.count, boneCount: mesh.boneCount,
                                   pose: [simd_float4x4](repeating: matrix_identity_float4x4, count: mesh.boneCount),
                                   given: [simd_float4x4](repeating: matrix_identity_float4x4, count: mesh.boneCount),
                                   parts: model.rigidParts, steps: [PartStep](repeating: PartStep(), count: model.rigidParts.count)))
            let bounds = model.bounds
            // A bound splat's covariance is J C J^T; its trace follows from the triangle's edges.
            func trace(_ splat: BoundSplat) -> Float {
                let triangle = mesh.triangles[Int(splat.face)]
                let e1 = mesh.positions[Int(triangle.y)] - mesh.positions[Int(triangle.x)]
                let e2 = mesh.positions[Int(triangle.z)] - mesh.positions[Int(triangle.x)]
                return splat.cuu * simd_length_squared(e1) + 2 * splat.cuv * simd_dot(e1, e2) + splat.cvv * simd_length_squared(e2)
            }
            let widest = model.splats.reduce(Float(0)) { max($0, trace($1)) }
            // As for clouds: the few largest splats (a far backdrop's, say)
            // must not make every pixel walk its whole list.
            let sampled = stride(from: 0, to: model.splats.count, by: max(model.splats.count / 20_000, 1)).map { trace(model.splats[$0]) }.sorted()
            let usual = sampled.isEmpty ? widest : sampled[min(sampled.count * 95 / 100, sampled.count - 1)]
            described.append(Model(first: all.count, count: model.splats.count, center: bounds.center, radius: bounds.radius,
                                   margin: Renderer.reach(covarianceTrace: widest) * model.reach,
                                   oriented: !model.doubleSided,
                                   surface: true,
                                   stray: Renderer.reach(covarianceTrace: usual) * 0.5,
                                   levels: model.levels.map { (all.count + $0.splats.lowerBound, $0.splats.count, $0.spacing) },
                                   framing: model.framing ?? bounds,
                                   clusters: model.clusters,
                                   clusterStarts: model.clusterStarts.map { $0.map { all.count + $0 } }))
            all.append(contentsOf: [GPUSplat](repeating: .empty,
                                              count: model.splats.count))
        }
        // Spherical harmonics, lined up with the splat buffer: zero for
        // splats without them (coarser levels, mesh-bound models).
        var harmonics: MTLBuffer?
        if clouds.contains(where: { !$0.sh.isEmpty }) {
            let stride = SplatCloud.shStride * MemoryLayout<Float16>.stride
            harmonics = try makeBuffer(all.count * stride)
            memset(harmonics!.contents(), 0, harmonics!.length)
            for (cloud, model) in zip(clouds, described) where cloud.sh.count == cloud.count * SplatCloud.shStride {
                cloud.sh.withUnsafeBytes { harmonics!.contents().advanced(by: model.levels[0].first * stride).copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
            }
        }
        harmonicsBuffer = harmonics
        guard let splats = all.withUnsafeBytes({
            device.makeBuffer(bytes: $0.baseAddress ?? UnsafeRawPointer(bitPattern: 16)!, length: max($0.count, 16), options: .storageModeShared)
        }) else { throw LoadError("Could not allocate GPU memory for \(all.count) splats.") }

        projectedBuffer = try makeBuffer(total * MemoryLayout<ProjectedSplat>.stride)
        boxBuffer = try makeBuffer(total * MemoryLayout<SIMD4<UInt16>>.stride)
        surfaceBuffer = try makeBuffer(total * MemoryLayout<SplatSurface>.stride)
        rayBuffer = try makeBuffer(total * 48)
        keyBuffers = [try makeBuffer(total * word), try makeBuffer(total * word)]
        seedBuffers = [try makeBuffer(total * 2 * word), try makeBuffer(total * 2 * word)]
        visibleState = try RadixSorter.makeState(device: device)
        visibleScratch = try sorter.makeScratch(device: device, capacity: total)

        entryBuffers = [try makeBuffer(entries * 2 * word), try makeBuffer(entries * 2 * word)]
        entryCapacity = entries
        roundStates = try (1..<Renderer.splitRounds).map { _ in try RadixSorter.makeState(device: device) }
        entryState = try RadixSorter.makeState(device: device)
        splitCounts = try makeBuffer(chunks * Renderer.splitFan * word)
        splitRunTotals = try makeBuffer(runs * Renderer.splitFan * word)
        splitChildTotals = try makeBuffer(Renderer.splitFan * word)
        splitMasks = try makeBuffer(entries * MemoryLayout<UInt16>.stride)

        // A sample of the scene's colours, for fitting a palette to it.
        var colors: [SIMD3<Float>] = []
        func sample(_ packed: [UInt32]) {
            for index in stride(from: 0, to: packed.count, by: max(1, packed.count / 20_000)) {
                let c = packed[index]
                colors.append(SIMD3(Float(c & 255), Float((c >> 8) & 255), Float((c >> 16) & 255)) / 255)
            }
        }
        for cloud in clouds { sample(cloud.splats.map(\.color)) }
        for model in bound { sample(model.splats.map(\.color)) }
        sceneColors = colors
        sceneColorsVersion += 1

        splatBuffer = splats
        models = described
        skinned = posable
        triangleSource = bound.map { ($0.mesh, $0.doubleSided) }
        triangleMeshesStale = true
        occlusionFrame = nil
        self.instances = instances
        count = total
        lodHistory = [:]            // the levels chosen last frame were another scene's,
        posedClusters = [:]         // and so were the cluster spheres kept by model number
        sceneVersion += 1
        structureVersion += 1
    }

    /// Moves the instances. They must name the same models, in the same
    /// order, as the instances the scene was set up with.
    func setInstances(_ moved: [SplatInstance]) {
        guard moved.count == instances.count, zip(moved, instances).allSatisfy({ $0.model == $1.model }) else {
            assertionFailure("setInstances cannot add, remove or re-model instances; use setScene")
            return
        }
        instances = moved
        sceneVersion += 1
    }

    /// Poses a mesh-bound model: one matrix per bone, taking rest-pose
    /// positions to posed ones. `index` counts the bound models given to
    /// setScene. The splats are rebuilt on the GPU before the next frame.
    func setPose(_ pose: [simd_float4x4], ofBound index: Int) {
        guard skinned.indices.contains(index), pose.count == skinned[index].boneCount else {
            assertionFailure("setPose needs one matrix per bone of an existing bound model")
            return
        }
        skinned[index].given = pose
        take(pose, forBound: index)
    }

    private func take(_ pose: [simd_float4x4], forBound index: Int) {
        skinned[index].pose = pose
        skinned[index].stale = true
        skinned[index].unskinned = true
        models[skinned[index].model].poseVersion += 1
        sceneVersion += 1
    }

    // MARK: Rigid parts on the art grid

    /// Where a rigid part was last put: the art pixel its pivot is on,
    /// counted from the pixel the scene's centre is on, its turning as whole
    /// steps about each axis, with the size of a step as a power of the
    /// square root of two, and under a perspective camera its distance as
    /// whole steps of the same size, in the distance's logarithm.
    private struct PartStep {
        var pixel = SIMD2<Float>.zero
        var turn = SIMD3<Float>.zero
        var octave: Float = 0
        var depth: Float = 0
        var known = false
    }

    /// The nearest whole number, but the one it was last time for as long as
    /// that is within three quarters: a part that sits halfway between two
    /// pixels must not jump to and fro between them.
    private static func whole(_ value: Float, last: Float, known: Bool) -> Float {
        known && abs(value - last) <= 0.75 ? last : value.rounded()
    }

    /// Puts every model's rigid parts on the art grid for this frame's
    /// camera (`--snap-objects`, `--snap-turns`), or back where their poses
    /// have them if `on` is false. `origin` is the art pixel the scene's
    /// centre is on, which a snapped camera keeps whole: counted from there,
    /// a pan leaves every part on the pixel it was on.
    private func placeParts(camera: Camera, uniforms: Uniforms, origin: SIMD2<Float>, on: Bool) {
        let places = on && options.pixel.snapObjects, turns = on && options.pixel.snapTurns
        for index in skinned.indices where !skinned[index].parts.isEmpty {
            let item = skinned[index]
            var pose = item.given
            let placed = instances.filter { $0.model == item.model }
            // (A model drawn in several places would need a pose for each.)
            if places || turns, placed.count == 1, pose.count == item.boneCount {
                let modelView = camera.viewMatrix * placed[0].transform
                let stretch = placed[0].transform.linear.largestStretch
                var turned = [simd_float3x3](repeating: matrix_identity_float3x3, count: item.parts.count)
                for (number, part) in item.parts.enumerated() where pose.indices.contains(part.frame) {
                    let motion = pose[part.frame]
                    let columns = motion.linear.columns
                    guard simd_length(columns.0) > 1e-6, simd_length(columns.1) > 1e-6, simd_length(columns.2) > 1e-6 else { continue }
                    let rotation = simd_float3x3(simd_normalize(columns.0), simd_normalize(columns.1), simd_normalize(columns.2))
                    turned[number] = rotation
                    let at = motion * SIMD4(part.pivot, 1), seen = modelView * at
                    let depth = uniforms.ortho > 0 ? uniforms.ortho : -seen.z
                    guard depth > uniforms.near else { continue }
                    var step = item.steps[number]
                    var change = matrix_identity_float4x4          // what is done to the part where its pose has it
                    // A step moves the part's rim by about one art pixel:
                    // that is its size in radians, and as a share of the
                    // part's distance. It goes in half octaves, so that it
                    // does not creep as the part nears the camera.
                    let across = max(part.radius * stretch * uniforms.focal / depth, 1)
                    step.octave = Renderer.whole(-2 * log2(across), last: step.octave, known: step.known)
                    let size = pow(2, step.octave / 2)
                    if turns {
                        // Its turning from rest, or from the part it is on, as a vector along the axis.
                        let base = part.within.flatMap { turned.indices.contains($0) && $0 < number ? turned[$0] : nil } ?? matrix_identity_float3x3
                        var own = simd_quatf(base.transpose * rotation)
                        if own.real < 0 { own = simd_quatf(vector: -own.vector) }
                        let sine = simd_length(own.imag), angle = 2 * atan2(sine, own.real)
                        let vector = sine > 1e-7 ? own.imag / sine * angle : .zero
                        step.turn = SIMD3(Renderer.whole(vector.x / size, last: step.turn.x, known: step.known),
                                          Renderer.whole(vector.y / size, last: step.turn.y, known: step.known),
                                          Renderer.whole(vector.z / size, last: step.turn.z, known: step.known))
                        let stepped = step.turn * size, through = simd_length(stepped)
                        turned[number] = base * (through > 0 ? simd_float3x3(simd_quatf(angle: through, axis: stepped / through)) : matrix_identity_float3x3)
                        change = simd_float4x4(simd_quatf(turned[number] * rotation.transpose))
                    }
                    var pivot = SIMD3(at.x, at.y, at.z)
                    if places, part.within == nil {
                        let pixel = uniforms.focal * SIMD2(seen.x * uniforms.stretch, seen.y) / depth + uniforms.shift - origin
                        step.pixel = SIMD2(Renderer.whole(pixel.x, last: step.pixel.x, known: step.known),
                                           Renderer.whole(pixel.y, last: step.pixel.y, known: step.known))
                        let off = step.pixel - pixel
                        var moved = SIMD3(off.x / uniforms.stretch, off.y, 0) * (depth / uniforms.focal)
                        if uniforms.ortho == 0 {
                            // Nearer is larger: the part comes and goes in
                            // steps too, each of which grows or shrinks it
                            // by a pixel at the rim. It is slid along its
                            // own line of sight, which leaves its pixel be.
                            step.depth = Renderer.whole(log(depth) / size, last: step.depth, known: step.known)
                            let stepped = exp(step.depth * size) / depth
                            moved = (SIMD3(seen.x, seen.y, seen.z) + moved) * stepped - SIMD3(seen.x, seen.y, seen.z)
                        }
                        pivot += modelView.linear.inverse * moved
                    }
                    step.known = true
                    skinned[index].steps[number] = step
                    if !turns && part.within != nil { continue }
                    // Turned about the pivot where the pose has it, and then moved to where the pivot goes.
                    change = .translation(pivot) * change * .translation(-SIMD3(at.x, at.y, at.z))
                    for bone in part.bones where pose.indices.contains(bone) { pose[bone] = change * pose[bone] }
                }
            }
            if pose != item.pose { take(pose, forBound: index) }
        }
    }

    /// Encodes the passes that bring every re-posed model's splats up to
    /// date: move the mesh's vertices, then rebuild the splats bound to it.
    private func encodePoses(_ encoder: MTLComputeCommandEncoder) {
        for index in skinned.indices where skinned[index].stale || skinned[index].smooth != options.smoothNormals {
            let item = skinned[index], model = models[item.model]
            // Which splats to rebuild. A splat follows its triangle, and a
            // triangle the bones of its three corners, so a cluster of
            // triangles none of whose bones has moved since the last rebuild
            // still has its splats where they belong. Every level lays its
            // splats out cluster by cluster, so what is left is a few runs
            // of the buffer: in a scene where a flame, a flag or a figure
            // moves and the rest stands still, a small part of it.
            var runs = [0..<model.count]
            if options.partialRebuild, !item.whole, item.smooth == options.smoothNormals, item.rebuiltPose.count == item.pose.count,
               !model.clusters.isEmpty, model.clusterStarts.count == model.levels.count {
                let moved = Set(item.pose.indices.filter { item.pose[$0] != item.rebuiltPose[$0] }.map { UInt32($0) })
                runs = []
                if !moved.isEmpty {
                    let dirty = model.clusters.map { $0.bones.contains(where: moved.contains) }
                    for starts in model.clusterStarts {
                        for cluster in dirty.indices where dirty[cluster] && starts[cluster + 1] > starts[cluster] {
                            let run = (starts[cluster] - model.first)..<(starts[cluster + 1] - model.first)
                            if let last = runs.last, last.upperBound == run.lowerBound {
                                runs[runs.count - 1] = last.lowerBound..<run.upperBound
                            } else {
                                runs.append(run)
                            }
                        }
                    }
                }
            }
            skinned[index].stale = false
            skinned[index].whole = false
            skinned[index].smooth = options.smoothNormals
            skinned[index].rebuiltPose = item.pose
            if runs.isEmpty { continue }
            // A fresh buffer per pose, as for instances: earlier frames may still be waiting to read theirs.
            guard let bones = item.pose.withUnsafeBytes({
                device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared)
            }) else { continue }
            func run(_ kernel: MTLComputePipelineState, threads: Int) {
                encoder.setComputePipelineState(kernel)
                encoder.dispatchThreads(
                    MTLSize(width: threads, height: 1, depth: 1),
                    threadsPerThreadgroup: MTLSize(width: min(threads, kernel.threadExecutionWidth), height: 1, depth: 1))
            }
            var vertexCount = UInt32(item.vertexCount)
            encoder.setBuffer(item.vertices, offset: 0, index: 0)
            encoder.setBuffer(bones, offset: 0, index: 1)
            encoder.setBuffer(item.posed, offset: 0, index: 2)
            encoder.setBytes(&vertexCount, length: MemoryLayout<UInt32>.stride, index: 3)
            encoder.setBuffer(item.posedNormals, offset: 0, index: 4)
            run(skinKernel, threads: item.vertexCount)
            skinned[index].unskinned = false

            encoder.setBuffer(item.bound, offset: 0, index: 0)
            encoder.setBuffer(item.triangles, offset: 0, index: 1)
            encoder.setBuffer(item.posed, offset: 0, index: 2)
            encoder.setBuffer(splatBuffer, offset: model.first * MemoryLayout<GPUSplat>.stride, index: 3)
            encoder.setBuffer(item.posedNormals, offset: 0, index: 5)
            var smooth: UInt32 = options.smoothNormals ? 1 : 0
            encoder.setBytes(&smooth, length: MemoryLayout<UInt32>.stride, index: 6)
            for splats in runs {
                var splatCount = UInt32(splats.count)
                encoder.setBufferOffset(splats.lowerBound * MemoryLayout<BoundSplat>.stride, index: 0)
                encoder.setBufferOffset((model.first + splats.lowerBound) * MemoryLayout<GPUSplat>.stride, index: 3)
                encoder.setBytes(&splatCount, length: MemoryLayout<UInt32>.stride, index: 4)
                run(rebuildKernel, threads: splats.count)
            }
        }
    }

    /// A sphere around every instance: `tight` contains every splat centre,
    /// and is what the depth sort's key range covers; otherwise outliers are
    /// ignored, which is better for framing the camera.
    func sceneBounds(tight: Bool = false) -> (center: SIMD3<Float>, radius: Float) {
        guard !instances.isEmpty else { return (.zero, 1) }
        let spheres = instances.map { instance -> (center: SIMD3<Float>, radius: Float) in
            let model = models[instance.model]
            let sphere = tight ? (model.center, model.radius) : model.framing
            let centre = instance.transform * SIMD4(sphere.0, 1)
            // The stretch is an estimate from below, so the tight sphere gets a margin.
            return (SIMD3(centre.x, centre.y, centre.z),
                    sphere.1 * instance.transform.linear.largestStretch * (tight ? 1.02 : 1))
        }
        let centre = spheres.reduce(SIMD3<Float>.zero) { $0 + $1.center } / Float(spheres.count)
        return (centre, spheres.reduce(Float(1e-6)) { max($0, simd_distance($1.center, centre) + $1.radius) })
    }

    /// What the cull pass needs for each instance it has to look at under a
    /// given view. An instance whose bounding sphere lies wholly outside the
    /// view is left out, if instance culling is on.
    private func gpuInstances(view: simd_float4x4, uniforms: Uniforms, remember: Bool = false) -> [GPUInstance] {
        // With a budget, coarsen every level choice together until what
        // reaches the cull pass fits: the number of splats falls with the
        // square of their spacing, so the threshold grows by the square root
        // of how far over the budget the frame is.
        var threshold = options.lodPixels
        var placed = gpuInstances(view: view, uniforms: uniforms, threshold: threshold)
        if options.levelOfDetail && options.splatBudget > 0 {
            for _ in 0..<6 {
                let total = placed.reduce(0) { $0 + Int($1.count) }
                guard total > options.splatBudget else { break }
                threshold *= (Float(total) / Float(options.splatBudget)).squareRoot() * 1.05
                placed = gpuInstances(view: view, uniforms: uniforms, threshold: threshold)
            }
        }
        if remember { lodHistory = lodChoices }
        return placed
    }

    // Per instance and cluster, the level drawn last frame and the level
    // chosen this time; a cluster changes level only once the threshold is
    // passed by a margin, so that one sitting on it does not flip back and
    // forth as the camera drifts.
    private var lodHistory: [Int: [Int]] = [:]
    private var lastPlaced: [GPUInstance] = []     // what the last prepared frame sent to the cull pass
    private var lodChoices: [Int: [Int]] = [:]
    private static let lodHysteresis: Float = 1.15

    // Each skinned model's cluster spheres as posed, by pose version.
    private var posedClusters: [Int: (version: Int, spheres: [(center: SIMD3<Float>, radius: Float)])] = [:]

    /// A model's cluster spheres where its pose has carried them. A vertex
    /// skinned by linear blending lies in the convex hull of where each of
    /// its bones alone would take it, so a sphere round every bone's copy of
    /// the cluster's rest sphere holds the posed cluster.
    private func clusterSpheres(of modelIndex: Int) -> [(center: SIMD3<Float>, radius: Float)] {
        let model = models[modelIndex]
        if let cached = posedClusters[modelIndex], cached.version == model.poseVersion { return cached.spheres }
        let pose = skinned.first(where: { $0.model == modelIndex })?.pose ?? []
        let spheres: [(center: SIMD3<Float>, radius: Float)] = model.clusters.map { cluster in
            let copies: [(SIMD3<Float>, Float)] = cluster.bones.compactMap { bone in
                guard Int(bone) < pose.count else { return nil }
                let m = pose[Int(bone)]
                let c = m * SIMD4(cluster.center, 1)
                return (SIMD3(c.x, c.y, c.z), cluster.radius * m.linear.largestStretch)
            }
            guard !copies.isEmpty else { return (cluster.center, cluster.radius) }
            let centre = copies.reduce(SIMD3<Float>.zero) { $0 + $1.0 } / Float(copies.count)
            return (centre, copies.reduce(Float(0)) { max($0, simd_distance($1.0, centre) + $1.1) })
        }
        posedClusters[modelIndex] = (model.poseVersion, spheres)
        return spheres
    }

    private func gpuInstances(view: simd_float4x4, uniforms: Uniforms, threshold: Float) -> [GPUInstance] {
        // The view's side planes, a few pixels out to allow for the low-pass filter.
        // A lens shift moves the picture off the axis; widening both sides by it keeps the test safe.
        let slope = (uniforms.viewport * 0.5 + abs(uniforms.shift) + 8) / (uniforms.focal * SIMD2(uniforms.stretch, 1))
        let slant = (1 + slope * slope).squareRoot()
        func outside(_ centre: SIMD4<Float>, _ radius: Float) -> Bool {
            let depth = -centre.z
            if depth + radius < uniforms.near { return true }
            if uniforms.ortho > 0 {
                return abs(centre.x) - uniforms.ortho * slope.x > radius || abs(centre.y) - uniforms.ortho * slope.y > radius
            }
            return abs(centre.x) - depth * slope.x > radius * slant.x || abs(centre.y) - depth * slope.y > radius * slant.y
        }
        lodChoices = [:]
        var placed: [GPUInstance] = []
        var first = 0
        for (index, instance) in instances.enumerated() {
            let model = models[instance.model]
            // An instance that has moved or been re-posed since the occlusion
            // buffer was filled cannot be tested against it.
            let moved = occlusionFrame.map { $0.transforms[index] != instance.transform || $0.poses[index] != model.poseVersion } ?? true
            let modelView = view * instance.transform
            let stretch = instance.transform.linear.largestStretch
            let centre = modelView * SIMD4(model.center, 1)
            let radius = (model.radius + model.margin) * stretch * 1.02
            let depth = -centre.z
            if options.cullInstances {
                if depth + radius < uniforms.near { continue }
                if uniforms.ortho > 0 {
                    // The view is a box: as wide everywhere as at the camera's distance.
                    if abs(centre.x) - uniforms.ortho * slope.x > radius || abs(centre.y) - uniforms.ortho * slope.y > radius { continue }
                } else if abs(centre.x) - depth * slope.x > radius * slant.x || abs(centre.y) - depth * slope.y > radius * slant.y { continue }
            }
            let normal = modelView.linear.inverse.transpose
            func place(splat: Int, count: Int) {
                placed.append(GPUInstance(modelView: modelView,
                                          normal0: SIMD4(normal.columns.0, 0), normal1: SIMD4(normal.columns.1, 0),
                                          normal2: SIMD4(normal.columns.2, 0),
                                          eye: modelView.inverse.columns.3,
                                          first: UInt32(first), splat: UInt32(splat), count: UInt32(count),
                                          flags: (model.oriented && options.cullBackFaces ? 1 : 0) | (moved ? 2 : 0) | (model.surface ? 4 : 0),
                                          index: UInt32(index), bounds: SIMD4(model.center, model.radius)))
                first += count
            }
            if options.levelOfDetail && options.clusterLOD && !model.clusters.isEmpty && model.clusterStarts.count == model.levels.count {
                // Each cluster of nearby triangles takes the coarsest level
                // whose splats are close enough together at its own nearest
                // point, and is skipped if it is out of view. Every level
                // covers each triangle on its own, so neighbouring clusters
                // at different levels still meet without a gap. Neighbours
                // at the same level lie next to each other in the splat
                // buffer and go to the GPU as one run.
                let spheres = clusterSpheres(of: instance.model)
                // (Only a history of this same model: one left by another scene's
                // instance at this place has another's clusters and levels.)
                let previous = lodHistory[index].flatMap { $0.count == spheres.count ? $0 : nil }
                var chosen = [Int](repeating: -1, count: spheres.count)
                var run: (level: Int, start: Int, end: Int)?
                for (c, sphere) in spheres.enumerated() {
                    let centre = modelView * SIMD4(sphere.center, 1)
                    let reach = (sphere.radius + model.margin) * stretch
                    if options.cullInstances && outside(centre, reach) {
                        if let r = run { place(splat: r.start, count: r.end - r.start); run = nil }
                        continue
                    }
                    // Judged at the cluster's nearest point (its triangles; the margin for wide splats is only for culling).
                    let pixelsPerUnit = uniforms.focal * stretch / (uniforms.ortho > 0 ? uniforms.ortho : max(-centre.z - sphere.radius * stretch, uniforms.near))
                    // (Times its grain: faces built coarser than the level's spacing.)
                    let pixelsPerSpacing = pixelsPerUnit * (c < model.clusters.count ? model.clusters[c].grain : 1)
                    var level = 0
                    for l in model.levels.indices.dropFirst() where model.levels[l].spacing * pixelsPerSpacing <= threshold { level = l }
                    if let was = previous?[c], was >= 0, was < model.levels.count, was != level {
                        // Coarser only once it is well inside the threshold; finer only once the old level is well outside it.
                        if level > was, model.levels[level].spacing * pixelsPerSpacing * Renderer.lodHysteresis > threshold {
                            level = was
                            while level < model.levels.count - 1, model.levels[level + 1].spacing * pixelsPerSpacing * Renderer.lodHysteresis <= threshold { level += 1 }
                        } else if level < was, model.levels[was].spacing * pixelsPerSpacing <= threshold * Renderer.lodHysteresis {
                            level = was
                        }
                    }
                    chosen[c] = level
                    let starts = model.clusterStarts[level]
                    if let r = run, r.level == level, r.end == starts[c] {
                        run = (level, r.start, starts[c + 1])
                    } else {
                        if let r = run { place(splat: r.start, count: r.end - r.start) }
                        run = (level, starts[c], starts[c + 1])
                    }
                }
                if let r = run { place(splat: r.start, count: r.end - r.start) }
                lodChoices[index] = chosen
                continue
            }
            // Level of detail: the coarsest level whose splats, towards the
            // instance's near side, are close enough together on screen.
            var level = model.levels[0]
            if options.levelOfDetail {
                // (Halfway from its centre to its near side: judged by the
                // very nearest point, a model that fills the view would
                // never be coarsened.)
                let pixelsPerUnit = uniforms.focal * stretch / (uniforms.ortho > 0 ? uniforms.ortho : max(depth - 0.5 * radius, uniforms.near))
                for coarser in model.levels.dropFirst() where coarser.spacing * pixelsPerUnit <= threshold { level = coarser }
            }
            place(splat: level.first, count: level.count)
        }
        return placed
    }

    /// Splats that reached the screen, the tile size chosen and the tile
    /// entries written, as of the last frame the GPU finished.
    var statistics: (visible: Int, tileSize: Int, entries: Int) {
        guard let visibleState, let entryState else { return (0, 0, 0) }
        return (Int(visibleState.contents().load(as: CountState.self).count),
                Int(gridBuffer.contents().load(as: TileGrid.self).size),
                Int(entryState.contents().load(as: CountState.self).count))
    }

    private func uniforms(camera: Camera, size: SIMD2<Float>, focal: Float? = nil, stretch: Float = 1) -> Uniforms {
        let view = camera.viewMatrix
        // Sort keys cover the part of the scene's depth range that lies
        // beyond the near plane, so the 16 bits are spent on depths that can
        // actually be drawn.
        let (center, radius) = sceneBounds(tight: true)
        let near = camera.distance * 0.01
        // (With a radial sort the keys are distances from the camera, which
        // away from its axis are longer than depths: the range is then from
        // the nearest point of the scene's sphere to its farthest.)
        let viewCentre = view * SIMD4(center, 1)
        let centreDepth = options.radialSort ? simd_length(SIMD3(viewCentre.x, viewCentre.y, viewCentre.z)) : -viewCentre.z
        let nearest = max(centreDepth - radius, near)
        let depthRange = max(centreDepth + radius - nearest, radius * 1e-6)
        let light = view * SIMD4(lightDirection, 0)
        let focal = focal ?? size.y / (2 * tan(camera.fovY / 2))
        var uniforms = Uniforms(viewport: size,
                        focal: focal,
                        near: near,
                        background: options.background,
                        light: SIMD4(simd_normalize(SIMD3(light.x, light.y, light.z)), options.ambient),
                        keyScale: Float((1 << options.depthBits) - 1) / depthRange,
                        count: UInt32(count),
                        minTileSize: UInt32(Renderer.minTileSize(for: size)),
                        entryCapacity: UInt32(entryCapacity),
                        flags: options.flags | (harmonicsBuffer != nil && options.sphericalHarmonics ? 32768 : 0),     // FLAG_SH
                        filterVariance: options.filterVariance,
                        maxCut: options.cutoff,
                        show: options.show.rawValue,
                        depthNear: nearest,
                        depthFar: nearest + depthRange,
                        instanceCount: UInt32(instances.count),
                        keyMax: UInt32((1 << options.depthBits) - 1),
                        // Plus two steps of the sort key, within which the order of centres is not exact.
                        reach: (instances.map { models[$0.model].stray * $0.transform.linear.largestStretch }.max() ?? 0)
                            + 2 * depthRange / Float((1 << options.depthBits) - 1),
                        rampCount: UInt32(rampCount),
                        rampSteps: UInt32(options.pixel.rampSteps),
                        topK: UInt32(options.pixel.topK),
                        time: time,
                        minSplatPixels: options.minSplatPixels,
                        shape: options.pixel.splatShape.code,
                        motion: options.motion.code, motionSpeed: options.motionSpeed, motionAmount: options.motionAmount,
                        detailStrength: options.detailTiles,
                        lampCount: UInt32(lampCount),
                        sun: options.sun * sunUp,
                        specular: options.material.specular, roughness: options.material.roughness,
                        metallic: options.material.metallic, clearcoat: options.material.clearcoat,
                        anisotropy: options.material.anisotropy, rim: options.material.rim, stretch: stretch,
                        ortho: options.orthographic ? camera.distance : 0,
                        rimColor: SIMD4(options.material.rimColor, 1),
                        viewToWorld: view.inverse,
                        glassBelow: options.effects.glassBelow,
                        stableOrder: options.stableOrder * depthRange,
                        sunColor: SIMD4(options.sunColor, 1))
        // Lens shift moves the whole picture by a share of its height (in raster pixels, x across in the
        // art grid's own pixels). Everything that projects or casts rays goes through `shift`, so it all
        // follows: the rasteriser, rays for the sky, fog and water, the dither lattice, history.
        let pictureHeight = focal * 2 * tan(camera.fovY / 2)
        uniforms.shift = -camera.lensShift * pictureHeight * SIMD2(stretch, 1)
        return uniforms
    }

    /// The smallest tile that divides the target into at most 256 tiles
    /// across and down, which is as far as the splitting rounds reach.
    private static func minTileSize(for size: SIMD2<Float>) -> Int {
        max(smallestTile, (Int(max(size.x, size.y)) + tileSide - 1) / tileSide)
    }

    /// Encodes one frame into `target` and returns the command buffer,
    /// uncommitted, so the caller can present a drawable or read the texture
    /// back. The texture must allow shader writes. If a G-buffer of the same
    /// size is given, its depth and normal textures are filled too.
    func draw(camera: Camera, target: MTLTexture, gBuffer: GBuffer? = nil) -> MTLCommandBuffer? {
        guard let commands = queue.makeCommandBuffer() else { return nil }
        // Side by side: the same view twice, each half the target's width,
        // the left by the frame's own pipeline and the right by another.
        if let other = options.compare, other != options.pipeline, gBuffer == nil, profileStage == nil, target.width >= 64,
           let join = joinHalvesKernel, let halves = halfTargets(width: target.width / 2, height: target.height) {
            let shown = options
            options.compare = nil
            // (What a picture remembers of the one before it would be the other half's.)
            (options.pixel.hysteresis, options.pixel.surfaceHistory) = (false, false)
            var drawn = encode(camera: camera, target: halves.left, into: commands)
            options.pipeline = other
            drawn = drawn && encode(camera: camera, target: halves.right, into: commands)
            let across = options.pixel.pixelsAcross
            options = shown
            options.pixel.pixelsAcross = across
            guard drawn, let encoder = commands.makeComputeCommandEncoder() else { return nil }
            encoder.setComputePipelineState(join)
            encoder.setTexture(halves.left, index: 0)
            encoder.setTexture(halves.right, index: 1)
            encoder.setTexture(target, index: 2)
            let width = join.threadExecutionWidth
            encoder.dispatchThreads(MTLSize(width: target.width, height: target.height, depth: 1),
                                    threadsPerThreadgroup: MTLSize(width: width, height: join.maxTotalThreadsPerThreadgroup / width, depth: 1))
            encoder.endEncoding()
            return commands
        }
        return encode(camera: camera, target: target, into: commands, gBuffer: gBuffer) ? commands : nil
    }

    /// Encodes one picture by the pipeline the options name.
    private func encode(camera: Camera, target: MTLTexture, into commands: MTLCommandBuffer, gBuffer: GBuffer? = nil) -> Bool {
        // The texel pipeline draws the scene into its probes with the passes
        // below and puts their texels on screen itself (see TexelSplat.swift).
        // A caller that wants a G-buffer, or to time the tile pipeline's
        // stages, gets the tile pipeline.
        if options.pipeline == .texels, gBuffer == nil, profileStage == nil {
            return drawTexels(camera: camera, target: target, into: commands)
        }
        // The deferred pipeline is the tile pipeline with nothing lit in the
        // cull pass and one surface to a pixel; the pass that lights the
        // pixels comes after the rasteriser (see Deferred.swift). The
        // triangle pipeline has that same pass light what it draws from the
        // meshes instead (see Triangles.swift).
        if options.pipeline == .deferred || options.pipeline == .triangles {
            let shown = options
            options = DeferredOptions.frameOptions(shown)
            defer {
                // (Pixels tied to the model without a number take the number of the moment, and keep it.)
                let across = options.pixel.pixelsAcross
                options = shown
                options.pixel.pixelsAcross = across
            }
            return encodeFrame(into: commands, camera: camera, target: target, gBuffer: gBuffer)
        }
        return encodeFrame(into: commands, camera: camera, target: target, gBuffer: gBuffer)
    }

    // Side by side (`--compare`): the two halves, and the pass that joins them.
    private lazy var joinHalvesKernel = try? makeKernel("joinHalves")
    private var halves: (left: MTLTexture, right: MTLTexture)?
    private func halfTargets(width: Int, height: Int) -> (left: MTLTexture, right: MTLTexture)? {
        if let halves, halves.left.width == width, halves.left.height == height { return halves }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Renderer.colorFormat, width: width, height: height, mipmapped: false)
        descriptor.usage = [.shaderWrite, .shaderRead]
        guard let left = device.makeTexture(descriptor: descriptor), let right = device.makeTexture(descriptor: descriptor) else { return nil }
        halves = (left, right)
        return halves
    }

    // MARK: The triangle pipeline

    /// The triangle pipeline's meshes and render passes, made when it is first chosen.
    private lazy var triangleRasteriser = try? TriangleRasteriser(device: device, library: library)
    private lazy var closeCracksKernel = try? makeKernel("closeCracks")
    private lazy var takeNearerKernel = try? makeKernel("takeNearer")
    private var triangleSource: [(mesh: SkinnedMesh, doubleSided: Bool)] = []
    private var triangleMeshesStale = true

    /// Whether the scene has any mesh for the triangle pipeline to draw (a
    /// cloud of splats from a file has none).
    var hasTriangles: Bool { !skinned.isEmpty }

    /// Triangles the triangle pipeline drew last frame, over all instances.
    var trianglesDrawn: Int? { options.pipeline == .triangles ? triangleRasteriser?.trianglesDrawn : nil }

    /// Encodes the triangle pipeline's part of a frame: the posed meshes
    /// drawn onto the art grid, unlit, and before that the shadow maps the
    /// frame wants, from the same meshes.
    private func encodeTriangles(into commands: MTLCommandBuffer, art: ArtTargets, uniforms: Uniforms, view: simd_float4x4,
                                 width: Int, height: Int) -> Bool {
        guard let rasteriser = triangleRasteriser else { return false }
        if triangleMeshesStale {
            guard (try? rasteriser.setMeshes(triangleSource)) != nil else { return false }
            triangleMeshesStale = false
        }
        // The meshes' vertices, where the bones have carried them. (The
        // splats bound to them are left as they are, for the next frame a
        // pipeline that draws splats is asked for.)
        let unposed = skinned.indices.filter { skinned[$0].unskinned }
        if !unposed.isEmpty {
            guard let encoder = commands.makeComputeCommandEncoder() else { return false }
            for index in unposed {
                let item = skinned[index]
                guard let bones = item.pose.withUnsafeBytes({
                    device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared)
                }) else { continue }
                var vertexCount = UInt32(item.vertexCount)
                encoder.setComputePipelineState(skinKernel)
                encoder.setBuffer(item.vertices, offset: 0, index: 0)
                encoder.setBuffer(bones, offset: 0, index: 1)
                encoder.setBuffer(item.posed, offset: 0, index: 2)
                encoder.setBytes(&vertexCount, length: MemoryLayout<UInt32>.stride, index: 3)
                encoder.setBuffer(item.posedNormals, offset: 0, index: 4)
                encoder.dispatchThreads(
                    MTLSize(width: item.vertexCount, height: 1, depth: 1),
                    threadsPerThreadgroup: MTLSize(width: min(item.vertexCount, skinKernel.threadExecutionWidth), height: 1, depth: 1))
                skinned[index].unskinned = false
            }
            encoder.endEncoding()
        }
        let meshOf = Dictionary(uniqueKeysWithValues: skinned.enumerated().map { ($1.model, $0) })
        let draws = instances.enumerated().compactMap { index, instance -> TriangleRasteriser.Draw? in
            guard let mesh = meshOf[instance.model] else { return nil }
            return TriangleRasteriser.Draw(mesh: mesh, positions: skinned[mesh].posed, normals: skinned[mesh].posedNormals,
                                           transform: instance.transform, index: index)
        }
        instanceCounts = (draws.count, instances.count)
        // The depth buffer spans the scene's sphere, from the near plane on.
        let (center, radius) = sceneBounds(tight: true)
        let centreDepth = -(view * SIMD4(center, 1)).z
        let near = max(centreDepth - 1.05 * radius, uniforms.near), far = max(centreDepth + 1.05 * radius, 2 * near)
        let frame = TriangleFrame(viewToWorld: view.inverse, light: uniforms.light, background: uniforms.background,
                                  size: SIMD2(Float(width), Float(height)), shift: uniforms.shift,
                                  focal: uniforms.focal, stretch: uniforms.stretch, ortho: uniforms.ortho, near: near, far: far,
                                  time: time, depthNear: uniforms.depthNear, depthFar: uniforms.depthFar, show: options.show.rawValue,
                                  flags: (options.sheen ? 1 : 0) | (options.effects.sky.on ? 2 : 0))
        let wantsSun = options.shadows || options.subsurface > 0 || options.effects.needsShadowMap
        // The lamps that cast shadows, as places in the world with their ranges.
        var places: [SIMD4<Float>] = []
        if options.lampShadows {
            let framing = sceneBounds(), toWorld = view.inverse
            places = gpuLamps(view: view, center: framing.center, radius: framing.radius).map { lamp in
                let p = toWorld * SIMD4(lamp.position.x, lamp.position.y, lamp.position.z, 1)
                return SIMD4(p.x, p.y, p.z, lamp.color.w)
            }
        }
        // Which of the two id textures this frame writes.
        idTurn = 1 - idTurn
        let targets = TriangleRasteriser.Targets(color: art.color, depth: art.surface.depth, normal: art.surface.normal, ids: art.ids[idTurn],
                                                 width: width, height: height)
        return rasteriser.encode(into: commands, targets: targets, frame: frame, sky: skyUniforms(view: view), view: view,
                                 draws: draws, smooth: options.smoothNormals, cullBack: options.cullBackFaces,
                                 samples: options.deferred.triangleSamples, scene: sceneVersion,
                                 sun: (lightDirection, center, radius), shadows: wantsSun, probes: options.bounce > 0 ? Renderer.probeSide : 0,
                                 lamps: places, uniforms: uniforms)
    }

    private lazy var shadePixelsKernel = try? makeKernel("shadePixels")
    private lazy var presentSmoothKernel = try? makeKernel("presentSmooth")

    /// The texel pipeline's probes and passes, made when it is first chosen.
    private lazy var texelSplatter = try? TexelSplatter(device: device, library: library)

    /// The texel pipeline as of the last frame: its probes' size and the
    /// grid's cell, the faces it had to draw, and (as of the last frame the
    /// GPU finished) the texels it put on screen.
    var texelStatistics: (side: Int, cell: Float, faces: Int, texels: Int)? {
        guard options.pipeline == .texels, let splatter = texelSplatter, splatter.side > 0 else { return nil }
        return (splatter.side, splatter.cell, splatter.facesDrawn, splatter.texelsDrawn)
    }

    /// The options a probe's face is drawn with: the frame's own, but one
    /// art pixel to a texel, and without what belongs to a screen and not to
    /// a point in the world. Texels keep their place by standing still, so
    /// nothing that steadies a moving grid is wanted either.
    private func faceOptions(_ shown: RenderOptions) -> RenderOptions {
        var face = shown
        face.pipeline = .tiles
        face.texel = TexelOptions()
        face.orthographic = false               // a probe sees all round itself from one point
        face.occlusionCulling = false           // the last frame drawn was another face
        // Faces look along the world's axes, and so do the floors and walls of
        // most scenes: sorted by depth along a face's axis, every splat of a
        // wall square to it would tie, and ties fall out differently each time
        // a face is drawn. By distance from the probe they do not tie, and the
        // six faces agree on the order where they meet.
        face.radialSort = true
        face.depthOfField = RenderOptions.DepthOfField()
        face.pixel.pixelSize = 1
        (face.pixel.tiedToModel, face.pixel.pixelsAcross, face.pixel.pixelsHigh, face.pixel.pixelAspect) = (false, nil, nil, 1)
        (face.pixel.snap, face.pixel.hysteresis, face.pixel.surfaceHistory) = (false, false, false)
        face.effects.ascii = 0
        (face.effects.chromatic, face.effects.glitch, face.effects.pixelSort, face.effects.letterbox) = (0, 0, nil, 0)
        return face
    }

    /// Encodes a frame of the texel pipeline: bring the probes' faces up to
    /// date, each drawn by the tile pipeline as a frame of its own, then put
    /// their texels on the target.
    private func drawTexels(camera: Camera, target: MTLTexture, into commands: MTLCommandBuffer) -> Bool {
        guard let splatter = texelSplatter else { return false }
        let shown = options, texel = options.texel
        let view = camera.viewMatrix, viewToWorld = view.inverse
        let eye = SIMD3(viewToWorld.columns.3.x, viewToWorld.columns.3.y, viewToWorld.columns.3.z)
        let size = SIMD2(Float(target.width), Float(target.height))
        let tangent = tan(camera.fovY / 2)
        let focal = size.y / (2 * tangent)
        let shift = -camera.lensShift * size.y
        // A texel in the middle of a face seen straight on is one art pixel
        // across; towards a face's edges texels are smaller, down to half.
        let pixelSize = shown.pixel.pixelsHigh.map { max((size.y / Float($0)).rounded(.down), 1) } ?? Float(max(shown.pixel.pixelSize, 1))
        let side = texel.probeSize ?? min(max(Int((size.y / (pixelSize * tangent)).rounded()), 64), 1024)
        guard splatter.resize(side: side) else { return false }
        let bounds = sceneBounds()
        splatter.advance(eye: eye, cell: texel.cell.map { $0 * bounds.radius } ?? 0.1 * camera.distance,
                         fixedCell: texel.cell != nil, fadeFrames: texel.fadeFrames)
        guard let gridOrigin = splatter.origin else { return false }
        // The eye's probe stands at the eye, or on a finer grid of its own.
        let fine = splatter.cell / Float(max(texel.eyeSteps, 1))
        let origins = [texel.eyeSteps > 0 ? (eye / fine).rounded(.toNearestOrEven) * fine : eye, gridOrigin, splatter.previousOrigin]
        // The faces the view takes in. A probe away from the eye sees what the
        // eye sees in other directions, by more the nearer the scene is.
        let rays = SIMD4((-size.x / 2 - shift.x) / focal, (size.x / 2 - shift.x) / focal, (-size.y / 2 - shift.y) / focal, (size.y / 2 - shift.y) / focal)
        let nearest = max(simd_distance(eye, bounds.center) - bounds.radius, splatter.cell)
        func regions(_ probe: Int) -> [TexelSplatter.Region?] {
            TexelSplatter.faceRegions(viewToWorld: viewToWorld, rays: rays, margin: atan(simd_distance(eye, origins[probe]) / nearest), side: side)
        }
        let none = [TexelSplatter.Region?](repeating: nil, count: 6)
        let needed = [texel.eyeProbe ? regions(TexelSplatter.eye) : none, regions(TexelSplatter.grid),
                      splatter.blending ? regions(TexelSplatter.previous) : none]
        let masks = needed.map { faces in faces.indices.reduce(UInt32(0)) { $0 | (faces[$1] != nil ? 1 << UInt32($1) : 0) } }

        // The near plane the faces are drawn with follows the camera's
        // distance in steps of two, so that zooming does not put every face
        // out of date with every frame.
        let near = exp2(log2(camera.distance * 0.01).rounded(.down))
        options = faceOptions(shown)
        defer { options = shown }
        updateRamps()
        updatePalette()
        updateMood()
        // Passes that look well beyond a texel's neighbours get more of the
        // next faces to look at, so that they do not stop short at an edge.
        let effects = options.effects
        let border = effects.bloom > 0 || effects.halation > 0 || effects.ambientOcclusion > 0 || effects.contactShadows > 0
            || effects.hasWater || effects.glassBelow > 0 ? 16 : 1
        // What moves by the clock alone, with nothing in the scene posed.
        let clocked = options.motion != .none || options.sunPosition.dayLength > 0 || effects.hasWater
            || (effects.sky.on && effects.sky.clouds > 0) || options.pixel.cycle != nil
        let setup = TexelSplatter.Setup(options: options, palette: paletteVersion, border: border, near: near)
        let moment = TexelSplatter.Moment(scene: sceneVersion, clock: clocked ? time : 0)
        // (An eye probe that stays put between steps is drawn with room for the camera to turn a little.)
        for capture in splatter.plan(needed: needed, origins: origins, setup: setup, moment: moment, eyeSlack: texel.eyeSteps > 0 ? side / 16 : 0) {
            // The face's camera, with the lens shifted to look at the part to be drawn.
            var faceCamera = Camera()
            faceCamera.fixedView = TexelSplatter.view(face: capture.face, origin: capture.key.origin)
            faceCamera.fovY = .pi / 2
            let region = capture.region, half = Float(side) / 2
            faceCamera.lensShift = SIMD2(Float(region.x0 + region.x1) / 2 - half, half - Float(region.y0 + region.y1) / 2) / Float(side)
            faceCamera.distance = 100 * near
            guard let colors = splatter.colors,
                  encodeFrame(into: commands, camera: faceCamera, target: colors,
                              probe: ProbeFace(splatter: splatter, layer: capture.layer, region: region, border: border)) else { return false }
            splatter.didCapture(capture)
        }
        options = shown

        // Clip space for the quads: the picture as the tile pipeline frames
        // it, lens shift and all, with depth as near / distance.
        var frame = TexelFrame()
        let cameraNear = camera.distance * 0.01
        let projection = simd_float4x4(SIMD4(2 * focal / size.x, 0, 0, 0), SIMD4(0, 2 * focal / size.y, 0, 0),
                                       SIMD4(-2 * shift.x / size.x, -2 * shift.y / size.y, 0, -1), SIMD4(0, 0, cameraNear, 0))
        frame.viewProjection = projection * view
        frame.view = view
        frame.viewToWorld = viewToWorld
        frame.eye = SIMD4(eye, 1)
        frame.background = shown.background
        frame.viewport = size
        frame.shift = shift
        frame.slope = SIMD2(max(abs(rays.x), abs(rays.y)), max(abs(rays.z), abs(rays.w)))
        frame.focal = focal
        frame.near = cameraNear
        frame.ditherCell = max((size.y / (Float(side) * tangent)).rounded(), 1)
        let sky = shown.effects.sky
        return splatter.encodeSplat(into: commands, frame: frame, masks: masks, origins: origins, options: texel,
                                    sky: sky.on && sky.smooth ? skyUniforms(view: view) : nil, target: target)
    }

    /// Part of a face of one of the texel pipeline's probes, for a frame to
    /// be drawn into in place of a target: the frame is then drawn on an art
    /// grid of one art pixel per texel with `border` spare texels all round,
    /// finished there as any frame is, and copied into the probe's layer.
    struct ProbeFace {
        let splatter: TexelSplatter
        let layer: Int
        let region: TexelSplatter.Region        // the part of the face to draw; the camera's lens shift centres the view on it
        let border: Int
    }

    /// Encodes the tile pipeline's passes for one frame into a compute
    /// encoder of its own on `commands`. False if it could not.
    private func encodeFrame(into commands: MTLCommandBuffer, camera given: Camera, target finalTarget: MTLTexture,
                             gBuffer: GBuffer? = nil, probe: ProbeFace? = nil) -> Bool {
        var camera = given
        // With the pixel-art look on, the scene is drawn on the art grid and
        // put on the target at the end. A caller that wants a G-buffer gets
        // the plain image at full resolution instead.
        let pixel = options.pixel
        // The deferred pipeline lights whole art pixels, so it always has an art grid, if only one of screen pixels.
        // The triangle pipeline fills the same grid from the scene's meshes, and is lit by the same pass.
        let triangles = options.pipeline == .triangles && gBuffer == nil && probe == nil
        let deferred = (options.pipeline == .deferred || triangles) && gBuffer == nil && probe == nil
        let onArtGrid = (pixel.usesArtGrid || options.effects.active || options.depthOfField.aperture > 0 || probe != nil || deferred) && gBuffer == nil
        var target = finalTarget
        var focal: Float?
        var scale: Float = 1
        var drawWidth = finalTarget.width, drawHeight = finalTarget.height     // the part of the target drawn into
        if onArtGrid {
            // The grid covers the target with a spare art pixel all round,
            // so that sliding it by part of a pixel never runs off the edge.
            // Screen pixels per art pixel. Normally that is simply the pixel
            // size. Tied to the model, it follows the camera instead: the
            // scene is always the same number of art pixels across, so its
            // pixels grow and shrink on screen with it, like a sprite's.
            if pixel.tiedToModel {
                let bounds = sceneBounds()
                let depth = options.orthographic ? camera.distance : max(-(camera.viewMatrix * SIMD4(bounds.center, 1)).z, camera.distance * 0.01)
                let onScreen = 2 * bounds.radius * Float(finalTarget.height) / (2 * tan(camera.fovY / 2)) / depth
                // Turned on without a number, it keeps the look of the moment.
                if options.pixel.pixelsAcross == nil { options.pixel.pixelsAcross = max(onScreen / Float(pixel.pixelSize), 1) }
                scale = min(max(onScreen / (options.pixel.pixelsAcross ?? onScreen), 1), 64)
            } else if let high = pixel.pixelsHigh {
                // A picture of a set number of lines: the largest whole pixel size that shows them all.
                scale = max((Float(finalTarget.height) / Float(high)).rounded(.down), 1)
            } else {
                scale = Float(pixel.pixelSize)
            }
            // Art pixels need not be square: `pixelAspect` times as wide as tall.
            drawWidth = Int((Float(finalTarget.width) / (scale * pixel.pixelAspect)).rounded(.up)) + 2
            drawHeight = Int((Float(finalTarget.height) / scale).rounded(.up)) + 2
            if let probe { (drawWidth, drawHeight) = (probe.region.width + 2 * probe.border, probe.region.height + 2 * probe.border) }
            guard let art = artTargets(width: drawWidth, height: drawHeight) else { return false }
            target = art.color
            focal = Float(finalTarget.height) / scale / (2 * tan(camera.fovY / 2))
        }
        let size = SIMD2(Float(drawWidth), Float(drawHeight))
        updateRamps()
        var uniforms = uniforms(camera: camera, size: size, focal: focal, stretch: onArtGrid ? 1 / pixel.pixelAspect : 1)

        // Snapping: where the scene's centre falls on the art grid, as a
        // whole pixel and the part of a pixel left over. Drawing with the
        // image shifted by minus the leftover puts the centre on the whole
        // pixel; presenting slides it back.
        var anchor = SIMD2<Int32>.zero, leftover = SIMD2<Float>.zero, centrePixel = SIMD2<Float>.zero
        // (A probe's face has no anchor: its patterns are laid out from the
        // face's own corner, the same wherever the scene falls on it and
        // whichever part of the face is drawn.)
        if let probe { anchor = SIMD2(Int32(probe.border - probe.region.x0), Int32(probe.border - probe.region.y0)) }
        if onArtGrid, probe == nil {
            let centre = camera.viewMatrix * SIMD4(sceneBounds().center, 1)
            if -centre.z > uniforms.near {
                let at = uniforms.focal * SIMD2(centre.x * uniforms.stretch, centre.y) / (uniforms.ortho > 0 ? uniforms.ortho : -centre.z) + uniforms.shift
                let whole = at.rounded(.toNearestOrEven)
                centrePixel = whole
                // In texel coordinates: x across, y down, from the grid's corner.
                anchor = SIMD2(Int32(whole.x + size.x / 2), Int32(size.y / 2 - whole.y))
                if pixel.snap {
                    leftover = at - whole
                    if pixel.eyeSnap && uniforms.ortho == 0 {
                        // Under a perspective camera a shift of the image
                        // puts only the centre's depth on the grid: nearer
                        // and farther things still creep by parts of a pixel
                        // as the camera pans. Moving the eye sideways
                        // instead, by the leftover at the centre's depth,
                        // draws the scene from a point that stays put until
                        // the centre has crossed a whole pixel, so between
                        // those moments the picture does not change at all,
                        // and parallax comes in whole steps (Texel
                        // Splatting's snapped origin, without its cube map).
                        let z = simd_normalize(camera.eye - camera.target)
                        let x = simd_normalize(simd_cross(SIMD3(0, 1, 0), z)), y = simd_cross(z, x)
                        let perPixel = -centre.z / uniforms.focal
                        camera.target += (x * (leftover.x / uniforms.stretch) + y * leftover.y) * perPixel
                        uniforms = self.uniforms(camera: camera, size: size, focal: focal, stretch: onArtGrid ? 1 / pixel.pixelAspect : 1)
                    } else {
                        uniforms.shift -= leftover
                    }
                }
            }
        }
        // The scene's rigid parts go on the grid too, now that the grid is where it will be.
        placeParts(camera: camera, uniforms: uniforms, origin: centrePixel, on: onArtGrid && probe == nil && gBuffer == nil)
        // Supersampling: the scene is drawn at twice the art grid's
        // resolution and resolved to it afterwards (see resolveFine).
        // Everything after that works at the art grid's own resolution.
        let nativeFocal = uniforms.focal, nativeShift = uniforms.shift
        let supersampling = onArtGrid && pixel.supersample
        let rasterWidth = supersampling ? 2 * drawWidth : drawWidth, rasterHeight = supersampling ? 2 * drawHeight : drawHeight
        if supersampling {
            uniforms.viewport *= 2
            uniforms.focal *= 2
            uniforms.shift *= 2
            uniforms.minSplatPixels *= 2
            uniforms.minTileSize = UInt32(Renderer.minTileSize(for: uniforms.viewport))
        }
        let rasterSize = uniforms.viewport
        let fine = supersampling ? fineTargets(width: rasterWidth, height: rasterHeight) : nil
        if supersampling && fine == nil { return false }
        // The tile lists only change with the camera, the target size, the
        // options or the scene. Command buffers run in the order they are
        // committed, so reusing the buffers from frame to frame is safe.
        let view = camera.viewMatrix
        // The triangle pipeline draws the grid with render passes of its
        // own, which come before every pass below; none of the splats'
        // geometry passes run, nor the rasteriser.
        if triangles {
            guard let art, encodeTriangles(into: commands, art: art, uniforms: uniforms, view: view, width: drawWidth, height: drawHeight) else { return false }
        }
        guard let encoder = commands.makeComputeCommandEncoder() else { return false }
        if !triangles { encodePoses(encoder) }
        if profileStage == 0 {
            preparedFor = nil
            encoder.endEncoding()
            return true
        }

        // The occlusion buffer, sized for this target. If it is fresh, or the
        // scene has gained or lost instances, there is nothing to test against.
        let blocks = SIMD2(UInt32((rasterWidth + Renderer.occlusionBlock - 1) / Renderer.occlusionBlock),
                           UInt32((rasterHeight + Renderer.occlusionBlock - 1) / Renderer.occlusionBlock))
        if occlusionBuffer == nil || blocks != occlusionBlocks {
            occlusionBuffer = device.makeBuffer(length: Int(blocks.x * blocks.y) * MemoryLayout<UInt32>.stride, options: .storageModeShared)
            occlusionBlocks = blocks
            occlusionFrame = nil
        }
        if !options.occlusionCulling || occlusionFrame?.size != rasterSize || occlusionFrame?.transforms.count != instances.count {
            occlusionFrame = nil
        }
        uniforms.blocks = blocks
        if let occlusionFrame {
            uniforms.flags |= 32                    // FLAG_OCCLUSION
            uniforms.reproject = occlusionFrame.view * view.inverse
            uniforms.previousViewport = occlusionFrame.size
            uniforms.previousFocal = occlusionFrame.focal
            uniforms.previousShift = occlusionFrame.shift
        }

        // Procedural motion moves splats with every tick of the clock.
        let clock = options.motion != .none || options.sunPosition.dayLength > 0 ? time : 0
        if count > 0, !triangles, preparedFor?.view != view || preparedFor?.size != rasterSize || preparedFor?.options != options
            || preparedFor?.scene != sceneVersion || preparedClock != clock {
            preparedClock = clock
            // Each face of a probe looks another way: a level of detail kept
            // because the last face drew it would differ from face to face.
            if probe != nil { lodHistory = [:] }
            guard encodePrepare(encoder, uniforms: &uniforms, view: view) else {
                encoder.endEncoding()
                return false
            }
            preparedFor = (view, rasterSize, options, sceneVersion)
            if profileStage != nil {
                preparedFor = nil       // the lists are unfinished: nothing may draw from them
                encoder.endEncoding()
                return true
            }
        }

        // Outlines are found from the depth and normal of each art pixel, and
        // dither patterns fixed to the scene from where each pixel's surface is.
        let ditherFixed = pixel.palette != .none && pixel.dither > 0 && pixel.ditherSpace != .screen
        let artSurface = onArtGrid && (pixel.outlines || pixel.creases || pixel.partLines || pixel.ditherPattern == .engraving || ditherFixed || pixel.fillHoles || options.effects.needsSurface || options.depthOfField.aperture > 0 || probe != nil || deferred) ? art?.surface : nil
        if gBuffer != nil || artSurface != nil || supersampling { uniforms.flags |= 16 }      // FLAG_GBUFFER
        // Which splat each art pixel shows, for what needs to know which object it belongs to.
        let wantsIDs = onArtGrid && (ditherFixed && pixel.ditherSpace == .object || pixel.surfaceHistory && pixel.palette != .none || probe != nil)
        if wantsIDs { uniforms.flags |= 2048 }                               // FLAG_IDS
        if onArtGrid { uniforms.flags |= 131072 }                            // FLAG_COVERAGE
        if wantsIDs && !triangles { idTurn = 1 - idTurn }
        let recordOcclusion = options.occlusionCulling && count > 0 && occlusionBuffer != nil
        var features: RasterFeatures = []
        if options.sortWindow { features.insert([.window, .trackDepth]) }
        if options.show == .sortError { features.insert(.trackDepth) }
        if recordOcclusion { features.insert(.occlusion) }
        if pixel.hardEdges || pixel.coverageEdges { features.insert(.hardEdges) }
        if pixel.coverageEdges { features.insert(.coverageEdges) }
        if options.raySpace && !options.orthographic { features.insert(.raySpace) }
        if options.detailTiles > 0 { features.insert(.detailTiles) }
        let glassing = onArtGrid && options.effects.glassBelow > 0
        if glassing { features.insert(.glass) }
        if pixel.ownerTakesAll { features.insert(.ownerTakesAll) }
        if pixel.ownerTakesAll && pixel.depthTest { features.insert(.depthTest) }
        if pixel.topK > 0 { features.insert(.topK) }
        if pixel.squareSplats { features.insert(.squareSplats) }
        if !triangles {
            guard let rasterKernel = try? rasterKernel(features) else {
                encoder.endEncoding()
                return false
            }
            encoder.setComputePipelineState(rasterKernel)
            encoder.setTexture(fine?.color ?? target, index: 0)
            encoder.setTexture((fine?.surface ?? gBuffer ?? artSurface ?? noGBuffer).depth, index: 1)
            encoder.setTexture((fine?.surface ?? gBuffer ?? artSurface ?? noGBuffer).normal, index: 2)
            encoder.setTexture(wantsIDs ? (fine?.ids ?? art?.ids[idTurn]) : noIDs, index: 3)
            encoder.setTexture(glassing ? glassTexture(width: rasterWidth, height: rasterHeight) : noGBuffer.normal, index: 4)
            encoder.setBuffer(surfaceBuffer ?? rangeBuffer, offset: 0, index: 5)
            encoder.setBuffer(projectedBuffer ?? rangeBuffer, offset: 0, index: 0)   // placeholders when nothing is loaded
            encoder.setBuffer(count > 0 ? entryBuffers[0] : rangeBuffer, offset: 0, index: 1)
            encoder.setBuffer(rangeBuffer, offset: 0, index: 2)
            encoder.setBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 3)
            encoder.setBuffer(gridBuffer, offset: 0, index: 4)
            encoder.setBuffer(occlusionBuffer ?? rangeBuffer, offset: 0, index: 6)
            encoder.setBuffer(rayBuffer ?? rangeBuffer, offset: 0, index: 7)
            // One thread group per occlusion block.
            encoder.dispatchThreads(
                MTLSize(width: rasterWidth, height: rasterHeight, depth: 1),
                threadsPerThreadgroup: MTLSize(width: Renderer.occlusionBlock, height: Renderer.occlusionBlock, depth: 1))
        }
        if let fine, let art {
            updatePalette()
            updateMood()
            var resolve = ResolveUniforms(size: SIMD2(UInt32(drawWidth), UInt32(drawHeight)),
                                          paletteCount: UInt32(paletteBuffer == nil ? 0 : paletteCount), match: pixel.paletteMatch.code,
                                          chromaWeight: paletteMatch.chromaWeight, lightnessScale: paletteMatch.lightnessScale,
                                          lightnessOffset: paletteMatch.lightnessOffset, background: options.background)
            encoder.setTexture(fine.color, index: 0)
            encoder.setTexture(fine.surface.depth, index: 1)
            encoder.setTexture(fine.surface.normal, index: 2)
            encoder.setTexture(fine.ids, index: 3)
            encoder.setTexture(art.color, index: 4)
            encoder.setTexture(art.surface.depth, index: 5)
            encoder.setTexture(art.surface.normal, index: 6)
            encoder.setTexture(art.ids[idTurn], index: 7)
            encoder.setBuffer(paletteBuffer ?? rangeBuffer, offset: 0, index: 0)
            encoder.setBytes(&resolve, length: MemoryLayout<ResolveUniforms>.stride, index: 1)
            encoder.setComputePipelineState(resolveFineKernel)
            let width = resolveFineKernel.threadExecutionWidth
            encoder.dispatchThreads(MTLSize(width: drawWidth, height: drawHeight, depth: 1),
                                    threadsPerThreadgroup: MTLSize(width: width, height: resolveFineKernel.maxTotalThreadsPerThreadgroup / width, depth: 1))
        }

        // Passes over whole art pixels. Those before the palette work on the
        // scene's colour, depth and normal, those after it on the finished
        // pixels; each that cannot work in place writes to a spare texture,
        // which then takes the original's place.
        func runOnGrid(_ kernel: MTLComputePipelineState) {
            encoder.setComputePipelineState(kernel)
            let width = kernel.threadExecutionWidth
            encoder.dispatchThreads(MTLSize(width: drawWidth, height: drawHeight, depth: 1),
                                    threadsPerThreadgroup: MTLSize(width: width, height: kernel.maxTotalThreadsPerThreadgroup / width, depth: 1))
        }
        var gridSize = SIMD2(UInt32(drawWidth), UInt32(drawHeight))
        let effects = options.effects
        var sceneColor = art?.color, sceneSurface = art?.surface
        var spareColor = art?.spareColor, spareSurface = art?.spareSurface
        func swapScene() { swap(&sceneColor, &spareColor); swap(&sceneSurface, &spareSurface) }
        if onArtGrid, pixel.fillHoles, let current = sceneColor, let surface = sceneSurface, let spare = spareColor, let spareSurface {
            encoder.setTexture(current, index: 0)
            encoder.setTexture(surface.depth, index: 1)
            encoder.setTexture(surface.normal, index: 2)
            encoder.setTexture(spare, index: 3)
            encoder.setTexture(spareSurface.depth, index: 4)
            encoder.setTexture(spareSurface.normal, index: 5)
            encoder.setBytes(&gridSize, length: MemoryLayout<SIMD2<UInt32>>.stride, index: 0)
            runOnGrid(fillHolesKernel)
            swapScene()
        }
        if onArtGrid, pixel.cleanPixels, let current = sceneColor, let spare = spareColor {
            encoder.setTexture(current, index: 0)
            encoder.setTexture(spare, index: 1)
            encoder.setBytes(&gridSize, length: MemoryLayout<SIMD2<UInt32>>.stride, index: 0)
            runOnGrid(cleanPixelsKernel)
            swap(&sceneColor, &spareColor)
        }
        // The triangle pipeline: what was too thin for the pixels' centres to catch is taken from the samples (see Triangles.metal).
        if triangles, let samples = triangleRasteriser?.samplesDrawn, let kernel = takeNearerKernel,
           let current = sceneColor, let surface = sceneSurface, let spare = spareColor, let spareSurface {
            var grid = SIMD4(Float(drawWidth), Float(drawHeight), nativeFocal, uniforms.ortho)
            for (index, texture) in [current, surface.depth, surface.normal, spare, spareSurface.depth, spareSurface.normal,
                                     samples.color, samples.depth, samples.normal].enumerated() { encoder.setTexture(texture, index: index) }
            encoder.setBytes(&grid, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            runOnGrid(kernel)
            swapScene()
        }
        // The triangle pipeline: hairline cracks where a mesh's faces do not quite meet are closed (see Triangles.metal).
        if triangles, options.deferred.closeCracks, let kernel = closeCracksKernel,
           let current = sceneColor, let surface = sceneSurface, let spare = spareColor, let spareSurface {
            var grid = SIMD4(Float(drawWidth), Float(drawHeight), nativeFocal, uniforms.ortho)
            encoder.setTexture(current, index: 0)
            encoder.setTexture(surface.depth, index: 1)
            encoder.setTexture(surface.normal, index: 2)
            encoder.setTexture(spare, index: 3)
            encoder.setTexture(spareSurface.depth, index: 4)
            encoder.setTexture(spareSurface.normal, index: 5)
            encoder.setBytes(&grid, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            runOnGrid(kernel)
            swapScene()
        }
        // The shadow maps the passes below read: the splats' own, or those
        // the triangle pipeline drew from the meshes.
        var sunShadow: (viewToLight: simd_float4x4, bias: Float, glassScale: Float, shadow: MTLBuffer, glass: MTLBuffer)?
        var lampShadow: (casting: UInt32, side: UInt32, moments: MTLBuffer)?
        if triangles {
            if let map = triangleRasteriser?.sunMap { sunShadow = (map.toLight, map.bias, 0, map.shadow, map.glass) }
            lampShadow = triangleRasteriser?.lampMaps
        } else {
            if let shadowFrame, let shadowBuffer, let glassMap { sunShadow = (shadowFrame.viewToLight, shadowFrame.bias, shadowFrame.glassScale, shadowBuffer, glassMap) }
            if let lampShadowFrame, let lampMoments { lampShadow = (lampShadowFrame.casting, lampShadowFrame.side, lampMoments) }
        }
        // The deferred pipeline: so far the grid holds every pixel's own
        // colour. Light it, and draw its lines (see Deferred.metal).
        if deferred, options.show == .color, let kernel = shadePixelsKernel,
           let current = sceneColor, let surface = sceneSurface, let spare = spareColor {
            let (center, radius) = sceneBounds()
            let settings = options.deferred, material = options.material
            var shade = DeferredUniforms(viewToWorld: view.inverse, light: uniforms.light,
                                         sunColor: SIMD4(options.sunColor, uniforms.sun),
                                         shadeColor: SIMD4(settings.shadeColor, 1),
                                         rimColor: SIMD4(material.rimColor, material.rim),
                                         size: gridSize, focal: nativeFocal, stretch: uniforms.stretch, shift: nativeShift,
                                         ortho: uniforms.ortho, horizon: options.horizon ?? .infinity)
            (shade.bands, shade.lampBands) = (Float(settings.bands), Float(settings.lampBands))
            (shade.edgeShade, shade.edgeLight, shade.creaseShade) = (settings.edgeShade, settings.edgeLight, settings.creaseShade)
            (shade.specular, shade.roughness) = (material.specular, material.roughness)
            shade.clouds = effects.sky.on ? 1 : 0
            shade.shadeForm = settings.shadeForm
            // The sun's shadow map, as the geometry passes last made it.
            if options.shadows || options.subsurface > 0, let sunShadow {
                shade.viewToLight = sunShadow.viewToLight
                shade.shadowSize = UInt32(Renderer.shadowSize)
                shade.shadowBias = sunShadow.bias
                shade.shadows = options.shadows ? 1 : 0
                shade.glassDepthScale = effects.glassBelow > 0 ? sunShadow.glassScale : 0
                shade.subsurface = options.subsurface
                shade.subsurfaceDepth = options.subsurfaceDepth * sceneBounds(tight: true).radius
                encoder.setBuffer(sunShadow.shadow, offset: 0, index: 1)
                encoder.setBuffer(sunShadow.glass, offset: 0, index: 2)
            } else {
                encoder.setBuffer(rangeBuffer, offset: 0, index: 1)
                encoder.setBuffer(rangeBuffer, offset: 0, index: 2)
            }
            let lamps = gpuLamps(view: view, center: center, radius: radius)
            shade.lampCount = UInt32(lamps.count)
            if !lamps.isEmpty, let buffer = lamps.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }) {
                encoder.setBuffer(buffer, offset: 0, index: 3)
            } else {
                encoder.setBuffer(rangeBuffer, offset: 0, index: 3)
            }
            if options.lampShadows, !lamps.isEmpty, let lampShadow {
                (shade.lampShadows, shade.lampShadowSize) = (lampShadow.casting, lampShadow.side)
                encoder.setBuffer(lampShadow.moments, offset: 0, index: 4)
            } else {
                encoder.setBuffer(rangeBuffer, offset: 0, index: 4)
            }
            if options.bounce > 0, triangles, let probes = triangleRasteriser?.bounce {
                (shade.probeOrigin, shade.probeSide, shade.bounce) = (probes.origin, probes.side, options.bounce)
                encoder.setBuffer(probes.probes, offset: 0, index: 5)
            } else if options.bounce > 0, !triangles, let bounceFrame, let probeBuffer {
                (shade.probeOrigin, shade.probeSide, shade.bounce) = (bounceFrame.origin, bounceFrame.side, options.bounce)
                encoder.setBuffer(probeBuffer, offset: 0, index: 5)
            } else {
                encoder.setBuffer(rangeBuffer, offset: 0, index: 5)
            }
            var sky = skyUniforms(view: view)
            encoder.setBytes(&sky, length: MemoryLayout<SkyUniforms>.stride, index: 6)
            encoder.setTexture(current, index: 0)
            encoder.setTexture(surface.depth, index: 1)
            encoder.setTexture(surface.normal, index: 2)
            encoder.setTexture(spare, index: 3)
            encoder.setBytes(&shade, length: MemoryLayout<DeferredUniforms>.stride, index: 0)
            runOnGrid(kernel)
            swap(&sceneColor, &spareColor)
        }
        // Effects on the scene, before the palette.
        var finish = FinishUniforms(viewToWorld: view.inverse, background: options.background, light: uniforms.light,
                                    size: gridSize, focal: nativeFocal, time: time, shift: nativeShift,
                                    aoStrength: effects.ambientOcclusion, aoRadius: effects.aoRadius,
                                    contactStrength: effects.contactShadows, contactReach: effects.contactReach)
        finish.stretch = uniforms.stretch
        finish.ortho = uniforms.ortho
        // Noise laid over the grid pixel by pixel stays with a probe's texels whichever part of the face is drawn.
        if let probe { finish.patternOrigin = SIMD2(Int32(probe.region.x0 - probe.border), Int32(probe.region.y0 - probe.border)) }
        func runEffect(_ kernel: MTLComputePipelineState) {
            guard let current = sceneColor, let surface = sceneSurface, let spare = spareColor else { return }
            encoder.setTexture(current, index: 0)
            encoder.setTexture(surface.depth, index: 1)
            encoder.setTexture(surface.normal, index: 2)
            encoder.setTexture(spare, index: 3)
            encoder.setBytes(&finish, length: MemoryLayout<FinishUniforms>.stride, index: 0)
            runOnGrid(kernel)
            swap(&sceneColor, &spareColor)
        }
        if onArtGrid, effects.sky.on, let kernel = drawSkyKernel {
            var sky = skyUniforms(view: view)
            encoder.setBytes(&sky, length: MemoryLayout<SkyUniforms>.stride, index: 1)
            runEffect(kernel)
        }
        if onArtGrid, effects.hasWater, let kernel = waterKernel {
            let (center, radius) = sceneBounds()
            finish.sceneRadius = radius
            finish.waterLevel = effects.water.map { center.y - radius + $0 * radius } ?? effects.waterLevel ?? 0
            // Red is lost first, then green: clarity is how far blue carries.
            finish.waterAbsorb = SIMD4(SIMD3<Float>(4.5, 1.6, 1.0) / (effects.waterClarity * radius), 0)
            finish.waterTint = SIMD4(0.04, 0.16, 0.22, 1)
            finish.waterRefraction = max(1.5, Float(drawHeight) / 200)
            finish.waterFoam = effects.waterFoam
            var sky = skyUniforms(view: view)
            encoder.setBytes(&sky, length: MemoryLayout<SkyUniforms>.stride, index: 1)
            runEffect(kernel)
        }
        if glassing, let glass, let kernel = glassKernel {
            if supersampling {
                // The glass was gathered at the fine resolution; the pass reads every other texel.
                finish.glassStep = 2
            }
            finish.glassRefraction = Float(drawHeight) / 180        // in art pixels, so the bend is the same share of the picture at any pixel size
            encoder.setTexture(glass, index: 4)
            runEffect(kernel)
        }
        if onArtGrid, effects.ambientOcclusion > 0 { runEffect(ambientOcclusionKernel) }
        if onArtGrid, effects.visionRepair != .none, let kernel = repairVisionKernel {
            finish.visionRepair = effects.visionRepair.code
            runEffect(kernel)
        }
        if onArtGrid, effects.grade.active, let kernel = gradeKernel {
            var grade = effects.grade.uniforms()
            if effects.grade.lutPath != nil, lookupTable(for: effects.grade.lutPath) == nil { grade.lutMix = 0 }
            encoder.setBytes(&grade, length: MemoryLayout<GradeUniforms>.stride, index: 1)
            encoder.setTexture(lut ?? noLUT, index: 4)
            runEffect(kernel)
        }
        if onArtGrid, effects.bloom > 0 || effects.halation > 0, let bright = bloomBrightKernel, let blur = bloomBlurKernel, let add = bloomAddKernel,
           let scratch = scratchTextures(width: drawWidth, height: drawHeight), let current = sceneColor {
            finish.bloom = effects.bloom
            finish.bloomThreshold = effects.bloomThreshold
            finish.halation = effects.halation
            // Halation reaches further than bloom.
            finish.bloomRadius = effects.bloomRadius * (effects.halation > 0 && effects.bloom == 0 ? 2 : 1)
            encoder.setBytes(&finish, length: MemoryLayout<FinishUniforms>.stride, index: 0)
            encoder.setTexture(current, index: 0)
            encoder.setTexture(scratch.0, index: 1)
            runOnGrid(bright)
            var across = SIMD2<Int32>(1, 0), down = SIMD2<Int32>(0, 1)
            encoder.setTexture(scratch.0, index: 0)
            encoder.setTexture(scratch.1, index: 1)
            encoder.setBytes(&across, length: 8, index: 1)
            runOnGrid(blur)
            encoder.setTexture(scratch.1, index: 0)
            encoder.setTexture(scratch.0, index: 1)
            encoder.setBytes(&down, length: 8, index: 1)
            runOnGrid(blur)
            encoder.setTexture(scratch.0, index: 4)
            runEffect(add)
        }
        if onArtGrid, effects.fog > 0 || effects.scatter > 0, let kernel = fogKernel {
            let (center, radius) = sceneBounds()
            finish.fogColor = SIMD4(effects.fogColor ?? (effects.sky.on ? effects.sky.horizon : SIMD3(options.background.x, options.background.y, options.background.z)), 1)
            finish.fogDensity = effects.fog / radius
            finish.fogFalloff = effects.fogFalloff * radius
            finish.fogBase = effects.fogBase ?? center.y - radius
            // The fog lies over the scene's water, if it has any.
            finish.waterLevel = effects.hasWater ? effects.water.map { center.y - radius + $0 * radius } ?? effects.waterLevel ?? 0 : -.infinity
            finish.fogBands = effects.fogBands
            finish.scatter = effects.scatter
            finish.sceneRadius = radius
            if effects.scatter > 0, let sunShadow {
                finish.viewToLight = sunShadow.viewToLight
                finish.shadowSize = UInt32(Renderer.shadowSize)
                finish.shadowBias = sunShadow.bias
                finish.glassDepthScale = sunShadow.glassScale
                encoder.setBuffer(sunShadow.shadow, offset: 0, index: 1)
                encoder.setBuffer(sunShadow.glass, offset: 0, index: 2)
            } else {
                encoder.setBuffer(rangeBuffer, offset: 0, index: 1)
                encoder.setBuffer(rangeBuffer, offset: 0, index: 2)
            }
            let lamps = gpuLamps(view: view, center: center, radius: radius)
            finish.lampCount = UInt32(lamps.count)
            if !lamps.isEmpty, let buffer = lamps.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }) {
                encoder.setBuffer(buffer, offset: 0, index: 3)
            } else {
                encoder.setBuffer(rangeBuffer, offset: 0, index: 3)
            }
            runEffect(kernel)
        }
        if onArtGrid, effects.contactShadows > 0, let kernel = contactShadowsKernel { runEffect(kernel) }
        if onArtGrid, options.depthOfField.aperture > 0, let kernel = depthOfFieldKernel {
            let (center, radius) = sceneBounds()
            finish.dofLens = options.depthOfField.aperture * radius
            finish.dofFocus = max(camera.distance + options.depthOfField.focus * radius, uniforms.near)
            // No point is blurred wider than the nearest and farthest of the
            // scene are, nor than a twenty-fourth of the picture's height:
            // the taps reach that far and no farther.
            let centreDepth = -(view * SIMD4(center, 1)).z
            let nearest = max(centreDepth - radius, uniforms.near), farthest = centreDepth + radius
            let widest = uniforms.ortho > 0
                ? nativeFocal / uniforms.ortho * max(abs(nearest - finish.dofFocus), abs(farthest - finish.dofFocus)) / finish.dofFocus
                : nativeFocal * max(abs(1 / nearest - 1 / finish.dofFocus), 1 / finish.dofFocus)
            finish.dofMost = max(min(finish.dofLens * widest, Float(drawHeight) / 24), 1)
            if let current = sceneColor, let surface = sceneSurface, let spare = spareColor, let discs = depthOfFieldDiscsKernel {
                encoder.setTexture(current, index: 0)
                encoder.setTexture(surface.depth, index: 1)
                encoder.setTexture(spare, index: 2)
                encoder.setBytes(&finish, length: MemoryLayout<FinishUniforms>.stride, index: 0)
                runOnGrid(discs)
                // The picture is read once per pixel, for its alpha, and written at that same pixel.
                encoder.setTexture(spare, index: 0)
                encoder.setTexture(current, index: 1)
                runOnGrid(kernel)
            }
        }
        if onArtGrid, !pixel.stylises, let sceneColor { target = sceneColor }
        if onArtGrid, pixel.stylises, let art, let sceneColor, let sceneSurface {
            updatePalette()
            updateMood()
            // With error diffusion the palette is applied afterwards, by its own pass.
            let diffusing = pixel.errorDiffusion && paletteBuffer != nil && diffuseErrorsKernel != nil
            var stylise = StyliseUniforms(size: SIMD2(UInt32(drawWidth), UInt32(drawHeight)),
                                          paletteCount: UInt32(paletteBuffer == nil || diffusing ? 0 : paletteCount), dither: pixel.dither,
                                          chromaWeight: paletteMatch.chromaWeight, lightnessScale: paletteMatch.lightnessScale,
                                          lightnessOffset: paletteMatch.lightnessOffset,
                                          outlines: (pixel.outlines ? 1 : 0) | (pixel.creases ? 2 : 0) | (pixel.partLines ? 16 : 0),
                                          anchor: anchor, background: options.background, horizon: options.horizon ?? .infinity,
                                          ditherPattern: pixel.ditherPattern.code, ditherSpace: pixel.ditherSpace.code,
                                          focal: nativeFocal, shift: nativeShift, viewToWorld: view.inverse,
                                          match: pixel.paletteMatch.code)
            stylise.stretch = uniforms.stretch
            stylise.ortho = uniforms.ortho
            stylise.pairs = pixel.ditherPairs ? 1 : 0
            if let cycle = pixel.cycle, cycle.start < paletteCount {
                stylise.cycleStart = UInt32(cycle.start)
                stylise.cycleLength = UInt32(min(cycle.length, paletteCount - cycle.start))
                stylise.cycleShift = UInt32(max(0, Int(floor(time * cycle.rate))) % max(Int(stylise.cycleLength), 1))
            }
            // A pattern fixed to the scene has cells about an art pixel across
            // where the scene is, in steps of a power of two so that they keep
            // their size while the camera moves a little.
            let sceneDepth = max(-(view * SIMD4(sceneBounds().center, 1)).z, uniforms.near)
            stylise.cell = exp2((log2(sceneDepth / nativeFocal)).rounded())
            var snappedCamera = camera
            snappedCamera.yaw = (camera.yaw / (.pi / 4)).rounded() * (.pi / 4)
            snappedCamera.pitch = (camera.pitch / (.pi / 4)).rounded() * (.pi / 4)
            var snappedRotation = snappedCamera.viewMatrix
            snappedRotation.columns.3 = SIMD4(0, 0, 0, 1)
            stylise.viewToSnapped = snappedRotation * view.inverse
            let ditherInstances = (instances.isEmpty ? [SplatInstance(model: 0, transform: matrix_identity_float4x4)] : instances).map { instance -> DitherInstance in
                DitherInstance(viewToObject: (view * instance.transform).inverse,
                               cell: stylise.cell / max(instance.transform.linear.largestStretch, 1e-6))
            }
            encoder.setTexture(art.ids[idTurn], index: 6)
            encoder.setTexture(art.ids[1 - idTurn], index: 7)
            // Surface history: each pixel's point in the scene is carried back
            // to where its instance was in the last frame, and from there to
            // the last frame's art pixel.
            let modelViews = instances.map { view * $0.transform }
            var historyInstances = [matrix_identity_float4x4]
            if pixel.surfaceHistory, let frame = historyFrame, frame.modelViews.count == modelViews.count,
               (frame.palette, frame.colors) == (pixel.palette, sceneColorsVersion) {
                stylise.outlines |= 8
                stylise.previousSize = frame.size
                stylise.previousFocal = frame.focal
                stylise.previousShift = frame.shift
                historyInstances = zip(frame.modelViews, modelViews).map { $0 * $1.inverse }
            }
            historyFrame = pixel.surfaceHistory ? (size, nativeFocal, nativeShift, modelViews, pixel.palette, sceneColorsVersion) : nil
            if let buffer = historyInstances.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }) {
                encoder.setBuffer(buffer, offset: 0, index: 4)
            }
            if let buffer = ditherInstances.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: max($0.count, 16), options: .storageModeShared) }) {
                encoder.setBuffer(buffer, offset: 0, index: 2)
            }
            encoder.setBuffer(blueNoise, offset: 0, index: 3)
            // Last frame's palette choices can be used if there was a last
            // frame on this grid with this palette.
            var turn = 0
            if let history = paletteHistory, pixel.hysteresis || pixel.surfaceHistory,
               (history.palette, history.size, history.colors) == (pixel.palette, pixel.paletteSize, sceneColorsVersion) {
                if pixel.hysteresis { stylise.outlines |= 4 }
                stylise.history = anchor &- history.anchor
                turn = 1 - history.turn
            } else {
                stylise.outlines &= ~8
            }
            encoder.setTexture(art.chosen[1 - turn], index: 4)
            encoder.setTexture(art.chosen[turn], index: 5)
            paletteHistory = (turn, anchor, pixel.palette, pixel.paletteSize, sceneColorsVersion)
            encoder.setComputePipelineState(styliseKernel)
            encoder.setTexture(sceneColor, index: 0)
            encoder.setTexture(art.styled, index: 1)
            encoder.setTexture(sceneSurface.depth, index: 2)
            encoder.setTexture(sceneSurface.normal, index: 3)
            encoder.setBuffer(paletteBuffer ?? rangeBuffer, offset: 0, index: 0)
            encoder.setBytes(&stylise, length: MemoryLayout<StyliseUniforms>.stride, index: 1)
            let width = styliseKernel.threadExecutionWidth
            encoder.dispatchThreads(
                MTLSize(width: drawWidth, height: drawHeight, depth: 1),
                threadsPerThreadgroup: MTLSize(width: width, height: styliseKernel.maxTotalThreadsPerThreadgroup / width, depth: 1))
            target = art.styled
            if diffusing, let kernel = diffuseErrorsKernel {
                let errorBytes = drawWidth * drawHeight * 16
                if (errorBuffer?.length ?? 0) < errorBytes { errorBuffer = device.makeBuffer(length: errorBytes, options: .storageModePrivate) }
                var resolve = ResolveUniforms(size: SIMD2(UInt32(drawWidth), UInt32(drawHeight)), paletteCount: UInt32(paletteCount),
                                              match: pixel.paletteMatch.code, chromaWeight: paletteMatch.chromaWeight,
                                              lightnessScale: paletteMatch.lightnessScale, lightnessOffset: paletteMatch.lightnessOffset,
                                              background: options.background)
                encoder.setComputePipelineState(kernel)
                encoder.setTexture(art.styled, index: 0)
                encoder.setTexture(art.spareStyled, index: 1)
                encoder.setTexture(art.chosen[turn], index: 2)
                encoder.setBuffer(paletteBuffer, offset: 0, index: 0)
                encoder.setBytes(&resolve, length: MemoryLayout<ResolveUniforms>.stride, index: 1)
                encoder.setBuffer(errorBuffer, offset: 0, index: 2)
                let rows = min(drawHeight, kernel.maxTotalThreadsPerThreadgroup)
                encoder.dispatchThreadgroups(MTLSize(width: 1, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: rows, height: 1, depth: 1))
                target = art.spareStyled
            }
        }
        // Effects on the finished pixels.
        if onArtGrid, effects.finishing, let art {
            var finished = target
            func post(_ kernel: MTLComputePipelineState?, rows: Bool = false) {
                guard let kernel else { return }
                let output = finished === art.spareStyled ? art.styled : art.spareStyled
                encoder.setComputePipelineState(kernel)
                encoder.setTexture(finished, index: 0)
                encoder.setTexture(output, index: 1)
                encoder.setBytes(&finish, length: MemoryLayout<FinishUniforms>.stride, index: 0)
                if rows {
                    encoder.dispatchThreadgroups(MTLSize(width: 1, height: drawHeight, depth: 1),
                                                 threadsPerThreadgroup: MTLSize(width: min(1024, kernel.maxTotalThreadsPerThreadgroup), height: 1, depth: 1))
                } else {
                    runOnGrid(kernel)
                }
                finished = output
            }
            finish.chromatic = effects.chromatic
            finish.glitch = effects.glitch
            finish.sortThreshold = effects.pixelSort ?? 1
            finish.letterbox = effects.letterbox
            finish.fadeColor = SIMD4(effects.fadeColor, effects.fade)
            if effects.pixelSort != nil { post(pixelSortKernel, rows: true) }
            if effects.glitch > 0 { post(glitchKernel) }
            if effects.chromatic > 0 { post(chromaticKernel) }
            if effects.letterbox > 0 || effects.fade > 0 { post(frameKernel) }
            if effects.visionSimulate != .none {
                finish.visionSimulate = effects.visionSimulate.code
                post(simulateVisionKernel)
            }
            target = finished
        }
        if let probe, let art, let depth = sceneSurface?.depth {
            // A probe's face: the finished texels go into its layer, with their depths and whose they are.
            probe.splatter.encodeCapture(encoder, color: target, coverage: sceneColor ?? target, depth: depth, ids: art.ids[idTurn],
                                         layer: probe.layer, region: probe.region, border: probe.border)
        } else if onArtGrid, effects.ascii > 0, let kernel = presentASCIIKernel {
            var present = PresentTextUniforms(targetSize: SIMD2(Float(finalTarget.width), Float(finalTarget.height)),
                                              artSize: size, shift: SIMD2(leftover.x, -leftover.y), pixelSize: scale, cell: effects.ascii, aspect: pixel.pixelAspect)
            encoder.setComputePipelineState(kernel)
            encoder.setTexture(target, index: 0)
            encoder.setTexture(finalTarget, index: 1)
            encoder.setBytes(&present, length: MemoryLayout<PresentTextUniforms>.stride, index: 0)
            let width = kernel.threadExecutionWidth
            encoder.dispatchThreads(MTLSize(width: finalTarget.width, height: finalTarget.height, depth: 1),
                                    threadsPerThreadgroup: MTLSize(width: width, height: kernel.maxTotalThreadsPerThreadgroup / width, depth: 1))
        } else if onArtGrid, effects.sky.smooth, let kernel = presentWithSkyKernel, let coverage = sceneColor {
            var present = PresentSkyUniforms(viewToWorld: view.inverse, targetSize: SIMD2(Float(finalTarget.width), Float(finalTarget.height)),
                                             artSize: size, shift: SIMD2(leftover.x, -leftover.y), pixelSize: scale,
                                             focal: Float(finalTarget.height) / (2 * tan(camera.fovY / 2)), aspect: pixel.pixelAspect)
            var sky = skyUniforms(view: view)
            encoder.setComputePipelineState(kernel)
            encoder.setTexture(target, index: 0)
            encoder.setTexture(finalTarget, index: 1)
            encoder.setTexture(coverage, index: 2)
            encoder.setBytes(&present, length: MemoryLayout<PresentSkyUniforms>.stride, index: 0)
            encoder.setBytes(&sky, length: MemoryLayout<SkyUniforms>.stride, index: 1)
            let width = kernel.threadExecutionWidth
            encoder.dispatchThreads(MTLSize(width: finalTarget.width, height: finalTarget.height, depth: 1),
                                    threadsPerThreadgroup: MTLSize(width: width, height: kernel.maxTotalThreadsPerThreadgroup / width, depth: 1))
        } else if onArtGrid {
            var present = PresentUniforms(targetSize: SIMD2(Float(finalTarget.width), Float(finalTarget.height)),
                                          artSize: size, shift: SIMD2(leftover.x, -leftover.y), pixelSize: scale, aspect: pixel.pixelAspect)
            // Art pixels blended over one screen pixel at their borders, or
            // each screen pixel the one art pixel its centre falls in.
            let kernel = (pixel.smoothPixels ?? deferred) ? presentSmoothKernel ?? presentKernel : presentKernel
            encoder.setComputePipelineState(kernel)
            encoder.setTexture(target, index: 0)
            encoder.setTexture(finalTarget, index: 1)
            encoder.setBytes(&present, length: MemoryLayout<PresentUniforms>.stride, index: 0)
            let width = kernel.threadExecutionWidth
            encoder.dispatchThreads(
                MTLSize(width: finalTarget.width, height: finalTarget.height, depth: 1),
                threadsPerThreadgroup: MTLSize(width: width, height: kernel.maxTotalThreadsPerThreadgroup / width, depth: 1))
        }
        encoder.endEncoding()
        occlusionFrame = recordOcclusion
            ? OcclusionFrame(view: view, size: rasterSize, focal: uniforms.focal, shift: uniforms.shift, transforms: instances.map(\.transform),
                             poses: instances.map { models[$0.model].poseVersion })
            : nil
        return true
    }

    /// Encodes everything that depends on the camera and the instances:
    /// projection and culling, the depth sort, and splitting into tile lists.
    private func encodePrepare(_ encoder: MTLComputeCommandEncoder, uniforms: inout Uniforms, view: simd_float4x4) -> Bool {
        // The instances get a fresh buffer each time: an earlier frame's
        // commands may not have run yet and must still see their own.
        var placed = gpuInstances(view: view, uniforms: uniforms, remember: true)
        lastPlaced = placed
        instanceCounts = (Set(placed.map(\.index)).count, instances.count)
        // With nothing in view there is still a list to build, an empty one;
        // one instance, whose splats will all be culled, keeps every pass in business.
        if placed.isEmpty, let any = instances.first {
            let level = models[any.model].levels[models[any.model].levels.count - 1], modelView = view * any.transform
            placed = [GPUInstance(modelView: modelView, normal0: SIMD4(1, 0, 0, 0), normal1: SIMD4(0, 1, 0, 0),
                                  normal2: SIMD4(0, 0, 1, 0), eye: modelView.inverse.columns.3,
                                  first: 0, splat: UInt32(level.first), count: UInt32(level.count))]
        }
        let looked = placed.reduce(0) { $0 + Int($1.count) }
        uniforms.count = UInt32(looked)
        uniforms.instanceCount = UInt32(placed.count)
        guard let visibleState, let visibleScratch, let entryState,
              let instanceBuffer = placed.withUnsafeBytes({
                  device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared)
              }) else { return false }
        let uniformBytes = MemoryLayout<Uniforms>.stride

        func run(_ kernel: MTLComputePipelineState, threads: Int) {
            encoder.setComputePipelineState(kernel)
            encoder.dispatchThreads(
                MTLSize(width: threads, height: 1, depth: 1),
                threadsPerThreadgroup: MTLSize(width: min(threads, kernel.threadExecutionWidth), height: 1, depth: 1))
        }
        // One thread per element of a GPU-side count, in groups of 256.
        func runGroups(_ kernel: MTLComputePipelineState, of state: MTLBuffer) {
            encoder.setComputePipelineState(kernel)
            encoder.dispatchThreadgroups(
                indirectBuffer: state, indirectBufferOffset: CountState.groupDispatchOffset,
                threadsPerThreadgroup: MTLSize(width: RadixSorter.group, height: 1, depth: 1))
        }
        // One thread per 256 elements of a GPU-side count, or 16 of them.
        func runChunks(_ kernel: MTLComputePipelineState, of state: MTLBuffer, perChild: Bool = false) {
            encoder.setComputePipelineState(kernel)
            encoder.dispatchThreadgroups(
                indirectBuffer: state,
                indirectBufferOffset: perChild ? CountState.splitDispatchOffset : CountState.chunkDispatchOffset,
                threadsPerThreadgroup: MTLSize(width: CountState.chunkWidth, height: 1, depth: 1))
        }

        // 0. The sun's shadow map, from every instance whether in view or not.
        if options.shadows || options.subsurface > 0 || options.effects.needsShadowMap { encodeShadowMap(encoder, uniforms: &uniforms, view: view) }
        if options.bounce > 0 { encodeBounce(encoder, uniforms: &uniforms, view: view) }
        let framing = sceneBounds()
        let lamps = gpuLamps(view: view, center: framing.center, radius: framing.radius)
        if options.lampShadows && !lamps.isEmpty { encodeLampShadows(encoder, uniforms: &uniforms, view: view, lamps: lamps) }
        if profileStage == 1 { return true }

        // 1. Project and cull into a compact list of footprints, totalling
        //    the tile entries they would need at each tile size.
        sorter.encodeReset(encoder, state: visibleState)
        encoder.setBuffer(gridBuffer, offset: 0, index: 0)
        run(gridResetKernel, threads: 1)
        encoder.setComputePipelineState(cullKernel)
        encoder.setBuffer(splatBuffer, offset: 0, index: 0)
        encoder.setBuffer(keyBuffers[0], offset: 0, index: 1)
        encoder.setBuffer(gridBuffer, offset: TileGrid.totalsOffset, index: 2)
        encoder.setBuffer(visibleState, offset: 0, index: 3)
        encoder.setBytes(&uniforms, length: uniformBytes, index: 4)
        encoder.setBuffer(projectedBuffer, offset: 0, index: 5)
        encoder.setBuffer(boxBuffer, offset: 0, index: 6)
        encoder.setBuffer(surfaceBuffer, offset: 0, index: 7)
        encoder.setBuffer(instanceBuffer, offset: 0, index: 8)
        encoder.setBuffer(occlusionBuffer ?? rangeBuffer, offset: 0, index: 9)
        encoder.setBuffer(rampBuffer ?? rangeBuffer, offset: 0, index: 10)
        encoder.setBuffer(rayBuffer ?? rangeBuffer, offset: 0, index: 11)
        encoder.setBuffer(harmonicsBuffer ?? rangeBuffer, offset: 0, index: 12)
        encoder.setBuffer(uniforms.shadowSize > 0 ? shadowBuffer : rangeBuffer, offset: 0, index: 14)
        encoder.setBuffer(uniforms.probeSide > 0 ? probeBuffer : rangeBuffer, offset: 0, index: 15)
        var sky = skyUniforms(view: view)
        encoder.setBytes(&sky, length: MemoryLayout<SkyUniforms>.stride, index: 16)
        encoder.setBuffer(uniforms.shadowSize > 0 ? glassMap : rangeBuffer, offset: 0, index: 17)
        encoder.setBuffer(uniforms.lampShadows > 0 ? lampMoments : rangeBuffer, offset: 0, index: 18)
        if !lamps.isEmpty, let buffer = lamps.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }) {
            encoder.setBuffer(buffer, offset: 0, index: 13)
        } else {
            encoder.setBuffer(rangeBuffer, offset: 0, index: 13)
        }
        encoder.dispatchThreadgroups(
            MTLSize(width: (looked + RadixSorter.group - 1) / RadixSorter.group, height: 1, depth: 1),
            threadsPerThreadgroup: MTLSize(width: RadixSorter.group, height: 1, depth: 1))
        sorter.encodePrepare(encoder, state: visibleState)

        // 2. Choose the smallest tile size whose entries fit the buffers.
        encoder.setBuffer(gridBuffer, offset: 0, index: 0)
        encoder.setBytes(&uniforms, length: uniformBytes, index: 1)
        encoder.setBuffer(visibleState, offset: 0, index: 2)
        run(gridChooseKernel, threads: 1)
        if profileStage == 2 { return true }

        // 3. Give each footprint an entry, the tiles it touches, and sort the
        //    entries by depth, nearest first. That is the list for the whole grid.
        encoder.setBuffer(boxBuffer, offset: 0, index: 0)
        encoder.setBuffer(seedBuffers[0], offset: 0, index: 1)
        encoder.setBuffer(visibleState, offset: 0, index: 2)
        encoder.setBuffer(gridBuffer, offset: 0, index: 3)
        runGroups(splitSeedKernel, of: visibleState)
        sorter.encodeSort(encoder, keys: keyBuffers, values: seedBuffers,
                          state: visibleState, scratch: visibleScratch, passes: depthPasses)
        if profileStage == 3 { return true }

        // 4. Split every region 4 x 4, four times over, down to single tiles.
        //    The last round fills in each tile's range of entries.
        encoder.setBuffer(rangeBuffer, offset: 0, index: 0)
        run(tileClearKernel, threads: Renderer.tileSide * Renderer.tileSide)
        let states = [visibleState] + roundStates + [entryState]
        for round in 0..<Renderer.splitRounds {
            let source = round == 0 ? sortedSeeds : entryBuffers[round % 2], target = entryBuffers[1 - round % 2]
            let state = states[round], produced = states[round + 1]
            var parameters = SplitRound(shift: UInt32(2 * (Renderer.splitRounds - 1 - round)),
                                        last: round == Renderer.splitRounds - 1 ? 1 : 0)
            let parameterBytes = MemoryLayout<SplitRound>.stride

            encoder.setBuffer(source, offset: 0, index: 0)
            encoder.setBuffer(splitCounts, offset: 0, index: 1)
            encoder.setBuffer(state, offset: 0, index: 2)
            encoder.setBytes(&parameters, length: parameterBytes, index: 3)
            encoder.setBuffer(projectedBuffer, offset: 0, index: 4)
            encoder.setBuffer(splitMasks, offset: 0, index: 5)
            encoder.setBytes(&uniforms, length: uniformBytes, index: 6)
            encoder.setBuffer(gridBuffer, offset: 0, index: 7)
            runChunks(splitCountKernel, of: state)

            // One thread group per run; its 16 threads take one child number each.
            encoder.setComputePipelineState(splitScanRunsKernel)
            encoder.setBuffer(splitCounts, offset: 0, index: 0)
            encoder.setBuffer(splitRunTotals, offset: 0, index: 1)
            encoder.setBuffer(state, offset: 0, index: 2)
            encoder.dispatchThreadgroups(
                indirectBuffer: state, indirectBufferOffset: CountState.superDispatchOffset,
                threadsPerThreadgroup: MTLSize(width: 1, height: Renderer.splitFan, depth: 1))

            encoder.setBuffer(splitRunTotals, offset: 0, index: 0)
            encoder.setBuffer(splitChildTotals, offset: 0, index: 1)
            encoder.setBuffer(state, offset: 0, index: 2)
            run(splitScanChildrenKernel, threads: Renderer.splitFan)

            encoder.setBuffer(splitChildTotals, offset: 0, index: 0)
            encoder.setBuffer(produced, offset: 0, index: 1)
            encoder.setBytes(&uniforms, length: uniformBytes, index: 2)
            run(splitScanTotalsKernel, threads: 1)

            encoder.setBuffer(source, offset: 0, index: 0)
            encoder.setBuffer(splitCounts, offset: 0, index: 1)
            encoder.setBuffer(splitRunTotals, offset: 0, index: 2)
            encoder.setBuffer(splitChildTotals, offset: 0, index: 3)
            encoder.setBuffer(target, offset: 0, index: 4)
            encoder.setBuffer(target, offset: 0, index: 5)
            encoder.setBuffer(rangeBuffer, offset: 0, index: 6)
            encoder.setBuffer(state, offset: 0, index: 7)
            encoder.setBytes(&parameters, length: parameterBytes, index: 8)
            encoder.setBytes(&uniforms, length: uniformBytes, index: 9)
            encoder.setBuffer(splitMasks, offset: 0, index: 10)
            encoder.setBuffer(gridBuffer, offset: 0, index: 11)
            runChunks(splitWriteKernel, of: state, perChild: true)
            if profileStage == 4 + round { return true }
        }
        return true
    }

    // The sun's shadow map: one depth per texel, as the bits of a float.
    private static let shadowSize = 1024
    private static let shadowLODSpacing: Float = 1.5     // texels apart a level's splats may be and still be stamped
    private var shadowBuffer: MTLBuffer?
    private var shadowFrame: (viewToLight: simd_float4x4, bias: Float, glassScale: Float)?     // how the last shadow map was made
    /// What a shadow map or a set of bounce-light probes was made from:
    /// everything they depend on, which the camera is not part of.
    private struct LightKey: Equatable {
        var scene: Int
        var light: SIMD3<Float>
        var clock: Float
        var motion: SIMD3<Float>
        var glassBelow: Float
        var coarse = false          // stamped from coarser levels of detail
    }
    private var shadowMadeFor: LightKey?
    /// The casters that have stood still, stamped into a shadow map and a
    /// glass map of their own, and what they were stamped as: the poses and
    /// placings then, and which clusters, models and instances have since
    /// been found to move and are left out of it.
    private struct ShadowBase {
        var key: LightKey
        var poses: [Int: [simd_float4x4]]               // by model
        var transforms: [simd_float4x4]                 // by instance
        var movingClusters: [Int: Set<Int>] = [:]       // by model
        var movingModels: Set<Int> = []
        var movingInstances: Set<Int> = []
    }
    private var shadowBase: ShadowBase?
    private var stillShadow: MTLBuffer?
    private var stillGlass: MTLBuffer?
    private var glassMapEmpty = false           // the glass map is known to hold no glass, and
    private var stillGlassEmpty = false         // so is the still casters' one
    private lazy var shadowCopyKernel = try? makeKernel("shadowCopy")
    private var bounceMadeFor: LightKey?
    private var glassMap: MTLBuffer?            // per shadow-map texel: the nearest glass's depth and colour
    private var glass: MTLTexture?              // per pixel: the tint and thickness of glass in front
    private lazy var glassKernel = try? makeKernel("glass")

    private func glassTexture(width: Int, height: Int) -> MTLTexture? {
        if let glass, glass.width == width, glass.height == height { return glass }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: width, height: height, mipmapped: false)
        descriptor.usage = [.shaderWrite, .shaderRead]
        descriptor.storageMode = .private
        glass = device.makeTexture(descriptor: descriptor)
        return glass
    }
    private lazy var shadowClearKernel = try? makeKernel("shadowClear")
    private lazy var contactShadowsKernel = try? makeKernel("contactShadows")
    private lazy var depthOfFieldKernel = try? makeKernel("depthOfField")
    private lazy var depthOfFieldDiscsKernel = try? makeKernel("depthOfFieldDiscs")
    private lazy var drawSkyKernel = try? makeKernel("drawSky")
    private lazy var fogKernel = try? makeKernel("fog")
    private lazy var waterKernel = try? makeKernel("water")
    private lazy var bloomBrightKernel = try? makeKernel("bloomBright")
    private lazy var bloomBlurKernel = try? makeKernel("bloomBlur")
    private lazy var bloomAddKernel = try? makeKernel("bloomAdd")
    private lazy var chromaticKernel = try? makeKernel("chromatic")
    private lazy var diffuseErrorsKernel = try? makeKernel("diffuseErrors")
    private var errorBuffer: MTLBuffer?
    private lazy var frameKernel = try? makeKernel("frame")
    private lazy var presentWithSkyKernel = try? makeKernel("presentWithSky")
    private lazy var repairVisionKernel = try? makeKernel("repairVision")
    private lazy var simulateVisionKernel = try? makeKernel("simulateVision")
    private lazy var presentASCIIKernel = try? makeKernel("presentASCII")
    private lazy var gradeKernel = try? makeKernel("grade")
    private var lut: MTLTexture?
    private var lutPath: String?
    private lazy var noLUT: MTLTexture? = {
        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = .type3D
        descriptor.pixelFormat = .rgba32Float
        descriptor.width = 2; descriptor.height = 2; descriptor.depth = 2
        return device.makeTexture(descriptor: descriptor)
    }()

    /// The 3D look-up table in a .cube file, read once and kept on the GPU.
    private func lookupTable(for path: String?) -> MTLTexture? {
        guard let path else { return nil }
        if path == lutPath { return lut }
        lutPath = path
        lut = nil
        do {
            let (size, entries) = try GradeOptions.readCube(path)
            let descriptor = MTLTextureDescriptor()
            descriptor.textureType = .type3D
            descriptor.pixelFormat = .rgba32Float
            descriptor.width = size; descriptor.height = size; descriptor.depth = size
            descriptor.usage = .shaderRead
            guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
            entries.withUnsafeBytes {
                texture.replace(region: MTLRegionMake3D(0, 0, 0, size, size, size), mipmapLevel: 0, slice: 0, withBytes: $0.baseAddress!,
                                bytesPerRow: size * 16, bytesPerImage: size * size * 16)
            }
            lut = texture
        } catch {
            FileHandle.standardError.write(Data("warning: \(error.localizedDescription)\n".utf8))
        }
        return lut
    }
    private lazy var glitchKernel = try? makeKernel("glitch")
    private lazy var pixelSortKernel = try? makeKernel("pixelSort")
    private var scratch: (MTLTexture, MTLTexture)?

    /// Two more textures the size of the art grid, for passes that need room to work.
    private func scratchTextures(width: Int, height: Int) -> (MTLTexture, MTLTexture)? {
        if let scratch, scratch.0.width >= width, scratch.0.height >= height, scratch.0.width * scratch.0.height <= 4 * width * height { return scratch }
        func texture() -> MTLTexture? {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: width, height: height, mipmapped: false)
            descriptor.usage = [.shaderWrite, .shaderRead]
            descriptor.storageMode = .private
            return device.makeTexture(descriptor: descriptor)
        }
        guard let a = texture(), let b = texture() else { return nil }
        scratch = (a, b)
        return scratch
    }
    private lazy var shadowSplatsKernel = try? makeKernel("shadowSplats")

    private func makeKernel(_ name: String) throws -> MTLComputePipelineState {
        guard let function = library.makeFunction(name: name) else { throw LoadError("Shader function \(name) is missing.") }
        return try device.makeComputePipelineState(function: function)
    }

    /// Encodes the passes that fill the shadow map, and sets the uniforms
    /// that let the cull pass look splats up in it.
    private func encodeShadowMap(_ encoder: MTLComputeCommandEncoder, uniforms: inout Uniforms, view: simd_float4x4) {
        guard let clear = shadowClearKernel, let stamp = shadowSplatsKernel, let splatBuffer, !instances.isEmpty else { return }
        let side = Renderer.shadowSize
        if shadowBuffer == nil { shadowBuffer = device.makeBuffer(length: side * side * 4, options: .storageModePrivate) }
        if glassMap == nil { glassMap = device.makeBuffer(length: side * side * 4, options: .storageModePrivate) }
        guard let shadowBuffer, let glassMap else { return }
        // Looking along the sunlight at the scene's bounding sphere: x and y
        // in texels across the map, z the distance from the sphere's sunward side.
        let (center, radius) = sceneBounds(tight: true)
        let towards = lightDirection
        let side3 = simd_normalize(simd_cross(abs(towards.y) > 0.95 ? SIMD3<Float>(1, 0, 0) : SIMD3<Float>(0, 1, 0), towards))
        let up = simd_cross(towards, side3)
        let texels = Float(side) / (2 * radius)
        let rotation = simd_float4x4(rows: [SIMD4(side3 * texels, -simd_dot(side3, center) * texels + Float(side) / 2),
                                            SIMD4(up * texels, -simd_dot(up, center) * texels + Float(side) / 2),
                                            SIMD4(-towards, simd_dot(towards, center) + radius),
                                            SIMD4(0, 0, 0, 1)])
        uniforms.viewToLight = rotation * view.inverse
        uniforms.shadowSize = UInt32(side)
        uniforms.shadowBias = 3 / texels
        uniforms.glassDepthScale = 65535 / (2 * radius + 1e-6)
        shadowFrame = (uniforms.viewToLight, uniforms.shadowBias, uniforms.glassDepthScale)
        defer {
            if !options.shadows && !options.effects.needsShadowMap { uniforms.shadowBias = .infinity }
            if !options.shadows && options.effects.needsShadowMap && options.subsurface == 0 { uniforms.shadowSize = 0 }     // the map is only wanted for how thick things are
            uniforms.subsurface = options.subsurface
            uniforms.subsurfaceDepth = options.subsurfaceDepth * radius
        }
        // The map is of the scene as the sun sees it, which the camera has no
        // part in: while neither the scene nor the sun has changed, the one
        // made for an earlier frame is still right, and a camera move need
        // not stamp every splat again.
        var made = LightKey(scene: sceneVersion, light: towards, clock: options.motion != .none ? time : 0,
                            motion: SIMD3(Float(options.motion.code), options.motionSpeed, options.motionAmount),
                            glassBelow: options.effects.glassBelow, coarse: options.shadowLOD && options.levelOfDetail)
        if options.cacheLightMaps, shadowMadeFor == made { return }
        shadowMadeFor = made

        // When the scene has changed, most of it usually has not: a flame
        // dances and the room stands still. The casters that have never
        // moved are stamped once into a map of their own; each frame that map
        // is copied and only the moving casters are stamped over it. What
        // counts as moving is found out as it happens: a cluster whose bones
        // differ from the pose the static map was made for, or an instance
        // that has been moved, joins the moving set, and the static map is
        // made once more without it. Procedural motion moves every splat and
        // a sun on its daily track moves every shadow, so then there is
        // nothing to keep.
        let split = options.shadowSplit && options.motion == .none && options.sunPosition.dayLength <= 0
        var remake = false
        if split {
            made.scene = structureVersion
            remake = follow(&shadowBase, key: made)
        } else {
            shadowBase = nil
        }
        // A level of detail whose splats are about a texel apart covers
        // the map as well as the finest does, with far fewer to stamp.
        let (still, moving) = casters(shadowBase, transform: { rotation * $0.transform }, level: { instance, model in
            var level = 0
            if options.shadowLOD && options.levelOfDetail {
                let texelsPerUnit = texels * instance.transform.linear.largestStretch
                for coarser in model.levels.indices.dropFirst() where model.levels[coarser].spacing * texelsPerUnit <= Renderer.shadowLODSpacing { level = coarser }
            }
            return level
        })

        var count = UInt32(side * side)
        func fill(_ buffer: MTLBuffer, with value: UInt32) {
            var value = value
            encoder.setComputePipelineState(clear)
            encoder.setBuffer(buffer, offset: 0, index: 0)
            encoder.setBytes(&count, length: 4, index: 1)
            encoder.setBytes(&value, length: 4, index: 2)
            encoder.dispatchThreads(MTLSize(width: side * side, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 256, height: 1, depth: 1))
        }
        func stampCasters(_ placed: [GPUInstance], shadow: MTLBuffer, glass: MTLBuffer) {
            guard let last = placed.last, let instanceBuffer = placed.withUnsafeBytes({
                device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared)
            }) else { return }
            var instanceCount = UInt32(placed.count), total = last.first + last.count
            encoder.setComputePipelineState(stamp)
            encoder.setBuffer(glass, offset: 0, index: 6)
            encoder.setBuffer(splatBuffer, offset: 0, index: 0)
            encoder.setBuffer(shadow, offset: 0, index: 1)
            encoder.setBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 2)
            encoder.setBuffer(instanceBuffer, offset: 0, index: 3)
            encoder.setBytes(&instanceCount, length: 4, index: 4)
            encoder.setBytes(&total, length: 4, index: 5)
            encoder.dispatchThreads(MTLSize(width: Int(total), height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 256, height: 1, depth: 1))
        }
        let far = Float.infinity.bitPattern, none = UInt32.max        // nothing nearer; all ones, no glass
        // With no glass in the scene nothing is ever stamped into a glass
        // map, so one that is known to be empty is left alone.
        let glassy = options.effects.glassBelow > 0
        guard split, let copy = shadowCopyKernel else {
            fill(shadowBuffer, with: far)
            if glassy || !glassMapEmpty {
                fill(glassMap, with: none)
                glassMapEmpty = !glassy
            }
            stampCasters(still + moving.map { var run = $0; run.first += still.last.map { $0.first + $0.count } ?? 0; return run },
                         shadow: shadowBuffer, glass: glassMap)
            return
        }
        if stillShadow == nil { stillShadow = device.makeBuffer(length: side * side * 4, options: .storageModePrivate) }
        if stillGlass == nil { stillGlass = device.makeBuffer(length: side * side * 4, options: .storageModePrivate) }
        guard let stillShadow, let stillGlass else { return }
        if remake {
            fill(stillShadow, with: far)
            if glassy || !stillGlassEmpty {
                fill(stillGlass, with: none)
                stillGlassEmpty = !glassy
            }
            stampCasters(still, shadow: stillShadow, glass: stillGlass)
        }
        var copies = [(stillShadow, shadowBuffer)]
        if glassy || !glassMapEmpty {
            copies.append((stillGlass, glassMap))
            glassMapEmpty = !glassy
        }
        for (from, to) in copies {
            encoder.setComputePipelineState(copy)
            encoder.setBuffer(from, offset: 0, index: 0)
            encoder.setBuffer(to, offset: 0, index: 1)
            encoder.setBytes(&count, length: 4, index: 2)
            encoder.dispatchThreads(MTLSize(width: side * side, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 256, height: 1, depth: 1))
        }
        stampCasters(moving, shadow: shadowBuffer, glass: glassMap)
    }

    // Lamp shadows: an octahedral map of distances per lamp, and its blurred moments.
    private static let lampShadowSize = 128
    private static let mostLampShadows = 8
    private var lampDepths: MTLBuffer?
    private var lampShadowFrame: (casting: UInt32, side: UInt32)?       // how the lamps' maps were last made, for the deferred pipeline
    private var lampMoments: MTLBuffer?
    private var lampShadowsMadeFor: (key: LightKey, places: [SIMD4<Float>])?
    private var stillLampDepths: MTLBuffer?     // the maps of the casters that stand still,
    private var lampBase: ShadowBase?           // what they were stamped as,
    private var lampBasePlaces: [SIMD4<Float>] = []     // and where the lamps were then
    private lazy var lampShadowSplatsKernel = try? makeKernel("lampShadowSplats")
    private lazy var lampShadowBlurKernel = try? makeKernel("lampShadowBlur")

    /// Encodes the passes that fill the lamps' shadow maps, for the first
    /// few lamps, and sets the uniforms that let the cull pass read them.
    private func encodeLampShadows(_ encoder: MTLComputeCommandEncoder, uniforms: inout Uniforms, view: simd_float4x4, lamps: [GPULamp]) {
        guard let clear = shadowClearKernel, let stamp = lampShadowSplatsKernel, let blur = lampShadowBlurKernel, let splatBuffer, !instances.isEmpty else { return }
        let side = Renderer.lampShadowSize, casting = min(lamps.count, Renderer.mostLampShadows)
        let texels = Renderer.mostLampShadows * side * side
        if lampDepths == nil { lampDepths = device.makeBuffer(length: texels * 4, options: .storageModePrivate) }
        if lampMoments == nil { lampMoments = device.makeBuffer(length: texels * 8, options: .storageModePrivate) }
        guard let lampDepths, let lampMoments else { return }
        uniforms.lampShadows = UInt32(casting)
        uniforms.lampShadowSize = UInt32(side)
        lampShadowFrame = (UInt32(casting), UInt32(side))
        // Where each lamp is in the world, and how far its light goes.
        let toWorld = view.inverse
        let places = lamps.prefix(casting).map { lamp -> SIMD4<Float> in
            let p = toWorld * SIMD4(lamp.position.x, lamp.position.y, lamp.position.z, 1)
            return SIMD4(p.x, p.y, p.z, lamp.color.w)
        }
        // The maps hold nothing of the camera: they last until the scene or a lamp moves.
        let made = LightKey(scene: sceneVersion, light: .zero, clock: options.motion != .none ? time : 0,
                            motion: SIMD3(Float(options.motion.code), options.motionSpeed, options.motionAmount),
                            glassBelow: options.effects.glassBelow, coarse: options.levelOfDetail)
        // (Places come back from view space, so they are compared with a little slack.)
        func same(_ a: [SIMD4<Float>], _ b: [SIMD4<Float>]) -> Bool {
            a.count == b.count && zip(a, b).allSatisfy { simd_distance($0, $1) <= 1e-4 * max($1.w, 1e-6) }
        }
        if options.cacheLightMaps, let was = lampShadowsMadeFor, was.key == made, same(was.places, places) { return }
        lampShadowsMadeFor = (made, places)
        guard let placeBuffer = places.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }) else { return }

        // As for the sun: the casters that stand still are stamped once into
        // maps of their own, which are copied before the moving ones are
        // stamped. A lamp that moves takes its still map with it.
        let split = options.shadowSplit && options.motion == .none
        var remake = false
        if split {
            var key = made
            key.scene = structureVersion
            remake = follow(&lampBase, key: key) || !same(lampBasePlaces, places)
            if remake { lampBasePlaces = places }
        } else {
            lampBase = nil
        }
        // A texel of a lamp's map spans 2 / side of the distance to what it
        // shows. Casters are stamped from the level of detail whose splats
        // are about a texel apart a third of the way out along the shortest
        // range, which is nearer than most of what a lamp lights.
        let unitsPerTexel = (places.map(\.w).min() ?? 1) / 3 * 2 / Float(side)
        let (still, moving) = casters(lampBase, transform: { $0.transform }, level: { instance, model in
            var level = 0
            if options.levelOfDetail {
                let stretch = instance.transform.linear.largestStretch
                for coarser in model.levels.indices.dropFirst() where model.levels[coarser].spacing * stretch <= 1.5 * unitsPerTexel { level = coarser }
            }
            return level
        })
        var count = UInt32(casting * side * side)
        func stampCasters(_ placed: [GPUInstance], into maps: MTLBuffer) {
            guard let last = placed.last, let instanceBuffer = placed.withUnsafeBytes({
                device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared)
            }) else { return }
            var instanceCount = UInt32(placed.count), total = last.first + last.count
            encoder.setComputePipelineState(stamp)
            encoder.setBuffer(splatBuffer, offset: 0, index: 0)
            encoder.setBuffer(maps, offset: 0, index: 1)
            encoder.setBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 2)
            encoder.setBuffer(instanceBuffer, offset: 0, index: 3)
            encoder.setBytes(&instanceCount, length: 4, index: 4)
            encoder.setBytes(&total, length: 4, index: 5)
            encoder.setBuffer(placeBuffer, offset: 0, index: 6)
            encoder.dispatchThreads(MTLSize(width: Int(total), height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 256, height: 1, depth: 1))
        }
        func clearMaps(_ maps: MTLBuffer) {
            var far = Float.infinity.bitPattern
            encoder.setComputePipelineState(clear)
            encoder.setBuffer(maps, offset: 0, index: 0)
            encoder.setBytes(&count, length: 4, index: 1)
            encoder.setBytes(&far, length: 4, index: 2)
            encoder.dispatchThreads(MTLSize(width: Int(count), height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 256, height: 1, depth: 1))
        }
        if stillLampDepths == nil { stillLampDepths = device.makeBuffer(length: texels * 4, options: .storageModePrivate) }
        if split, let copy = shadowCopyKernel, let stillLampDepths {
            if remake {
                clearMaps(stillLampDepths)
                stampCasters(still, into: stillLampDepths)
            }
            encoder.setComputePipelineState(copy)
            encoder.setBuffer(stillLampDepths, offset: 0, index: 0)
            encoder.setBuffer(lampDepths, offset: 0, index: 1)
            encoder.setBytes(&count, length: 4, index: 2)
            encoder.dispatchThreads(MTLSize(width: Int(count), height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 256, height: 1, depth: 1))
            stampCasters(moving, into: lampDepths)
        } else {
            clearMaps(lampDepths)
            stampCasters(still + moving.map { var run = $0; run.first += still.last.map { $0.first + $0.count } ?? 0; return run }, into: lampDepths)
        }
        encoder.setComputePipelineState(blur)
        encoder.setBuffer(lampDepths, offset: 0, index: 0)
        encoder.setBuffer(lampMoments, offset: 0, index: 1)
        encoder.setBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 2)
        encoder.setBuffer(placeBuffer, offset: 0, index: 3)
        encoder.dispatchThreads(MTLSize(width: Int(count), height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 256, height: 1, depth: 1))
    }

    /// Brings a record of the still casters up to date with the scene: what
    /// has moved since it was made joins its moving sets. Returns whether
    /// the still casters' map has to be made again, because the record is
    /// new or something not known to move has moved.
    private func follow(_ record: inout ShadowBase?, key: LightKey) -> Bool {
        let poses = Dictionary(uniqueKeysWithValues: skinned.map { ($0.model, $0.pose) })
        guard var base = record, base.key == key, base.transforms.count == instances.count else {
            record = ShadowBase(key: key, poses: poses, transforms: instances.map(\.transform))
            return true
        }
        var remake = false
        for (index, instance) in instances.enumerated() where instance.transform != base.transforms[index] && !base.movingInstances.contains(index) {
            base.movingInstances.insert(index)
            remake = true
        }
        for item in skinned where !base.movingModels.contains(item.model) {
            let model = models[item.model]
            guard let was = base.poses[item.model], was.count == item.pose.count else { continue }
            let moved = Set(item.pose.indices.filter { item.pose[$0] != was[$0] }.map { UInt32($0) })
            if moved.isEmpty { continue }
            guard !model.clusters.isEmpty, model.clusterStarts.count == model.levels.count else {
                base.movingModels.insert(item.model)
                remake = true
                continue
            }
            let dirty = Set(model.clusters.indices.filter { model.clusters[$0].bones.contains(where: moved.contains) })
            if !dirty.isSubset(of: base.movingClusters[item.model] ?? []) {
                base.movingClusters[item.model, default: []].formUnion(dirty)
                remake = true
            }
        }
        if remake { (base.poses, base.transforms) = (poses, instances.map(\.transform)) }
        record = base
        return remake
    }

    /// Every instance's splats at a level of detail, as runs for a stamping
    /// kernel, divided into those a record says stand still and those it
    /// says move. Without a record all count as still.
    private func casters(_ base: ShadowBase?, transform: (SplatInstance) -> simd_float4x4,
                         level choose: (SplatInstance, Model) -> Int) -> (still: [GPUInstance], moving: [GPUInstance]) {
        var still: [GPUInstance] = [], moving: [GPUInstance] = []
        for (index, instance) in instances.enumerated() {
            let model = models[instance.model], level = choose(instance, model)
            func place(_ list: inout [GPUInstance], splat: Int, count: Int) {
                guard count > 0 else { return }
                list.append(GPUInstance(modelView: transform(instance), normal0: .zero, normal1: .zero, normal2: .zero, eye: .zero,
                                        first: UInt32(list.last.map { Int($0.first + $0.count) } ?? 0), splat: UInt32(splat), count: UInt32(count),
                                        index: UInt32(index), bounds: SIMD4(model.center, model.radius)))
            }
            let whole = model.levels[level]
            if let base, base.movingInstances.contains(index) || base.movingModels.contains(instance.model) {
                place(&moving, splat: whole.first, count: whole.count)
            } else if let base, let clusters = base.movingClusters[instance.model], !clusters.isEmpty {
                // Runs of clusters that are all moving or all still.
                let starts = model.clusterStarts[level]
                var from = 0
                while from < model.clusters.count {
                    let isMoving = clusters.contains(from)
                    var to = from + 1
                    while to < model.clusters.count, clusters.contains(to) == isMoving { to += 1 }
                    if isMoving { place(&moving, splat: starts[from], count: starts[to] - starts[from]) }
                    else { place(&still, splat: starts[from], count: starts[to] - starts[from]) }
                    from = to
                }
            } else {
                place(&still, splat: whole.first, count: whole.count)
            }
        }
        return (still, moving)
    }

    /// Every lamp as the shaders read it. The command line's lamps are placed
    /// about the scene's centre. The scene's own belong to its model, so
    /// each instance of the model has them, carried wherever the instance
    /// has been moved or turned to, and scaled with it.
    private static let mostSceneLamps = 64
    private var lampCount: Int { options.lamps.count + min(options.sceneLamps.count * instances.count, Renderer.mostSceneLamps) }

    private func gpuLamps(view: simd_float4x4, center: SIMD3<Float>, radius: Float) -> [GPULamp] {
        var lamps = options.lamps.map { $0.gpu(view: view, center: center, radius: radius) }
        for instance in instances {
            let stretch = instance.transform.linear.largestStretch
            for var lamp in options.sceneLamps where lamps.count - options.lamps.count < Renderer.mostSceneLamps {
                lamp.range *= stretch
                lamp.size *= stretch
                lamps.append(lamp.gpu(view: view * instance.transform, center: center, radius: radius))
            }
        }
        return lamps
    }

    /// The sky as the shaders read it, for the scene as it is.
    private func skyUniforms(view: simd_float4x4) -> SkyUniforms {
        let (center, radius) = sceneBounds()
        let eye = view.inverse.columns.3
        return options.effects.sky.uniforms(eye: SIMD3(eye.x, eye.y, eye.z), sun: lightDirection, center: center, radius: radius, time: time)
    }

    // Bounce light: a grid of probes, nine rgb coefficients each.
    static let probeSide = 4                    // must match PROBE_SIDE
    private var probeBuffer: MTLBuffer?
    private var bounceFrame: (origin: SIMD4<Float>, side: UInt32)?      // where the probes were last gathered, for the deferred pipeline
    private lazy var gatherBounceKernel = try? makeKernel("gatherBounce")

    /// Encodes the pass that fills the bounce-light probes.
    private func encodeBounce(_ encoder: MTLComputeCommandEncoder, uniforms: inout Uniforms, view: simd_float4x4) {
        guard let kernel = gatherBounceKernel, let splatBuffer, !instances.isEmpty else { return }
        let side = Renderer.probeSide, probes = side * side * side
        if probeBuffer == nil { probeBuffer = device.makeBuffer(length: probes * 9 * 16, options: .storageModePrivate) }
        let (center, radius) = sceneBounds(tight: true)
        let cell = 2 * radius / Float(side)
        uniforms.probeOrigin = SIMD4(center - radius, cell)
        uniforms.probeSide = UInt32(side)
        bounceFrame = (uniforms.probeOrigin, UInt32(side))
        uniforms.bounce = options.bounce
        uniforms.viewToWorld = view.inverse
        var placed: [GPUInstance] = []
        var first = 0
        for (index, instance) in instances.enumerated() {
            let model = models[instance.model], level = model.levels[model.levels.count - 1]     // the coarsest level is plenty
            placed.append(GPUInstance(modelView: instance.transform, normal0: .zero, normal1: .zero, normal2: .zero, eye: .zero,
                                      first: UInt32(first), splat: UInt32(level.first), count: UInt32(level.count),
                                      index: UInt32(index), bounds: SIMD4(model.center, model.radius)))
            first += level.count
        }
        guard let instanceBuffer = placed.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }) else { return }
        // Like the shadow map, the probes hold nothing the camera changes.
        let made = LightKey(scene: sceneVersion, light: lightDirection, clock: 0, motion: .zero, glassBelow: 0)
        if options.cacheLightMaps, bounceMadeFor == made { return }
        bounceMadeFor = made
        var instanceCount = UInt32(placed.count)
        var sampling = SIMD2(UInt32(first), UInt32(max(1, first / 65_536)))
        var sun = lightDirection
        encoder.setComputePipelineState(kernel)
        encoder.setBuffer(splatBuffer, offset: 0, index: 0)
        encoder.setBuffer(probeBuffer, offset: 0, index: 1)
        encoder.setBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 2)
        encoder.setBuffer(instanceBuffer, offset: 0, index: 3)
        encoder.setBytes(&instanceCount, length: 4, index: 4)
        encoder.setBytes(&sampling, length: 8, index: 5)
        encoder.setBytes(&sun, length: 16, index: 6)
        encoder.dispatchThreadgroups(MTLSize(width: probes, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 256, height: 1, depth: 1))
    }

    /// Renders one frame offscreen and returns the texture and the GPU time taken.
    private func renderOffscreen(camera: Camera, width: Int, height: Int,
                                 gBuffer: GBuffer? = nil) -> (texture: MTLTexture, gpuSeconds: Double)? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Renderer.colorFormat, width: width, height: height, mipmapped: false)
        descriptor.usage = [.shaderWrite]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor),
              let commands = draw(camera: camera, target: texture, gBuffer: gBuffer) else { return nil }
        commands.commit()
        commands.waitUntilCompleted()
        return (texture, commands.gpuEndTime - commands.gpuStartTime)
    }

    /// Renders offscreen and measures the depth-order error left in the
    /// image: per pixel, how far out of order consecutive splats were
    /// blended, weighted by how much each shows, as a share of the scene's
    /// depth range. Returns the mean over all pixels and the share of pixels
    /// whose error exceeds 0.01% of the range.
    func sortError(camera: Camera, width: Int, height: Int) -> (mean: Double, affected: Double)? {
        let shown = options.show
        options.show = .sortError
        defer { options.show = shown }
        guard count > 0, let gBuffer = Renderer.makeGBuffer(device: device, width: width, height: height),
              renderOffscreen(camera: camera, width: width, height: height, gBuffer: gBuffer) != nil else { return nil }
        var errors = [Float](repeating: 0, count: width * height)
        gBuffer.depth.getBytes(&errors, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        let total = errors.reduce(0.0) { $0 + Double($1) }
        return (total / Double(errors.count), Double(errors.filter { $0 > 1e-4 }.count) / Double(errors.count))
    }

    /// Renders offscreen and returns, per pixel, how many tile-list entries
    /// the rasteriser walked before the pixel became opaque or its list ran
    /// out (row by row, width x height).
    func walkLengths(camera: Camera, width: Int, height: Int) -> [Float]? {
        let shown = options.show
        options.show = .walk
        defer { options.show = shown }
        guard count > 0, let gBuffer = Renderer.makeGBuffer(device: device, width: width, height: height),
              renderOffscreen(camera: camera, width: width, height: height, gBuffer: gBuffer) != nil else { return nil }
        var walked = [Float](repeating: 0, count: width * height)
        gBuffer.depth.getBytes(&walked, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        return walked
    }

    /// Renders offscreen with a G-buffer and checks it against the model:
    /// every surface pixel must have a unit normal facing the camera and a
    /// depth inside the model's bounding sphere. Returns nil if it could not
    /// run, otherwise what failed (nil when everything is right), the share
    /// of pixels that show a surface and the range of their depths.
    func verifyGBuffer(camera: Camera, width: Int, height: Int)
        -> (failure: String?, coverage: Double, depths: ClosedRange<Float>)? {
        guard count > 0, let gBuffer = Renderer.makeGBuffer(device: device, width: width, height: height),
              renderOffscreen(camera: camera, width: width, height: height, gBuffer: gBuffer) != nil else { return nil }
        var depths = [Float](repeating: 0, count: width * height)
        var normals = [SIMD4<Float16>](repeating: .zero, count: width * height)
        let region = MTLRegionMake2D(0, 0, width, height)
        gBuffer.depth.getBytes(&depths, bytesPerRow: width * 4, from: region, mipmapLevel: 0)
        gBuffer.normal.getBytes(&normals, bytesPerRow: width * 8, from: region, mipmapLevel: 0)

        let view = camera.viewMatrix
        let (center, radius) = sceneBounds(tight: true)
        let centreDepth = -(view * SIMD4(center, 1)).z
        // Depth planes may run up to half the centre's depth off a splat seen edge-on.
        let allowed = (max(centreDepth - radius, 0) * 0.5)...((centreDepth + radius) * 1.5)
        // The camera as the frame was drawn: its rays all run down the view
        // axis if it is orthographic, and start from a picture that a lens
        // shift has moved off the axis otherwise.
        let orthographic = options.orthographic
        let focal = Float(height) / (2 * tan(camera.fovY / 2)), shift = -camera.lensShift * Float(height)
        // How far a splat can reach from its centre, in the world.
        let reach = instances.map { models[$0.model].margin * $0.transform.linear.largestStretch }.max() ?? 0
        var surfaces = 0, nearest = Float.infinity, farthest: Float = 0
        for i in 0..<(width * height) {
            let normal = SIMD4<Float>(normals[i])
            if normal.w == 0 {
                guard depths[i] == .infinity, normal == .zero else { return ("a pixel without a surface has a depth or normal", 0, 0...0) }
                continue
            }
            surfaces += 1
            nearest = min(nearest, depths[i]); farthest = max(farthest, depths[i])
            guard abs(simd_length(normal.xyz) - 1) < 0.01 else { return ("a normal is not unit length", 0, 0...0) }
            // Facing the camera: the normal points back along the pixel's ray, give or take rounding.
            // A splat's normal is turned to face the ray to its centre, and a pixel elsewhere on
            // the splat looks at it from a slightly different direction: by no more than the
            // splat's reach over its distance (with half as much again, for depths that run off
            // a splat seen edge-on). Parallel rays all see it from the same one.
            let point = SIMD2(Float(i % width) + 0.5 - Float(width) / 2, Float(height) / 2 - Float(i / width) - 0.5) - shift
            let ray = orthographic ? SIMD3<Float>(0, 0, -1) : simd_normalize(SIMD3(point.x, point.y, -focal))
            let apart = orthographic ? 0 : min(1.5 * reach * -ray.z / max(depths[i], 1e-6), 1)
            guard simd_dot(normal.xyz, ray) < 0.05 + apart else { return ("a normal faces away from the camera", 0, 0...0) }
            guard allowed.contains(depths[i]) else { return ("a depth of \(depths[i]) is outside the model", 0, 0...0) }
        }
        guard surfaces > 0 else { return ("no pixel shows a surface", 0, 0...0) }
        return (nil, Double(surfaces) / Double(width * height), nearest...farthest)
    }

    /// GPU time for one offscreen frame, including the camera-dependent
    /// passes if the camera moved.
    func gpuFrameTime(camera: Camera, width: Int, height: Int) -> Double? {
        renderOffscreen(camera: camera, width: width, height: height)?.gpuSeconds
    }

    /// Renders offscreen and returns BGRA8 pixels (rows top to bottom).
    func snapshot(camera: Camera, width: Int, height: Int) -> [UInt8]? {
        timedSnapshot(camera: camera, width: width, height: height)?.pixels
    }

    /// The same, with the GPU time the frame took.
    func timedSnapshot(camera: Camera, width: Int, height: Int) -> (pixels: [UInt8], gpuSeconds: Double)? {
        guard let (texture, seconds) = renderOffscreen(camera: camera, width: width, height: height) else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(&pixels, bytesPerRow: width * 4,
                         from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        return (pixels, seconds)
    }

    /// Runs the camera-dependent passes on their own and checks the result on
    /// the CPU. Returns nil if it could not run, otherwise what failed (nil
    /// when everything is right).
    func verify(camera: Camera, width: Int, height: Int) -> (failure: String?, visible: Int, entries: Int)? {
        guard let splatBuffer, let projectedBuffer, let boxBuffer, let visibleState, let entryState, count > 0,
              let commands = queue.makeCommandBuffer(), let encoder = commands.makeComputeCommandEncoder() else { return nil }
        let size = SIMD2(Float(width), Float(height))
        updateRamps()
        var uniforms = uniforms(camera: camera, size: size)
        let view = camera.viewMatrix
        encodePoses(encoder)
        guard encodePrepare(encoder, uniforms: &uniforms, view: view) else { encoder.endEncoding(); return nil }
        encoder.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
        preparedFor = (view, size, options, sceneVersion)

        let splats = splatBuffer.contents().bindMemory(to: GPUSplat.self, capacity: models.reduce(0) { $0 + $1.count })
        // What the frame was drawn with: choosing again would see this
        // frame's level choices as history and could choose differently.
        let placed = lastPlaced
        let projected = projectedBuffer.contents().bindMemory(to: ProjectedSplat.self, capacity: count)
        let seeds = sortedSeeds.contents().bindMemory(to: SIMD2<UInt32>.self, capacity: count)
        let keys = keyBuffers[depthPasses % 2].contents().bindMemory(to: UInt32.self, capacity: count)
        let visible = Int(visibleState.contents().load(as: CountState.self).count)
        let boxes = boxBuffer.contents().bindMemory(to: SIMD4<UInt16>.self, capacity: count)
        let entryCounts = entryState.contents().load(as: CountState.self)
        let entries = Int(entryCounts.count)
        func fail(_ message: String) -> (failure: String?, visible: Int, entries: Int) { (message, visible, entries) }
        guard visible <= count else { return fail("more visible splats than splats") }
        let half = size * 0.5
        // A centre this far inside the viewport is on screen whatever the
        // splat's size, and CPU/GPU rounding cannot disagree about it.
        func wellInside(_ centre: SIMD2<Float>) -> Bool { simd_reduce_max(simd_abs(centre) / half) < 0.999 }
        func reach(_ p: ProjectedSplat) -> SIMD2<Float> {
            let det = p.conic.0 * p.conic.2 - p.conic.1 * p.conic.1
            return (p.cut * SIMD2(p.conic.2, p.conic.0) / det).squareRoot()
        }

        // --- Culling and depth sort ---
        var expected = 0                    // splats that must be listed, counted independently
        var doubtful = 0                    // splats so close to facing away that either answer is right
        for instance in placed {
            let normalMatrix = simd_float3x3(instance.normal0.xyz, instance.normal1.xyz, instance.normal2.xyz)
            for index in 0..<Int(instance.count) {
                let splat = splats[Int(instance.splat) + index]
                let v = instance.modelView * SIMD4(splat.center, 1)
                // As the cull pass projects: through the eye, or with the
                // orthographic camera straight down the view axis.
                let orthographic = uniforms.ortho > 0
                let centre = uniforms.focal * SIMD2(v.x * uniforms.stretch, v.y) / (orthographic ? uniforms.ortho : -v.z) + uniforms.shift
                guard -v.z > uniforms.near * 1.001, wellInside(centre) else { continue }
                if instance.flags & 1 != 0 {
                    let normal = simd_normalize(normalMatrix * splat.normal)
                    let away = simd_dot(normal, orthographic ? SIMD3(0, 0, -1) : simd_normalize(v.xyz))
                    if away > 0.21 { continue }
                    if away > 0.19 { doubtful += 1; continue }
                }
                expected += 1
            }
        }
        var rank = [UInt32](repeating: .max, count: count)     // footprint slot -> depth rank
        var inside = 0
        for i in 0..<visible {
            let slot = Int(seeds[i].y)
            guard slot < visible, rank[slot] == .max else { return fail("a footprint is listed twice or out of range") }
            rank[slot] = UInt32(i)
            let p = projected[slot]
            guard simd_reduce_max(simd_abs(p.centre) - reach(p) - half) <= 0.5 else { return fail("an off-screen footprint was kept") }
            guard i == 0 || keys[i] >= keys[i - 1] else { return fail("footprints are not in depth order") }
            if wellInside(p.centre) { inside += 1 }
        }
        // Allow a handful to differ where rounding puts a splat either side
        // of the near plane or the margin.
        guard inside >= expected - max(4, expected / 100_000), inside <= expected + doubtful + max(4, expected / 100_000) else {
            return fail("\(inside) on-screen footprints, expected \(expected)")
        }

        // --- Tile lists ---
        let grid = gridBuffer.contents().load(as: TileGrid.self)
        let tile = Int(grid.size), side = Renderer.tileSide
        let wide = Int(grid.wide), high = Int(grid.high)
        guard tile >= Int(uniforms.minTileSize), wide <= side, high <= side, wide >= 1, high >= 1,
              wide == (width + tile - 1) / tile, high == (height + tile - 1) / tile else { return fail("the tile grid is invalid") }
        // The entries each tile should have, from the footprints' boxes. With
        // the exact tile test a splat may be left out of a tile its box
        // touches, but only if its ellipse does not reach any pixel centre
        // there; `certain` and `possible` bracket that for rounding.
        let exact = grid.exact != 0
        guard options.exactTileTest || !exact else { return fail("the ellipse test ran although it is switched off") }
        /// The smallest r² of a footprint over a tile's pixel centres, as the
        /// GPU works it out, and the allowance the GPU makes for rounding.
        func nearestR2(_ p: ProjectedSplat, tileX: Int, tileY: Int) -> (r2: Float, allowance: Float) {
            let x0 = Float(tileX * tile), y0 = Float(tileY * tile)
            let x1 = min(Float((tileX + 1) * tile), size.x) - 1, y1 = min(Float((tileY + 1) * tile), size.y) - 1
            let lo = SIMD2(x0 + 0.5 - half.x, half.y - y1 - 0.5) - p.centre
            let hi = SIMD2(x1 + 0.5 - half.x, half.y - y0 - 0.5) - p.centre
            func r2(_ d: SIMD2<Float>) -> (r2: Float, allowance: Float) {
                (p.conic.0 * d.x * d.x + 2 * p.conic.1 * d.x * d.y + p.conic.2 * d.y * d.y,
                 1e-5 * (p.conic.0 * d.x * d.x + 2 * abs(p.conic.1 * d.x * d.y) + p.conic.2 * d.y * d.y))
            }
            let nearest = simd_clamp(SIMD2<Float>.zero, lo, hi)
            if nearest == .zero { return (0, 0) }
            var best = (r2: Float.greatestFiniteMagnitude, allowance: Float(0))
            if nearest.x != 0 { best = r2(SIMD2(nearest.x, min(max(-p.conic.1 * nearest.x / p.conic.2, lo.y), hi.y))) }
            if nearest.y != 0 {
                let other = r2(SIMD2(min(max(-p.conic.1 * nearest.y / p.conic.0, lo.x), hi.x), nearest.y))
                if other.r2 - other.allowance < best.r2 - best.allowance { best = other }
            }
            return best
        }
        var expectedLength = [UInt32](repeating: 0, count: side * side)
        var certain = [UInt32](repeating: 0, count: visible), possible = [UInt32](repeating: 0, count: visible)
        var mustList = Set<UInt64>()        // (slot, tile) pairs the ellipse certainly reaches
        var wanted = 0
        for slot in 0..<visible {
            let p = projected[slot], r = reach(p), box = boxes[slot]
            let c = SIMD2(p.centre.x + half.x, half.y - p.centre.y)
            let lo = simd_clamp(c - r, .zero, size - 1), hi = simd_clamp(c + r, .zero, size - 1)
            // The GPU derives the box from the ellipse axes, not the conic,
            // so allow for rounding either side of a pixel edge.
            let exactBox = SIMD4(lo.x, lo.y, hi.x, hi.y), got = SIMD4<Float>(box)
            guard simd_reduce_max(simd_abs(got - exactBox.rounded(.down))) <= 1 else { return fail("a footprint's bounding box is wrong") }
            for y in (Int(box.y) / tile)...(Int(box.w) / tile) {
                for x in (Int(box.x) / tile)...(Int(box.z) / tile) {
                    expectedLength[y * side + x] += 1
                    if exact {
                        let nearest = nearestR2(p, tileX: x, tileY: y)
                        // Certainly listed, possibly listed (the GPU gives
                        // itself the allowance), or certainly clear.
                        let lowest = nearest.r2 - 1.5 * nearest.allowance
                        if nearest.r2 < p.cut * 0.9975 {
                            certain[slot] += 1
                            mustList.insert(UInt64(slot) << 16 | UInt64(y * side + x))
                        }
                        if lowest < p.cut * 1.0025 { possible[slot] += 1 }
                        // Where the formula says the splat stays clear of a
                        // tile, check that against the rasteriser's own
                        // arithmetic at every pixel of the tile.
                        if lowest >= p.cut * 1.0025 {
                            for py in (y * tile)..<min((y + 1) * tile, height) {
                                for px in (x * tile)..<min((x + 1) * tile, width) {
                                    let d = SIMD2(Float(px) + 0.5 - half.x, half.y - Float(py) - 0.5) - p.centre
                                    let r2 = p.conic.0 * d.x * d.x + 2 * p.conic.1 * d.x * d.y + p.conic.2 * d.y * d.y
                                    guard r2 > p.cut else { return fail("the ellipse test clears a tile that the splat colours") }
                                }
                            }
                        }
                    }
                }
            }
            wanted += (Int(box.z) / tile - Int(box.x) / tile + 1) * (Int(box.w) / tile - Int(box.y) / tile + 1)
        }
        guard wanted <= entryCapacity else { return fail("the tile size chosen needs \(wanted) entries but only \(entryCapacity) fit") }
        guard exact ? entries <= wanted : (entries == wanted && Int(entryCounts.wanted) == wanted) else {
            return fail("\(entryCounts.wanted) tile entries, expected \(wanted)")
        }

        // Each tile's list must hold the footprints that touch it, nearest
        // first, with no repeats, and no two lists may share an entry. With
        // box tests the right length then means the list is exactly right;
        // with the exact test, each splat must be listed in a number of tiles
        // within the bracket worked out above.
        let entrySlots = entryBuffers[0].contents().bindMemory(to: UInt32.self, capacity: max(entries, 1))
        let ranges = rangeBuffer.contents().bindMemory(to: SIMD2<UInt32>.self, capacity: side * side)
        var claimed = [Bool](repeating: false, count: entries)
        var listed = [UInt32](repeating: 0, count: visible)
        for t in 0..<(side * side) {
            var range = ranges[t]
            let x = t % side, y = t / side
            if range.x == .max, range.y == 0 { range = .zero }      // an empty tile
            guard range.x <= range.y, Int(range.y) <= entries else { return fail("a tile range is out of bounds") }
            guard exact ? range.y - range.x <= expectedLength[t] : range.y - range.x == expectedLength[t] else {
                return fail("tile \(x),\(y) lists \(range.y - range.x) splats, expected \(expectedLength[t])")
            }
            var previous: UInt32?
            for i in Int(range.x)..<Int(range.y) {
                guard !claimed[i] else { return fail("two tiles' lists overlap") }
                claimed[i] = true
                let slot = Int(entrySlots[i])
                guard slot < visible else { return fail("an entry names a footprint that does not exist") }
                listed[slot] += 1
                mustList.remove(UInt64(slot) << 16 | UInt64(t))
                let box = boxes[slot]
                guard (Int(box.x) / tile...Int(box.z) / tile).contains(x), (Int(box.y) / tile...Int(box.w) / tile).contains(y) else {
                    return fail("a tile lists a splat that does not touch it")
                }
                if let previous, rank[slot] <= previous { return fail("a tile's entries are not nearest first") }
                previous = rank[slot]
            }
        }
        if exact {
            guard mustList.isEmpty else { return fail("\(mustList.count) tiles lack a splat whose ellipse reaches them") }
            for slot in 0..<visible where listed[slot] < certain[slot] || listed[slot] > possible[slot] {
                return fail("a splat is listed in \(listed[slot]) tiles; its ellipse reaches \(certain[slot]) to \(possible[slot])")
            }
        }
        return (nil, visible, entries)
    }
}
