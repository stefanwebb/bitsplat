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
    /// The height in the world at and below which the fog is at its full
    /// density; the bottom of the scene's bounds if not given.
    var fogBase: Float?
    /// Sunbeams: sunlight scattered by the haze, marched through the sun's
    /// shadow map so that shadows cast shafts through it.
    var scatter: Float = 0
    /// A plane of water at `water` scene radii above the scene's foot (nil
    /// for none), with `waterClarity` radii of clear sight down through it
    /// and foam where it is shallower than `waterFoam` radii.
    var water: Float?
    /// The height of the scene's own water in the world, set by the scene on
    /// show; `water` overrides it.
    var waterLevel: Float?
    var hasWater: Bool { water != nil || waterLevel != nil }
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
    /// Letterbox bars to this aspect ratio (2.35, say), and a fade towards
    /// `fadeColor` by `fade` (0 to 1).
    var letterbox: Float = 0
    var fade: Float = 0
    var fadeColor = SIMD3<Float>(0, 0, 0)
    /// The picture as text, in character cells this many screen pixels
    /// across, each the glyph that best matches its shape. 0 for none.
    var ascii: Float = 0
    /// Animation stepped to this many frames a second (12, say), as hand-drawn
    /// animation is, while the camera still moves smoothly. 0 for smooth.
    var stepRate: Float = 0
    /// Colour-vision deficiencies: repair the picture for one before the
    /// palette (moving what such a viewer cannot tell apart into what they
    /// can), or show it as seen with one, after it.
    var visionRepair = Vision.none
    var visionSimulate = Vision.none

    enum Vision: String, CaseIterable {
        case none, protan, deutan, tritan
        var code: UInt32 { UInt32(Vision.allCases.firstIndex(of: self)!) }
    }

    /// Colour grading; see GradeOptions.
    var grade = GradeOptions()

    /// A moment of the clock as stepped animation shows it.
    func stepped(_ time: Float) -> Float { stepRate > 0 ? (time * stepRate).rounded(.down) / stepRate : time }

    /// Whether any effect runs on the finished pixels.
    var finishing: Bool { chromatic > 0 || glitch > 0 || pixelSort != nil || letterbox > 0 || fade > 0 || visionSimulate != .none }

    /// Whether any effect is on, which puts the image through the art grid.
    var active: Bool { needsSurface || sky.on || hasWater || glassBelow > 0 || bloom > 0 || halation > 0 || finishing || grade.active || ascii > 0 || visionRepair != .none }
    /// Whether the sun's shadow map is wanted.
    var needsShadowMap: Bool { scatter > 0 }
    /// Whether the effects need each pixel's depth and normal.
    var needsSurface: Bool { ambientOcclusion > 0 || contactShadows > 0 || fog > 0 || scatter > 0 || hasWater }

    static let usage = SkyOptions.usage + " " + GradeOptions.usage + " [--ao STRENGTH] [--ao-radius PIXELS] [--contact-shadows STRENGTH] [--contact-reach SHARE] [--fog DENSITY] [--fog-falloff RADII] [--fog-bands N] [--fog-color R,G,B] [--fog-base HEIGHT] [--sunbeams S] [--water HEIGHT] [--water-clarity RADII] [--water-foam RADII] [--glass-below OPACITY] [--bloom S] [--bloom-threshold T] [--bloom-radius PIXELS] [--halation S] [--chromatic S] [--glitch S] [--pixel-sort THRESHOLD] [--letterbox ASPECT] [--fade A[,R,G,B]] [--ascii CELL] [--step-fps N] [--repair-vision protan|deutan|tritan] [--simulate-vision protan|deutan|tritan]"

    mutating func parse(_ flag: String, value: () -> String?) throws -> Bool {
        func number(_ range: ClosedRange<Float>, _ what: String) throws -> Float {
            guard let v = Float(value() ?? ""), range.contains(v) else { throw LoadError("\(flag) expects \(what)") }
            return v
        }
        if try sky.parse(flag, value: value) { return true }
        if try grade.parse(flag, value: value) { return true }
        switch flag {
        case "--ao": ambientOcclusion = try number(0...1, "a strength from 0 to 1")
        case "--ao-radius": aoRadius = try number(1...32, "a radius from 1 to 32 art pixels")
        case "--fog": fog = try number(0...50, "a density from 0 to 50 per scene radius")
        case "--fog-falloff": fogFalloff = try number(0.01...100, "a height in scene radii")
        case "--fog-base": fogBase = try number(-1e6...1e6, "a height in the world")
        case "--fog-bands": fogBands = try number(0...32, "a number of bands from 0 to 32")
        case "--fog-color":
            let numbers = (value() ?? "").split(separator: ",").compactMap { Float($0) }
            guard numbers.count == 3 else { throw LoadError("--fog-color expects R,G,B") }
            fogColor = SIMD3(numbers[0], numbers[1], numbers[2])
        case "--bloom": bloom = try number(0...4, "a strength from 0 to 4")
        case "--bloom-threshold": bloomThreshold = try number(0...0.99, "a level from 0 to 0.99")
        case "--bloom-radius": bloomRadius = try number(1...128, "a radius from 1 to 128 art pixels")
        case "--halation": halation = try number(0...4, "a strength from 0 to 4")
        case "--letterbox": letterbox = try number(0.2...5, "an aspect ratio from 0.2 to 5")
        case "--fade":
            let numbers = (value() ?? "").split(separator: ",").compactMap { Float($0) }
            guard numbers.count == 1 || numbers.count == 4, (0...1).contains(numbers[0]) else { throw LoadError("--fade expects A[,R,G,B]") }
            fade = numbers[0]
            if numbers.count == 4 { fadeColor = SIMD3(numbers[1], numbers[2], numbers[3]) }
        case "--ascii": ascii = try number(4...64, "a cell size from 4 to 64 screen pixels")
        case "--step-fps": stepRate = try number(0...120, "a rate from 0 to 120 frames a second")
        case "--repair-vision", "--simulate-vision":
            guard let choice = Vision(rawValue: value() ?? ""), choice != .none else { throw LoadError("\(flag) expects protan, deutan or tritan") }
            if flag == "--repair-vision" { visionRepair = choice } else { visionSimulate = choice }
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
    var letterbox: Float = 0
    var fadeColor = SIMD4<Float>.zero
    var visionRepair: UInt32 = 0
    var visionSimulate: UInt32 = 0
    var lampCount: UInt32 = 0
    var stretch: Float = 1
    var ortho: Float = 0
    var dofLens: Float = 0
    var dofFocus: Float = 1
    var dofMost: Float = 0
    var patternOrigin = SIMD2<Int32>.zero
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
    var sunDiscColor: SIMD3<Float>?         // the colour of the disc and its glow, in place of the one that follows the sun's height
    var sunGlow: Float = 0.35               // how strongly the sky glows round the sun, 0 for a disc alone
    var bands: Float = 0                    // flat bands in the gradient, 0 for smooth
    var clouds: Float = 0                   // cover, 0 to 1
    var cloudScale: Float = 1               // larger for smaller clouds
    var cloudShadows: Float = 0.6           // how much they darken the sunlight below
    var horizonBands: Float = 0             // rings of land round the horizon, 0 to 4
    var smooth = false                      // drawn at the screen's resolution behind the art grid

    static let usage = "[--sky] [--sky-colors ZR,ZG,ZB,HR,HG,HB] [--sky-bands N] [--sun-disc DEGREES] [--sun-disc-color R,G,B] [--sun-glow S] [--clouds COVER] [--cloud-scale S] [--cloud-shadows S] [--horizon-bands N] [--smooth-sky] [--sky-ground R,G,B]"

    mutating func parse(_ flag: String, value: () -> String?) throws -> Bool {
        func number(_ range: ClosedRange<Float>) throws -> Float {
            guard let v = Float(value() ?? ""), range.contains(v) else { throw LoadError("\(flag) expects a number from \(range.lowerBound) to \(range.upperBound)") }
            return v
        }
        switch flag {
        case "--sky": on = true
        case "--smooth-sky": (smooth, on) = (true, true)
        case "--sky-colors":
            let numbers = (value() ?? "").split(separator: ",").compactMap { Float($0) }
            guard numbers.count == 6 else { throw LoadError("--sky-colors expects ZR,ZG,ZB,HR,HG,HB") }
            (zenith, horizon, on) = (SIMD3(numbers[0], numbers[1], numbers[2]), SIMD3(numbers[3], numbers[4], numbers[5]), true)
        case "--sky-ground":
            let numbers = (value() ?? "").split(separator: ",").compactMap { Float($0) }
            guard numbers.count == 3 else { throw LoadError("--sky-ground expects R,G,B") }
            (ground, on) = (SIMD3(numbers[0], numbers[1], numbers[2]), true)
        case "--sky-bands": (bands, on) = (try number(0...64), true)
        case "--sun-disc": (sunDisc, on) = (try number(0...20), true)
        case "--sun-glow": (sunGlow, on) = (try number(0...2), true)
        case "--sun-disc-color":
            let numbers = (value() ?? "").split(separator: ",").compactMap { Float($0) }
            guard numbers.count == 3 else { throw LoadError("--sun-disc-color expects R,G,B") }
            (sunDiscColor, on) = (SIMD3(numbers[0], numbers[1], numbers[2]), true)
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
        // A low sun is orange and reddens the horizon; below it, the sky darkens to night.
        let height = sun.y
        let day = min(max(height * 4 + 0.3, 0), 1), low = 1 - min(max(height * 3, 0), 1)
        let sunColor = sunDiscColor ?? simd_mix(SIMD3<Float>(1, 0.96, 0.82), SIMD3<Float>(1, 0.55, 0.25), SIMD3(repeating: low))
        let night = SIMD3<Float>(0.02, 0.03, 0.08)
        return SkyUniforms(zenith: SIMD4(simd_mix(night, zenith, SIMD3(repeating: day)), 1),
                    horizon: SIMD4(simd_mix(night * 1.5, simd_mix(horizon, SIMD3(0.95, 0.6, 0.4), SIMD3(repeating: low * 0.6)), SIMD3(repeating: day)), 1),
                    ground: SIMD4(ground * (0.2 + 0.8 * day), 1),
                    sun: SIMD4(sun, sunDisc > 0 ? cos(sunDisc * .pi / 180) : 0),
                    sunColor: SIMD4(sunColor, 1), cloudColor: SIMD4(simd_mix(SIMD3<Float>(0.15, 0.15, 0.2), SIMD3<Float>(0.97, 0.97, 1) * (1 - 0.3 * low) + SIMD3(0.1, 0, -0.05) * low, SIMD3(repeating: day)), 1),
                    eye: SIMD4(eye, center.y + 3 * radius), scene: SIMD4(center, radius),
                    cloudScale: cloudScale * 1.5 / radius, cloudCoverage: clouds, cloudShadow: cloudShadows,
                    bands: bands, time: time, on: on ? 1 : 0, horizonBands: horizonBands, sunGlow: sunGlow)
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
    var sunGlow: Float = 0.35
}

/// Colour grading before the palette: exposure, white balance, contrast,
/// saturation, lift, gamma and gain, curves, and a 3D look-up table read
/// from a .cube file. A named stack sets several at once.
struct GradeOptions: Equatable {
    var exposure: Float = 0
    var temperature: Float = 0
    var tint: Float = 0
    var contrast: Float = 1
    var saturation: Float = 1
    var lift = SIMD3<Float>(repeating: 0)
    var gamma = SIMD3<Float>(repeating: 1)
    var gain = SIMD3<Float>(repeating: 1)
    var curves: [[SIMD2<Float>]] = [[], [], [], []]      // master, red, green, blue
    var lutPath: String?
    var lutMix: Float = 1

    var active: Bool { self != GradeOptions() }

    /// Named stacks of settings.
    static let stacks: [String: (inout GradeOptions) -> Void] = [
        "warm": { $0.temperature = 0.5; $0.saturation = 1.1 },
        "cool": { $0.temperature = -0.5; $0.lift = SIMD3(0, 0.01, 0.04) },
        "faded": { $0.contrast = 0.85; $0.saturation = 0.75; $0.lift = SIMD3(repeating: 0.08) },
        "noir": { $0.saturation = 0; $0.contrast = 1.35; $0.gamma = SIMD3(repeating: 0.9) },
        "vivid": { $0.saturation = 1.4; $0.contrast = 1.15 },
        "sepia": { $0.saturation = 0.2; $0.temperature = 0.8; $0.gain = SIMD3(1, 0.95, 0.82) },
        "dusk": { $0.temperature = 0.35; $0.tint = 0.3; $0.exposure = -0.4; $0.lift = SIMD3(0.03, 0, 0.06) },
    ]

    static let usage = "[--grade \(stacks.keys.sorted().joined(separator: "|"))] [--exposure STOPS] [--temperature T] [--tint T] [--contrast C] [--saturation S] [--lift R,G,B] [--gamma R,G,B] [--gain R,G,B] [--curve [r|g|b:]X,Y,X,Y...] [--lut FILE.cube] [--lut-mix M]"

    mutating func parse(_ flag: String, value: () -> String?) throws -> Bool {
        func number(_ range: ClosedRange<Float>) throws -> Float {
            guard let v = Float(value() ?? ""), range.contains(v) else { throw LoadError("\(flag) expects a number from \(range.lowerBound) to \(range.upperBound)") }
            return v
        }
        func triple() throws -> SIMD3<Float> {
            let numbers = (value() ?? "").split(separator: ",").compactMap { Float($0) }
            guard numbers.count == 3 || numbers.count == 1 else { throw LoadError("\(flag) expects R,G,B or one number") }
            return numbers.count == 1 ? SIMD3(repeating: numbers[0]) : SIMD3(numbers[0], numbers[1], numbers[2])
        }
        switch flag {
        case "--grade":
            guard let name = value(), let stack = GradeOptions.stacks[name] else {
                throw LoadError("--grade expects one of: \(GradeOptions.stacks.keys.sorted().joined(separator: ", "))")
            }
            stack(&self)
        case "--exposure": exposure = try number(-8...8)
        case "--temperature": temperature = try number(-1...1)
        case "--tint": tint = try number(-1...1)
        case "--contrast": contrast = try number(0...4)
        case "--saturation": saturation = try number(0...4)
        case "--lift": lift = try triple()
        case "--gamma": gamma = try triple()
        case "--gain": gain = try triple()
        case "--curve":
            var text = value() ?? ""
            var channel = 0
            if let colon = text.firstIndex(of: ":") {
                channel = ["r": 1, "g": 2, "b": 3][String(text[..<colon])] ?? -1
                text = String(text[text.index(after: colon)...])
            }
            let numbers = text.split(separator: ",").compactMap { Float($0) }
            guard channel >= 0, numbers.count >= 4, numbers.count % 2 == 0, numbers.count <= 16 else { throw LoadError("--curve expects [r|g|b:]X,Y,X,Y... with 2 to 8 points") }
            curves[channel] = stride(from: 0, to: numbers.count, by: 2).map { SIMD2(numbers[$0], numbers[$0 + 1]) }.sorted { $0.x < $1.x }
        case "--lut": lutPath = value()
        case "--lut-mix": lutMix = try number(0...1)
        default: return false
        }
        return true
    }

    /// Reads a .cube file (Adobe/Resolve 3D LUT): its size and entries, red changing fastest.
    static func readCube(_ path: String) throws -> (size: Int, entries: [SIMD4<Float>]) {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { throw LoadError("Cannot read the LUT \(path).") }
        var size = 0
        var entries: [SIMD4<Float>] = []
        var low = SIMD3<Float>(repeating: 0), high = SIMD3<Float>(repeating: 1)
        for line in text.split(whereSeparator: \.isNewline) {
            let words = line.split(whereSeparator: \.isWhitespace)
            guard let first = words.first, !first.hasPrefix("#") else { continue }
            if first == "LUT_3D_SIZE", words.count > 1 { size = Int(words[1]) ?? 0; continue }
            if first == "DOMAIN_MIN", words.count > 3 { low = SIMD3(Float(words[1]) ?? 0, Float(words[2]) ?? 0, Float(words[3]) ?? 0); continue }
            if first == "DOMAIN_MAX", words.count > 3 { high = SIMD3(Float(words[1]) ?? 1, Float(words[2]) ?? 1, Float(words[3]) ?? 1); continue }
            let numbers = words.compactMap { Float($0) }
            if numbers.count == 3 { entries.append(SIMD4((SIMD3(numbers[0], numbers[1], numbers[2]) - low) / (high - low), 1)) }
        }
        guard (2...256).contains(size), entries.count == size * size * size else { throw LoadError("\(path) is not a 3D .cube LUT this can read.") }
        return (size, entries)
    }

    func uniforms() -> GradeUniforms {
        var g = GradeUniforms()
        g.lift = SIMD4(lift, 0); g.gamma = SIMD4(gamma, 1); g.gain = SIMD4(gain, 1)
        g.exposure = exposure; g.temperature = temperature; g.tint = tint
        g.contrast = contrast; g.saturation = saturation
        g.lutMix = lutPath == nil ? 0 : lutMix
        withUnsafeMutableBytes(of: &g.curves) { raw in
            let points = raw.bindMemory(to: SIMD4<Float>.self)
            for (channel, curve) in curves.enumerated() {
                for (index, point) in curve.prefix(8).enumerated() { points[channel * 8 + index] = SIMD4(point.x, point.y, 0, 0) }
            }
        }
        g.curvePoints = (UInt32(curves[0].count), UInt32(curves[1].count), UInt32(curves[2].count), UInt32(curves[3].count))
        return g
    }
}

/// Must match `Grade` in Effects.metal.
struct GradeUniforms {
    var lift = SIMD4<Float>.zero
    var gamma = SIMD4<Float>(repeating: 1)
    var gain = SIMD4<Float>(repeating: 1)
    var curves: (SIMD16<Float>, SIMD16<Float>, SIMD16<Float>, SIMD16<Float>, SIMD16<Float>, SIMD16<Float>, SIMD16<Float>, SIMD16<Float>) =
        (.zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero)    // 4 curves x 8 points x float4
    var curvePoints: (UInt32, UInt32, UInt32, UInt32) = (0, 0, 0, 0)
    var exposure: Float = 0
    var temperature: Float = 0
    var tint: Float = 0
    var contrast: Float = 1
    var saturation: Float = 1
    var lutMix: Float = 0
    var pad0: Float = 0, pad1: Float = 0
}
