import Foundation
import simd

extension SceneDefaults {
    static let desert = "--lit --shadows --sky --sky-colors 0.30,0.50,0.80,0.99,0.80,0.56 --sun-position 322,21 --ambient 0.42 --ao 0.5 --contact-shadows 0.4 --bounce 0.6"
}

fileprivate extension SkinnedMesh {
    /// Moves everything added since `start` (a count of `positions` taken
    /// before it was added): for parts that are easier to model upright and
    /// then lay down, lean or enlarge.
    mutating func place(from start: Int, _ matrix: simd_float4x4) {
        for index in start..<positions.count {
            let moved = matrix * SIMD4(positions[index], 1)
            positions[index] = SIMD3(moved.x, moved.y, moved.z)
        }
    }

    /// A dune: a long smooth mound with its crest pushed to one side, so one
    /// flank is gentle and the other steep. `along` is the way its crest
    /// runs, as an angle round from x.
    mutating func addDune(at: SIMD3<Float>, along: Float, long: Float, wide: Float, high: Float, slip: Float = 0.45,
                          color: SIMD3<Float>, dice: inout Dice) {
        let u = SIMD3(cos(along), 0, sin(along)), v = SIMD3(-sin(along), 0, cos(along)), y = SIMD3<Float>(0, 1, 0)
        let levels: [(size: Float, height: Float)] = [(1, -0.1), (0.8, 0.22), (0.58, 0.52), (0.36, 0.8), (0.16, 0.96)]
        var rings = levels.map { level in
            ring(at + y * high * level.height + v * wide * slip * (1 - level.size), u * long * level.size, v * wide * level.size, sides: 14)
        }
        // The crest: a line, not a point.
        rings.append(ring(at + y * high + v * wide * slip, u * long * 0.1, v * 0.01, sides: 14))
        addLoft(rings, color: color, caps: false, variation: 0.035, dice: &dice)
    }
}

