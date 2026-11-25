import Foundation
import simd

extension SceneDefaults {
    static let props = "--lit --shadows --sky --clouds 0.3 --horizon-bands 3 --ambient 0.32 --ao 0.5 --contact-shadows 0.5 --bloom 0.4 --bloom-threshold 0.7"
}

/// Things an adventurer can use, in a row on a strip of stone floor, each
/// going through its action on a loop of eight seconds: a pressure plate
/// sinks, and a treasure chest opens on its gold; a lever is thrown, and a
/// door in a stone wall swings open; then each goes back. A signpost stands
/// at the end.
extension LowPoly {
    static func props() -> DemoModel {
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        let ground = 0, lid = 1, door = 2, lever = 3, plate = 4, flame = 5
        let boneCount = 6
        var mesh = SkinnedMesh()
        mesh.boneCount = boneCount
        var dice = Dice(2024)
        let wood = SIMD3<Float>(0.50, 0.34, 0.20), iron = SIMD3<Float>(0.24, 0.24, 0.27), stone = SIMD3<Float>(0.60, 0.59, 0.57), gold = SIMD3<Float>(1.0, 0.78, 0.22)
        let brass = SIMD3<Float>(0.80, 0.62, 0.22)

        // The floor: a slab, flagged, with moss between some of the stones, and a few weeds at its edge.
        mesh.grain = 2
        mesh.addBox(center: SIMD3(0, -0.14, -0.05), half: SIMD3(3.45, 0.14, 1.45), color: stone * 0.62, dice: &dice)
        mesh.grain = 1
        mesh.addFlagstones(corner: SIMD3(-3.4, 0, -1.45), across: 17, deep: 7, size: 0.4, stone, stone * 0.9, mossy: 0.07, dice: &dice)
        for _ in 0..<14 {
            let at = SIMD3(3.3 * dice.roll(), 0, 1.3 + 0.05 * dice.roll())
            for _ in 0..<3 {
                let lean = SIMD3(0.07 * dice.roll(), 0, 0.05 * abs(dice.roll()))
                mesh.addLoft([ring(at + lean * 0.5, x * 0.018, z * 0.018, sides: 3), ring(at + lean * 2 + y * (0.12 + 0.06 * dice.roll()), .zero, .zero, sides: 3)],
                             color: SIMD3(0.38, 0.58, 0.28), caps: false, variation: 0.2, dice: &dice)
            }
        }

        // 1. The treasure chest. Its body is open at the top and heaped with
        // gold; its lid is a hollow half barrel, hinged along the back.
        let chest = SIMD3<Float>(-2.45, 0, 0.15), wide: Float = 0.48, deep: Float = 0.3, tall: Float = 0.42
        // Walls with thickness, so the inside shows when the lid is up.
        for (center, half) in [(SIMD3<Float>(0, tall / 2, deep - 0.025), SIMD3<Float>(wide, tall / 2, 0.025)), (SIMD3(0, tall / 2, -deep + 0.025), SIMD3(wide, tall / 2, 0.025)),
                               (SIMD3(wide - 0.025, tall / 2, 0), SIMD3(0.025, tall / 2, deep - 0.05)), (SIMD3(-wide + 0.025, tall / 2, 0), SIMD3(0.025, tall / 2, deep - 0.05)),
                               (SIMD3(0, 0.03, 0), SIMD3(wide - 0.05, 0.03, deep - 0.05))] {
            mesh.addBox(center: chest + center, half: half, color: wood, dice: &dice)
        }
        for band: Float in [-0.3, 0.3] {
            mesh.addBox(center: chest + SIMD3(band, tall / 2, 0), half: SIMD3(0.035, tall / 2 + 0.004, deep + 0.008), color: iron, dice: &dice)
        }
        for corner in [SIMD3<Float>(-1, 0, -1), SIMD3(1, 0, -1), SIMD3(-1, 0, 1), SIMD3(1, 0, 1)] {
            mesh.addBox(center: chest + corner * SIMD3(wide - 0.02, 0, deep - 0.02) + y * 0.03, half: SIMD3(0.04, 0.035, 0.04), color: iron, dice: &dice)
        }
        mesh.addBox(center: chest + SIMD3(0, tall - 0.09, deep + 0.008), half: SIMD3(0.06, 0.07, 0.01), color: brass, dice: &dice)
        mesh.addBox(center: chest + SIMD3(0, tall - 0.1, deep + 0.02), half: SIMD3(0.015, 0.025, 0.004), color: iron * 0.5, dice: &dice)
        // The gold: a heap of it, coins on top, a cup and a couple of gems. It glows.
        mesh.glow = 0.55
        mesh.addBlob(center: chest + y * (tall - 0.06), radii: SIMD3(wide - 0.07, 0.13, deep - 0.07), color: gold, detail: 2, jitter: 0.12, variation: 0.22, dice: &dice)
        for _ in 0..<16 {
            let at = chest + SIMD3((wide - 0.14) * dice.roll(), tall + 0.035 + 0.02 * dice.roll(), (deep - 0.12) * dice.roll())
            let tip = simd_normalize(SIMD3(0.5 * dice.roll(), 1, 0.5 * dice.roll())), flat = simd_normalize(simd_cross(tip, x))
            mesh.addLoft([ring(at, flat * 0.04, simd_cross(tip, flat) * 0.04, sides: 6), ring(at + tip * 0.012, flat * 0.04, simd_cross(tip, flat) * 0.04, sides: 6)],
                         color: gold * 1.05, variation: 0.15, dice: &dice)
        }
        mesh.addBlob(center: chest + SIMD3(-0.2, tall + 0.07, 0.03), radii: SIMD3(0.04, 0.05, 0.04), color: SIMD3(0.9, 0.15, 0.25), detail: 0, jitter: 0.1, dice: &dice)
        mesh.addBlob(center: chest + SIMD3(0.24, tall + 0.06, -0.06), radii: SIMD3(0.035, 0.045, 0.035), color: SIMD3(0.2, 0.75, 0.5), detail: 0, jitter: 0.1, dice: &dice)
        mesh.glow = 0
        // The lid: staves bent over in an arch, closed at each end, banded with iron like the body.
        let hinge = chest + SIMD3(0, tall + 0.005, -deep)
        let arch = { (across: Float, out: Float) -> [SIMD3<Float>] in
            (0...6).map { step in
                let angle = Float.pi * Float(step) / 6
                return chest + SIMD3(across, tall + 0.008 + (0.2 + out) * sin(angle), (deep + out) * cos(angle))
            }
        }
        let near = arch(-wide, 0), far = arch(wide, 0)
        for step in 0..<6 {
            let shade = 1 + 0.1 * dice.roll()
            mesh.addFin([near[step], near[step + 1], far[step + 1], far[step]], color: wood * shade, skin: rigid(lid))
        }
        mesh.addFin(near, color: wood * 0.9, skin: rigid(lid))
        mesh.addFin(far, color: wood * 0.9, skin: rigid(lid))
        for band: Float in [-0.3, 0.3] {
            let inner = arch(band - 0.035, 0.008), outer = arch(band + 0.035, 0.008)
            for step in 0..<6 {
                mesh.addFin([inner[step], inner[step + 1], outer[step + 1], outer[step]], color: iron, skin: rigid(lid))
            }
        }
        mesh.addBox(center: chest + SIMD3(0, tall + 0.04, deep + 0.012), half: SIMD3(0.045, 0.035, 0.01), color: brass, dice: &dice, skin: rigid(lid))

        // 2. The door, in a stretch of stone wall: boards on two iron straps, with a ring to pull, hinged on its left.
        let front: Float = -0.85, back: Float = -1.2, high: Float = 2.15, sill: Float = 1.76
        let jambs: (left: Float, right: Float) = (-0.95, 0.05)
        for (from, to, low, top) in [(Float(-1.75), jambs.left, Float(0), high), (jambs.right, 0.95, 0, high), (jambs.left, jambs.right, sill, high)] {
            mesh.addBox(center: SIMD3((from + to) / 2, (low + top) / 2, (front + back) / 2), half: SIMD3((to - from) / 2, (top - low) / 2, (front - back) / 2 - 0.006),
                        color: stone * 0.55, dice: &dice)
            let inside = SIMD3((from + to) / 2, (low + top) / 2, (front + back) / 2)
            mesh.addBricks(origin: SIMD3(from, low, front), u: x * (to - from), v: y * (top - low), inside: inside, color: stone * 0.95, course: 0.22, length: 0.45, dice: &dice)
            mesh.addBricks(origin: SIMD3(from, low, back), u: x * (to - from), v: y * (top - low), inside: inside, color: stone * 0.9, course: 0.22, length: 0.45, dice: &dice)
        }
        // Capstones along the top, and dressed stones round the doorway.
        for step in 0..<6 {
            let from = -1.78 + 0.46 * Float(step)
            mesh.addBox(center: SIMD3(from + 0.22, high + 0.05, (front + back) / 2), half: SIMD3(0.215, 0.05, (front - back) / 2 + 0.03), color: stone * (1 + 0.06 * dice.roll()),
                        dice: &dice)
        }
        for side in [jambs.left - 0.07, jambs.right + 0.07] {
            mesh.addBox(center: SIMD3(side, sill / 2, front + 0.015), half: SIMD3(0.07, sill / 2, 0.03), color: stone * 1.08, dice: &dice)
        }
        mesh.addBox(center: SIMD3((jambs.left + jambs.right) / 2, sill + 0.08, front + 0.015), half: SIMD3((jambs.right - jambs.left) / 2 + 0.14, 0.08, 0.03), color: stone * 1.08, dice: &dice)
        mesh.addBox(center: SIMD3((jambs.left + jambs.right) / 2, 0.02, (front + back) / 2), half: SIMD3((jambs.right - jambs.left) / 2, 0.02, (front - back) / 2), color: stone * 0.8, dice: &dice)
        let hinges = SIMD3<Float>(jambs.left + 0.02, 0, front - 0.06)
        let boards = 5, leaf = jambs.right - jambs.left - 0.04
        for board in 0..<boards {
            let from = hinges.x + leaf * Float(board) / Float(boards), to = hinges.x + leaf * Float(board + 1) / Float(boards)
            mesh.addBox(center: SIMD3((from + to) / 2, 0.04 + (sill - 0.06) / 2, hinges.z), half: SIMD3((to - from) / 2 - 0.004, (sill - 0.06) / 2, 0.03), color: wood * (1 + 0.1 * dice.roll()),
                        dice: &dice, skin: rigid(door))
        }
        for strap: Float in [0.4, 1.4] {
            for face: Float in [-1, 1] {
                mesh.addBox(center: SIMD3(hinges.x + leaf * 0.42, strap, hinges.z + 0.034 * face), half: SIMD3(leaf * 0.42, 0.04, 0.006), color: iron, dice: &dice, skin: rigid(door))
            }
            mesh.addBox(center: SIMD3(hinges.x - 0.005, strap, hinges.z + 0.045), half: SIMD3(0.025, 0.06, 0.02), color: iron * 0.8, dice: &dice)
        }
        for face: Float in [-1, 1] {
            let ringAt = SIMD3(hinges.x + leaf * 0.86, 0.92, hinges.z + 0.05 * face)
            mesh.addBox(center: ringAt + y * 0.07, half: SIMD3(0.025, 0.025, 0.012), color: iron, dice: &dice, skin: rigid(door))
            for step in 0..<8 {
                let a = Float(step) / 8 * 2 * .pi, b = Float(step + 1) / 8 * 2 * .pi
                let from = ringAt + SIMD3(cos(a), sin(a), 0) * 0.065, to = ringAt + SIMD3(cos(b), sin(b), 0) * 0.065
                mesh.addLoft([ring(from, z * 0.012, SIMD3(cos(a), sin(a), 0) * 0.012, sides: 4), ring(to, z * 0.012, SIMD3(cos(b), sin(b), 0) * 0.012, sides: 4)], color: brass,
                             caps: false, dice: &dice, skin: rigid(door))
            }
        }
        // A torch on the wall beside it.
        let torch = mesh.addTorch(at: SIMD3(0.52, 1.3, front), out: z, dice: &dice, flameSkin: rigid(flame))
        let flameRoot = SIMD3<Float>(0.52, 1.5, front + 0.2)

        // 3. The lever: an iron arm with a red grip, in a slotted stone base; it is thrown from one side to the other.
        let base = SIMD3<Float>(1.45, 0, 0.25), pivot = base + y * 0.16
        mesh.addLoft([ring(base, x * 0.42, z * 0.3, sides: 4, phase: 0.5), ring(base + y * 0.14, x * 0.36, z * 0.24, sides: 4, phase: 0.5)], color: stone * 0.8, dice: &dice)
        for side: Float in [-1, 1] {
            mesh.addBox(center: base + SIMD3(0, 0.2, 0.07 * side), half: SIMD3(0.2, 0.065, 0.03), color: iron, dice: &dice)
            mesh.addBox(center: pivot + z * 0.105 * side, half: SIMD3(0.03, 0.03, 0.012), color: brass, dice: &dice)
        }
        mesh.addBox(center: base + SIMD3(0, 0.143, 0), half: SIMD3(0.2, 0.004, 0.04), color: iron * 0.4, dice: &dice)
        mesh.addLoft([ring(pivot - y * 0.02, x * 0.03, z * 0.03, sides: 6), ring(pivot + y * 0.62, x * 0.022, z * 0.022, sides: 6)], color: iron * 1.5, dice: &dice, skin: rigid(lever))
        mesh.smoothing = 1.1
        mesh.addBlob(center: pivot + y * 0.68, radii: SIMD3(0.065, 0.075, 0.065), color: SIMD3(0.82, 0.16, 0.14), detail: 1, jitter: 0.03, dice: &dice, skin: rigid(lever))
        mesh.smoothing = 0

        // 4. The pressure plate: a slab with a brass rune, in a stone surround it sinks into.
        let pad = SIMD3<Float>(2.6, 0, 0.55), size: Float = 0.42
        for (center, half) in [(SIMD3<Float>(0, 0.03, size + 0.06), SIMD3<Float>(size + 0.12, 0.03, 0.06)), (SIMD3(0, 0.03, -size - 0.06), SIMD3(size + 0.12, 0.03, 0.06)),
                               (SIMD3(size + 0.06, 0.03, 0), SIMD3(0.06, 0.03, size)), (SIMD3(-size - 0.06, 0.03, 0), SIMD3(0.06, 0.03, size))] {
            mesh.addBox(center: pad + center, half: half, color: stone * 0.72, dice: &dice)
        }
        mesh.addBox(center: pad + y * 0.008, half: SIMD3(size, 0.004, size), color: stone * 0.3, dice: &dice)
        mesh.addBox(center: pad + y * 0.045, half: SIMD3(size - 0.012, 0.05, size - 0.012), color: stone * 1.08, dice: &dice, skin: rigid(plate))
        for (center, half) in [(SIMD3<Float>(0, 0, 0), SIMD3<Float>(0.03, 0, 0.24)), (SIMD3(0, 0, 0.12), SIMD3(0.16, 0, 0.03)), (SIMD3(0.1, 0, -0.14), SIMD3(0.1, 0, 0.03))] {
            mesh.addBox(center: pad + center + y * 0.097, half: half + y * 0.004, color: brass, dice: &dice, skin: rigid(plate))
        }

        // 5. The signpost: a post in a heap of stones, with two boards pointing different ways.
        let post = SIMD3<Float>(2.75, 0, -0.75)
        mesh.addLoft([ring(post, x * 0.06, z * 0.06, sides: 6), ring(post + y * 1.85, x * 0.05, z * 0.05, sides: 6), ring(post + y * 1.93, .zero, .zero, sides: 6)], color: wood * 0.85,
                     variation: 0.1, dice: &dice)
        for (at, size) in [(SIMD3<Float>(0.14, 0.04, 0.08), Float(0.12)), (SIMD3(-0.13, 0.03, 0.05), 0.1), (SIMD3(0.02, 0.03, -0.14), 0.11)] {
            mesh.addRock(at: post + at, size: size, color: stone * 0.9, dice: &dice)
        }
        for (height, way, long, color) in [(Float(1.55), simd_normalize(SIMD3<Float>(-1, 0, 0.35)), Float(0.85), wood * 1.15), (1.2, simd_normalize(SIMD3(0.8, 0, 0.6)), 0.7, wood)] {
            let face = simd_normalize(simd_cross(way, y)), from = post + y * height - way * 0.15 + face * 0.065
            // A board with a pointed end, with thickness, and a painted line for its lettering.
            let outline = [from - y * 0.12, from + way * long - y * 0.12, from + way * (long + 0.16), from + way * long + y * 0.12, from + y * 0.12]
            mesh.addLoft([outline.map { $0 - face * 0.02 }, outline.map { $0 + face * 0.02 }], color: color, variation: 0.08, dice: &dice)
            for paint: Float in [-1, 1] {
                mesh.addBox(center: from + way * (long * 0.5 + 0.06) + face * 0.022 * paint, half: abs(way) * (long * 0.3) + SIMD3(0.004, 0.025, 0.004), color: SIMD3(0.16, 0.12, 0.10), dice: &dice)
            }
        }

        /// How far through the eight seconds each thing is in its action, 0 (at rest) to 1 (done).
        func progress(_ time: Float) -> (plate: Float, chest: Float, lever: Float, door: Float) {
            let turn = time.truncatingRemainder(dividingBy: 8)
            let ease = { (from: Float, to: Float) -> Float in
                let share = min(max((turn - from) / (to - from), 0), 1)
                return share * share * (3 - 2 * share)
            }
            return (ease(0.4, 0.7) - ease(4.4, 4.8), ease(0.9, 1.9) - ease(4.9, 5.6), ease(2.4, 2.75) - ease(6.0, 6.35), ease(2.8, 4.0) - ease(6.4, 7.5))
        }

        var model = BoundModel(mesh: mesh, spacing: LowPoly.spacing * 0.75, reach: 1.1)
        model.doubleSided = true
        model.framing = (SIMD3(0, 0.7, -0.1), 2.8)
        var demo = DemoModel(name: "props", model: model, isAnimated: true) { time in
            var bones = [simd_float4x4](repeating: matrix_identity_float4x4, count: boneCount)
            guard let time else { return bones }
            let now = progress(time)
            // The lid swings up and back past upright, and bounces a little as it gets there.
            let bounce = 0.05 * sin(now.chest * .pi * 3) * now.chest * (1 - now.chest) * 4
            bones[lid] = .turn(-(1.85 * now.chest + bounce), about: x, through: hinge)
            bones[door] = .turn(-1.75 * now.door, about: y, through: hinges)
            bones[lever] = .turn(0.75 - 1.5 * now.lever, about: z, through: pivot)
            bones[plate] = .translation(SIMD3(0, -0.06 * now.plate, 0))
            bones[flame] = Flame.bone(root: flameRoot, time: time)
            return bones
        }
        demo.lamps = { time in
            // The gold lights the inside of the lid and the floor in front, but only while the chest is open.
            let open = time.map { progress($0).chest } ?? 0
            return [Lamp(kind: .point, position: chest + SIMD3(0, tall + 0.3, 0.1), color: SIMD3(1.0, 0.78, 0.3) * 1.5 * open, range: 2.2, absolute: true),
                    Flame.lamp(at: torch, strength: 1.2, range: 2.5, time: time)]
        }
        return demo
    }
}
