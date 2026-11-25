import Foundation
import simd

extension SceneDefaults {
    static let skeleton = "--lit --shadows --sun 0.55 --sun-position 55,42 --ambient 0.27 --rim 0.5,0.5,0.62,0.9 --contact-shadows 0.4 --bloom 0.5 --bloom-threshold 0.6 --fog 0.2 --fog-falloff 3 --fog-color 0.03,0.05,0.09"
}

fileprivate extension SkinnedMesh {
    /// A bone of a skeleton: a shaft from one joint to the next, with a knob at each end.
    mutating func addShaft(from: SIMD3<Float>, to: SIMD3<Float>, thick: Float, color: SIMD3<Float>, dice: inout Dice, skin: Skin) {
        let along = simd_normalize(to - from), length = simd_distance(from, to)
        let side = simd_normalize(simd_cross(along, abs(along.y) < 0.9 ? SIMD3(0, 1, 0) : SIMD3(1, 0, 0))), up = simd_cross(along, side)
        let at = { (far: Float, radius: Float) in ring(from + along * far, side * radius, up * radius, sides: 5) }
        addLoft([at(-thick * 0.6, thick * 0.9), at(thick * 0.3, thick * 1.5), at(length * 0.18, thick * 0.85), at(length * 0.82, thick * 0.85),
                 at(length - thick * 0.3, thick * 1.5), at(length + thick * 0.6, thick * 0.9)], color: color, variation: 0.07, dice: &dice, skin: skin)
    }

    /// A hoop: a bar bent round an ellipse with half-axes `u` and `v`.
    mutating func addHoop(center: SIMD3<Float>, u: SIMD3<Float>, v: SIMD3<Float>, thick: Float, sides: Int = 10, color: SIMD3<Float>,
                          dice: inout Dice, skin: Skin) {
        let axis = simd_normalize(simd_cross(u, v))
        let rings = (0...sides).map { step -> [SIMD3<Float>] in
            let angle = Float(step) / Float(sides) * 2 * .pi
            let point = center + u * cos(angle) + v * sin(angle)
            return ring(point, simd_normalize(point - center) * thick, axis * thick, sides: 4, phase: 0.5)
        }
        for (lower, upper) in zip(rings, rings.dropFirst()) {
            addLoft([lower, upper], color: color, caps: false, variation: 0.07, dice: &dice, skin: skin)
        }
    }
}

