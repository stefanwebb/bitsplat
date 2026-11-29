import Foundation
import simd

/// One splat as the shaders read it: an ellipsoid given by its centre, its
/// axes (a rotation) and its extent along each. 32 bytes. Must match `Splat`
/// in Shaders.metal.
struct GPUSplat {
    var position: (Float, Float, Float)
    var color: UInt32               // rgba, 8 bits each, r lowest; rgb in display space, a = opacity
    var rotation: SIMD4<Int16>      // quaternion x, y, z, w, each scaled by 32767
    var scale: SIMD4<Float16>       // standard deviation along each axis; w: the number of its colour ramp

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
    /// Spherical-harmonic coefficients of degrees 1 to 3, for colour that
    /// changes with the direction it is seen from: `SplatCloud.shStride`
    /// halves per splat (15 coefficients of rgb, then padding), zero for
    /// bands the file lacks. Empty when the model has none.
    var sh: [Float16] = []
    static let shStride = 48

    /// Signs that carry spherical-harmonic coefficients across the flip
    /// to +y up (y and z negated), per coefficient of degrees 1 to 3.
    static let shFlipSigns: [Float] = [-1, -1, 1,  -1, 1, 1, -1, 1,  -1, 1, -1, -1, 1, -1, 1]

    /// Appends one splat's coefficients: `coefficient(k, channel)` for k in 0..<bands.
    mutating func appendSH(bands: Int, flip: Bool, _ coefficient: (Int, Int) -> Float) {
        var record = [Float16](repeating: 0, count: SplatCloud.shStride)
        for k in 0..<min(bands, 15) {
            let sign: Float = flip ? SplatCloud.shFlipSigns[k] : 1
            for channel in 0..<3 { record[k * 3 + channel] = Float16(sign * coefficient(k, channel)) }
        }
        sh.append(contentsOf: record)
    }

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
        throw LoadError("Unrecognised file. Expected a 3D Gaussian splat .ply, .splat or .spz, or a binary glTF .glb mesh.")
    }
    guard cloud.count > 0 else { throw LoadError("The file contains no splats.") }
    return cloud
}

// MARK: Levels of detail

extension GPUSplat {
    /// The rotation whose columns are the splat's axes.
    var axes: simd_float3x3 { simd_float3x3(simd_quatf(vector: simd_normalize(SIMD4<Float>(rotation)))) }

    var extents: SIMD3<Float> { SIMD3(Float(scale.x), Float(scale.y), Float(scale.z)) }

    /// Roughly the area the splat presents: its two largest extents multiplied.
    var area: Float {
        let e = extents
        return e.x * e.y * e.z / max(min(e.x, e.y, e.z), 1e-20) + 1e-20
    }
}

extension simd_float3x3 {
    /// The eigenvectors (as the columns of a rotation) and eigenvalues of a
    /// symmetric matrix, by Jacobi rotations.
    var symmetricEigen: (vectors: simd_float3x3, values: SIMD3<Float>) {
        var a = self, v = matrix_identity_float3x3
        for _ in 0..<8 {
            for (p, q) in [(0, 1), (0, 2), (1, 2)] {
                let apq = a[q][p]
                guard abs(apq) > 1e-30 else { continue }
                let theta = (a[q][q] - a[p][p]) / (2 * apq)
                let t = (theta >= 0 ? 1 : -1) / (abs(theta) + (theta * theta + 1).squareRoot())
                let c = 1 / (t * t + 1).squareRoot(), s = t * c
                var rotation = matrix_identity_float3x3
                rotation[p][p] = c; rotation[q][q] = c; rotation[q][p] = s; rotation[p][q] = -s
                a = rotation.transpose * a * rotation
                v = v * rotation
            }
        }
        // Make it a proper rotation, so that it can be stored as a quaternion.
        if simd_determinant(v) < 0 { v.columns.2 = -v.columns.2 }
        return (v, SIMD3(a[0][0], a[1][1], a[2][2]))
    }
}

extension SplatCloud {
    /// Coarser versions of the model, for drawing it small: each is the
    /// model with the splats in every cell of a grid merged into one, the
    /// grid twice as coarse each time. Returned with the cell size each was
    /// built with, finest first; the model itself is not included.
    func coarserLevels(most: Int = 7) -> [(splats: [GPUSplat], cell: Float)] {
        guard count > 4096 else { return [] }
        // Start from cells a little larger than the typical splat.
        let widths = stride(from: 0, to: count, by: max(1, count / 4096)).map { index -> Float in
            let e = splats[index].extents
            return max(e.x, e.y, e.z)
        }.sorted()
        var cell = max(widths[widths.count / 2] * 1.5, 1e-6)
        var levels: [(splats: [GPUSplat], cell: Float)] = []
        var current = splats
        // A model painted in a few flat colours (most authored and
        // pixel-art models) keeps them: a merged splat takes the colour that
        // holds most of its cell, as a pixel artist shrinking a sprite picks
        // a pixel rather than averaging, so no colour appears that the model
        // does not have. A model with many colours, a captured scene, say,
        // is averaged.
        var distinct = Set<UInt32>()
        for splat in splats where distinct.count <= SplatCloud.flatColorLimit { distinct.insert(splat.color & 0xFFFFFF) }
        let keepColors = distinct.count <= SplatCloud.flatColorLimit
        for _ in 0..<most {
            let merged = SplatCloud.merge(current, cell: cell, keepColors: keepColors)
            // Not worth keeping unless it is a good deal smaller than the level before.
            if merged.count * 3 <= current.count * 2 {
                levels.append((merged, cell))
                current = merged
            }
            if merged.count < 2048 { break }
            cell *= 2
        }
        return levels
    }

