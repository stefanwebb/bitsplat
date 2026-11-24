import Foundation
import simd

/// One splat as the shaders read it. Must match `Splat` in Shaders.metal.
/// The w components of the first three fields hold the splat's normal.
struct GPUSplat {
    var position: SIMD4<Float> // xyz, w = normal.x
    var covA: SIMD4<Float>     // xx, xy, xz, w = normal.y
    var covB: SIMD4<Float>     // yy, yz, zz, w = normal.z
    var color: SIMD4<Float>    // rgb in display space, a = opacity
}

/// A loaded model, in the viewer's convention: right-handed, +y up.
struct SplatCloud {
    var splats: [GPUSplat] = []

    var count: Int { splats.count }

    /// Adds a splat from the usual Gaussian parameters.
    /// - Parameters:
    ///   - scale: linear (already exponentiated) standard deviations per axis.
    ///   - rotation: quaternion, need not be normalised.
    ///   - color: rgb 0...1 in display space, alpha = opacity 0...1.
    mutating func append(position: SIMD3<Float>, scale: SIMD3<Float>,
                         rotation: simd_quatf, color: SIMD4<Float>) {
        let length = simd_length(rotation.vector)
        let q = length > 0 ? simd_quatf(vector: rotation.vector / length)
                           : simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        // Sigma = R S S^T R^T
        let r = simd_float3x3(q)
        let m = r * simd_float3x3(diagonal: scale)
        let sigma = m * m.transpose
        // The normal is the thinnest axis: for a flat splat, the direction
        // its surface faces. (Which of the two ways is not defined.)
        let magnitude = simd_abs(scale)
        let thinnest = magnitude.x <= magnitude.y ? (magnitude.x <= magnitude.z ? 0 : 2)
                                                  : (magnitude.y <= magnitude.z ? 1 : 2)
        let normal = [r.columns.0, r.columns.1, r.columns.2][thinnest]
        splats.append(GPUSplat(
            position: SIMD4(position, normal.x),
            covA: SIMD4(sigma[0][0], sigma[0][1], sigma[0][2], normal.y),
            covB: SIMD4(sigma[1][1], sigma[1][2], sigma[2][2], normal.z),
            color: simd_clamp(color, SIMD4(repeating: 0), SIMD4(repeating: 1))))
    }

    /// Centroid and a radius that ignores stray outliers (2x RMS distance).
    var bounds: (center: SIMD3<Float>, radius: Float) {
        guard !splats.isEmpty else { return (.zero, 1) }
        var sum = SIMD3<Double>.zero
        for s in splats { sum += SIMD3<Double>(s.position.xyz) }
        let center = SIMD3<Float>(sum / Double(splats.count))
        var squared = 0.0
        for s in splats { squared += Double(simd_length_squared(s.position.xyz - center)) }
        let radius = Float(2 * (squared / Double(splats.count)).squareRoot())
        return (center, max(radius, 1e-4))
    }
}

/// PLY and .splat files use the COLMAP/3DGS convention (+y down, +z forward).
/// Rotating 180 degrees about x converts to the viewer's +y up convention.
enum Convention {
    static func flipPosition(_ p: SIMD3<Float>) -> SIMD3<Float> { SIMD3(p.x, -p.y, -p.z) }
    static func flipRotation(_ q: simd_quatf) -> simd_quatf {
        simd_quatf(ix: q.imag.x, iy: -q.imag.y, iz: -q.imag.z, r: q.real)
    }
}

let shC0: Float = 0.28209479177387814

struct LoadError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

extension SIMD4 where Scalar == Float {
    var xyz: SIMD3<Float> { SIMD3(x, y, z) }
}

extension UnsafeRawBufferPointer {
    @inline(__always) func read<T>(_ offset: Int, as type: T.Type) -> T {
        loadUnaligned(fromByteOffset: offset, as: type)
    }
}

func loadSplatCloud(url: URL) throws -> SplatCloud {
    let data = try Data(contentsOf: url, options: .mappedIfSafe)
    let cloud: SplatCloud
    // Sniff the content first, then fall back to the extension.
    if data.starts(with: Array("ply".utf8)) {
        cloud = try loadPLY(data)
    } else if SPZ.matches(data) {
        cloud = try loadSPZ(data)
    } else if url.pathExtension.lowercased() == "splat" {
        cloud = try loadDotSplat(data)
    } else {
        throw LoadError("Unrecognised file. Expected a 3D Gaussian splat .ply, .splat or .spz.")
    }
    guard cloud.count > 0 else { throw LoadError("The file contains no splats.") }
    return cloud
}
