import Foundation
import CoreGraphics
import ImageIO
import simd

/// sRGB encoding, as stored in images and in `SkinnedMesh.colors`, to linear light and back.
enum SRGB {
    static let decodeTable: [Float] = (0..<256).map { decode(Float($0) / 255) }

    static func decode(_ c: Float) -> Float {
        c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    static func encode(_ linear: Float) -> Float {
        let c = min(max(linear, 0), 1)
        return c <= 0.0031308 ? 12.92 * c : 1.055 * pow(c, 1 / 2.4) - 0.055
    }

    static func decode(_ c: SIMD3<Float>) -> SIMD3<Float> { SIMD3(decode(c.x), decode(c.y), decode(c.z)) }
    static func encode(_ c: SIMD3<Float>) -> SIMD3<Float> { SIMD3(encode(c.x), encode(c.y), encode(c.z)) }
}

/// An image that colours a mesh's faces (a glTF base colour texture), with
/// how it is read: its wrapping, and what its alpha does. Kept as sRGB bytes,
/// RGBA, top row first, in a chain of mipmaps each half the size of the one
/// before (averaged in linear light), so a splat can take the average of
/// the patch of texture it covers rather than one texel of it: a coarse
/// level of detail then shows the pattern's mean colour instead of noise.
struct MeshTexture {
    enum Wrap { case `repeat`, clamp, mirror }
    enum Alpha {
        case opaque                 // alpha is ignored
        case mask(Float)            // splats where alpha is below this are left out
        case blend                  // alpha scales the splat's opacity
    }

    struct Level {
        var width: Int
        var height: Int
        var texels: [UInt8]
    }

    var levels: [Level]
    var wrap: (s: Wrap, t: Wrap) = (.repeat, .repeat)
    var alpha: Alpha = .opaque

    init(width: Int, height: Int, rgba: [UInt8]) {
        levels = [Level(width: width, height: height, texels: rgba)]
        while let last = levels.last, last.width > 1 || last.height > 1 {
            let w = max(1, last.width / 2), h = max(1, last.height / 2)
            var texels = [UInt8](repeating: 0, count: w * h * 4)
            for y in 0..<h {
                for x in 0..<w {
                    var sum = SIMD4<Float>.zero
                    for (dx, dy) in [(0, 0), (1, 0), (0, 1), (1, 1)] {
                        let at = (min(2 * y + dy, last.height - 1) * last.width + min(2 * x + dx, last.width - 1)) * 4
                        sum += SIMD4(SRGB.decodeTable[Int(last.texels[at])], SRGB.decodeTable[Int(last.texels[at + 1])],
                                     SRGB.decodeTable[Int(last.texels[at + 2])], Float(last.texels[at + 3]) / 255)
                    }
                    sum /= 4
                    let rgb = SRGB.encode(SIMD3(sum.x, sum.y, sum.z))
                    let bytes = SIMD4<UInt8>(SIMD4<Float>(rgb, sum.w) * 255 + 0.5)
                    let to = (y * w + x) * 4
                    texels[to] = bytes.x; texels[to + 1] = bytes.y; texels[to + 2] = bytes.z; texels[to + 3] = bytes.w
                }
            }
            levels.append(Level(width: w, height: h, texels: texels))
        }
    }

    /// The image in an encoded file (PNG, JPEG and whatever else ImageIO reads), or nil if it cannot be read.
    init?(encoded data: Data) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let w = image.width, h = image.height
        guard w > 0, h > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let drawn = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                          space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        for at in stride(from: 0, to: bytes.count, by: 4) {          // CoreGraphics only draws premultiplied
            let a = Int(bytes[at + 3])
            guard a > 0, a < 255 else { continue }
            for k in 0..<3 { bytes[at + k] = UInt8(min(255, (Int(bytes[at + k]) * 255 + a / 2) / a)) }
        }
        self.init(width: w, height: h, rgba: bytes)
    }

    /// The colour at `uv` (glTF's: 0,0 the image's top left), in linear
    /// light, with alpha: the average over a patch about `footprint` across
    /// in uv units, from the two mipmaps whose texels are nearest that size.
    func sample(_ uv: SIMD2<Float>, footprint: Float) -> SIMD4<Float> {
        let base = levels[0]
        let texelsAcross = footprint * Float(max(base.width, base.height))
        let lod = min(max(log2(max(texelsAcross, 1)), 0), Float(levels.count - 1))
        let fine = Int(lod), blend = lod - Float(fine)
        let colour = bilinear(levels[fine], uv)
        guard blend > 0.01, fine + 1 < levels.count else { return colour }
        return colour + (bilinear(levels[fine + 1], uv) - colour) * blend
    }

    private func bilinear(_ level: Level, _ uv: SIMD2<Float>) -> SIMD4<Float> {
        let x = uv.x * Float(level.width) - 0.5, y = uv.y * Float(level.height) - 0.5
        let x0 = x.rounded(.down), y0 = y.rounded(.down)
        let fx = x - x0, fy = y - y0
        let xs = (wrapped(Int(x0), level.width, wrap.s), wrapped(Int(x0) + 1, level.width, wrap.s))
        let ys = (wrapped(Int(y0), level.height, wrap.t), wrapped(Int(y0) + 1, level.height, wrap.t))
        func texel(_ x: Int, _ y: Int) -> SIMD4<Float> {
            let at = (y * level.width + x) * 4
            return SIMD4(SRGB.decodeTable[Int(level.texels[at])], SRGB.decodeTable[Int(level.texels[at + 1])],
                         SRGB.decodeTable[Int(level.texels[at + 2])], Float(level.texels[at + 3]) / 255)
        }
        let top = texel(xs.0, ys.0) * (1 - fx) + texel(xs.1, ys.0) * fx
        let bottom = texel(xs.0, ys.1) * (1 - fx) + texel(xs.1, ys.1) * fx
        return top * (1 - fy) + bottom * fy
    }

    private func wrapped(_ i: Int, _ n: Int, _ mode: Wrap) -> Int {
        switch mode {
        case .repeat: return ((i % n) + n) % n
        case .clamp: return min(max(i, 0), n - 1)
        case .mirror:
            let m = ((i % (2 * n)) + 2 * n) % (2 * n)
            return m < n ? m : 2 * n - 1 - m
        }
    }
}
