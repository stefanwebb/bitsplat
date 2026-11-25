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

    /// Whether any effect is on, which puts the image through the art grid.
    var active: Bool { ambientOcclusion > 0 }
    /// Whether the effects need each pixel's depth and normal.
    var needsSurface: Bool { ambientOcclusion > 0 }

    static let usage = "[--ao STRENGTH] [--ao-radius PIXELS]"

    mutating func parse(_ flag: String, value: () -> String?) throws -> Bool {
        func number(_ range: ClosedRange<Float>, _ what: String) throws -> Float {
            guard let v = Float(value() ?? ""), range.contains(v) else { throw LoadError("\(flag) expects \(what)") }
            return v
        }
        switch flag {
        case "--ao": ambientOcclusion = try number(0...1, "a strength from 0 to 1")
        case "--ao-radius": aoRadius = try number(1...32, "a radius from 1 to 32 art pixels")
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
}
