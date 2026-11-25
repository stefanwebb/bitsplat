import Foundation
import simd

/// Effects that work on the drawn image and its depth and normal: they need
/// the art grid (at pixel size 1 if no pixel-art option asks for more), and
/// run before the palette, so that what they add is matched and dithered
/// like the rest of the picture.
struct EffectOptions: Equatable {
    /// Screen-space ambient occlusion, 0 to 1: how much a surface darkens
    /// where nearer surfaces crowd it, judged from eight depth samples
    /// `aoRadius` art pixels around each pixel.
    var ambientOcclusion: Float = 0
    var aoRadius: Float = 3
    /// Contact shadows, 0 to 1: a short march towards the sun through the
    /// depth buffer from every pixel, darkening it where a nearer surface
    /// stands in the way. `contactReach` is how far, as a share of depth.
    var contactShadows: Float = 0
    var contactReach: Float = 0.05
    /// The procedural sky; see SkyOptions.
    var sky = SkyOptions()
    /// Exponential height fog: `fog` is its density at the scene's foot,
    /// per scene radius; it thins to a third over `fogFalloff` radii of
    /// height, comes in `fogBands` flat bands if that is not 0, and is
    /// `fogColor` (the sky's horizon, or the backdrop, if not given).
    var fog: Float = 0
    var fogFalloff: Float = 0.5
    var fogBands: Float = 0
    var fogColor: SIMD3<Float>?
    /// Sunbeams: sunlight scattered by the haze, marched through the sun's
    /// shadow map so that shadows cast shafts through it.
    var scatter: Float = 0
    /// A plane of water at `water` scene radii above the scene's foot (nil
    /// for none), with `waterClarity` radii of clear sight down through it
    /// and foam where it is shallower than `waterFoam` radii.
    var water: Float?
    var waterClarity: Float = 0.5
    var waterFoam: Float = 0.04
    /// Glass: splats less opaque than this refract and tint what lies behind
    /// them instead of being blended over it, and stain sunbeams. 0 for none.
    var glassBelow: Float = 0
    /// Bloom: colours brighter than `bloomThreshold` spill light round
    /// themselves over `bloomRadius` art pixels, added back at this strength;
    /// halation adds a wider red glow round bright edges, as on film.
    var bloom: Float = 0
    var bloomThreshold: Float = 0.75
    var bloomRadius: Float = 6
    var halation: Float = 0
    /// After the palette, on the finished pixels: chromatic aberration (red
    /// and blue pulled apart by whole pixels), block glitches, and pixel
    /// sorting of every row's runs brighter than `pixelSort` (nil for off).
    var chromatic: Float = 0
    var glitch: Float = 0
    var pixelSort: Float?

    /// Whether any effect runs on the finished pixels.
    var finishing: Bool { chromatic > 0 || glitch > 0 || pixelSort != nil }

    /// Whether any effect is on, which puts the image through the art grid.
    var active: Bool { needsSurface || sky.on || water != nil || glassBelow > 0 || bloom > 0 || halation > 0 || finishing }
    /// Whether the sun's shadow map is wanted.
    var needsShadowMap: Bool { scatter > 0 }
    /// Whether the effects need each pixel's depth and normal.
    var needsSurface: Bool { ambientOcclusion > 0 || contactShadows > 0 || fog > 0 || scatter > 0 || water != nil }

    static let usage = SkyOptions.usage + " [--ao STRENGTH] [--ao-radius PIXELS] [--contact-shadows STRENGTH] [--contact-reach SHARE] [--fog DENSITY] [--fog-falloff RADII] [--fog-bands N] [--fog-color R,G,B] [--sunbeams S] [--water HEIGHT] [--water-clarity RADII] [--water-foam RADII] [--glass-below OPACITY] [--bloom S] [--bloom-threshold T] [--bloom-radius PIXELS] [--halation S] [--chromatic S] [--glitch S] [--pixel-sort THRESHOLD]"

