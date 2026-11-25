import Foundation
import simd

/// An adventurer walking through the night with a lantern: hooded and
/// cloaked, a pack on the back, a sword at the hip, walking on the spot on a
/// patch of path. The lantern is a lamp of the scene's own, and hangs from
/// the hand that carries it: as the arm sways, the light moves with it.
extension LowPoly {
    static func adventurer() -> DemoModel {
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        let ground = 0, trunk = 1, head = 2, armRight = 3, armLeft = 4, legRight = 5, legLeft = 6, cloak = 7
        let shinRight = 8, shinLeft = 9, forearmRight = 10      // below the knees, and below the free arm's elbow
        let boneCount = 11
        var mesh = SkinnedMesh()
        mesh.boneCount = boneCount
        var dice = Dice(151)
        let skin = SIMD3<Float>(0.90, 0.72, 0.58), tunic = SIMD3<Float>(0.30, 0.45, 0.36), cloth = SIMD3<Float>(0.45, 0.20, 0.22)
        let leather = SIMD3<Float>(0.42, 0.28, 0.17), dark = SIMD3<Float>(0.14, 0.12, 0.13), steel = SIMD3<Float>(0.62, 0.64, 0.68)
        let trousers = SIMD3<Float>(0.33, 0.30, 0.36)

        // The ground: a mound of earth with a path of flat stones along the way, tufts of grass and a milestone.
        mesh.addLoft([ring(y * -0.25, x * 1.9, z * 1.9, sides: 11), ring(y * -0.04, x * 1.7, z * 1.7, sides: 11, phase: 0.4),
                      ring(.zero, x * 1.2, z * 1.2, sides: 11), ring(y * 0.01, .zero, .zero, sides: 11)],
                     color: SIMD3(0.30, 0.42, 0.24), variation: 0.1, dice: &dice)
        for index in 0..<7 {
            let at = SIMD3(-1.35 + Float(index) * 0.45 + 0.08 * dice.roll(), 0.012, 0.12 * dice.roll())
            let stone = ring(at, x * (0.17 + 0.03 * dice.roll()), z * (0.2 + 0.04 * dice.roll()), sides: 7, phase: dice.roll())
            mesh.addFace(stone, color: SIMD3(0.55, 0.54, 0.52), awayFrom: SIMD3(0, -10, 0), shade: 1 + 0.12 * dice.roll())
        }
        for _ in 0..<26 {
            let angle = Float.pi * dice.roll(), reach = 0.55 + 0.9 * abs(dice.roll())
            let at = SIMD3(reach * cos(angle), 0, reach * sin(angle))
            guard abs(at.z) > 0.35 else { continue }
            for _ in 0..<3 {
                let lean = SIMD3(0.07 * dice.roll(), 0, 0.07 * dice.roll())
                mesh.addLoft([ring(at + lean * 0.5, x * 0.018, z * 0.018, sides: 3), ring(at + lean * 2 + y * (0.14 + 0.06 * dice.roll()), .zero, .zero, sides: 3)],
                             color: SIMD3(0.36, 0.56, 0.28), caps: false, variation: 0.2, dice: &dice)
            }
        }
        mesh.addLoft([ring(SIMD3(0.5, 0, -0.75), x * 0.11, z * 0.08, sides: 6), ring(SIMD3(0.5, 0.36, -0.75), x * 0.1, z * 0.07, sides: 6),
                      ring(SIMD3(0.5, 0.44, -0.75), x * 0.05, z * 0.04, sides: 6)], color: SIMD3(0.58, 0.57, 0.55), dice: &dice)

        // Legs, in two parts: the thigh swings from the hip, and the shin,
        // with its boot, bends at the knee. The thigh runs a little past the
        // knee and the shin starts a little above it, so the joint stays
        // closed as it bends.
        var hips: [SIMD3<Float>] = [], knees: [SIMD3<Float>] = []
        let kneeHigh: Float = 0.5
        for (thigh, shin, side) in [(legRight, shinRight, Float(-1)), (legLeft, shinLeft, 1)] {
            hips.append(SIMD3(0, 0.88, 0.1 * side))
            knees.append(SIMD3(0, kneeHigh, 0.1 * side))
            let square = { (height: Float, half: Float) in ring(SIMD3(0, height, 0.1 * side), x * half * 1.41, z * half * 1.41, sides: 4, phase: 0.5) }
            mesh.addLoft([square(0.9, 0.085), square(kneeHigh - 0.05, 0.07)], color: trousers, dice: &dice, skin: rigid(thigh))
            mesh.addLoft([square(kneeHigh + 0.05, 0.068), square(0.3, 0.06)], color: trousers * 0.94, dice: &dice, skin: rigid(shin))
            mesh.addLoft([square(0.32, 0.068), square(0.1, 0.065)], color: leather, dice: &dice, skin: rigid(shin))
            mesh.addBox(center: SIMD3(0.045, 0.05, 0.1 * side), half: SIMD3(0.12, 0.05, 0.07), color: leather * 0.85, dice: &dice, skin: rigid(shin))
        }

        // The trunk: a tunic, belted, with a sword at the left hip and a pack and bedroll on the back.
        let chest = { (height: Float, deep: Float, wide: Float) in ring(SIMD3(0, height, 0), x * deep, z * wide, sides: 8, phase: 0.5) }
        mesh.smoothing = 1.0
        mesh.addLoft([chest(0.8, 0.14, 0.19), chest(0.95, 0.15, 0.2), chest(1.2, 0.16, 0.22), chest(1.42, 0.14, 0.24), chest(1.5, 0.07, 0.1)],
                     color: tunic, variation: 0.06, dice: &dice, skin: rigid(trunk))
        mesh.smoothing = 0
        mesh.addLoft([chest(0.93, 0.158, 0.208), chest(0.99, 0.158, 0.208)], color: dark, caps: false, dice: &dice, skin: rigid(trunk))
        mesh.addBox(center: SIMD3(0.16, 0.96, 0), half: SIMD3(0.012, 0.03, 0.035), color: SIMD3(0.80, 0.65, 0.25), dice: &dice, skin: rigid(trunk))
        let scabbard = simd_normalize(SIMD3<Float>(-0.45, -1, 0))
        let hilt = SIMD3<Float>(0.06, 0.98, 0.23)
        mesh.addBox(center: hilt + scabbard * 0.3, half: SIMD3(0.025, 0.3, 0.012), color: leather * 0.7, dice: &dice,
                    skin: rigid(trunk))
        mesh.addBox(center: hilt - scabbard * 0.08, half: SIMD3(0.02, 0.08, 0.015), color: dark, dice: &dice, skin: rigid(trunk))
        mesh.addBox(center: hilt, half: SIMD3(0.06, 0.015, 0.02), color: steel, dice: &dice, skin: rigid(trunk))
        mesh.addBox(center: SIMD3(-0.25, 1.18, 0), half: SIMD3(0.09, 0.17, 0.15), color: leather, dice: &dice, skin: rigid(trunk))
        mesh.addBox(center: SIMD3(-0.35, 1.12, 0), half: SIMD3(0.02, 0.08, 0.1), color: leather * 0.8, dice: &dice, skin: rigid(trunk))
        mesh.smoothing = 1.0
        mesh.addLoft([ring(SIMD3(-0.25, 1.42, -0.19), x * 0.07, y * 0.07, sides: 8), ring(SIMD3(-0.25, 1.42, 0.19), x * 0.07, y * 0.07, sides: 8)],
                     color: SIMD3(0.55, 0.50, 0.36), variation: 0.08, dice: &dice, skin: rigid(trunk))
        mesh.smoothing = 0

        // The cloak: a sheet down the back from the shoulders, wider towards
        // its hem; the lower it hangs, the more it follows the cloak's own bone.
        let shoulder: Float = 1.44, hem: Float = 0.5
        let hang: Skin = { point in
            let low = min(max((shoulder - point.y) / (shoulder - hem), 0), 1)
            return (SIMD4(UInt32(trunk), UInt32(cloak), 0, 0), SIMD4(1 - low * low, low * low, 0, 0))
        }
        let drape = { (height: Float, back: Float, wide: Float) -> [SIMD3<Float>] in
            // Half a ring, round the back from one side to the other.
            (0...6).map { step in
                let angle = Float.pi * (0.5 + Float(step) / 6)
                return SIMD3(-0.02 + back * cos(angle) * 0.9, height, wide * sin(angle))
            }
        }
        let folds = [drape(shoulder, 0.17, 0.25), drape(1.1, 0.24, 0.29), drape(0.8, 0.3, 0.33), drape(hem, 0.34, 0.36)]
        for (upper, lower) in zip(folds, folds.dropFirst()) {
            for step in 0..<6 {
                let shade = 1 + 0.1 * dice.roll()
                mesh.addFace([upper[step], upper[step + 1], lower[step + 1], lower[step]], color: cloth * shade, skin: hang)
                mesh.addFace([lower[step], lower[step + 1], upper[step + 1], upper[step]], color: cloth * 0.8 * shade, skin: hang)
            }
        }

        // The head: a face in a hood.
        let neck = SIMD3<Float>(0, 1.5, 0)
        mesh.smoothing = 1.1
        mesh.addBlob(center: SIMD3(0.035, 1.64, 0), radii: SIMD3(0.12, 0.14, 0.115), color: skin, detail: 1, jitter: 0.03, variation: 0.03, dice: &dice,
                     skin: rigid(head))
        mesh.addLoft([ring(SIMD3(-0.02, 1.5, 0), z * 0.17, x * 0.16, sides: 9), ring(SIMD3(-0.03, 1.66, 0), z * 0.175, x * 0.17, sides: 9),
                      ring(SIMD3(-0.05, 1.8, 0), z * 0.12, x * 0.13, sides: 9), ring(SIMD3(-0.1, 1.86, 0), .zero, .zero, sides: 9)],
                     color: cloth, caps: false, variation: 0.08, dice: &dice, skin: rigid(head))
        mesh.smoothing = 0
        // The hood is open at the front: the face shows through a dark opening.
        mesh.addFace(ring(SIMD3(0.118, 1.64, 0), z * 0.105, y * 0.125, sides: 8), color: skin * 0.92, awayFrom: SIMD3(-1, 1.64, 0), skin: rigid(head))
        for side: Float in [-1, 1] {
            mesh.addBox(center: SIMD3(0.125, 1.665, 0.045 * side), half: SIMD3(0.008, 0.016, 0.014), color: dark, dice: &dice, skin: rigid(head))
        }

        // The right arm swings; the left is held forward, and the lantern hangs from its hand.
        let shoulderRight = SIMD3<Float>(0, 1.4, -0.27), shoulderLeft = SIMD3<Float>(0, 1.4, 0.27)
        let limb = { (at: SIMD3<Float>, radius: Float) in ring(at, x * radius, z * radius, sides: 6) }
        let elbowRight = shoulderRight - y * 0.28
        mesh.addLoft([limb(shoulderRight, 0.06), limb(elbowRight - y * 0.04, 0.052)], color: tunic * 0.92, dice: &dice, skin: rigid(armRight))
        mesh.addLoft([limb(elbowRight + y * 0.04, 0.05), limb(shoulderRight - y * 0.52, 0.045)], color: tunic * 0.92, dice: &dice, skin: rigid(forearmRight))
        mesh.addBlob(center: shoulderRight - y * 0.58, radii: SIMD3(0.045, 0.05, 0.04), color: skin, detail: 0, jitter: 0.05, dice: &dice,
                     skin: rigid(forearmRight))
        let elbow = shoulderLeft + SIMD3(0.04, -0.28, 0.02), hand = elbow + SIMD3(0.3, 0.02, 0)
        mesh.addLoft([limb(shoulderLeft, 0.06), limb(elbow, 0.052)], color: tunic * 0.92, dice: &dice, skin: rigid(armLeft))
        mesh.addLoft([ring(elbow, y * 0.05, z * 0.05, sides: 6), ring(hand, y * 0.042, z * 0.042, sides: 6)], color: tunic * 0.92, dice: &dice,
                     skin: rigid(armLeft))
        mesh.addBlob(center: hand + x * 0.04, radii: SIMD3(0.045, 0.045, 0.04), color: skin, detail: 0, jitter: 0.05, dice: &dice, skin: rigid(armLeft))
        let lantern = hand + SIMD3(0.05, -0.3, 0)
        mesh.addBox(center: lantern + y * 0.2, half: SIMD3(0.006, 0.09, 0.006), color: dark, dice: &dice, skin: rigid(armLeft))
        for end: Float in [-1, 1] {
            mesh.addBox(center: lantern + y * 0.105 * end, half: SIMD3(0.07, 0.012, 0.07), color: dark, dice: &dice, skin: rigid(armLeft))
        }
        for (i, j) in [(Float(-1), Float(-1)), (1, -1), (-1, 1), (1, 1)] {
            mesh.addBox(center: lantern + SIMD3(i * 0.06, 0, j * 0.06), half: SIMD3(0.008, 0.1, 0.008), color: dark, dice: &dice, skin: rigid(armLeft))
        }
        mesh.glow = 1
        mesh.addBox(center: lantern, half: SIMD3(0.05, 0.09, 0.05), color: SIMD3(1.0, 0.80, 0.42), dice: &dice, skin: rigid(armLeft))
        mesh.glow = 0

        /// The bones at a moment of the walk.
        func bones(at time: Float?) -> [simd_float4x4] {
            var bones = [simd_float4x4](repeating: matrix_identity_float4x4, count: boneCount)
            guard let time else { return bones }
            let stride = time * 4.6
            // The body rises and falls twice a stride, and leans into the walk.
            let body = simd_float4x4.translation(SIMD3(0, 0.022 * cos(stride * 2), 0)) * .turn(-0.05, about: z, through: SIMD3(0, 0.9, 0))
                * .turn(0.04 * sin(stride), about: y, through: SIMD3(0, 0.9, 0))
            bones[ground] = matrix_identity_float4x4
            bones[trunk] = body
            bones[head] = body * .turn(0.05 * sin(stride * 2 + 0.6), about: z, through: neck) * .turn(-0.04 * sin(stride), about: y, through: neck)
            // Legs swing opposite each other. A leg coming forward bends at
            // the knee, most as it passes under the body, which lifts its
            // foot clear; it straightens to reach, and stays nearly straight
            // while it carries the weight back.
            for (index, (thigh, shin)) in [(legRight, shinRight), (legLeft, shinLeft)].enumerated() {
                let phase = stride + (index == 0 ? 0 : .pi)
                let swing = 0.06 + 0.46 * sin(phase)
                let bend = 0.1 + 1.0 * pow(max(cos(phase + 0.35), 0), 1.6)
                bones[thigh] = body * .turn(swing, about: z, through: hips[index])
                bones[shin] = bones[thigh] * .turn(-bend, about: z, through: knees[index])
            }
            // The free arm swings against its leg, bending at the elbow as it
            // comes forward; the lantern arm only sways.
            bones[armRight] = body * .turn(-0.4 * sin(stride), about: z, through: shoulderRight)
            bones[forearmRight] = bones[armRight] * .turn(0.3 + 0.25 * max(-sin(stride), 0), about: z, through: elbowRight)
            bones[armLeft] = body * .turn(0.07 * sin(stride * 2 + 1), about: z, through: shoulderLeft) * .turn(0.05 * sin(stride), about: x, through: shoulderLeft)
            // The cloak trails behind and swings from side to side, a beat late.
            bones[cloak] = body * .turn(0.16 + 0.05 * sin(stride * 2 - 1), about: z, through: SIMD3(0, shoulder, 0))
                * .turn(0.07 * sin(stride - 0.9), about: x, through: SIMD3(0, shoulder, 0))
            return bones
        }

        var model = BoundModel(mesh: mesh, spacing: LowPoly.spacing * 0.6, reach: 1.15)
        model.framing = (SIMD3(0, 0.85, 0), 1.45)       // the figure, not the whole patch of ground
        var demo = DemoModel(name: "adventurer", model: model, isAnimated: true, pose: bones(at:))
        demo.lamps = { time in
            // The lamp is where the arm has carried the lantern, and its flame wavers a little.
            let carried = bones(at: time)[armLeft] * SIMD4(lantern, 1)
            let waver = time.map { 0.94 + 0.06 * sin($0 * 13) } ?? 1
            return [Lamp(kind: .point, position: SIMD3(carried.x, carried.y, carried.z), color: SIMD3(1.0, 0.72, 0.38) * 2.2 * waver, range: 4.0, absolute: true)]
        }
        return demo
    }
}
