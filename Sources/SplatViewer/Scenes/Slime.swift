import Foundation
import simd

extension SceneDefaults {
    static let slime = "--lit --shadows --sky --clouds 0.3 --horizon-bands 3 --ambient 0.34 --specular 0.9 --roughness 0.16 --rim 0.35,0.75,1.0,0.85 --contact-shadows 0.5 --ao 0.4"
}

/// A slime hopping on the spot: it gathers itself, squashing down, stretches
/// as it leaves the ground, and wobbles when it lands. Its foot and its crown
/// are two bones the body blends between, so the crown trails the foot; its
/// face (the eyes, the mouth and the bubbles inside it) is on a bone of its
/// own that is a beat later still. Three small slimes hop round it.
extension LowPoly {
    static func slime() -> DemoModel {
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        let ground = 0, foot = 1, crown = 2, face = 3, small = 4          // the small slimes are bones 4...6
        let boneCount = 7
        var mesh = SkinnedMesh()
        mesh.boneCount = boneCount
        var dice = Dice(404)
        let jelly = SIMD3<Float>(0.30, 0.78, 0.55), deep = SIMD3<Float>(0.10, 0.46, 0.42), pale = SIMD3<Float>(0.72, 0.97, 0.80)
        let dark = SIMD3<Float>(0.06, 0.10, 0.12), white = SIMD3<Float>(0.97, 0.98, 0.95)

        // The ground: a grassy mound with a few stones, tufts and flowers, and a wet patch where the slime lands.
        mesh.addLoft([ring(y * -0.25, x * 2.0, z * 2.0, sides: 11), ring(y * -0.04, x * 1.8, z * 1.8, sides: 11, phase: 0.4),
                      ring(.zero, x * 1.25, z * 1.25, sides: 11), ring(y * 0.01, .zero, .zero, sides: 11)],
                     color: SIMD3(0.36, 0.56, 0.27), variation: 0.1, dice: &dice)
        mesh.sheen = 0.6
        mesh.addFace(ring(y * 0.014, x * 0.8, z * 0.76, sides: 9, phase: 0.3), color: deep * 0.9, awayFrom: SIMD3(0, -10, 0))
        mesh.sheen = 0
        for _ in 0..<34 {
            let angle = Float.pi * dice.roll(), reach = 1.0 + 0.75 * abs(dice.roll())
            let at = SIMD3(reach * cos(angle), -0.02, reach * sin(angle))
            for _ in 0..<3 {
                let lean = SIMD3(0.07 * dice.roll(), 0, 0.07 * dice.roll())
                mesh.addLoft([ring(at + lean * 0.5, x * 0.02, z * 0.02, sides: 3), ring(at + lean * 2 + y * (0.16 + 0.07 * dice.roll()), .zero, .zero, sides: 3)],
                             color: SIMD3(0.40, 0.64, 0.28), caps: false, variation: 0.2, dice: &dice)
            }
        }
        for (at, petal) in [(SIMD3<Float>(-0.9, 0, 1.25), SIMD3<Float>(0.95, 0.85, 0.35)), (SIMD3(-1.45, 0, -0.5), SIMD3(0.95, 0.55, 0.70)),
                            (SIMD3(0.5, 0, -1.5), SIMD3(0.95, 0.85, 0.35)), (SIMD3(1.5, 0, 0.75), SIMD3(0.92, 0.92, 0.96))] {
            mesh.addBox(center: at + y * 0.09, half: SIMD3(0.008, 0.1, 0.008), color: SIMD3(0.30, 0.50, 0.22), dice: &dice)
            mesh.addBlob(center: at + y * 0.2, radii: SIMD3(0.055, 0.03, 0.055), color: petal, detail: 0, jitter: 0.1, dice: &dice)
        }
        mesh.addRock(at: SIMD3(-1.25, 0.03, 0.75), size: 0.2, dice: &dice)
        mesh.addRock(at: SIMD3(-0.75, 0.0, -1.35), size: 0.14, dice: &dice)
        mesh.addRock(at: SIMD3(1.3, 0.0, -0.95), size: 0.11, dice: &dice)

        // A slime's body: a drop, wide at the foot with a peak on top, dark
        // below and pale towards the top as if light came through it. Points
        // follow the foot bone low down and the crown bone high up.
        func drop(at: SIMD3<Float>, size: Float, sides: Int, skin: @escaping Skin) {
            let profile: [(height: Float, radius: Float, color: SIMD3<Float>)] = [
                (0.0, 0.52, deep), (0.07, 0.64, deep), (0.24, 0.68, simd_mix(deep, jelly, SIMD3(repeating: 0.6))), (0.44, 0.61, jelly),
                (0.62, 0.47, jelly), (0.76, 0.30, simd_mix(jelly, pale, SIMD3(repeating: 0.45))), (0.87, 0.14, simd_mix(jelly, pale, SIMD3(repeating: 0.7))),
                (0.97, 0.0, pale)]
            mesh.smoothing = 1.2
            for (index, (lower, upper)) in zip(profile, profile.dropFirst()).enumerated() {
                mesh.addLoft([ring(at + y * lower.height * size, x * lower.radius * size, z * lower.radius * size, sides: sides),
                              ring(at + y * upper.height * size, x * upper.radius * size, z * upper.radius * size, sides: sides)],
                             color: upper.color, caps: index == 0, variation: 0.04, dice: &dice, skin: skin)
            }
            mesh.smoothing = 0
        }
        let bodySkin: Skin = { point in
            let high = min(max((point.y - 0.1) / 0.7, 0), 1)
            return (SIMD4(UInt32(foot), UInt32(crown), 0, 0), SIMD4(1 - high, high, 0, 0))
        }
        drop(at: .zero, size: 1, sides: 12, skin: bodySkin)
        // What sits in the jelly goes mostly where the jelly round it goes, and partly where the face bone does.
        let faceSkin: Skin = { point in
            let high = min(max((point.y - 0.1) / 0.7, 0), 1)
            return (SIMD4(UInt32(foot), UInt32(crown), UInt32(face), 0), SIMD4(0.55 * (1 - high), 0.55 * high, 0.45, 0))
        }

        // The face, looking out along +x: two eyes with a glint each, a
        // mouth, and the bubbles and the bright patch that show in the jelly.
        mesh.smoothing = 1.1
        for side: Float in [-1, 1] {
            let eye = SIMD3<Float>(0.575, 0.47, 0.2 * side)
            mesh.addBlob(center: eye, radii: SIMD3(0.05, 0.105, 0.085), color: white, detail: 1, jitter: 0.02, variation: 0.02, dice: &dice, skin: faceSkin)
            mesh.addBlob(center: eye + SIMD3(0.03, -0.012, -0.012 * side), radii: SIMD3(0.035, 0.07, 0.052), color: dark, detail: 1, jitter: 0.02,
                         variation: 0.02, dice: &dice, skin: faceSkin)
            mesh.addBlob(center: eye + SIMD3(0.058, 0.022, 0.012), radii: SIMD3(0.012, 0.022, 0.018), color: white, detail: 0, jitter: 0, dice: &dice, skin: faceSkin)
        }
        mesh.addBlob(center: SIMD3(0.665, 0.29, 0), radii: SIMD3(0.02, 0.028, 0.085), color: dark, detail: 1, jitter: 0.02, dice: &dice, skin: faceSkin)
        for (at, size) in [(SIMD3<Float>(0.32, 0.66, 0.36), Float(0.05)), (SIMD3(0.12, 0.76, 0.3), 0.03), (SIMD3(0.5, 0.2, 0.47), 0.035), (SIMD3(-0.1, 0.3, 0.68), 0.045),
                           (SIMD3(0.52, 0.6, -0.3), 0.03), (SIMD3(0.2, 0.14, 0.64), 0.025)] {
            mesh.addBlob(center: at, radii: SIMD3(repeating: size * 0.8), color: simd_mix(jelly, pale, SIMD3(repeating: 0.45)), detail: 0, jitter: 0.05, variation: 0.03, dice: &dice, skin: faceSkin)
        }
        mesh.smoothing = 0

        // Three small slimes round it, each a bone, and droplets it has shed.
        let littles: [(at: SIMD3<Float>, size: Float, turn: Float)] = [(SIMD3(0.95, 0, 1.0), 0.36, 0.5), (SIMD3(-1.1, 0, -0.35), 0.3, 2.6), (SIMD3(0.9, 0, -1.05), 0.24, -0.9)]
        for (index, little) in littles.enumerated() {
            drop(at: little.at, size: little.size, sides: 8, skin: rigid(small + index))
            let forward = SIMD3(cos(little.turn), 0, -sin(little.turn)), across = SIMD3(sin(little.turn), 0, cos(little.turn))
            for side: Float in [-1, 1] {
                let eye = little.at + (forward * 0.56 + y * 0.46 + across * 0.2 * side) * little.size
                mesh.addBlob(center: eye, radii: SIMD3(repeating: 0.085 * little.size), color: dark, detail: 0, jitter: 0, dice: &dice, skin: rigid(small + index))
            }
        }
        mesh.smoothing = 1.1
        for _ in 0..<9 {
            let angle = Float.pi * dice.roll(), reach = 0.85 + 0.6 * abs(dice.roll()), size = 0.04 + 0.035 * abs(dice.roll())
            mesh.addBlob(center: SIMD3(reach * cos(angle), size * 0.5, reach * sin(angle)), radii: SIMD3(size * 1.3, size * 0.7, size * 1.3), color: jelly,
                         detail: 0, jitter: 0.05, dice: &dice)
        }
        mesh.smoothing = 0

        /// A hop, by how far through it the slime is (0...1): how high it is
        /// off the ground, and how tall it is drawn (1 at rest; it keeps its
        /// volume, so it is as much thinner as it is taller).
        func hop(_ phase: Float) -> (height: Float, tall: Float) {
            let phase = phase - floor(phase)
            let ease = { (t: Float) in t * t * (3 - 2 * t) }
            if phase < 0.22 {               // gathering: sinking down, wide and low
                return (0, 1 - 0.3 * ease(phase / 0.22))
            } else if phase < 0.3 {         // springing up, still on the ground
                return (0, 0.7 + 0.62 * ease((phase - 0.22) / 0.08))
            } else if phase < 0.66 {        // in the air: long going up, rounder at the top, long again coming down
                let air = (phase - 0.3) / 0.36
                return (0.62 * 4 * air * (1 - air), 1.14 + 0.18 * abs(cos(air * .pi)))
            } else {                        // landed: flattened, then a wobble that dies away
                let after = (phase - 0.66) / 0.34
                return (0, 1 - 0.36 * exp(-after * 5.5) * cos(after * 15) * (1 - after * after) + 0.32 * max(1 - after * 14, 0))
            }
        }
        /// The bone of a part that is `tall` times its height and `height` off the ground, standing at `at`.
        func squash(at: SIMD3<Float>, _ pose: (height: Float, tall: Float)) -> simd_float4x4 {
            let wide = 1 / sqrt(pose.tall)
            return .translation(at + y * pose.height) * .scale(SIMD3(wide, pose.tall, wide)) * .translation(-at)
        }

        var model = BoundModel(mesh: mesh, spacing: LowPoly.spacing * 0.6, reach: 1.3)
        model.framing = (SIMD3(0, 0.6, 0), 1.55)
        return DemoModel(name: "slime", model: model, isAnimated: true) { time in
            var bones = [simd_float4x4](repeating: matrix_identity_float4x4, count: boneCount)
            guard let time else { return bones }
            let phase = time / 1.5
            // The crown is a little behind the foot, and the face behind that:
            // the top of the slime follows its base as jelly does.
            let low = hop(phase), high = hop(phase - 0.035), late = hop(phase - 0.06)
            bones[ground] = matrix_identity_float4x4
            bones[foot] = squash(at: .zero, low)
            // The crown overshoots: it exaggerates what the foot does, and leans as it wobbles.
            let over = (height: high.height, tall: high.tall + 0.35 * (high.tall - low.tall))
            let lean = 0.05 * sin(phase * 2 * .pi * 3) * (late.height > 0 ? 0.3 : 1)
            bones[crown] = squash(at: .zero, over) * .turn(lean, about: z, through: .zero)
            // The face rides between the two, later than both, so it sinks into the body on landing and bobs after.
            bones[face] = squash(at: .zero, late)
            // The small ones hop in their own time, lower and quicker.
            for (index, little) in littles.enumerated() {
                let own = hop(time / (1.0 + 0.17 * Float(index)) + 0.37 * Float(index + 1))
                bones[small + index] = squash(at: little.at, (own.height * (0.45 + 0.1 * Float(index)), own.tall))
            }
            return bones
        }
    }
}
