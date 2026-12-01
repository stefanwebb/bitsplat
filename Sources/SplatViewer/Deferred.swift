import Foundation
import simd

/// The deferred pipeline's own settings (`--pipeline deferred`), which the
/// triangle pipeline (`--pipeline triangles`) shares: 3D drawn as
/// pixel art the way t3ssel8r's renders are. The splats keep their own
/// colours, the rasteriser records the one surface each art pixel shows, and
/// a pass over the art grid then lights every pixel in a few flat tones and
/// draws its lines (see Deferred.metal). The sun, the lamps, shadows, the
/// sky and every effect on the drawn image are the tile pipeline's options.
struct DeferredOptions: Equatable {
    /// The steps sunlight comes in, 1 to 8: a surface is in the shade's
    /// tone or on one of this many even steps up to full light, by how
    /// squarely it faces the sun. 0 shades smoothly. With steps, shadows
    /// and the clouds' shade end on a pixel's edge.
    var bands = 3
    /// The steps a lamp's light falls off in, which show as rings on the
    /// floor round it; 0 lets it fade smoothly.
    var lampBands = 4
    /// How much darker an outline is than the surface it outlines: along
    /// silhouettes, and wherever a nearer surface stands in front of a
    /// farther one. 0 for none.
    var edgeShade: Float = 0.4
    /// How much lighter an edge is where two faces of one form meet in an
    /// outward corner. 0 for none.
    var edgeLight: Float = 0.3
    /// How much darker an inside corner is. 0 for none.
    var creaseShade: Float = 0.15
    /// The colour of the light in shade: what the ambient level is tinted
    /// by, so that shadows turn a little towards the sky's blue instead of
    /// only getting darker.
    var shadeColor = SIMD3<Float>(0.86, 0.9, 1.0)
    /// How much the light in shade varies with the way a surface faces:
    /// lighter by up to this share towards the sun and as much darker away
    /// from it, in the same steps as sunlight, so that what stands in
    /// shadow keeps its form. 0 leaves the shade one flat tone.
    var shadeForm: Float = 0.15
    /// The triangle pipeline only: close hairline cracks, where faces of one
    /// surface do not quite meet and a dotted line of what is behind shows
    /// between them. Splats overlap and have no such cracks; the scenes were
    /// modelled for them.
    var closeCracks = true
    /// The triangle pipeline only: how many samples to an art pixel the
    /// meshes are drawn with a second time, 1, 2 or 4. A pixel whose centre
    /// missed something that one of its samples hit, standing clearly in
    /// front, takes that, so that a rope or an oar thinner than a pixel is a
    /// line and not a row of dots. 1 draws a triangle on the pixels whose
    /// centres it covers and no others.
    var triangleSamples = 4

    /// What choosing the pipeline sets up, as `--pixel-art` sets up its
    /// look: an art grid of 4 screen pixels if none was asked for, the
    /// orthographic camera, snapping (so that a pan moves the picture by
    /// whole art pixels and the present slides it the rest of the way), the
    /// sun's shadows, the ordinary ambient level, and full colour: no
    /// palette, so no dither, which is how the look is drawn. Options after
    /// it adjust it.
    static func enter(_ options: inout RenderOptions) {
        if options.pixel.pixelSize == 1 && !options.pixel.tiedToModel && options.pixel.pixelsHigh == nil { options.pixel.pixelSize = 4 }
        options.orthographic = true
        options.pixel.snap = true
        options.pixel.snapObjects = true
        options.pixel.snapTurns = true
        options.pixel.palette = .none
        options.shadows = true
        // (The preset's ambient level is high, to keep shaded faces near a
        // palette's entries; here the tones are the picture.)
        if !options.ambientGiven { options.ambient = RenderOptions().ambient }
    }

