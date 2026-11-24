import Foundation

/// Renderer features that can be switched on and off, from the command line
/// or with keys in the viewer.
struct RenderOptions: Equatable {
    /// Scale each splat's opacity so the low-pass filter spreads its light
    /// instead of adding to it (the 2D filter of Mip-Splatting).
    var compensateOpacity = true
    /// Variance, in square pixels, of the low-pass filter added to every
    /// footprint. 0.3 is the classic value; 0.1 is crisper.
    var filterVariance: Float = 0.3
    /// List a splat only in the tiles its ellipse actually reaches, instead
    /// of every tile its bounding box touches. The image is the same. The
    /// GPU applies it only when splats span enough tiles for it to pay.
    var exactTileTest = true

    /// Bit flags as the shaders read them. Must match the FLAG_ constants in Shaders.metal.
    var flags: UInt32 {
        (compensateOpacity ? 1 : 0) | (exactTileTest ? 2 : 0)
    }

    /// One line per option, for the viewer's overlay.
    var summary: [String] {
        ["1  opacity compensation \(compensateOpacity ? "on" : "off")",
         "[ ]  filter \(String(format: "%.2f", filterVariance)) px²",
         "2  exact tile test \(exactTileTest ? "on" : "off")"]
    }

    /// Handles a command-line flag. Returns false if it is not a render option.
    mutating func parse(_ flag: String, value: () -> String?) throws -> Bool {
        switch flag {
        case "--no-compensation": compensateOpacity = false
        case "--no-tile-test": exactTileTest = false
        case "--filter":
            guard let v = Float(value() ?? ""), (0.05...2).contains(v) else {
                throw LoadError("--filter expects a variance between 0.05 and 2 square pixels")
            }
            filterVariance = v
        default: return false
        }
        return true
    }

    static let usage = "[--no-compensation] [--filter VARIANCE] [--no-tile-test]"

    /// Handles a key press in the viewer. Returns false if the key is not bound.
    mutating func handleKey(_ key: String) -> Bool {
        switch key {
        case "1": compensateOpacity.toggle()
        case "2": exactTileTest.toggle()
        case "[": filterVariance = max(0.1, filterVariance - 0.1)
        case "]": filterVariance = min(1.0, filterVariance + 0.1)
        default: return false
        }
        return true
    }
}
