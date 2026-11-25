import Foundation
import simd

extension SceneDefaults {
    static let bat = "--lit --shadows --sun 0.45 --sun-position 140,50 --ambient 0.3 --rim 0.7,0.6,0.7,1.0 --bloom 0.5 --bloom-threshold 0.6"
}

/// A bat hovering over a cave floor. Each wing is three bones, from the
/// shoulder out to the tip, and the membrane blends between them, so the wing
/// bends: the outer parts are later in the beat than the inner. The body
/// rises as the wings come down and sinks as they go up.
extension LowPoly {
    static func bat() -> DemoModel {
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        let ground = 0, body = 1, head = 2, wings = 3, feet = 9      // wings: 3...5 on the +z side, 6...8 on the -z side, from the shoulder out
        let boneCount = 10
        var mesh = SkinnedMesh()
        mesh.boneCount = boneCount
        var dice = Dice(909)
        let fur = SIMD3<Float>(0.50, 0.37, 0.44), belly = SIMD3<Float>(0.72, 0.58, 0.56), skin = SIMD3<Float>(0.52, 0.30, 0.40)
        let membrane = SIMD3<Float>(0.70, 0.36, 0.48), pink = SIMD3<Float>(0.80, 0.50, 0.55), dark = SIMD3<Float>(0.09, 0.07, 0.10)
        let rock = SIMD3<Float>(0.27, 0.28, 0.36)

        // The cave floor: a slab of rock, stalagmites, rubble, a few glowing mushrooms and a puddle.
        mesh.addLoft([ring(y * -0.3, x * 2.3, z * 2.3, sides: 10), ring(y * -0.05, x * 2.1, z * 2.1, sides: 10, phase: 0.4),
                      ring(.zero, x * 1.5, z * 1.5, sides: 10), ring(y * 0.02, .zero, .zero, sides: 10)],
                     color: rock, variation: 0.12, dice: &dice)
        func stalagmite(at: SIMD3<Float>, tall: Float, wide: Float) {
            let lean = SIMD3(0.06 * dice.roll(), 0, 0.06 * dice.roll())
            mesh.addLoft([ring(at - y * 0.05, x * wide, z * wide, sides: 7), ring(at + y * tall * 0.3 + lean, x * wide * 0.62, z * wide * 0.66, sides: 7, phase: 0.3),
                          ring(at + y * tall * 0.7 + lean * 2, x * wide * 0.3, z * wide * 0.3, sides: 7, phase: 0.6), ring(at + y * tall + lean * 3, .zero, .zero, sides: 7)],
                         color: rock * 1.12, caps: false, variation: 0.14, dice: &dice)
        }
        stalagmite(at: SIMD3(-1.15, 0, -0.85), tall: 1.0, wide: 0.3)
        stalagmite(at: SIMD3(-0.7, 0, -1.25), tall: 0.6, wide: 0.19)
        stalagmite(at: SIMD3(1.2, 0, -1.0), tall: 0.8, wide: 0.24)
        stalagmite(at: SIMD3(-1.4, 0, 0.9), tall: 0.45, wide: 0.16)
        stalagmite(at: SIMD3(0.5, 0, 1.55), tall: 0.3, wide: 0.12)
        for (at, size) in [(SIMD3<Float>(1.35, 0.05, 0.6), Float(0.2)), (SIMD3(0.2, 0.02, -1.6), 0.15), (SIMD3(-0.4, 0.02, 1.5), 0.12), (SIMD3(1.65, 0.0, -0.2), 0.1)] {
            mesh.addRock(at: at, size: size, color: rock * 1.05, dice: &dice)
        }
        mesh.sheen = 0.8
        mesh.addFace(ring(SIMD3(0.25, 0.022, 0.3), x * 0.6, z * 0.42, sides: 8, phase: 0.2), color: SIMD3(0.10, 0.16, 0.24), awayFrom: SIMD3(0, -10, 0))
        mesh.sheen = 0
        let mushrooms: [SIMD3<Float>] = [SIMD3(-0.95, 0, 0.35), SIMD3(-1.12, 0, 0.5), SIMD3(-0.85, 0, 0.58), SIMD3(1.0, 0, 1.15), SIMD3(1.15, 0, 1.0)]
        for (index, at) in mushrooms.enumerated() {
            let tall: Float = 0.12 + 0.05 * Float(index % 3)
            mesh.addBox(center: at + y * tall * 0.5, half: SIMD3(0.012, tall * 0.5, 0.012), color: SIMD3(0.75, 0.85, 0.80), dice: &dice)
            mesh.glow = 0.9
            mesh.addLoft([ring(at + y * tall, x * 0.06, z * 0.06, sides: 6), ring(at + y * (tall + 0.035), x * 0.035, z * 0.035, sides: 6),
                          ring(at + y * (tall + 0.05), .zero, .zero, sides: 6)], color: SIMD3(0.35, 0.95, 0.85), dice: &dice)
            mesh.glow = 0
        }

        // The body: a ball of fur, paler down the front, with tufts sticking out of it. It faces +x.
        let centre = SIMD3<Float>(0, 1.85, 0)
        mesh.addBlob(center: centre, radii: SIMD3(0.2, 0.25, 0.2), color: fur, detail: 1, jitter: 0.1, variation: 0.14, dice: &dice, skin: rigid(body))
        mesh.addBlob(center: centre + SIMD3(0.07, -0.03, 0), radii: SIMD3(0.16, 0.2, 0.15), color: belly, detail: 1, jitter: 0.1, variation: 0.1, dice: &dice,
                     skin: rigid(body))
        for _ in 0..<26 {
            let out = simd_normalize(SIMD3(dice.roll(), dice.roll() * 0.9 + 0.1, dice.roll()))
            let root = centre + out * SIMD3(0.18, 0.23, 0.18), across = simd_normalize(simd_cross(out, SIMD3(0.3, 1, 0.2)))
            mesh.addLoft([ring(root, across * 0.035, simd_cross(out, across) * 0.035, sides: 3), ring(root + out * 0.085 - y * 0.03, .zero, .zero, sides: 3)],
                         color: out.x > 0.45 ? belly : fur, caps: false, variation: 0.2, dice: &dice, skin: rigid(body))
        }
        // Feet tucked up under it, on a bone that dangles.
        let hip = centre + SIMD3(-0.05, -0.2, 0)
        for side: Float in [-1, 1] {
            let foot = hip + SIMD3(-0.02, -0.12, 0.07 * side)
            mesh.addBox(center: (hip + foot) * 0.5 + z * 0.035 * side, half: SIMD3(0.018, 0.07, 0.018), color: skin, dice: &dice, skin: rigid(feet))
            for toe in -1...1 {
                mesh.addLoft([ring(foot + SIMD3(0.02 * Float(toe), 0.0, 0.0), x * 0.012, z * 0.012, sides: 3),
                              ring(foot + SIMD3(0.035 * Float(toe) + 0.02, -0.065, 0), .zero, .zero, sides: 3)], color: dark, caps: false, dice: &dice, skin: rigid(feet))
            }
        }

        // The head: furry, with a snub nose, two fangs, eyes that shine and very big ears, pink inside.
        let neck = centre + SIMD3(0.06, 0.2, 0)
        let skull = centre + SIMD3(0.1, 0.33, 0)
        mesh.addBlob(center: skull, radii: SIMD3(0.16, 0.15, 0.17), color: fur * 1.08, detail: 1, jitter: 0.08, variation: 0.12, dice: &dice, skin: rigid(head))
        mesh.addBlob(center: skull + SIMD3(0.14, -0.035, 0), radii: SIMD3(0.06, 0.05, 0.07), color: skin * 1.25, detail: 0, jitter: 0.05, dice: &dice, skin: rigid(head))
        mesh.addBox(center: skull + SIMD3(0.2, -0.02, 0), half: SIMD3(0.012, 0.016, 0.03), color: dark, dice: &dice, skin: rigid(head))
        for side: Float in [-1, 1] {
            mesh.glow = 1
            mesh.addBlob(center: skull + SIMD3(0.125, 0.045, 0.075 * side), radii: SIMD3(0.024, 0.03, 0.028), color: SIMD3(1.0, 0.78, 0.25), detail: 0, jitter: 0,
                         dice: &dice, skin: rigid(head))
            mesh.glow = 0
            mesh.addBox(center: skull + SIMD3(0.148, 0.045, 0.078 * side), half: SIMD3(0.006, 0.02, 0.008), color: dark, dice: &dice, skin: rigid(head))
            mesh.addLoft([ring(skull + SIMD3(0.165, -0.075, 0.03 * side), x * 0.012, z * 0.012, sides: 3), ring(skull + SIMD3(0.17, -0.14, 0.03 * side), .zero, .zero, sides: 3)],
                         color: SIMD3(0.95, 0.94, 0.88), caps: false, dice: &dice, skin: rigid(head))
            // An ear: a tall pointed cup, open to the front.
            let root = skull + SIMD3(-0.02, 0.1, 0.1 * side), tip = root + SIMD3(-0.04, 0.4, 0.12 * side)
            let back = root + SIMD3(-0.07, 0.12, 0.02 * side), outer = root + SIMD3(0.0, 0.14, 0.13 * side), inner = root + SIMD3(0.0, 0.12, -0.07 * side)
            mesh.addFin([inner, back, tip], color: fur * 1.1, skin: rigid(head))
            mesh.addFin([back, outer, tip], color: fur * 1.1, skin: rigid(head))
            mesh.addFin([root + x * 0.03, inner, back, outer], color: fur, skin: rigid(head))
            mesh.addFace([inner + x * 0.012, outer + x * 0.012, tip + SIMD3(0.012, -0.05, -0.012 * side)], color: pink, awayFrom: back - x, skin: rigid(head))
        }

        // The wings. Each runs out along z from its shoulder: an arm bone to
        // the wrist, then fingers to the tip, the leading edge sweeping back
        // and the trailing edge scalloped between the fingers. The membrane
        // is a row of strips across the span, each blended between the bones
        // on either side of it, so it bends without a break at the joints.
        let shoulder = centre + SIMD3(0.03, 0.12, 0)
        let joints: [Float] = [0.16, 0.72, 1.22, 1.75]              // out from the body: shoulder, elbow, wrist, tip
        let span = joints[3] - joints[0]
        func leading(_ out: Float) -> SIMD3<Float> {
            let along = (out - joints[0]) / span
            return shoulder + SIMD3(0.16 * sin(along * 2.6) - 0.3 * along * along, 0.05 * sin(along * .pi), out)
        }
        func trailing(_ out: Float) -> SIMD3<Float> {
            let along = (out - joints[0]) / span
            // Between the fingers the edge is cut in towards the arm.
            var cut: Float = 0
            for (from, to) in zip(joints, joints.dropFirst()) where out >= from && out <= to {
                cut = sin((out - from) / (to - from) * .pi)
            }
            let chord = 0.62 * (1 - along * along * 0.9) + 0.06
            return leading(out) - x * (chord - 0.13 * cut * (1 - 0.5 * along)) - y * 0.02
        }
        for side: Float in [1, -1] {
            let first = side > 0 ? wings : wings + 3
            let wingSkin: Skin = { point in
                let out = abs(point.z)
                // Each bone has the stretch from its joint to the next; they blend over a little way round each joint.
                var weights = SIMD3<Float>(0, 0, 0)
                let elbow = min(max((out - joints[1]) / 0.2 + 0.5, 0), 1), wrist = min(max((out - joints[2]) / 0.2 + 0.5, 0), 1)
                weights.x = 1 - elbow
                weights.y = elbow * (1 - wrist)
                weights.z = elbow * wrist
                return (SIMD4(UInt32(first), UInt32(first + 1), UInt32(first + 2), 0), SIMD4(weights.x, weights.y, weights.z, 0))
            }
            let mirror = { (point: SIMD3<Float>) in SIMD3(point.x, point.y, point.z * side) }
            let strips = 21
            for strip in 0..<strips {
                let from = joints[0] + span * Float(strip) / Float(strips), to = joints[0] + span * Float(strip + 1) / Float(strips)
                let shade = 1 + 0.1 * dice.roll()
                // Two faces along the chord, so the membrane can be darker towards its edge.
                let a = leading(from), b = leading(to), c = trailing(to), d = trailing(from)
                let midA = simd_mix(a, d, SIMD3(repeating: 0.5)), midB = simd_mix(b, c, SIMD3(repeating: 0.5))
                mesh.addFin([a, b, midB, midA].map(mirror), color: membrane * shade, skin: wingSkin)
                mesh.addFin([midA, midB, c, d].map(mirror), color: membrane * shade * 0.86, skin: wingSkin)
            }
            // The arm along the leading edge, and a finger across the membrane at each joint.
            let pieces = 12
            for piece in 0..<pieces {
                let from = joints[0] - 0.08 + (span + 0.08) * Float(piece) / Float(pieces), to = joints[0] - 0.08 + (span + 0.08) * Float(piece + 1) / Float(pieces)
                let thick = 0.03 - 0.018 * Float(piece) / Float(pieces)
                mesh.addLoft([ring(mirror(leading(from)), x * thick, y * thick, sides: 4), ring(mirror(leading(to)), x * thick * 0.9, y * thick * 0.9, sides: 4)],
                             color: skin, caps: false, dice: &dice, skin: wingSkin)
            }
            for joint in joints.dropLast() {
                let from = mirror(leading(joint)), to = mirror(trailing(joint))
                mesh.addLoft([ring(from, z * 0.014, y * 0.014, sides: 4), ring(simd_mix(from, to, SIMD3(repeating: 0.97)), z * 0.006, y * 0.006, sides: 4)],
                             color: skin, caps: false, dice: &dice, skin: wingSkin)
            }
            // A claw at the wrist.
            let wrist = mirror(leading(joints[2]))
            mesh.addLoft([ring(wrist, z * 0.016, y * 0.016, sides: 3), ring(wrist + SIMD3(0.11, 0.05, 0), .zero, .zero, sides: 3)], color: dark, caps: false, dice: &dice,
                         skin: wingSkin)
        }

        /// The bones at a moment of the hover.
        func bones(at time: Float?) -> [simd_float4x4] {
            var bones = [simd_float4x4](repeating: matrix_identity_float4x4, count: boneCount)
            guard let time else { return bones }
            let beat = time * 11.5
            // The wing's angle above the level: it comes down faster than it goes up.
            let stroke = { (phase: Float) in sin(phase + 0.35 * sin(phase)) }
            // The body is thrown up by each down beat, so it is highest just after the wings are lowest,
            // and it drifts a little, slowly, as a hovering thing does.
            let bob = -0.075 * stroke(beat - 0.5)
            let drift = SIMD3(0.05 * sin(time * 1.3), 0.06 * sin(time * 0.9 + 1), 0.05 * sin(time * 1.1 + 2))
            let trunk = simd_float4x4.translation(drift + y * bob) * .turn(0.3 + 0.07 * stroke(beat - 0.8), about: z, through: centre)
            bones[body] = trunk
            bones[head] = trunk * .turn(-0.25 - 0.05 * stroke(beat - 1.2), about: z, through: neck) * .turn(0.12 * sin(time * 1.7), about: y, through: neck)
            bones[feet] = trunk * .turn(0.25 * stroke(beat - 1.6), about: z, through: hip)
            for (index, side) in [Float(1), -1].enumerated() {
                let first = wings + 3 * index
                let lift = { (angle: Float, joint: Float) in
                    simd_float4x4.turn(-angle * side, about: x, through: SIMD3(shoulder.x, shoulder.y, joint * side))
                }
                // Each part is later than the one inside it: on the way down
                // the tip is still up, and on the way up it trails below.
                bones[first] = trunk * lift(0.12 + 0.72 * stroke(beat), joints[0])
                bones[first + 1] = bones[first] * lift(0.02 + 0.38 * stroke(beat - 0.9), joints[1])
                bones[first + 2] = bones[first + 1] * lift(0.36 * stroke(beat - 1.7), joints[2])
            }
            return bones
        }

        var model = BoundModel(mesh: mesh, spacing: LowPoly.spacing * 0.6, reach: 1.25)
        model.doubleSided = true
        model.framing = (SIMD3(0, 1.15, 0), 2.1)
        var demo = DemoModel(name: "bat", model: model, isAnimated: true, pose: bones(at:))
        demo.lamps = { time in
            // The mushrooms' glow, pulsing slowly, and a cold light from deeper in the cave that picks out the bat from behind.
            let pulse = time.map { 0.85 + 0.15 * sin($0 * 1.6) } ?? 1
            return [Lamp(kind: .point, position: SIMD3(-0.95, 0.35, 0.5), color: SIMD3(0.25, 0.9, 0.8) * 1.3 * pulse, range: 2.2, absolute: true),
                    Lamp(kind: .point, position: SIMD3(1.05, 0.3, 1.05), color: SIMD3(0.25, 0.9, 0.8) * 0.9 * pulse, range: 1.6, absolute: true),
                    Lamp(kind: .point, position: SIMD3(-1.5, 2.9, -1.3), color: SIMD3(0.45, 0.55, 0.95) * 3.0, range: 3.4, absolute: true)]
        }
        return demo
    }
}
