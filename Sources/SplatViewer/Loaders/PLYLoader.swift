import Foundation
import simd

/// Loads the standard 3D Gaussian Splatting PLY (INRIA/Graphdeco layout):
/// binary little-endian vertices with x/y/z, scale_0-2 (log), rot_0-3 (wxyz),
/// opacity (logit), f_dc_0-2 (SH degree 0) and, if present, f_rest_* (the
/// higher bands, all of red's coefficients, then green's, then blue's).
func loadPLY(_ data: Data) throws -> SplatCloud {
    // --- Header ---
    let terminator = Data("end_header\n".utf8)
    guard let end = data.range(of: terminator, in: 0..<min(data.count, 1 << 16)),
          let header = String(data: data[0..<end.lowerBound], encoding: .ascii) else {
        throw LoadError("PLY header is missing or malformed.")
    }
    let sizes: [String: Int] = [
        "char": 1, "uchar": 1, "int8": 1, "uint8": 1,
        "short": 2, "ushort": 2, "int16": 2, "uint16": 2,
        "int": 4, "uint": 4, "int32": 4, "uint32": 4, "float": 4, "float32": 4,
        "double": 8, "float64": 8,
    ]
    var count: Int?
    var stride = 0
    var floatOffsets: [String: Int] = [:]
    var inVertex = false
    for line in header.split(whereSeparator: \.isNewline) {
        let words = line.split(separator: " ").map(String.init)
        guard let keyword = words.first else { continue }
        switch keyword {
        case "format":
            guard words.count > 1, words[1] == "binary_little_endian" else {
                throw LoadError("Only binary_little_endian PLY files are supported.")
            }
        case "element":
            guard words.count == 3 else { throw LoadError("Malformed PLY element line.") }
            if count == nil {
                guard words[1] == "vertex", let n = Int(words[2]) else {
                    throw LoadError("PLY must start with a vertex element.")
                }
                count = n
                inVertex = true
            } else {
                inVertex = false
            }
        case "property" where inVertex:
            guard words.count == 3, let size = sizes[words[1]] else {
                throw LoadError("Unsupported PLY property: \(line)")
            }
            if words[1] == "float" || words[1] == "float32" { floatOffsets[words[2]] = stride }
            stride += size
        default:
            break
        }
    }
    guard let count, count >= 0 else { throw LoadError("PLY has no vertex element.") }

    let names = ["x", "y", "z", "scale_0", "scale_1", "scale_2",
                 "rot_0", "rot_1", "rot_2", "rot_3", "opacity", "f_dc_0", "f_dc_1", "f_dc_2"]
    let o = try names.map { name -> Int in
        guard let offset = floatOffsets[name] else {
            throw LoadError("PLY is not a Gaussian splat: missing float property '\(name)'.")
        }
        return offset
    }
    // Higher spherical-harmonic bands: 3, 8 or 15 coefficients a channel.
    var rest: [Int] = []
    while let offset = floatOffsets["f_rest_\(rest.count)"] { rest.append(offset) }
    let bands = [9, 24, 45].contains(rest.count) ? rest.count / 3 : 0
    let body = end.upperBound
    guard data.count - body >= count * stride else { throw LoadError("PLY vertex data is truncated.") }

    // --- Vertices ---
    var cloud = SplatCloud()
    cloud.splats.reserveCapacity(count)
    data.withUnsafeBytes { bytes in
        for i in 0..<count {
            let base = body + i * stride
            func f(_ k: Int) -> Float { bytes.read(base + o[k], as: Float.self) }
            let position = SIMD3(f(0), f(1), f(2))
            let scale = SIMD3(exp(f(3)), exp(f(4)), exp(f(5)))
            let rotation = simd_quatf(ix: f(7), iy: f(8), iz: f(9), r: f(6))
            let opacity = 1 / (1 + exp(-f(10)))
            let rgb = SIMD3(f(11), f(12), f(13)) * shC0 + 0.5
            guard position.x.isFinite, position.y.isFinite, position.z.isFinite,
                  scale.x.isFinite, scale.y.isFinite, scale.z.isFinite else { continue }
            cloud.append(position: Convention.flipPosition(position), scale: scale,
                         rotation: Convention.flipRotation(rotation),
                         color: SIMD4(rgb, opacity))
            if bands > 0 {
                cloud.appendSH(bands: bands, flip: true) { k, channel in bytes.read(base + rest[channel * bands + k], as: Float.self) }
            }
        }
    }
    return cloud
}
