import Foundation
import simd

extension SceneDefaults {
    static let shrine = "--lit --shadows --sky --clouds 0.25 --horizon-bands 3 --sun-position 285,48 --ambient 0.34 --ao 0.5 --contact-shadows 0.4 --subsurface 0.5 --bounce 0.6 --bloom 0.4 --bloom-threshold 0.8"
}

/// A forest shrine in a clearing: a path of stepping stones goes under a red
/// gate to a small stone shrine with a mossy roof, a stone lantern burns
/// beside the path, weathered standing stones ring the clearing and tall
/// trees stand round it, with ferns and flowers in the moss. Fireflies drift
/// about on four bones, and the lantern is a soft lamp of the scene's own.
extension LowPoly {
    static func shrine() -> DemoModel {
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        let swarms = 4
        var mesh = SkinnedMesh()
        mesh.boneCount = 1 + swarms
        var dice = Dice(311)
        let moss = SIMD3<Float>(0.30, 0.50, 0.24), earth = SIMD3<Float>(0.40, 0.33, 0.22), stone = SIMD3<Float>(0.58, 0.58, 0.56)
        let red = SIMD3<Float>(0.80, 0.17, 0.12), dark = SIMD3<Float>(0.13, 0.12, 0.13), wood = SIMD3<Float>(0.45, 0.30, 0.20)
        let below = SIMD3<Float>(0, -100, 0)

        // The ground: rings of small faces, coarser towards the trees, with a
        // skirt of earth round the edge. Its colour does not follow the
        // faces: it drifts in soft patches, moss that is a little lighter
        // here and darker there, thinning to bare earth in a few places.
        let rings = 11, step: Float = 0.62
        let groundStart = mesh.positions.count
        for band in 0..<rings {
            let inner = Float(band) * step, outer = inner + step
            let count = max(Int(2 * Float.pi * outer / 0.7), 6)
            mesh.grain = band < 6 ? 1.5 : 3
            for index in 0..<count {
                let from = Float(index) / Float(count) * 2 * .pi, to = Float(index + 1) / Float(count) * 2 * .pi
                mesh.addFace([SIMD3(cos(from) * inner, 0, sin(from) * inner), SIMD3(cos(from) * outer, 0, sin(from) * outer),
                              SIMD3(cos(to) * outer, 0, sin(to) * outer), SIMD3(cos(to) * inner, 0, sin(to) * inner)],
                             color: moss, awayFrom: below)
            }
        }
        mesh.recolor(from: groundStart) { point in
            let at = SIMD2(point.x, point.z)
            let light = Patches.soft(at, size: 2.4, seed: 3)                    // lighter and darker moss, gently
            let bare = Patches.soft(at + 40, size: 3.2, seed: 7)                // where the earth shows through
            let worn = min(max((bare - 0.6) / 0.12, 0), 1) * 0.4
            return simd_mix(moss * (0.95 + 0.1 * light), earth, SIMD3(repeating: worn))
        }
        let edge = Float(rings) * step
        mesh.addLoft([ring(SIMD3(0, -0.5, 0), x * edge * 0.94, z * edge * 0.94, sides: 24), ring(.zero, x * edge, z * edge, sides: 24)],
                     color: earth * 0.8, caps: false, variation: 0.1, dice: &dice)
        mesh.grain = 1
        // Low cushions of brighter moss.
        for _ in 0..<16 {
            let angle = dice.roll() * .pi, far = 1.2 + 3.6 * abs(dice.roll())
            let size = 0.3 + 0.2 * abs(dice.roll())
            mesh.addBlob(center: SIMD3(cos(angle) * far, -0.02, sin(angle) * far), radii: SIMD3(size, 0.09, size * 0.8),
                         color: SIMD3(0.38, 0.60, 0.26) * (1 + 0.1 * dice.roll()), detail: 0, jitter: 0.2, dice: &dice)
        }

        // The path: stepping stones from the front of the clearing, under the gate, to the shrine.
        var along: Float = 5.4
        while along > -0.7 {
            let at = SIMD3(0.16 * sin(along * 2.1) + 0.05 * dice.roll(), 0, along)
            let size = 0.24 + 0.05 * dice.roll()
            mesh.addLoft([ring(at, x * size * 1.05, z * size * 0.85, sides: 7, phase: dice.roll()),
                          ring(at + y * 0.05, x * size, z * size * 0.8, sides: 7, phase: dice.roll() * 0.3)],
                         color: stone * (1 + 0.08 * dice.roll()), variation: 0.06, dice: &dice)
            along -= 0.56 + 0.06 * dice.roll()
        }

        // The gate: two red pillars leaning in a little, on dark stone feet,
        // a tie beam through them, and a lintel with a black cap that turns
        // up at its ends. Paper streamers hang from the tie beam.
        let gate: Float = 2.0
        for side: Float in [-1, 1] {
            let foot = SIMD3(side * 0.82, 0, gate), head = SIMD3(side * 0.74, 2.12, gate)
            mesh.addLoft([ring(foot, x * 0.16, z * 0.16, sides: 8), ring(foot + y * 0.22, x * 0.13, z * 0.13, sides: 8)], color: dark * 1.6, dice: &dice)
            mesh.smoothing = 1.0
            mesh.addShrineTube(from: foot + y * 0.22, to: head, wide: 0.095, narrow: 0.085, sides: 8, color: red, dice: &dice)
            mesh.smoothing = 0
        }
        mesh.addBox(center: SIMD3(0, 1.62, gate), half: SIMD3(1.02, 0.06, 0.05), color: red * 0.95, dice: &dice)
        mesh.addBox(center: SIMD3(0, 1.87, gate), half: SIMD3(0.06, 0.19, 0.04), color: red * 0.9, dice: &dice)
        mesh.addBox(center: SIMD3(0, 1.87, gate + 0.045), half: SIMD3(0.12, 0.15, 0.012), color: SIMD3(0.20, 0.24, 0.20), dice: &dice)
        mesh.addBox(center: SIMD3(0, 1.87, gate + 0.06), half: SIMD3(0.08, 0.11, 0.006), color: SIMD3(0.85, 0.72, 0.35), dice: &dice)
        for side: Float in [-1, 1] {
            // Each half of the lintel rises towards its end.
            let rise = { (at: Float, lift: Float) -> [SIMD3<Float>] in
                let up = 0.11 * at * at + lift
                return [SIMD3(side * at * 1.32, 2.06 + up, gate - 0.09), SIMD3(side * at * 1.32, 2.06 + up, gate + 0.09),
                        SIMD3(side * at * 1.32, 2.20 + up, gate + 0.09), SIMD3(side * at * 1.32, 2.20 + up, gate - 0.09)]
            }
            mesh.addLoft([rise(0, 0), rise(0.5, 0), rise(1, 0)], color: red, dice: &dice)
            let cap = { (at: Float) -> [SIMD3<Float>] in
                let up = 0.11 * at * at
                return [SIMD3(side * at * 1.42, 2.20 + up, gate - 0.13), SIMD3(side * at * 1.42, 2.20 + up, gate + 0.13),
                        SIMD3(side * at * 1.42, 2.27 + up, gate + 0.13), SIMD3(side * at * 1.42, 2.27 + up, gate - 0.13)]
            }
            mesh.addLoft([cap(0), cap(0.5), cap(1)], color: dark, dice: &dice)
        }
        for hang: Float in [-0.5, -0.17, 0.17, 0.5] {
            var top = SIMD3(hang, 1.56, gate + 0.01)
            for piece in 0..<3 {
                let shift: Float = piece % 2 == 0 ? 0.03 : -0.03
                mesh.addFin([top + x * (-0.035 + shift), top + x * (0.035 + shift), top + x * (0.035 - shift) - y * 0.09, top + x * (-0.035 - shift) - y * 0.09],
                            color: SIMD3(0.95, 0.94, 0.88))
                top = top - y * 0.09
            }
        }

        // The shrine: two stone steps, a little stone house with wooden
        // doors standing ajar, and a gabled roof gone green.
        let home = SIMD3<Float>(0, 0, -1.7)
        mesh.addBricks(origin: home + SIMD3(-0.85, 0, 0.7), u: x * 1.7, v: y * 0.2, inside: home, color: stone * 0.9, course: 0.2, length: 0.42, dice: &dice)
        mesh.addBox(center: home + y * 0.1, half: SIMD3(0.85, 0.1, 0.7), color: stone * 0.9, dice: &dice)
        mesh.addBox(center: home + y * 0.29, half: SIMD3(0.66, 0.09, 0.52), color: stone, dice: &dice)
        mesh.addBox(center: home + y * 0.74, half: SIMD3(0.38, 0.36, 0.32), color: stone * 1.05, dice: &dice)
        mesh.addBox(center: home + SIMD3(0, 0.70, 0.322), half: SIMD3(0.2, 0.26, 0.006), color: dark * 0.6, dice: &dice)
        for side: Float in [-1, 1] {
            // A door, swung part of the way open.
            let hinge = home + SIMD3(side * 0.2, 0.45, 0.33), swing = SIMD3(-side * 0.13, 0, 0.15)
            mesh.addFin([hinge, hinge + swing, hinge + swing + y * 0.5, hinge + y * 0.5], color: wood * 1.1)
            for corner: Float in [-1, 1] {
                mesh.addBox(center: home + SIMD3(side * 0.33, 0.74, corner * 0.27 + 0.0), half: SIMD3(0.06, 0.37, 0.06), color: stone * 0.85, dice: &dice)
            }
        }
        let eaves: Float = 1.08, ridge: Float = 1.56
        let mossy = simd_mix(stone, SIMD3(0.36, 0.52, 0.26), SIMD3(repeating: 0.65))
        mesh.addBox(center: home + y * (eaves + 0.03), half: SIMD3(0.6, 0.035, 0.58), color: stone * 0.8, dice: &dice)
        mesh.addLoft([[home + SIMD3(-0.66, eaves + 0.06, -0.62), home + SIMD3(0.66, eaves + 0.06, -0.62), home + SIMD3(0.66, eaves + 0.06, 0.62), home + SIMD3(-0.66, eaves + 0.06, 0.62)],
                      [home + SIMD3(-0.56, ridge, 0), home + SIMD3(0.56, ridge, 0), home + SIMD3(0.56, ridge, 0), home + SIMD3(-0.56, ridge, 0)]],
                     color: mossy, variation: 0.1, dice: &dice)
        mesh.addBox(center: home + y * (ridge + 0.02), half: SIMD3(0.62, 0.045, 0.05), color: stone * 0.75, dice: &dice)
        // An offering bowl on the step, with two rice cakes, and a pair of little guardian foxes.
        let bowl = home + SIMD3(0, 0.38, 0.42)
        mesh.addLoft([ring(bowl, x * 0.05, z * 0.05, sides: 8), ring(bowl + y * 0.06, x * 0.11, z * 0.11, sides: 8)], color: SIMD3(0.72, 0.30, 0.18), dice: &dice)
        mesh.addBlob(center: bowl + y * 0.07, radii: SIMD3(0.06, 0.035, 0.06), color: SIMD3(0.96, 0.94, 0.86), detail: 0, jitter: 0.05, dice: &dice)
        for side: Float in [-1, 1] {
            let seat = home + SIMD3(side * 0.62, 0.2, 0.9)
            mesh.addBox(center: seat + y * 0.08 - y * 0.2, half: SIMD3(0.14, 0.14, 0.14), color: stone * 0.85, dice: &dice)
            mesh.smoothing = 1.0
            mesh.addLoft([ring(seat + y * 0.02, x * 0.09, z * 0.11, sides: 6), ring(seat + SIMD3(0, 0.2, 0.02), x * 0.065, z * 0.075, sides: 6),
                          ring(seat + SIMD3(0, 0.32, 0.04), x * 0.04, z * 0.04, sides: 6)], color: stone * 1.1, dice: &dice)
            mesh.addBlob(center: seat + SIMD3(0, 0.37, 0.07), radii: SIMD3(0.055, 0.05, 0.075), color: stone * 1.1, detail: 0, jitter: 0.04, dice: &dice)
            mesh.smoothing = 0
            for ear: Float in [-1, 1] {
                mesh.addLoft([ring(seat + SIMD3(ear * 0.035, 0.4, 0.05), x * 0.018, z * 0.018, sides: 3), ring(seat + SIMD3(ear * 0.04, 0.47, 0.05), .zero, .zero, sides: 3)],
                             color: stone * 1.1, caps: false, dice: &dice)
            }
            mesh.addFin([seat + SIMD3(-0.05, 0.3, 0.085), seat + SIMD3(0.05, 0.3, 0.085), seat + SIMD3(0.03, 0.22, 0.09), seat + SIMD3(-0.03, 0.22, 0.09)], color: red)
        }

        // The stone lantern beside the path: a foot, a post, a table, a
        // fire box with a light in it, and a broad cap with a knob on top.
        let lantern = SIMD3<Float>(1.05, 0, 0.75)
        mesh.addLoft([ring(lantern, x * 0.24, z * 0.24, sides: 6), ring(lantern + y * 0.1, x * 0.2, z * 0.2, sides: 6)], color: stone * 0.9, dice: &dice)
        mesh.addLoft([ring(lantern + y * 0.1, x * 0.09, z * 0.09, sides: 6), ring(lantern + y * 0.62, x * 0.075, z * 0.075, sides: 6)], color: stone, dice: &dice)
        mesh.addLoft([ring(lantern + y * 0.62, x * 0.1, z * 0.1, sides: 6), ring(lantern + y * 0.72, x * 0.21, z * 0.21, sides: 6),
                      ring(lantern + y * 0.76, x * 0.21, z * 0.21, sides: 6)], color: stone * 0.95, dice: &dice)
        for (i, j) in [(Float(-1), Float(-1)), (1, -1), (-1, 1), (1, 1)] {
            mesh.addBox(center: lantern + SIMD3(i * 0.11, 0.88, j * 0.11), half: SIMD3(0.025, 0.12, 0.025), color: stone, dice: &dice)
        }
        mesh.glow = 1
        mesh.addBox(center: lantern + y * 0.88, half: SIMD3(0.085, 0.1, 0.085), color: SIMD3(1.0, 0.80, 0.42), dice: &dice)
        mesh.glow = 0
        mesh.addLoft([ring(lantern + y * 1.0, x * 0.34, z * 0.34, sides: 6), ring(lantern + y * 1.05, x * 0.3, z * 0.3, sides: 6),
                      ring(lantern + y * 1.2, x * 0.07, z * 0.07, sides: 6)], color: simd_mix(stone, mossy, SIMD3(repeating: 0.5)), variation: 0.08, dice: &dice)
        mesh.addBlob(center: lantern + y * 1.25, radii: SIMD3(0.06, 0.07, 0.06), color: stone, detail: 0, jitter: 0.05, dice: &dice)
        let light = lantern + y * 0.9

        // The standing stones: a ring of them, leaning, each capped with moss, with a gap where the path comes in.
        for index in 0..<9 where index != 2 && index != 1 {
            let angle = Float(index) / 9 * 2 * .pi + 0.2, far = 3.35 + 0.2 * dice.roll()
            let foot = SIMD3(cos(angle) * far, -0.05, sin(angle) * far)
            let tall = 1.15 + 0.45 * abs(dice.roll()), wide = 0.24 + 0.06 * dice.roll()
            let lean = SIMD3(0.12 * dice.roll(), 0, 0.12 * dice.roll())
            let turn = dice.roll() * 3
            let u = SIMD3(cos(turn), 0, sin(turn)), v = SIMD3(-sin(turn), 0, cos(turn))
            mesh.addLoft([ring(foot, u * wide * 1.15, v * wide * 0.8, sides: 5), ring(foot + y * tall * 0.55 + lean * 0.5, u * wide, v * wide * 0.7, sides: 5, phase: 0.15),
                          ring(foot + y * tall * 0.88 + lean, u * wide * 0.8, v * wide * 0.55, sides: 5, phase: 0.3)],
                         color: stone * (0.9 + 0.08 * dice.roll()), caps: false, variation: 0.1, dice: &dice)
            mesh.addLoft([ring(foot + y * tall * 0.88 + lean, u * wide * 0.8, v * wide * 0.55, sides: 5, phase: 0.3),
                          ring(foot + y * tall + lean * 1.1, u * wide * 0.45, v * wide * 0.3, sides: 5, phase: 0.4)],
                         color: mossy * 0.95, variation: 0.1, dice: &dice)
        }
        mesh.addRock(at: SIMD3(-1.7, 0.08, 1.2), size: 0.28, color: stone * 0.9, dice: &dice)
        mesh.addRock(at: SIMD3(2.0, 0.05, -1.4), size: 0.2, color: stone * 0.9, dice: &dice)

        // The trees round the clearing: big ones behind and to the sides,
        // covered coarsely, and none in front where the camera looks in.
        let trees: [(angle: Float, far: Float, tall: Float, fir: Bool)] = [
            (2.45, 5.6, 5.6, true), (2.9, 4.9, 5.0, false), (3.35, 5.7, 6.2, true), (3.75, 5.0, 5.2, false),
            (4.2, 5.6, 6.0, true), (4.65, 4.9, 4.8, false), (5.1, 5.7, 5.8, true), (5.55, 5.1, 4.4, false), (6.0, 5.9, 4.6, true),
            (2.2, 6.3, 5.4, false), (3.1, 6.3, 6.6, false), (4.4, 6.4, 6.8, false), (5.85, 6.4, 5.2, false),
        ]
        for tree in trees {
            let at = SIMD3(cos(tree.angle) * tree.far, 0, sin(tree.angle) * tree.far)
            mesh.grain = tree.far > 5.5 ? 4 : 3
            if tree.fir {
                mesh.addConifer(at: at, tall: tree.tall, color: SIMD3(0.14, 0.34, 0.22) * (1 + 0.1 * dice.roll()), dice: &dice)
            } else {
                mesh.addBroadleaf(at: at, tall: tree.tall, color: SIMD3(0.24, 0.52, 0.24) * (1 + 0.12 * dice.roll()), dice: &dice)
            }
        }
        mesh.grain = 1

        // Ferns: fronds arching out from a crown, mostly near the stones and the trees.
        func fern(_ at: SIMD3<Float>, size: Float) {
            let fronds = 7
            for frond in 0..<fronds {
                let angle = Float(frond) / Float(fronds) * 2 * .pi + dice.roll() * 0.4
                let out = SIMD3(cos(angle), 0, sin(angle)), side = SIMD3(-sin(angle), 0, cos(angle))
                let knee = at + out * size * 0.5 + y * size * (0.55 + 0.1 * dice.roll()), tip = at + out * size * 1.05 + y * size * 0.25
                let green = SIMD3<Float>(0.22, 0.52, 0.22) * (1 + 0.15 * dice.roll())
                mesh.addFin([at + side * size * 0.03, knee + side * size * 0.13, knee - side * size * 0.13, at - side * size * 0.03], color: green)
                mesh.addFin([knee + side * size * 0.13, tip, knee - side * size * 0.13], color: green * 1.12)
            }
        }
        for _ in 0..<26 {
            let angle = dice.roll() * .pi, far = 2.6 + 2.6 * abs(dice.roll())
            let at = SIMD3(cos(angle) * far, 0, sin(angle) * far)
            if abs(at.x) < 0.6 && at.z > 0 { continue }
            fern(at, size: 0.3 + 0.14 * abs(dice.roll()))
        }
        fern(SIMD3(-0.95, 0, -1.3), size: 0.34)
        fern(SIMD3(1.45, 0, 0.45), size: 0.28)

        // Flowers in small drifts: a stalk and a bright head.
        let petals: [SIMD3<Float>] = [SIMD3(0.96, 0.92, 0.98), SIMD3(0.70, 0.52, 0.95), SIMD3(0.98, 0.80, 0.30), SIMD3(0.98, 0.55, 0.70)]
        for drift in 0..<11 {
            let angle = dice.roll() * .pi, far = 0.9 + 3.4 * abs(dice.roll())
            let centre = SIMD3(cos(angle) * far, 0, sin(angle) * far)
            if abs(centre.x) < 0.5 { continue }
            for _ in 0..<6 {
                let at = centre + SIMD3(0.3 * dice.roll(), 0, 0.3 * dice.roll())
                let tall = 0.12 + 0.07 * abs(dice.roll())
                mesh.addLoft([ring(at, x * 0.008, z * 0.008, sides: 3), ring(at + y * tall, x * 0.006, z * 0.006, sides: 3)],
                             color: SIMD3(0.30, 0.55, 0.25), caps: false, dice: &dice)
                mesh.addBlob(center: at + y * tall, radii: SIMD3(0.035, 0.022, 0.035), color: petals[drift % petals.count], detail: 0, jitter: 0.15, dice: &dice)
            }
        }

        // Fireflies: a dozen sparks, three to a bone, each bone drifting on its own slow round.
        var swarmCentres: [SIMD3<Float>] = []
        mesh.glow = 1
        for swarm in 0..<swarms {
            let centre = [SIMD3<Float>(1.5, 0.75, 1.5), SIMD3(-1.5, 0.9, 0.6), SIMD3(0.9, 1.2, -1.0), SIMD3(-0.8, 0.6, 2.4)][swarm]
            swarmCentres.append(centre)
            for _ in 0..<3 {
                let at = centre + SIMD3(0.55 * dice.roll(), 0.35 * dice.roll(), 0.55 * dice.roll())
                mesh.addBlob(center: at, radii: SIMD3(repeating: 0.032), color: SIMD3(0.92, 1.0, 0.45), detail: 0, jitter: 0.05, dice: &dice, skin: rigid(1 + swarm))
            }
        }
        mesh.glow = 0

        /// Where each swarm has drifted to.
        func drift(_ swarm: Int, _ time: Float) -> SIMD3<Float> {
            let s = Float(swarm)
            return SIMD3(0.45 * sin(time * 0.55 + s * 1.9), 0.18 * sin(time * 0.8 + s * 2.7), 0.45 * cos(time * 0.43 + s * 1.3) - 0.45 * cos(s * 1.3))
        }
        var model = BoundModel(mesh: mesh, spacing: LowPoly.spacing)
        model.doubleSided = true        // fern fronds, doors and streamers are sheets
        model.framing = (SIMD3(0, 1.0, 0.3), 3.9)
        var demo = DemoModel(name: "shrine", model: model, isAnimated: true, pose: { time in
            var bones = [simd_float4x4](repeating: matrix_identity_float4x4, count: 1 + swarms)
            guard let time else { return bones }
            for swarm in 0..<swarms { bones[1 + swarm] = .translation(drift(swarm, time)) }
            return bones
        })
        demo.lamps = { time in
            // The lantern burns steadily with the faintest waver; each swarm of fireflies sheds a little green light.
            let waver = time.map { 0.95 + 0.05 * sin($0 * 5) } ?? 1
            var lamps = [Lamp(kind: .point, position: light, color: SIMD3(1.0, 0.76, 0.42) * 1.3 * waver, range: 3.2, absolute: true)]
            for swarm in 0..<swarms {
                lamps.append(Lamp(kind: .point, position: swarmCentres[swarm] + (time.map { drift(swarm, $0) } ?? .zero),
                                  color: SIMD3(0.75, 1.0, 0.4) * 0.35, range: 1.3, absolute: true))
            }
            return lamps
        }
        return demo
    }
}

fileprivate extension SkinnedMesh {
    /// A round bar from one point to another, tapering.
    mutating func addShrineTube(from: SIMD3<Float>, to: SIMD3<Float>, wide: Float, narrow: Float, sides: Int = 6, color: SIMD3<Float>,
                                dice: inout Dice, skin: Skin = rigid(0)) {
        let along = simd_normalize(to - from)
        let u = simd_normalize(simd_cross(along, abs(along.y) > 0.9 ? SIMD3(1, 0, 0) : SIMD3(0, 1, 0))), v = simd_cross(along, u)
        addLoft([ring(from, u * wide, v * wide, sides: sides), ring(to, u * narrow, v * narrow, sides: sides)], color: color, dice: &dice, skin: skin)
    }
}
