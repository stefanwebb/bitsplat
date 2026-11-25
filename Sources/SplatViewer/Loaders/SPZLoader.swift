import Foundation
import simd
import zlib

/// Loads Niantic SPZ versions 1-3: a gzip stream holding a 16-byte header and
/// column-wise quantised attributes. SPZ is already +y up, so no flip is needed.
/// Spherical harmonics of degrees 1 to 3 follow the rotations, a byte per
/// coefficient and channel, centred on 128.
enum SPZ {
    static let magic: UInt32 = 0x5053_474e   // "NGSP"

    static func matches(_ data: Data) -> Bool {
        if data.count >= 2, data[data.startIndex] == 0x1f, data[data.startIndex + 1] == 0x8b { return true }
        return data.count >= 4 && data.withUnsafeBytes { $0.read(0, as: UInt32.self) } == magic
    }
}

func loadSPZ(_ file: Data) throws -> SplatCloud {
    guard file.count >= 2, file[file.startIndex] == 0x1f, file[file.startIndex + 1] == 0x8b else {
        // SPZ v4 drops the gzip wrapper and stores zstd streams instead.
        throw LoadError("This SPZ is not gzip-compressed (version 4 / zstd files are not supported yet).")
    }
    let data = try gunzip(file)
    guard data.count >= 16 else { throw LoadError("SPZ data is truncated.") }

    return try data.withUnsafeBytes { bytes -> SplatCloud in
        guard bytes.read(0, as: UInt32.self) == SPZ.magic else { throw LoadError("Invalid SPZ signature.") }
        let version = bytes.read(4, as: UInt32.self)
        let count = Int(bytes.read(8, as: UInt32.self))
        let fractionalBits = Int(bytes[13])
        let degree = min(Int(bytes[12]), 3)
        let bands = [0, 3, 8, 15][degree]
        guard (1...3).contains(version) else { throw LoadError("Unsupported SPZ version \(version).") }

        let positionWidth = version == 1 ? 6 : 9
        let rotationWidth = version == 3 ? 4 : 3
        let positions = 16
        let alphas = positions + count * positionWidth
        let colors = alphas + count
        let scales = colors + count * 3
        let rotations = scales + count * 3
        let harmonics = rotations + count * rotationWidth
        guard harmonics + count * bands * 3 <= bytes.count else {
            throw LoadError("SPZ attribute data is truncated.")
        }

        let positionScale = 1 / Float(1 << fractionalBits)
        var cloud = SplatCloud()
        cloud.splats.reserveCapacity(count)
        for i in 0..<count {
            var position = SIMD3<Float>.zero
            var scale = SIMD3<Float>.zero
            var rgb = SIMD3<Float>.zero
            for axis in 0..<3 {
                if version == 1 {
                    position[axis] = Float(bytes.read(positions + (i * 3 + axis) * 2, as: Float16.self))
                } else {
                    // 24-bit signed fixed point.
                    let p = positions + (i * 3 + axis) * 3
                    let raw = Int32(bytes[p]) | Int32(bytes[p + 1]) << 8 | Int32(bytes[p + 2]) << 16
                    position[axis] = Float((raw << 8) >> 8) * positionScale
                }
                scale[axis] = exp(Float(bytes[scales + i * 3 + axis]) / 16 - 10)
                // Stored as SH degree-0 coefficients quantised around 0.5.
                let dc = (Float(bytes[colors + i * 3 + axis]) / 255 - 0.5) / 0.15
                rgb[axis] = 0.5 + shC0 * dc
            }
            let opacity = Float(bytes[alphas + i]) / 255

            var q = SIMD4<Float>.zero   // x, y, z, w
            if version < 3 {
                // xyz as bytes; w is the positive remainder.
                let r = rotations + i * 3
                let xyz = SIMD3(Float(bytes[r]), Float(bytes[r + 1]), Float(bytes[r + 2])) / 127.5 - 1
                q = SIMD4(xyz, max(0, 1 - simd_length_squared(xyz)).squareRoot())
            } else {
                // "Smallest three": 2 bits pick the dropped (largest) component,
                // the other three are 10 bits each (sign + 9-bit magnitude).
                var packed = bytes.read(rotations + i * 4, as: UInt32.self)
                let largest = Int(packed >> 30)
                var sum: Float = 0
                for component in stride(from: 3, through: 0, by: -1) where component != largest {
                    let magnitude = Float(packed & 511) / (511 * Float(2).squareRoot())
                    q[component] = packed & 512 != 0 ? -magnitude : magnitude
                    sum += q[component] * q[component]
                    packed >>= 10
                }
                q[largest] = max(0, 1 - sum).squareRoot()
            }
            cloud.append(position: position, scale: scale,
                         rotation: simd_quatf(vector: q), color: SIMD4(rgb, opacity))
            if bands > 0 {
                cloud.appendSH(bands: bands, flip: false) { k, channel in
                    (Float(bytes[harmonics + (i * bands + k) * 3 + channel]) - 128) / 128
                }
            }
        }
        return cloud
    }
}

private func gunzip(_ input: Data) throws -> Data {
    var stream = z_stream()
    // 15 window bits + 16 selects gzip decoding.
    guard inflateInit2_(&stream, 15 + 16, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
        throw LoadError("Could not initialise zlib.")
    }
    defer { inflateEnd(&stream) }

    var output = Data()
    let chunkSize = 1 << 20
    var chunk = [UInt8](repeating: 0, count: chunkSize)
    var status = Z_OK
    try input.withUnsafeBytes { (source: UnsafeRawBufferPointer) in
        stream.next_in = UnsafeMutablePointer(mutating: source.bindMemory(to: UInt8.self).baseAddress)
        stream.avail_in = uInt(source.count)
        while status != Z_STREAM_END {
            status = chunk.withUnsafeMutableBufferPointer { buffer -> Int32 in
                stream.next_out = buffer.baseAddress
                stream.avail_out = uInt(chunkSize)
                return inflate(&stream, Z_NO_FLUSH)
            }
            guard status == Z_OK || status == Z_STREAM_END else {
                throw LoadError("SPZ gzip stream is corrupt.")
            }
            let produced = chunkSize - Int(stream.avail_out)
            output.append(chunk, count: produced)
            if produced == 0 && stream.avail_in == 0 && status != Z_STREAM_END {
                throw LoadError("SPZ gzip stream is truncated.")
            }
        }
    }
    return output
}