/// A skeleton warrior walking through a graveyard at night, on the spot: a
/// rusty sword held up in one hand, a round shield on the other arm. It walks
/// as the adventurer does, with knees and elbows, but stiffly: each limb
/// lingers at the end of its swing and snaps across, the whole frame rattles,
/// and the jaw chatters in bursts.
extension LowPoly {
    static func skeleton() -> DemoModel {
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        let ground = 0, trunk = 1, head = 2, jaw = 3, armRight = 4, forearmRight = 5, armLeft = 6, forearmLeft = 7
        let legRight = 8, shinRight = 9, legLeft = 10, shinLeft = 11
        let boneCount = 12
        var mesh = SkinnedMesh()
        mesh.boneCount = boneCount
        var dice = Dice(1313)
        let bone = SIMD3<Float>(0.90, 0.87, 0.76), old = SIMD3<Float>(0.74, 0.70, 0.58), dark = SIMD3<Float>(0.07, 0.06, 0.08)
        let rust = SIMD3<Float>(0.52, 0.30, 0.18), steel = SIMD3<Float>(0.50, 0.52, 0.56), wood = SIMD3<Float>(0.40, 0.28, 0.18)
        let earth = SIMD3<Float>(0.30, 0.27, 0.25), stone = SIMD3<Float>(0.48, 0.50, 0.52)

        // The ground: a mound of bare earth, a leaning headstone and a broken one, dead grass, and bones lying about.
        mesh.addLoft([ring(y * -0.25, x * 1.9, z * 1.9, sides: 11), ring(y * -0.04, x * 1.7, z * 1.7, sides: 11, phase: 0.4),
                      ring(.zero, x * 1.2, z * 1.2, sides: 11), ring(y * 0.01, .zero, .zero, sides: 11)],
                     color: earth, variation: 0.12, dice: &dice)
        let grave = SIMD3<Float>(-0.75, 0, -1.0), tilt = SIMD3<Float>(0.1, 1, -0.06)
        mesh.addLoft([ring(grave - y * 0.05, x * 0.3, z * 0.09, sides: 4, phase: 0.5), ring(grave + tilt * 0.62, x * 0.3, z * 0.09, sides: 4, phase: 0.5),
                      ring(grave + tilt * 0.8, x * 0.2, z * 0.085, sides: 4, phase: 0.5), ring(grave + tilt * 0.86, x * 0.08, z * 0.08, sides: 4, phase: 0.5)],
                     color: stone, variation: 0.1, dice: &dice)
        mesh.addBox(center: grave + tilt * 0.5 + z * 0.068, half: SIMD3(0.025, 0.13, 0.006), color: stone * 0.55, dice: &dice)
        mesh.addBox(center: grave + tilt * 0.55 + z * 0.068, half: SIMD3(0.09, 0.025, 0.006), color: stone * 0.55, dice: &dice)
        mesh.addBox(center: SIMD3(0.9, 0.1, -1.2), half: SIMD3(0.22, 0.14, 0.07), color: stone * 0.9, dice: &dice)
        mesh.addRock(at: SIMD3(1.1, 0.02, -0.9), size: 0.1, color: stone, dice: &dice)
        mesh.addRock(at: SIMD3(-1.3, 0.0, 0.5), size: 0.13, color: stone * 0.9, dice: &dice)
        for _ in 0..<22 {
            let angle = Float.pi * dice.roll(), reach = 0.7 + 0.8 * abs(dice.roll())
            let at = SIMD3(reach * cos(angle), 0, reach * sin(angle))
            guard abs(at.z) > 0.4 else { continue }
            for _ in 0..<3 {
                let lean = SIMD3(0.09 * dice.roll(), 0, 0.09 * dice.roll())
                mesh.addLoft([ring(at + lean * 0.5, x * 0.016, z * 0.016, sides: 3), ring(at + lean * 2 + y * (0.12 + 0.06 * dice.roll()), .zero, .zero, sides: 3)],
                             color: SIMD3(0.44, 0.42, 0.28), caps: false, variation: 0.2, dice: &dice)
            }
        }
        mesh.addShaft(from: SIMD3(0.75, 0.03, 0.95), to: SIMD3(1.1, 0.03, 0.8), thick: 0.022, color: old, dice: &dice, skin: rigid(ground))
        mesh.addShaft(from: SIMD3(-0.9, 0.03, 0.9), to: SIMD3(-0.65, 0.03, 1.1), thick: 0.02, color: old, dice: &dice, skin: rigid(ground))
        mesh.smoothing = 1.1
        mesh.addBlob(center: SIMD3(-1.05, 0.08, 1.0), radii: SIMD3(0.1, 0.09, 0.09), color: old, detail: 1, jitter: 0.04, dice: &dice)
        mesh.smoothing = 0
        for side: Float in [-1, 1] {
            mesh.addBox(center: SIMD3(-0.97, 0.09, 1.0) + SIMD3(0.0, 0, 0.085) + x * 0.04 * side, half: SIMD3(0.018, 0.02, 0.012), color: dark, dice: &dice)
        }

        let wisp = SIMD3<Float>(-0.9, 0.5, -0.55)
        mesh.glow = 1
        mesh.addBlob(center: wisp, radii: SIMD3(0.035, 0.045, 0.035), color: SIMD3(0.6, 1.0, 0.9), detail: 0, jitter: 0.1, dice: &dice)
        mesh.glow = 0

        // Legs: thigh bone and shin bone, each a bone of the rig, and a long flat foot.
        var hips: [SIMD3<Float>] = [], knees: [SIMD3<Float>] = []
        for (thigh, shin, side) in [(legRight, shinRight, Float(-1)), (legLeft, shinLeft, 1)] {
            let hip = SIMD3<Float>(0, 0.92, 0.11 * side), knee = SIMD3<Float>(0.01, 0.5, 0.1 * side), ankle = SIMD3<Float>(-0.01, 0.07, 0.1 * side)
            hips.append(hip)
            knees.append(knee)
            mesh.addShaft(from: hip, to: knee, thick: 0.03, color: bone, dice: &dice, skin: rigid(thigh))
            mesh.addShaft(from: knee, to: ankle, thick: 0.025, color: bone, dice: &dice, skin: rigid(shin))
            mesh.addShaft(from: knee + SIMD3(-0.035, -0.03, 0), to: ankle + SIMD3(-0.03, 0.04, 0), thick: 0.012, color: old, dice: &dice, skin: rigid(shin))
            mesh.addBox(center: SIMD3(0.07, 0.03, 0.1 * side), half: SIMD3(0.12, 0.026, 0.045), color: bone * 0.95, dice: &dice, skin: rigid(shin))
            for toe in -1...1 {
                mesh.addBox(center: SIMD3(0.205, 0.022, 0.1 * side + 0.03 * Float(toe)), half: SIMD3(0.025, 0.016, 0.011), color: old, dice: &dice, skin: rigid(shin))
            }
        }

        // The trunk: a pelvis, a spine of separate vertebrae, four rib hoops sloping down to a breastbone, and collar bones.
        mesh.smoothing = 1.0
        mesh.addLoft([ring(SIMD3(-0.02, 0.88, 0), x * 0.06, z * 0.1, sides: 8), ring(SIMD3(-0.02, 0.96, 0), x * 0.1, z * 0.17, sides: 8),
                      ring(SIMD3(-0.03, 1.03, 0), x * 0.09, z * 0.165, sides: 8), ring(SIMD3(-0.04, 1.05, 0), x * 0.04, z * 0.06, sides: 8)],
                     color: bone, variation: 0.06, dice: &dice, skin: rigid(trunk))
        mesh.smoothing = 0
        mesh.addBox(center: SIMD3(0.065, 0.98, 0), half: SIMD3(0.012, 0.035, 0.05), color: dark, dice: &dice, skin: rigid(trunk))
        for step in 0..<9 {
            let high = 1.07 + 0.052 * Float(step)
            mesh.addBox(center: SIMD3(-0.085 + 0.012 * sin(Float(step) * 0.6), high, 0), half: SIMD3(0.032, 0.02, 0.034), color: step % 2 == 0 ? bone : old, dice: &dice,
                        skin: rigid(trunk))
        }
        mesh.smoothing = 1.0
        for (step, (deep, wide)) in [(Float(0.105), Float(0.145)), (0.125, 0.17), (0.13, 0.175), (0.115, 0.155)].enumerated() {
            let high = 1.15 + 0.08 * Float(step)
            mesh.addHoop(center: SIMD3(0.025, high, 0), u: SIMD3(deep, -0.035, 0), v: z * wide, thick: 0.017, color: bone, dice: &dice, skin: rigid(trunk))
        }
        mesh.smoothing = 0
        mesh.addBox(center: SIMD3(0.15, 1.24, 0), half: SIMD3(0.014, 0.12, 0.028), color: old, dice: &dice, skin: rigid(trunk))
        mesh.addBox(center: SIMD3(0.02, 1.44, 0), half: SIMD3(0.024, 0.018, 0.23), color: bone, dice: &dice, skin: rigid(trunk))
        mesh.addBox(center: SIMD3(-0.02, 1.5, 0), half: SIMD3(0.026, 0.04, 0.026), color: old, dice: &dice, skin: rigid(trunk))

        // The skull: a round cranium over a narrower face, with dark sockets
        // (a cold spark in each), a hole for the nose and a row of teeth.
        let neck = SIMD3<Float>(-0.02, 1.53, 0)
        mesh.smoothing = 1.1
        mesh.addBlob(center: SIMD3(0.0, 1.69, 0), radii: SIMD3(0.135, 0.125, 0.115), color: bone, detail: 1, jitter: 0.03, variation: 0.04, dice: &dice, skin: rigid(head))
        mesh.smoothing = 0
        mesh.addLoft([ring(SIMD3(0.06, 1.66, 0), x * 0.085, z * 0.095, sides: 4, phase: 0.5), ring(SIMD3(0.065, 1.555, 0), x * 0.075, z * 0.075, sides: 4, phase: 0.5)],
                     color: bone * 0.97, dice: &dice, skin: rigid(head))
        for side: Float in [-1, 1] {
            mesh.addBox(center: SIMD3(0.122, 1.675, 0.048 * side), half: SIMD3(0.012, 0.032, 0.03), color: dark, dice: &dice, skin: rigid(head))
            mesh.glow = 1
            mesh.addBox(center: SIMD3(0.132, 1.672, 0.048 * side), half: SIMD3(0.005, 0.01, 0.01), color: SIMD3(0.55, 1.0, 0.85), dice: &dice, skin: rigid(head))
            mesh.glow = 0
            // Cheek bones.
            mesh.addBox(center: SIMD3(0.07, 1.625, 0.092 * side), half: SIMD3(0.045, 0.014, 0.012), color: old, dice: &dice, skin: rigid(head))
        }
        mesh.addBox(center: SIMD3(0.128, 1.615, 0), half: SIMD3(0.008, 0.02, 0.014), color: dark, dice: &dice, skin: rigid(head))
        for tooth in -2...2 {
            mesh.addBox(center: SIMD3(0.128, 1.565, 0.024 * Float(tooth)), half: SIMD3(0.008, 0.014, 0.009), color: SIMD3(0.97, 0.95, 0.88), dice: &dice, skin: rigid(head))
        }
        // The jaw: hinged below the ears, with its own teeth.
        let hinge = SIMD3<Float>(-0.01, 1.585, 0)
        for side: Float in [-1, 1] {
            mesh.addLoft([ring(SIMD3(-0.005, 1.6, 0.078 * side), x * 0.02, z * 0.012, sides: 4, phase: 0.5), ring(SIMD3(0.0, 1.52, 0.074 * side), x * 0.022, z * 0.012, sides: 4, phase: 0.5)],
                         color: old, dice: &dice, skin: rigid(jaw))
            mesh.addBox(center: SIMD3(0.065, 1.512, 0.066 * side), half: SIMD3(0.07, 0.018, 0.012), color: bone * 0.96, dice: &dice, skin: rigid(jaw))
        }
        mesh.addBox(center: SIMD3(0.127, 1.508, 0), half: SIMD3(0.014, 0.022, 0.066), color: bone, dice: &dice, skin: rigid(jaw))
        for tooth in -2...2 {
            mesh.addBox(center: SIMD3(0.128, 1.538, 0.024 * Float(tooth)), half: SIMD3(0.007, 0.011, 0.008), color: SIMD3(0.97, 0.95, 0.88), dice: &dice, skin: rigid(jaw))
        }

        // The right arm, with the sword. At rest the arm hangs straight down
        // and the sword points forward from the fist; the pose bends the elbow, which raises the blade.
        let shoulderRight = SIMD3<Float>(0.02, 1.43, -0.25), elbowRight = shoulderRight - y * 0.3, handRight = elbowRight - y * 0.29
        mesh.addShaft(from: shoulderRight, to: elbowRight, thick: 0.026, color: bone, dice: &dice, skin: rigid(armRight))
        mesh.addShaft(from: elbowRight, to: handRight + y * 0.03, thick: 0.02, color: bone, dice: &dice, skin: rigid(forearmRight))
        mesh.addShaft(from: elbowRight + z * 0.03, to: handRight + SIMD3(0, 0.03, 0.025), thick: 0.012, color: old, dice: &dice, skin: rigid(forearmRight))
        mesh.addBox(center: handRight + SIMD3(0.01, -0.01, 0), half: SIMD3(0.04, 0.035, 0.032), color: old, dice: &dice, skin: rigid(forearmRight))
        let grip = handRight - y * 0.01
        mesh.addBox(center: grip - x * 0.02, half: SIMD3(0.09, 0.016, 0.016), color: wood * 0.7, dice: &dice, skin: rigid(forearmRight))
        mesh.addBlob(center: grip - x * 0.12, radii: SIMD3(0.03, 0.03, 0.03), color: rust, detail: 0, jitter: 0.1, dice: &dice, skin: rigid(forearmRight))
        mesh.addBox(center: grip + x * 0.075, half: SIMD3(0.014, 0.1, 0.022), color: rust * 0.9, dice: &dice, skin: rigid(forearmRight))
        // The blade: steel under patches of rust, notched along one edge.
        let lengths: [Float] = [0.09, 0.2, 0.33, 0.47, 0.6, 0.74, 0.86, 0.96]
        let section = { (far: Float, wide: Float) in ring(grip + x * far, y * wide, z * 0.011, sides: 4) }
        for (index, (from, to)) in zip(lengths, lengths.dropFirst()).enumerated() {
            let last = index == lengths.count - 2
            let notch = { (far: Float) -> Float in 0.042 - 0.006 * abs(sin(far * 23)) }
            mesh.addLoft([section(from, notch(from)), section(to, last ? 0.004 : notch(to))], color: index % 3 == 1 || index == 4 ? rust : steel, caps: false, variation: 0.16,
                         dice: &dice, skin: rigid(forearmRight))
        }

        // The left arm, with the shield strapped to its forearm: boards within an iron rim, an iron boss, and a faded blazon.
        let shoulderLeft = SIMD3<Float>(0.02, 1.43, 0.25), elbowLeft = shoulderLeft - y * 0.3, handLeft = elbowLeft - y * 0.29
        mesh.addShaft(from: shoulderLeft, to: elbowLeft, thick: 0.026, color: bone, dice: &dice, skin: rigid(armLeft))
        mesh.addShaft(from: elbowLeft, to: handLeft + y * 0.03, thick: 0.02, color: bone, dice: &dice, skin: rigid(forearmLeft))
        mesh.addBox(center: handLeft + SIMD3(0.01, -0.01, 0), half: SIMD3(0.035, 0.035, 0.03), color: old, dice: &dice, skin: rigid(forearmLeft))
        let shield = elbowLeft + SIMD3(0, -0.22, 0.06), round: Float = 0.28
        for board in 0..<5 {
            // Each board is a slice of the disc.
            let from = -round + 2 * round * Float(board) / 5, to = -round + 2 * round * Float(board + 1) / 5
            let reach = { (across: Float) in sqrt(max(round * round - across * across, 0.0004)) }
            let corners = [SIMD3(from, -reach(from), 0), SIMD3(to, -reach(to), 0), SIMD3(to, reach(to), 0), SIMD3(from, reach(from), 0)]
            mesh.addLoft([corners.map { shield + $0 }, corners.map { shield + $0 + z * 0.03 }], color: board == 2 ? SIMD3(0.50, 0.16, 0.14) : wood * (board % 2 == 0 ? 1 : 1.15),
                         variation: 0.08, dice: &dice, skin: rigid(forearmLeft))
        }
        mesh.smoothing = 1.0
        mesh.addHoop(center: shield + z * 0.015, u: x * round, v: y * round, thick: 0.026, sides: 14, color: steel * 0.8, dice: &dice, skin: rigid(forearmLeft))
        mesh.addLoft([ring(shield + z * 0.03, x * 0.085, y * 0.085, sides: 8), ring(shield + z * 0.07, x * 0.06, y * 0.06, sides: 8), ring(shield + z * 0.095, .zero, .zero, sides: 8)],
                     color: steel, caps: false, variation: 0.1, dice: &dice, skin: rigid(forearmLeft))
        mesh.smoothing = 0
        for rivet in 0..<6 {
            let angle = Float(rivet) / 6 * 2 * .pi + 0.3
            mesh.addBox(center: shield + SIMD3(cos(angle), sin(angle), 0) * round * 0.72 + z * 0.034, half: SIMD3(repeating: 0.012), color: rust, dice: &dice, skin: rigid(forearmLeft))
        }

        /// The bones at a moment of the walk.
        func bones(at time: Float?) -> [simd_float4x4] {
            var bones = [simd_float4x4](repeating: matrix_identity_float4x4, count: boneCount)
            guard let time else { return bones }
            let stride = time * 3.4
            // A swing that lingers at each end and snaps across the middle, as a thing moved by strings does.
            let snap = { (phase: Float) -> Float in
                let swing = sin(phase)
                return (swing < 0 ? -1 : 1) * pow(abs(swing), 0.45)
            }
            // The whole frame rattles: a quick shiver, strongest as each foot comes down.
            let jolt = pow(abs(sin(stride)), 6)
            let rattle = { (seed: Float) -> Float in sin(time * 31 + seed) * (0.25 + 0.75 * jolt) }
            // It drops onto each step, hunched forward, lurching from side to side over the standing leg.
            let body = simd_float4x4.translation(SIMD3(0, -0.03 * jolt, 0)) * .turn(-0.12, about: z, through: SIMD3(0, 0.92, 0))
                * .turn(0.07 * snap(stride), about: x, through: SIMD3(0, 0.92, 0)) * .turn(0.1 * snap(stride), about: y, through: SIMD3(0, 0.92, 0))
            bones[ground] = matrix_identity_float4x4
            bones[trunk] = body
            // The head lolls against the lurch and turns to look about in jerks.
            let look = 0.3 * snap(time * 0.9)
            bones[head] = body * .turn(0.1 + 0.03 * rattle(1), about: z, through: neck) * .turn(-0.1 * snap(stride) + 0.02 * rattle(2), about: x, through: neck)
                * .turn(look, about: y, through: neck)
            // The jaw chatters in bursts.
            let burst = max(sin(time * 1.9), 0)
            bones[jaw] = bones[head] * .turn(-0.04 - 0.3 * burst * abs(sin(time * 19)), about: z, through: hinge)
            // Legs, as the adventurer's, but each lingers and snaps, and the knee lifts high and stiff.
            for (index, (thigh, shin)) in [(legRight, shinRight), (legLeft, shinLeft)].enumerated() {
                let phase = stride + (index == 0 ? 0 : .pi)
                let swing = 0.1 + 0.42 * snap(phase)
                let bend = 0.06 + 1.1 * pow(max(cos(phase + 0.3), 0), 2.2)
                bones[thigh] = body * .turn(swing, about: z, through: hips[index])
                bones[shin] = bones[thigh] * .turn(-bend, about: z, through: knees[index])
            }
            // The sword arm: the upper arm jerks with the walk, the elbow is bent to hold the blade up, and now and then it is raised to threaten.
            let threat = pow(max(sin(time * 0.95 - 1), 0), 3)
            bones[armRight] = body * .turn(0.1 - 0.22 * snap(stride) + 0.5 * threat + 0.02 * rattle(3), about: z, through: shoulderRight)
                * .turn(0.12, about: x, through: shoulderRight)
            bones[forearmRight] = bones[armRight] * .turn(1.05 + 0.18 * snap(stride + 0.6) + 0.35 * threat + 0.03 * rattle(4), about: z, through: elbowRight)
            // The shield arm hangs low, the elbow a little bent, so the shield guards the hip and leaves the ribs bare; it jerks with each step.
            bones[armLeft] = body * .turn(0.05 + 0.12 * snap(stride) + 0.02 * rattle(5), about: z, through: shoulderLeft) * .turn(-0.12, about: x, through: shoulderLeft)
            bones[forearmLeft] = bones[armLeft] * .turn(0.4 + 0.12 * snap(stride + 0.8) + 0.25 * threat + 0.03 * rattle(6), about: z, through: elbowLeft)
            return bones
        }

        var model = BoundModel(mesh: mesh, spacing: LowPoly.spacing * 0.6, reach: 1.15)
        model.framing = (SIMD3(0, 0.9, 0), 1.5)
        var demo = DemoModel(name: "skeleton", model: model, isAnimated: true, pose: bones(at:))
        demo.lamps = { time in
            // A will-o'-the-wisp glimmers by the headstone.
            let glimmer = time.map { 0.8 + 0.2 * sin($0 * 2.3) } ?? 1
            return [Lamp(kind: .point, position: wisp, color: SIMD3(0.35, 0.8, 0.75) * 1.1 * glimmer, range: 2.6, absolute: true)]
        }
        return demo
    }
}
