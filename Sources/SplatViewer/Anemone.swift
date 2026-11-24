import Foundation
import simd

/// A built-in animated model: a sea anemone whose tentacles are tubes skinned
/// to chains of bones. It exists to exercise mesh-bound splats; everything
/// about it is generated here.
struct Anemone {
    static let tentacles = 13
    static let bonesPerTentacle = 8
    static let length: Float = 1.7

    let model: BoundModel
    private var roots: [SIMD3<Float>] = []          // where each tentacle leaves the body
    private var directions: [SIMD3<Float>] = []     // which way it points at rest

    init(spacing: Float = 0.02) {
        var mesh = SkinnedMesh()
        mesh.boneCount = 1 + Anemone.tentacles * Anemone.bonesPerTentacle

        // The body: a squashed dome, fixed to bone 0.
        let bodyRadius: Float = 0.95, bodyHeight: Float = 0.55
        let around = 28, up = 9
        var rings: [[UInt32]] = []
        for ring in 0...up {
            let angle = Float(ring) / Float(up) * .pi / 2
            let band = (ring / 2) % 2 == 0 ? SIMD3<Float>(0.36, 0.20, 0.50) : SIMD3<Float>(0.44, 0.26, 0.58)
            rings.append((0..<around).map { step in
                let turn = Float(step) / Float(around) * 2 * .pi
                let p = SIMD3(cos(angle) * cos(turn) * bodyRadius, sin(angle) * bodyHeight, cos(angle) * sin(turn) * bodyRadius)
                return mesh.addVertex(p, color: ring == up ? SIMD3(0.5, 0.3, 0.62) : band)
            })
        }
        for ring in 0..<up {
            for step in 0..<around {
                let a = rings[ring][step], b = rings[ring][(step + 1) % around]
                let c = rings[ring + 1][step], d = rings[ring + 1][(step + 1) % around]
                mesh.triangles.append(SIMD3(a, c, b))
                mesh.triangles.append(SIMD3(b, c, d))
            }
        }

        // The tentacles: one in the middle, a ring of five, a ring of seven.
        for tentacle in 0..<Anemone.tentacles {
            let (tilt, turn): (Float, Float) = tentacle == 0 ? (0, 0)
                : tentacle <= 5 ? (0.42, Float(tentacle) * 2 * .pi / 5)
                : (0.85, Float(tentacle) * 2 * .pi / 7 + 0.3)
            let direction = SIMD3(sin(tilt) * cos(turn), cos(tilt), sin(tilt) * sin(turn))
            let root = SIMD3(direction.x * bodyRadius, direction.y * bodyHeight, direction.z * bodyRadius) * 0.9
            roots.append(root)
            directions.append(direction)

            // A frame around the tentacle's axis.
            let side = simd_normalize(simd_cross(direction, abs(direction.y) < 0.9 ? SIMD3(0, 1, 0) : SIMD3(1, 0, 0)))
            let other = simd_cross(direction, side)
            let sides = 10, steps = 28
            let firstBone = 1 + tentacle * Anemone.bonesPerTentacle
            var previous: [UInt32] = []
            for step in 0...steps {
                let along = Float(step) / Float(steps)
                // Tapering, with a rounded tip.
                let radius = (0.115 - 0.07 * along) * (along > 0.93 ? sqrt(max(1 - pow((along - 0.93) / 0.07, 2), 0)) : 1)
                // Pink at the base, through orange, to pale tips, in bands.
                let band = Float(Int(along * 7)) / 6
                let color = band < 0.5 ? simd_mix(SIMD3<Float>(0.86, 0.25, 0.45), SIMD3(0.98, 0.55, 0.25), SIMD3(repeating: band * 2))
                                       : simd_mix(SIMD3<Float>(0.98, 0.55, 0.25), SIMD3(1.0, 0.93, 0.70), SIMD3(repeating: band * 2 - 1))
                // Each ring follows the two bones nearest to it, blended.
                let position = along * Float(Anemone.bonesPerTentacle) - 0.5
                let lower = min(max(Int(position.rounded(.down)), 0), Anemone.bonesPerTentacle - 1)
                let upper = min(lower + 1, Anemone.bonesPerTentacle - 1)
                let blend = min(max(position - Float(lower), 0), 1)
                let centre = root + direction * (along * Anemone.length)
                let ring: [UInt32] = (0..<sides).map { corner in
                    let angle = Float(corner) / Float(sides) * 2 * .pi
                    return mesh.addVertex(centre + (side * cos(angle) + other * sin(angle)) * radius, color: color,
                                          bones: SIMD4(UInt32(firstBone + lower), UInt32(firstBone + upper), 0, 0),
                                          weights: SIMD4(1 - blend, blend, 0, 0))
                }
                if !previous.isEmpty {
                    for corner in 0..<sides {
                        let a = previous[corner], b = previous[(corner + 1) % sides]
                        let c = ring[corner], d = ring[(corner + 1) % sides]
                        mesh.triangles.append(SIMD3(a, b, c))      // facing outwards
                        mesh.triangles.append(SIMD3(b, d, c))
                    }
                }
                previous = ring
            }
        }
        model = BoundModel(mesh: mesh, spacing: spacing, reach: 1.25)
    }

    /// The bone matrices at a moment in time: each tentacle sways as a wave
    /// travelling from root to tip. Time 0 is not the rest pose; `nil` is.
    func pose(time: Float?) -> [simd_float4x4] {
        var bones = [simd_float4x4](repeating: matrix_identity_float4x4, count: model.mesh.boneCount)
        guard let time else { return bones }
        for tentacle in 0..<Anemone.tentacles {
            let direction = directions[tentacle]
            let side = simd_normalize(simd_cross(direction, abs(direction.y) < 0.9 ? SIMD3(0, 1, 0) : SIMD3(1, 0, 0)))
            let other = simd_cross(direction, side)
            var matrix = matrix_identity_float4x4
            for bone in 0..<Anemone.bonesPerTentacle {
                // Bend at the joint where this bone begins. Joints and axes
                // are given in the rest pose; the parent's matrix carries
                // them to where the chain has got to.
                let joint = roots[tentacle] + direction * (Float(bone) / Float(Anemone.bonesPerTentacle) * Anemone.length)
                let phase = Float(tentacle) * 1.7 - Float(bone) * 0.55
                let sway = 0.16 * sin(time * 1.9 + phase), swirl = 0.11 * cos(time * 1.3 + phase * 0.7)
                let turn = simd_quatf(angle: sway, axis: side) * simd_quatf(angle: swirl, axis: other)
                matrix = matrix * .translation(joint) * simd_float4x4(turn) * .translation(-joint)
                bones[1 + tentacle * Anemone.bonesPerTentacle + bone] = matrix
            }
        }
        return bones
    }
}