/// A ruin in the desert: dunes all round, and between them a paved floor
/// showing through the sand, cracked; columns half buried, one fallen in
/// drums; the head of a colossal statue lying on its cheek and one of its
/// hands reaching out of the sand; an obelisk still standing, a little out of
/// true; two palms by a dry well, and the bleached bones of some beast. The
/// sun is low, and everything throws a long shadow.
extension LowPoly {
    static func desert() -> DemoModel {
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        // Bones: 0 stands still; 1 and 2 are the crowns of the palms.
        var mesh = SkinnedMesh()
        mesh.boneCount = 3
        var dice = Dice(307)
        let sand = SIMD3<Float>(0.90, 0.74, 0.48), paleSand = SIMD3<Float>(0.94, 0.80, 0.56)
        let stone = SIMD3<Float>(0.84, 0.72, 0.54), wornStone = SIMD3<Float>(0.74, 0.62, 0.46), darkStone = SIMD3<Float>(0.50, 0.40, 0.30)
        let haze = SIMD3<Float>(0.99, 0.82, 0.60)                // what the sand fades to far off: the sky at the horizon
        let paving = SIMD3<Float>(0.80, 0.77, 0.72), darkPaving = SIMD3<Float>(0.64, 0.52, 0.44)
        let bone = SIMD3<Float>(0.95, 0.92, 0.84), wood = SIMD3<Float>(0.46, 0.33, 0.21)
        let below = SIMD3<Float>(0, -100, 0)

        // The sand: flat where the ruin stands, and on out of sight, coarser
        // the farther off it lies. (The sky's own ground is dark earth, so
        // the sand has to reach the horizon itself.)
        mesh.smoothing = 1.2
        let reaches: [(far: Float, height: Float, grain: Float)] = [(0, 0, 3.5), (2.8, 0, 3.5), (5.6, 0, 4), (9, -0.2, 6), (14, -0.5, 8), (24, -0.7, 16), (40, -0.4, 24), (60, 0, 32)]
        for (index, pair) in zip(reaches, reaches.dropFirst()).enumerated() {
            mesh.grain = pair.1.grain
            mesh.addLoft([ring(y * pair.1.height, x * pair.1.far, z * pair.1.far, sides: 16, phase: Float(index) * 0.5),
                          ring(y * pair.0.height, x * pair.0.far, z * pair.0.far, sides: 16, phase: Float(index + 1) * 0.5)],
                         color: simd_mix(sand, haze, SIMD3(repeating: min(pair.1.far / 70, 0.6))), caps: false, variation: 0.015, dice: &dice)
        }
        // Dunes round about, the big ones behind and to the sides, so the view in stays open.
        mesh.grain = 4.5
        mesh.addDune(at: SIMD3(-1.5, 0, -7.2), along: 0.25, long: 5.5, wide: 2.6, high: 2.3, color: sand, dice: &dice)
        mesh.addDune(at: SIMD3(5.2, 0, -5.6), along: -0.5, long: 4.2, wide: 2.2, high: 1.8, color: paleSand, dice: &dice)
        mesh.addDune(at: SIMD3(-7.0, 0, -2.0), along: 1.2, long: 4.6, wide: 2.4, high: 2.0, color: paleSand, dice: &dice)
        mesh.addDune(at: SIMD3(-6.2, 0, 4.2), along: 0.7, long: 3.4, wide: 1.8, high: 1.1, color: sand, dice: &dice)
        mesh.addDune(at: SIMD3(7.6, 0, 0.2), along: 1.4, long: 3.8, wide: 2.0, high: 1.5, color: sand, dice: &dice)
        mesh.addDune(at: SIMD3(-9.5, 0, -8.0), along: 0.6, long: 5.0, wide: 2.6, high: 2.6, color: sand * 0.97, dice: &dice)
        mesh.addDune(at: SIMD3(2.5, 0, -10.5), along: -0.1, long: 6.0, wide: 2.6, high: 2.2, color: sand * 0.97, dice: &dice)
        // And a sea of great dunes far off, paler with distance, which stand up against the sky.
        for far in 0..<26 {
            let angle = Float(far) / 26 * 2 * .pi + 0.1 * dice.roll(), away = far % 2 == 0 ? 21 + 3 * abs(dice.roll()) : 34 + 6 * abs(dice.roll())
            mesh.grain = away > 30 ? 20 : 12
            mesh.addDune(at: SIMD3(cos(angle) * away, -0.6, sin(angle) * away), along: angle + .pi / 2 + 0.4 * dice.roll(), long: away * (0.4 + 0.08 * dice.roll()),
                         wide: away * 0.2, high: away * (0.13 + 0.04 * dice.roll()),
                         color: simd_mix(sand, haze, SIMD3(repeating: away > 30 ? 0.55 : 0.3)), dice: &dice)
        }
        mesh.grain = 2
        // Drifts among the ruins, against whatever stops the wind.
        for (at, along, long, wide, high) in [(SIMD3<Float>(-1.6, 0, -1.9), Float(0.2), Float(1.5), Float(0.7), Float(0.3)), (SIMD3(2.5, 0, 0.3), 1.1, 1.0, 0.5, 0.2),
                                              (SIMD3(-2.6, 0, 1.2), 0.9, 1.3, 0.8, 0.3), (SIMD3(0.6, 0, -2.3), -0.2, 1.4, 0.6, 0.24),
                                              (SIMD3(1.0, 0, 2.9), 0.3, 1.2, 0.6, 0.16), (SIMD3(3.3, 0, -1.9), 0.9, 1.2, 0.7, 0.3)] {
            mesh.addDune(at: at, along: along, long: long, wide: wide, high: high, slip: 0.3, color: paleSand, dice: &dice)
        }
        mesh.grain = 1
        mesh.smoothing = 0

        // The paved floor: what the sand has left bare of it. Some slabs are
        // gone, and some have cracked across and lie in two pieces.
        let size: Float = 0.5, across = 10, deep = 8
        let corner = SIMD3<Float>(-2.5, 0.012, -2.0)
        for i in 0..<across {
            for j in 0..<deep {
                let low = corner + x * Float(i) * size + z * Float(j) * size
                let centre = low + SIMD3(size / 2, 0, size / 2)
                // The sand has the edges, and comes and goes towards the middle.
                let buried = simd_length(SIMD2(centre.x / 2.6, centre.z / 2.1)) + 0.28 * dice.roll()
                if buried > 0.9 { continue }
                let color = ((i + j) % 2 == 0 ? paving : darkPaving) * (1 + 0.07 * dice.roll())
                let a = low + SIMD3(0.012, 0, 0.012), b = low + SIMD3(size - 0.012, 0, 0.012)
                let c = low + SIMD3(size - 0.012, 0, size - 0.012), d = low + SIMD3(0.012, 0, size - 0.012)
                if dice.roll() > 0.45 {
                    // Cracked: the break runs from one side to the other, and a line of sand shows in it.
                    let near = 0.25 + 0.5 * abs(dice.roll()), far = 0.25 + 0.5 * abs(dice.roll()), open: Float = 0.022
                    let p = simd_mix(a, b, SIMD3(repeating: near)), q = simd_mix(d, c, SIMD3(repeating: far))
                    mesh.addFace([a, p - x * open, q - x * open, d], color: color, awayFrom: below)
                    mesh.addFace([p + x * open, b, c, q + x * open], color: color * 0.93, awayFrom: below)
                } else {
                    mesh.addFace([a, b, c, d], color: color, awayFrom: below)
                }
            }
        }

        // Columns along the back of the floor, sunk to different depths:
        // two still whole and carrying a piece of their lintel, the rest broken off short.
        let rowZ: Float = -1.75
        mesh.grain = 1.3
        mesh.addColumn(at: SIMD3(-1.5, -0.35, rowZ), tall: 3.0, radius: 0.22, color: stone, dice: &dice)
        mesh.addColumn(at: SIMD3(-0.3, -0.35, rowZ), tall: 3.0, radius: 0.22, color: stone, dice: &dice)
        mesh.addBox(center: SIMD3(-0.9, 2.99, rowZ), half: SIMD3(1.0, 0.16, 0.27), color: wornStone, dice: &dice)
        mesh.addBox(center: SIMD3(-1.2, 3.25, rowZ), half: SIMD3(0.55, 0.1, 0.23), color: stone * 0.95, dice: &dice)
        mesh.addColumn(at: SIMD3(0.9, -0.5, rowZ), tall: 1.9, radius: 0.22, color: stone, capital: false, dice: &dice)
        mesh.addColumn(at: SIMD3(-2.6, -0.6, -0.4), tall: 1.5, radius: 0.22, color: stone * 0.97, capital: false, dice: &dice)
        // One leans, with the sand up to its middle.
        var start = mesh.positions.count
        mesh.addColumn(at: SIMD3(0, -1.2, 0), tall: 2.6, radius: 0.22, color: stone * 0.96, capital: false, dice: &dice)
        mesh.place(from: start, .translation(SIMD3(2.1, 0, -0.5)) * .turn(0.2, about: SIMD3(-0.3, 0, 1), through: .zero))
        mesh.grain = 1
        // And one has fallen across the floor, in drums, with its capital beyond it.
        let lying = simd_normalize(SIMD3<Float>(1, 0, 0.3)), side = simd_cross(y, lying)
        mesh.smoothing = 1.0
        for (from, long, sunk) in [(Float(0), Float(0.75), Float(0.02)), (0.86, 0.6, 0.05), (1.6, 0.5, 0.1)] {
            let end = SIMD3<Float>(-0.5, 0.2 - sunk, 0.75) + lying * from
            mesh.addLoft([ring(end, y * 0.2, side * 0.2, sides: 10), ring(end + lying * long, y * 0.2, side * 0.2, sides: 10)],
                         color: stone * 0.95, variation: 0.06, dice: &dice)
        }
        mesh.smoothing = 0
        start = mesh.positions.count
        mesh.addBox(center: .zero, half: SIMD3(0.28, 0.1, 0.28), color: stone, dice: &dice)
        mesh.place(from: start, .translation(SIMD3(2.15, 0.12, 1.5)) * .turn(0.5, about: SIMD3(1, 0, 0.4), through: .zero))
        // Blocks that have come down with them.
        for (at, half) in [(SIMD3<Float>(0.4, 0.1, -1.2), SIMD3<Float>(0.3, 0.14, 0.2)), (SIMD3(-2.2, 0.08, -1.3), SIMD3(0.22, 0.14, 0.3)),
                           (SIMD3(1.5, 0.06, -1.1), SIMD3(0.2, 0.1, 0.16))] {
            start = mesh.positions.count
            mesh.addBox(center: .zero, half: half, color: wornStone * (1 + 0.06 * dice.roll()), dice: &dice)
            mesh.place(from: start, .translation(at) * .turn(0.3 * dice.roll(), about: y, through: .zero) * .turn(0.15, about: x + z, through: .zero))
        }

        // The colossus's head, modelled upright (its neck at the origin,
        // looking along z) and then laid on its cheek in the sand.
        start = mesh.positions.count
        mesh.grain = 1.7                // it is made small and then enlarged
        mesh.smoothing = 1.1
        mesh.addBlob(center: SIMD3(0, 0.78, 0), radii: SIMD3(0.52, 0.66, 0.58), color: stone, detail: 2, jitter: 0.015, variation: 0.03, dice: &dice)
        // The neck, broken off.
        mesh.addLoft([ring(SIMD3(0, -0.12, -0.02), x * 0.3, z * 0.28, sides: 8, phase: 0.3), ring(SIMD3(0, 0.3, 0), x * 0.3, z * 0.27, sides: 8)],
                     color: stone * 0.96, variation: 0.08, dice: &dice)
        mesh.smoothing = 0
        // The headcloth: a band across the brow, the crown of it over the
        // skull, and a striped lappet down either side of the face.
        mesh.addLoft([ring(SIMD3(0, 1.1, -0.03), x * 0.6, z * 0.66, sides: 12), ring(SIMD3(0, 1.22, -0.03), x * 0.6, z * 0.66, sides: 12)],
                     color: wornStone, variation: 0.04, dice: &dice)
        mesh.smoothing = 1.0
        mesh.addLoft([ring(SIMD3(0, 1.22, -0.03), x * 0.58, z * 0.64, sides: 12), ring(SIMD3(0, 1.42, -0.06), x * 0.46, z * 0.52, sides: 12),
                      ring(SIMD3(0, 1.54, -0.08), x * 0.2, z * 0.26, sides: 12)], color: stone * 1.03, variation: 0.03, dice: &dice)
        mesh.smoothing = 0
        for flank: Float in [-1, 1] {
            for band in 0..<7 {
                let high = 1.1 - 0.17 * Float(band + 1)
                mesh.addBox(center: SIMD3(flank * (0.56 + 0.012 * Float(band)), high + 0.085, 0.02), half: SIMD3(0.08, 0.085, 0.3 + 0.012 * Float(band)),
                            color: band % 2 == 0 ? stone : SIMD3(0.50, 0.58, 0.62), dice: &dice)
            }
            // An eye under its brow, and an ear.
            mesh.addBox(center: SIMD3(flank * 0.2, 0.9, 0.5), half: SIMD3(0.11, 0.04, 0.04), color: darkStone * 0.6, dice: &dice)
            mesh.addBox(center: SIMD3(flank * 0.21, 0.975, 0.49), half: SIMD3(0.14, 0.022, 0.06), color: stone * 0.9, dice: &dice)
            mesh.addBox(center: SIMD3(flank * 0.5, 0.8, 0.12), half: SIMD3(0.05, 0.13, 0.07), color: stone * 0.94, dice: &dice)
        }
        // The nose (its tip knocked off), the mouth, the chin, and the stump of a ceremonial beard.
        mesh.addLoft([ring(SIMD3(0, 0.96, 0.53), x * 0.06, z * 0.05, sides: 4, phase: 0.5), ring(SIMD3(0, 0.66, 0.65), x * 0.13, z * 0.12, sides: 4, phase: 0.5)],
                     color: stone * 1.02, dice: &dice)
        mesh.addBox(center: SIMD3(0, 0.52, 0.53), half: SIMD3(0.16, 0.022, 0.04), color: darkStone * 0.7, dice: &dice)
        mesh.addBox(center: SIMD3(0, 0.575, 0.53), half: SIMD3(0.14, 0.03, 0.05), color: stone * 0.97, dice: &dice)
        mesh.addBox(center: SIMD3(0, 0.46, 0.52), half: SIMD3(0.13, 0.03, 0.05), color: stone * 0.97, dice: &dice)
        mesh.addLoft([ring(SIMD3(0, 0.28, 0.45), x * 0.1, z * 0.08, sides: 4, phase: 0.5), ring(SIMD3(0, 0.0, 0.5), x * 0.085, z * 0.07, sides: 4, phase: 0.5)],
                     color: wornStone, dice: &dice)
        // On its cheek, its face turned up a little and towards the way in.
        mesh.place(from: start, .translation(SIMD3(-1.7, 0.3, 2.1)) * .turn(0.55, about: y, through: .zero) * .turn(-0.4, about: x, through: .zero)
                   * .turn(1.0, about: z, through: .zero) * .scale(SIMD3(repeating: 1.7)))

        // One of its hands, modelled palm up (fingers along z) and then stood
        // in the sand on its forearm, its fingers curled at the sky.
        start = mesh.positions.count
        mesh.grain = 1.35
        mesh.addBox(center: SIMD3(0, 0, 0), half: SIMD3(0.31, 0.09, 0.32), color: stone, dice: &dice)
        mesh.smoothing = 1.0
        mesh.addLoft([ring(SIMD3(0, -0.02, -0.3), x * 0.26, y * 0.11, sides: 8), ring(SIMD3(0, -0.02, -1.1), x * 0.23, y * 0.12, sides: 8, phase: 0.4)],
                     color: stone * 0.96, variation: 0.07, dice: &dice)
        func finger(_ joints: [SIMD3<Float>], thick: Float) {
            for (index, pair) in zip(joints, joints.dropFirst()).enumerated() {
                let along = simd_normalize(pair.1 - pair.0)
                let u = simd_normalize(simd_cross(along, abs(along.x) > 0.9 ? y : x)), v = simd_cross(along, u)
                let wide = thick * (1 - 0.12 * Float(index))
                mesh.addLoft([ring(pair.0, u * wide, v * wide, sides: 6), ring(pair.1, u * wide * 0.9, v * wide * 0.9, sides: 6)],
                             color: stone * (1 - 0.03 * Float(index)), variation: 0.06, dice: &dice)
            }
        }
        for (index, across) in [Float(-0.225), -0.075, 0.075, 0.225].enumerated() {
            let reach: Float = [0.85, 1.0, 0.95, 0.75][index]
            let root = SIMD3<Float>(across, 0, 0.3)
            finger([root, root + SIMD3(0, 0.1, 0.3) * reach, root + SIMD3(0, 0.34, 0.47) * reach, root + SIMD3(0, 0.55, 0.42) * reach], thick: 0.072)
        }
        finger([SIMD3(0.28, 0, -0.12), SIMD3(0.5, 0.1, 0.08), SIMD3(0.56, 0.3, 0.24)], thick: 0.08)
        mesh.smoothing = 0
        mesh.place(from: start, .translation(SIMD3(2.6, 0.75, 2.2)) * .turn(.pi + 0.75, about: y, through: .zero) * .turn(-1.0, about: x, through: .zero)
                   * .scale(SIMD3(repeating: 1.35)))

        // The obelisk: a plinth, a tapering shaft cut with signs, and a gilded point; it leans a little.
        start = mesh.positions.count
        mesh.grain = 1.4
        mesh.addBox(center: SIMD3(0, 0.1, 0), half: SIMD3(0.42, 0.22, 0.42), color: wornStone, dice: &dice)
        func shaft(_ high: Float) -> Float { 0.27 - 0.1 * (high - 0.3) / 3.3 }       // half its width at a height
        let root2 = Float(2).squareRoot()
        mesh.addLoft([ring(y * 0.3, x * shaft(0.3) * root2, z * shaft(0.3) * root2, sides: 4, phase: 0.5),
                      ring(y * 3.6, x * shaft(3.6) * root2, z * shaft(3.6) * root2, sides: 4, phase: 0.5)], color: stone, variation: 0.04, dice: &dice)
        mesh.addLoft([ring(y * 3.6, x * shaft(3.6) * root2, z * shaft(3.6) * root2, sides: 4, phase: 0.5), ring(y * 4.0, .zero, .zero, sides: 4)],
                     color: SIMD3(0.92, 0.72, 0.28), caps: false, dice: &dice)
        for row in 0..<9 {
            let high = 0.75 + 0.31 * Float(row), out = shaft(high) + 0.004
            // Each sign a different little shape, on the two faces that are seen.
            let wide = 0.05 + 0.05 * abs(dice.roll()), tall = 0.04 + 0.07 * abs(dice.roll()), off = 0.06 * dice.roll()
            mesh.addBox(center: SIMD3(off, high, out), half: SIMD3(wide, tall, 0.012), color: darkStone, dice: &dice)
            mesh.addBox(center: SIMD3(out, high, -off), half: SIMD3(0.012, tall, wide), color: darkStone, dice: &dice)
        }
        mesh.place(from: start, .translation(SIMD3(3.0, 0, -2.3)) * .turn(0.06, about: SIMD3(1, 0, -0.6), through: .zero))

        mesh.grain = 1

        // The dry well: a ring of stones with nothing in it but shadow and
        // sand, two posts and a beam over it, and a rope's end.
        let well = SIMD3<Float>(-3.1, 0, 0.9)
        let outer = ring(well, x * 0.52, z * 0.52, sides: 10), outerTop = ring(well + y * 0.5, x * 0.52, z * 0.52, sides: 10)
        let innerTop = ring(well + y * 0.5, x * 0.36, z * 0.36, sides: 10), innerLow = ring(well + y * 0.06, x * 0.36, z * 0.36, sides: 10)
        mesh.addLoft([outer, ring(well + y * 0.25, x * 0.54, z * 0.54, sides: 10, phase: 0.5), outerTop], color: wornStone, caps: false, variation: 0.14, dice: &dice)
        for index in 0..<10 {
            let next = (index + 1) % 10
            mesh.addFace([outerTop[index], outerTop[next], innerTop[next], innerTop[index]], color: stone, awayFrom: below, shade: 1 + 0.1 * dice.roll())
            let outside = well + (innerTop[index] - well - y * 0.5) * 10
            mesh.addFace([innerTop[index], innerTop[next], innerLow[next], innerLow[index]], color: darkStone * 0.8, awayFrom: outside)
        }
        mesh.addFace(innerLow, color: sand * 0.55, awayFrom: below)
        for end: Float in [-1, 1] {
            mesh.addBox(center: well + SIMD3(end * 0.62, 0.75, 0), half: SIMD3(0.05, 0.75, 0.05), color: wood, dice: &dice)
        }
        mesh.addBox(center: well + y * 1.5, half: SIMD3(0.78, 0.05, 0.06), color: wood * 0.9, dice: &dice)
        mesh.addLoft([ring(well + y * 1.45, x * 0.014, z * 0.014, sides: 4), ring(well + SIMD3(0.03, 0.85, 0), x * 0.014, z * 0.014, sides: 4)],
                     color: SIMD3(0.70, 0.60, 0.42), dice: &dice)
        // Its bucket, on its side in the sand.
        mesh.addLoft([ring(well + SIMD3(0.7, 0.13, 0.75), y * 0.13, z * 0.13, sides: 8), ring(well + SIMD3(1.0, 0.12, 0.8), y * 0.1, z * 0.1, sides: 8)],
                     color: wood * 1.15, variation: 0.12, dice: &dice)

        // Two palms by the well: a ringed trunk that bows, and a crown of
        // fronds on a bone of its own, which the wind stirs.
        var crowns: [SIMD3<Float>] = []
        func palm(_ foot: SIMD3<Float>, tall: Float, lean: SIMD3<Float>, bone crown: Int) {
            func trunk(_ t: Float) -> SIMD3<Float> { foot + y * tall * t + lean * t * t }
            let rings = 9
            mesh.smoothing = 0.8
            for index in 0..<rings {
                let from = Float(index) / Float(rings), to = Float(index + 1) / Float(rings)
                let wide = 0.13 - 0.05 * from
                // Each ring of the bark flares a little at its top.
                mesh.addLoft([ring(trunk(from), x * wide, z * wide, sides: 7, phase: Float(index) * 0.3),
                              ring(trunk(to), x * wide * 1.08, z * wide * 1.08, sides: 7, phase: Float(index) * 0.3)],
                             color: SIMD3(0.55, 0.42, 0.28) * (index % 2 == 0 ? 1 : 0.86), caps: false, variation: 0.08, dice: &dice)
            }
            mesh.smoothing = 0
            let top = trunk(1)
            crowns.append(top)
            for frond in 0..<9 {
                let angle = Float(frond) / 9 * 2 * .pi + 0.3 * dice.roll()
                let out = SIMD3(cos(angle), 0, sin(angle)), across = SIMD3(-sin(angle), 0, cos(angle))
                let long = 1.25 + 0.25 * dice.roll(), rise = 0.45 + 0.2 * dice.roll()
                // The rib rises, arches over and droops; the leaf either side of it hangs a little.
                let steps = 6
                var rib: [SIMD3<Float>] = [], width: [Float] = []
                for step in 0...steps {
                    let t = Float(step) / Float(steps)
                    rib.append(top + out * long * t + y * (rise * 2.2 * t - (rise * 2.2 + 0.55) * t * t))
                    width.append(0.2 * sin(.pi * (0.12 + 0.88 * t)) + 0.01)
                }
                let green = SIMD3<Float>(0.30, 0.50, 0.22) * (1 + 0.15 * dice.roll())
                mesh.grain = 1.5
                for step in 0..<steps {
                    for flank: Float in [-1, 1] {
                        mesh.addFin([rib[step], rib[step + 1], rib[step + 1] + across * flank * width[step + 1] - y * width[step + 1] * 0.45,
                                     rib[step] + across * flank * width[step] - y * width[step] * 0.45],
                                    color: green * (flank < 0 ? 1 : 0.9), skin: rigid(crown))
                    }
                }
                mesh.grain = 1
            }
            for nut in 0..<3 {
                let angle = Float(nut) * 2.1 + 0.5
                mesh.addBlob(center: top + SIMD3(cos(angle) * 0.12, -0.1, sin(angle) * 0.12), radii: SIMD3(repeating: 0.075), color: SIMD3(0.40, 0.28, 0.16),
                             detail: 0, jitter: 0.1, dice: &dice, skin: rigid(crown))
            }
        }
        palm(SIMD3(-3.9, -0.05, -0.1), tall: 3.3, lean: SIMD3(0.7, 0, 0.3), bone: 1)
        palm(SIMD3(-4.2, -0.05, 1.5), tall: 2.5, lean: SIMD3(-0.5, 0, 0.6), bone: 2)

        // Bleached bones: the ribs and spine of some big beast, half in the
        // sand, its horned skull, and a few long bones lying about.
        let beast = SIMD3<Float>(0.5, 0, 2.7), spine = simd_normalize(SIMD3<Float>(1, 0, -0.35)), flank = simd_cross(y, spine)
        func rod(_ points: [SIMD3<Float>], thick: Float, taper: Float = 1) {
            for (index, pair) in zip(points, points.dropFirst()).enumerated() {
                let along = simd_normalize(pair.1 - pair.0)
                let u = simd_normalize(simd_cross(along, abs(along.y) > 0.9 ? x : y)), v = simd_cross(along, u)
                let from = thick * (1 - (1 - taper) * Float(index) / Float(points.count - 1))
                let to = thick * (1 - (1 - taper) * Float(index + 1) / Float(points.count - 1))
                mesh.addLoft([ring(pair.0, u * from, v * from, sides: 5), ring(pair.1, u * to, v * to, sides: 5)], color: bone, variation: 0.05, dice: &dice)
            }
        }
        rod([beast + y * 0.3 - spine * 0.1, beast + y * 0.36 + spine * 0.5, beast + y * 0.32 + spine * 1.0, beast + y * 0.16 + spine * 1.35], thick: 0.035)
        for rib in 0..<6 {
            let at = beast + spine * (0.02 + 0.17 * Float(rib)) + y * (0.3 + 0.012 * Float(rib))
            let girth: Float = 0.3 - 0.022 * abs(Float(rib) - 2)
            for way: Float in [-1, 1] {
                rod((0...4).map { step in
                    let angle = Float(step) / 4 * 2.2
                    return at + flank * way * girth * sin(angle) - y * girth * 0.95 * (1 - cos(angle))
                }, thick: 0.02, taper: 0.6)
            }
        }
        let skull = beast - spine * 0.42 + flank * 0.12 + y * 0.1
        mesh.smoothing = 1.0
        mesh.addBlob(center: skull, radii: SIMD3(0.19, 0.1, 0.12), color: bone, detail: 1, jitter: 0.06, dice: &dice)
        mesh.addBlob(center: skull - spine * 0.2 - y * 0.02, radii: SIMD3(0.12, 0.065, 0.075), color: bone * 0.97, detail: 1, jitter: 0.06, dice: &dice)
        mesh.smoothing = 0
        for way: Float in [-1, 1] {
            mesh.addBox(center: skull + flank * way * 0.085 + y * 0.05 - spine * 0.03, half: SIMD3(0.035, 0.03, 0.035), color: SIMD3(0.2, 0.17, 0.14), dice: &dice)
            rod([skull + spine * 0.1 + flank * way * 0.08 + y * 0.05, skull + spine * 0.16 + flank * way * 0.26 + y * 0.14,
                 skull + spine * 0.08 + flank * way * 0.36 + y * 0.3], thick: 0.035, taper: 0.25)
        }
        rod([SIMD3(1.6, 0.03, 3.3), SIMD3(2.05, 0.04, 3.15)], thick: 0.03)
        rod([SIMD3(-0.4, 0.03, 3.4), SIMD3(-0.75, 0.03, 3.1)], thick: 0.028)
        // Stones in the sand.
        for _ in 0..<14 {
            let far = 2.5 + 2.2 * abs(dice.roll()), angle = dice.roll() * .pi
            mesh.addRock(at: SIMD3(cos(angle) * far, 0.02, sin(angle) * far), size: 0.07 + 0.08 * abs(dice.roll()), color: wornStone * 0.95, dice: &dice)
        }

        var model = BoundModel(mesh: mesh, spacing: LowPoly.spacing)
        model.doubleSided = true        // the fronds are sheets
        model.framing = (SIMD3(0, 1.3, 0.3), 4.6)
        var demo = DemoModel(name: "desert", model: model, isAnimated: true, pose: { time in
            var bones = [simd_float4x4](repeating: matrix_identity_float4x4, count: 3)
            guard let time else { return bones }
            // A hot, slow wind: each crown nods and turns a little about the top of its trunk.
            for (index, top) in crowns.enumerated() {
                let t = time * (0.9 + 0.2 * Float(index)) + Float(index) * 1.6
                bones[1 + index] = .turn(0.06 * sin(t) + 0.02 * sin(t * 2.7), about: SIMD3(1, 0, 0.4), through: top)
                    * .turn(0.08 * sin(t * 0.6 + 1), about: SIMD3(0, 1, 0), through: top)
            }
            return bones
        })
        demo.horizon = 16
        return demo
    }
}