    mutating func parse(_ flag: String, value: () -> String?) throws -> Bool {
        func number(_ range: ClosedRange<Float>, _ what: String) throws -> Float {
            guard let v = Float(value() ?? ""), range.contains(v) else { throw LoadError("\(flag) expects \(what)") }
            return v
        }
        if try sky.parse(flag, value: value) { return true }
        switch flag {
        case "--ao": ambientOcclusion = try number(0...1, "a strength from 0 to 1")
        case "--ao-radius": aoRadius = try number(1...32, "a radius from 1 to 32 art pixels")
        case "--fog": fog = try number(0...50, "a density from 0 to 50 per scene radius")
        case "--fog-falloff": fogFalloff = try number(0.01...100, "a height in scene radii")
        case "--fog-bands": fogBands = try number(0...32, "a number of bands from 0 to 32")
        case "--fog-color":
            let numbers = (value() ?? "").split(separator: ",").compactMap { Float($0) }
            guard numbers.count == 3 else { throw LoadError("--fog-color expects R,G,B") }
            fogColor = SIMD3(numbers[0], numbers[1], numbers[2])
        case "--bloom": bloom = try number(0...4, "a strength from 0 to 4")
        case "--bloom-threshold": bloomThreshold = try number(0...0.99, "a level from 0 to 0.99")
        case "--bloom-radius": bloomRadius = try number(1...128, "a radius from 1 to 128 art pixels")
        case "--halation": halation = try number(0...4, "a strength from 0 to 4")
        case "--chromatic": chromatic = try number(0...8, "a strength from 0 to 8")
        case "--glitch": glitch = try number(0...1, "a share from 0 to 1")
        case "--pixel-sort": pixelSort = try number(0...1, "a brightness from 0 to 1")
        case "--glass-below": glassBelow = try number(0...1.01, "an opacity from 0 to 1")
        case "--water": water = try number(-2...4, "a height in scene radii above its foot")
        case "--water-clarity": waterClarity = try number(0.01...100, "a distance in scene radii")
        case "--water-foam": waterFoam = try number(0...1, "a depth in scene radii")
        case "--sunbeams": scatter = try number(0...4, "a strength from 0 to 4")
        case "--contact-shadows": contactShadows = try number(0...1, "a strength from 0 to 1")
        case "--contact-reach": contactReach = try number(0.001...0.5, "a share of depth from 0.001 to 0.5")
        default: return false
        }
        return true
    }
}

/// Must match `Finish` in Effects.metal: what the effect passes know about the frame.
struct FinishUniforms {
    var viewToWorld = matrix_identity_float4x4
    var background = SIMD4<Float>.zero
    var light = SIMD4<Float>.zero           // xyz: towards the light in view space; w: ambient
    var size = SIMD2<UInt32>.zero           // the art grid
    var focal: Float = 1
    var time: Float = 0
    var shift = SIMD2<Float>.zero
    var aoStrength: Float = 0
    var aoRadius: Float = 3
    var contactStrength: Float = 0
    var contactReach: Float = 0.05
    var viewToLight = matrix_identity_float4x4
    var fogColor = SIMD4<Float>.zero
    var fogDensity: Float = 0
    var fogFalloff: Float = 1
    var fogBase: Float = 0
    var fogBands: Float = 0
    var scatter: Float = 0
    var sceneRadius: Float = 1
    var shadowSize: UInt32 = 0
    var shadowBias: Float = 0
    var waterAbsorb = SIMD4<Float>.zero
    var waterTint = SIMD4<Float>.zero
    var waterLevel: Float = 0
    var waterRefraction: Float = 0
    var waterFoam: Float = 0
    var glassRefraction: Float = 0
    var glassStep: UInt32 = 1
    var glassDepthScale: Float = 0
    var bloom: Float = 0
    var bloomThreshold: Float = 0.75
    var bloomRadius: Float = 6
    var halation: Float = 0
    var chromatic: Float = 0
    var glitch: Float = 0
    var sortThreshold: Float = 1
}

