import Foundation
import simd

/// One splat as the shaders read it: an ellipsoid given by its centre, its
/// axes (a rotation) and its extent along each. 32 bytes. Must match `Splat`
/// in Shaders.metal.
struct GPUSplat {
    var position: (Float, Float, Float)
    var color: UInt32               // rgba, 8 bits each, r lowest; rgb in display space, a = opacity
    var rotation: SIMD4<Int16>      // quaternion x, y, z, w, each scaled by 32767
    var scale: SIMD4<Float16>       // standard deviation along each axis; w unused

    static let empty = GPUSplat(position: (0, 0, 0), color: 0, rotation: SIMD4(0, 0, 0, 32767), scale: .zero)

    var center: SIMD3<Float> { SIMD3(position.0, position.1, position.2) }

    /// The trace of the covariance: the sum of the squared extents.
    var covarianceTrace: Float { simd_length_squared(SIMD3(Float(scale.x), Float(scale.y), Float(scale.z))) }

    /// The axis of least extent: for a flat splat, the direction its surface
    /// faces. (Which of the two ways is only defined for mesh-bound splats.)
    var normal: SIMD3<Float> {
        let q = simd_normalize(SIMD4<Float>(rotation))
        let axes = simd_float3x3(simd_quatf(vector: q))
        let x = Float(scale.x), y = Float(scale.y), z = Float(scale.z)
        return x <= y ? (x <= z ? axes.columns.0 : axes.columns.2) : (y <= z ? axes.columns.1 : axes.columns.2)
    }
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
        let q = length > 0 ? rotation.vector / length : SIMD4<Float>(0, 0, 0, 1)
        let bytes = SIMD4<UInt32>(simd_clamp(color, SIMD4(repeating: 0), SIMD4(repeating: 1)) * 255 + 0.5)
        // Extents are stored as half floats, which run out just above 65,000.
        let extent = simd_min(simd_abs(scale), SIMD3(repeating: 65_000))
        splats.append(GPUSplat(
            position: (position.x, position.y, position.z),
            color: bytes.x | bytes.y << 8 | bytes.z << 16 | bytes.w << 24,
            rotation: SIMD4<Int16>((q * 32767).rounded(.toNearestOrAwayFromZero)),
            scale: SIMD4<Float16>(SIMD4<Float>(extent, 0))))
    }

    /// Centroid and a radius that ignores stray outliers (2x RMS distance).
    var bounds: (center: SIMD3<Float>, radius: Float) {
        guard !splats.isEmpty else { return (.zero, 1) }
        var sum = SIMD3<Double>.zero
        for s in splats { sum += SIMD3<Double>(s.center) }
        let center = SIMD3<Float>(sum / Double(splats.count))
        var squared = 0.0
        for s in splats { squared += Double(simd_length_squared(s.center - center)) }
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