    /// The options a frame of the deferred pipeline is drawn with: the
    /// frame's own, but with nothing lit in the cull pass, and one surface to
    /// a pixel, whole, since a pixel can only be lit as one surface. The
    /// triangle pipeline, lit by the same pass, takes them too, without what
    /// only splats have or need.
    static func frameOptions(_ shown: RenderOptions) -> RenderOptions {
        var frame = shown
        if shown.pipeline == .triangles {
            // A mesh has no gaps between splats to fill and no stray splats
            // to clean away, and its glass is mixed over what is behind it
            // as it is drawn.
            (frame.pixel.fillHoles, frame.pixel.cleanPixels, frame.pixel.supersample) = (false, false, false)
            frame.effects.glassBelow = 0
            frame.occlusionCulling = false
        }
        frame.lit = false
        frame.pixel.ramps = false
        frame.pixel.hardEdges = true
        frame.pixel.ownerTakesAll = true
        frame.pixel.depthTest = true
        frame.pixel.topK = 0
        // The pass that lights the pixels draws their lines too.
        (frame.pixel.outlines, frame.pixel.creases, frame.pixel.partLines) = (false, false, false)
        return frame
    }

    static let usage = "[--bands N] [--lamp-bands N] [--edge-shade S] [--edge-light S] [--crease-shade S] [--shade-color R,G,B] [--shade-form S] [--open-cracks] [--triangle-samples 1|2|4]"

    /// Handles a command-line flag. Returns false if it is not one of these.
    mutating func parse(_ flag: String, value: () -> String?) throws -> Bool {
        func strength() throws -> Float {
            guard let v = Float(value() ?? ""), (0...1).contains(v) else { throw LoadError("\(flag) expects a strength from 0 to 1") }
            return v
        }
        switch flag {
        case "--bands":
            guard let v = value().flatMap({ Int($0) }), (0...8).contains(v) else { throw LoadError("--bands expects a number of steps from 1 to 8, or 0 for smooth shading") }
            bands = v
        case "--lamp-bands":
            guard let v = value().flatMap({ Int($0) }), (0...16).contains(v) else { throw LoadError("--lamp-bands expects a number of steps from 1 to 16, or 0 for a smooth fall-off") }
            lampBands = v
        case "--edge-shade": edgeShade = try strength()
        case "--edge-light": edgeLight = try strength()
        case "--crease-shade": creaseShade = try strength()
        case "--shade-form": shadeForm = try strength()
        case "--open-cracks": closeCracks = false
        case "--triangle-samples":
            guard let v = value().flatMap({ Int($0) }), [1, 2, 4].contains(v) else { throw LoadError("--triangle-samples expects 1, 2 or 4") }
            triangleSamples = v
        case "--shade-color":
            let numbers = (value() ?? "").split(separator: ",").compactMap { Float($0) }
            guard numbers.count == 3 else { throw LoadError("--shade-color expects R,G,B") }
            shadeColor = SIMD3(numbers[0], numbers[1], numbers[2])
        default: return false
        }
        return true
    }
}

/// Must match `Deferred` in Deferred.metal.
struct DeferredUniforms {
    var viewToWorld = matrix_identity_float4x4
    var viewToLight = matrix_identity_float4x4
    var light = SIMD4<Float>.zero           // xyz: towards the sun in view space; w: the ambient level
    var sunColor = SIMD4<Float>(1, 1, 1, 1) // w: the sun's strength
    var shadeColor = SIMD4<Float>(1, 1, 1, 1)
    var probeOrigin = SIMD4<Float>.zero
    var rimColor = SIMD4<Float>.zero        // w: how much of it shows
    var size = SIMD2<UInt32>.zero
    var focal: Float = 1
    var stretch: Float = 1
    var shift = SIMD2<Float>.zero
    var ortho: Float = 0
    var horizon: Float = .infinity
    var shadowSize: UInt32 = 0
    var shadowBias: Float = 0
    var glassDepthScale: Float = 0
    var lampCount: UInt32 = 0
    var lampShadows: UInt32 = 0
    var lampShadowSize: UInt32 = 0
    var probeSide: UInt32 = 0
    var bounce: Float = 0
    var bands: Float = 0
    var lampBands: Float = 0
    var edgeShade: Float = 0
    var edgeLight: Float = 0
    var creaseShade: Float = 0
    var specular: Float = 0
    var roughness: Float = 0.5
    var subsurface: Float = 0
    var subsurfaceDepth: Float = 0
    var clouds: UInt32 = 0
    var shadows: UInt32 = 0
    var shadeForm: Float = 0
}