/// A procedural sky behind the scene: a gradient from horizon to zenith,
/// optionally in flat bands, a sun disc, and drifting clouds that shade the
/// scene below. Surfaces with highlights and water mirror it.
struct SkyOptions: Equatable {
    var on = false
    var zenith = SIMD3<Float>(0.22, 0.42, 0.82)
    var horizon = SIMD3<Float>(0.72, 0.84, 0.95)
    var ground = SIMD3<Float>(0.33, 0.31, 0.29)
    var sunDisc: Float = 0.6                // the sun's apparent radius in degrees, 0 for none
    var bands: Float = 0                    // flat bands in the gradient, 0 for smooth
    var clouds: Float = 0                   // cover, 0 to 1
    var cloudScale: Float = 1               // larger for smaller clouds
    var cloudShadows: Float = 0.6           // how much they darken the sunlight below
    var horizonBands: Float = 0             // rings of land round the horizon, 0 to 4

    static let usage = "[--sky] [--sky-colors ZR,ZG,ZB,HR,HG,HB] [--sky-bands N] [--sun-disc DEGREES] [--clouds COVER] [--cloud-scale S] [--cloud-shadows S] [--horizon-bands N]"

    mutating func parse(_ flag: String, value: () -> String?) throws -> Bool {
        func number(_ range: ClosedRange<Float>) throws -> Float {
            guard let v = Float(value() ?? ""), range.contains(v) else { throw LoadError("\(flag) expects a number from \(range.lowerBound) to \(range.upperBound)") }
            return v
        }
        switch flag {
        case "--sky": on = true
        case "--sky-colors":
            let numbers = (value() ?? "").split(separator: ",").compactMap { Float($0) }
            guard numbers.count == 6 else { throw LoadError("--sky-colors expects ZR,ZG,ZB,HR,HG,HB") }
            (zenith, horizon, on) = (SIMD3(numbers[0], numbers[1], numbers[2]), SIMD3(numbers[3], numbers[4], numbers[5]), true)
        case "--sky-bands": (bands, on) = (try number(0...64), true)
        case "--sun-disc": (sunDisc, on) = (try number(0...20), true)
        case "--clouds": (clouds, on) = (try number(0...1), true)
        case "--cloud-scale": cloudScale = try number(0.05...50)
        case "--horizon-bands": (horizonBands, on) = (Float(Int(try number(0...4))), true)
        case "--cloud-shadows": cloudShadows = try number(0...1)
        default: return false
        }
        return true
    }

    /// The sky as the shaders read it.
    func uniforms(eye: SIMD3<Float>, sun: SIMD3<Float>, center: SIMD3<Float>, radius: Float, time: Float) -> SkyUniforms {
        SkyUniforms(zenith: SIMD4(zenith, 1), horizon: SIMD4(horizon, 1), ground: SIMD4(ground, 1),
                    sun: SIMD4(sun, sunDisc > 0 ? cos(sunDisc * .pi / 180) : 0),
                    sunColor: SIMD4(1, 0.96, 0.82, 1), cloudColor: SIMD4(0.97, 0.97, 1, 1),
                    eye: SIMD4(eye, center.y + 3 * radius), scene: SIMD4(center, radius),
                    cloudScale: cloudScale * 1.5 / radius, cloudCoverage: clouds, cloudShadow: cloudShadows,
                    bands: bands, time: time, on: on ? 1 : 0, horizonBands: horizonBands)
    }
}

/// Must match `Sky` in ShaderCommon.h.
struct SkyUniforms {
    var zenith = SIMD4<Float>.zero
    var horizon = SIMD4<Float>.zero
    var ground = SIMD4<Float>.zero
    var sun = SIMD4<Float>.zero
    var sunColor = SIMD4<Float>.zero
    var cloudColor = SIMD4<Float>.zero
    var eye = SIMD4<Float>.zero
    var scene = SIMD4<Float>.zero
    var cloudScale: Float = 1
    var cloudCoverage: Float = 0
    var cloudShadow: Float = 0
    var bands: Float = 0
    var time: Float = 0
    var on: Float = 0
    var horizonBands: Float = 0
    var pad1: Float = 0
}
