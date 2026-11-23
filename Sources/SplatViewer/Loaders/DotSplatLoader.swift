import Foundation
import simd

/// Loads the headerless `.splat` format (antimatter15/splat). 32 bytes per splat:
/// position 3 x f32, scale 3 x f32 (linear), colour RGBA u8, rotation wxyz u8.
func loadDotSplat(_ data: Data) throws -> SplatCloud {
    let stride = 32
    guard data.count >= stride, data.count % stride == 0 else {
        throw LoadError(".splat file size must be a multiple of 32 bytes.")
    }
    let count = data.count / stride
    var cloud = SplatCloud()
    cloud.splats.reserveCapacity(count)
    data.withUnsafeBytes { bytes in
        for i in 0..<count {
            let base = i * stride
            func f(_ k: Int) -> Float { bytes.read(base + k * 4, as: Float.self) }
            func b(_ k: Int) -> Float { Float(bytes[base + 24 + k]) }
            let position = SIMD3(f(0), f(1), f(2))
            let scale = SIMD3(f(3), f(4), f(5))
            let color = SIMD4(b(0), b(1), b(2), b(3)) / 255
            let q = (SIMD4(b(4), b(5), b(6), b(7)) - 128) / 128      // w, x, y, z
            let rotation = simd_quatf(ix: q.y, iy: q.z, iz: q.w, r: q.x)
            guard position.x.isFinite, position.y.isFinite, position.z.isFinite,
                  scale.x.isFinite, scale.y.isFinite, scale.z.isFinite else { continue }
            cloud.append(position: Convention.flipPosition(position), scale: scale,
                         rotation: Convention.flipRotation(rotation), color: color)
        }
    }
    return cloud
}
