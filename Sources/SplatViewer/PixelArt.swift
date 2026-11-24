import Foundation
import simd

/// The switchable parts of the pixel-art look. They sit on top of the
/// ordinary renderer: with every one off, nothing here runs.
struct PixelArtOptions: Equatable {
    /// Screen pixels per art pixel, 1 to 16. Above 1 the scene is drawn on a
    /// grid that much coarser and enlarged without smoothing, which is what
    /// makes pixels visible at all; it also divides the rasteriser's work by
    /// the square of the size.
    var pixelSize = 1

    /// Whether the image goes through the art grid (as opposed to straight
    /// into the target).
    var usesArtGrid: Bool { pixelSize > 1 }

    var summary: [String] {
        ["Z X  pixel size \(pixelSize)"]
    }

    static let usage = "[--pixel-size N]"

    mutating func parse(_ flag: String, value: () -> String?) throws -> Bool {
        switch flag {
        case "--pixel-size":
            guard let size = Int(value() ?? ""), (1...16).contains(size) else { throw LoadError("--pixel-size expects a number from 1 to 16") }
            pixelSize = size
        default: return false
        }
        return true
    }

    mutating func handleKey(_ key: String) -> Bool {
        switch key {
        case "z": pixelSize = max(1, pixelSize - 1)
        case "x": pixelSize = min(16, pixelSize + 1)
        default: return false
        }
        return true
    }
}

/// Must match `Present` in Shaders.metal: how the art grid maps onto the target.
struct PresentUniforms {
    var targetSize: SIMD2<Float>
    var artSize: SIMD2<Float>
    var shift: SIMD2<Float>         // art pixels the image is slid by, for sub-pixel camera moves
    var pixelSize: Float
    var pad: Float = 0
}