    /// Merges the splats in each cell of a grid into one splat that covers
    /// what they covered: their centre of mass, the covariance of their
    /// combined spread (by matching second moments), their mean colour, and
    /// an opacity that keeps opacity times area the same.
    /// At most this many distinct colours makes a model flat-coloured.
    static let flatColorLimit = 256

    private static func merge(_ splats: [GPUSplat], cell: Float, keepColors: Bool) -> [GPUSplat] {
        struct Sum {
            var colors: [(rgb: UInt32, weight: Float)] = []   // with keepColors: how much of each colour the cell holds
            var weight: Float = 0
            var position = SIMD3<Float>.zero
            var outer = simd_float3x3()        // of position
            var covariance = simd_float3x3()
            var color = SIMD4<Float>.zero
            var coverage: Float = 0             // opacity times area
            var members = 0
        }
        var cells: [SIMD3<Int32>: Sum] = [:]
        cells.reserveCapacity(splats.count / 2)
        for splat in splats {
            let position = splat.center
            let key = SIMD3<Int32>((position / cell).rounded(.down))
            let rgba = SIMD4(Float(splat.color & 255), Float((splat.color >> 8) & 255),
                             Float((splat.color >> 16) & 255), Float(splat.color >> 24)) / 255
            let weight = rgba.w * splat.area + 1e-20
            let axes = splat.axes, extents = splat.extents
            let scaled = axes * simd_float3x3(diagonal: extents)
            var sum = cells[key] ?? Sum()
            sum.weight += weight
            sum.position += weight * position
            sum.outer += weight * simd_float3x3(columns: (position * position.x, position * position.y, position * position.z))
            sum.covariance += weight * (scaled * scaled.transpose)
            sum.color += weight * rgba
            if keepColors {
                let rgb = splat.color & 0xFFFFFF
                if let at = sum.colors.firstIndex(where: { $0.rgb == rgb }) { sum.colors[at].weight += weight }
                else { sum.colors.append((rgb, weight)) }
            }
            sum.coverage += rgba.w * splat.area
            sum.members += 1
            cells[key] = sum
        }
        var merged: [GPUSplat] = []
        merged.reserveCapacity(cells.count)
        for sum in cells.values {
            let mean = sum.position / sum.weight
            let spread = (1 / sum.weight) * sum.outer
                - simd_float3x3(columns: (mean * mean.x, mean * mean.y, mean * mean.z))
            let eigen = ((1 / sum.weight) * sum.covariance + spread).symmetricEigen
            // Splats spread evenly over a cell have a standard deviation of
            // about 0.29 cells, which would leave gaps between the merged
            // splats of neighbouring cells; widen them until they overlap as
            // the originals did. The opacity below allows for the extra area.
            // A cell's only splat needs none of this, and stays as it was.
            let widen: Float = sum.members == 1 ? 1 : 1.6
            let extents = simd_max(eigen.values, SIMD3(repeating: 0)).squareRoot() * widen
            let area = extents.x * extents.y * extents.z / max(extents.min(), 1e-20) + 1e-20
            var color = sum.color / sum.weight
            if let most = sum.colors.max(by: { $0.weight < $1.weight }) {
                color = SIMD4(Float(most.rgb & 255) / 255, Float((most.rgb >> 8) & 255) / 255, Float((most.rgb >> 16) & 255) / 255, color.w)
            }
            // Keeping opacity times area leaves a cell that holds little of
            // an opaque surface (two splats at its edge, say) with a faint
            // splat. Blended softly that is right on average, but drawn with
            // hard edges, where a splat counts only from half opacity up,
            // such cells vanished and took floors and roofs with them. So a
            // merged splat is never much fainter than what went into it.
            let opacity = min(max(sum.coverage / area, 0.7 * color.w), 1)
            var cloud = SplatCloud()
            cloud.append(position: mean, scale: extents, rotation: simd_quatf(eigen.vectors), color: SIMD4(color.x, color.y, color.z, opacity))
            merged.append(cloud.splats[0])
        }
        return merged
    }
}
