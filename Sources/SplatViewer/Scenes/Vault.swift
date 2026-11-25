import Foundation
import simd

extension SceneDefaults {
    static let vault = "--lit --sun 0 --ambient 0.16 --specular 0.9 --roughness 0.28 --clearcoat 0.4 --glass-below 0.6 --ao 0.5 --bloom 0.55 --bloom-threshold 0.6"
}

/// A treasure vault, cut away on two sides: stone walls and floor, heaps of
/// gold with coins scattered on and round them, chests (two open and full),
/// gems of glass, a crown, goblets, gold bars, a suit of armour, shields on
/// the wall and a barred door. In the middle a great gem turns over its
/// pedestal: a lamp of the scene's own that pulses softly. Two torches on the
/// walls flicker.
extension LowPoly {
    static func vault() -> DemoModel {
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        let gemBone = 1, flameBone = 2
        var mesh = SkinnedMesh()
        mesh.boneCount = 4
        var dice = Dice(311)
        let stone = SIMD3<Float>(0.40, 0.40, 0.45), wood = SIMD3<Float>(0.42, 0.27, 0.16), iron = SIMD3<Float>(0.16, 0.15, 0.17)
        let gold = SIMD3<Float>(0.95, 0.70, 0.18), steel = SIMD3<Float>(0.62, 0.65, 0.72)
        let jewels: [SIMD3<Float>] = [SIMD3(0.90, 0.12, 0.20), SIMD3(0.15, 0.80, 0.40), SIMD3(0.20, 0.40, 0.95), SIMD3(0.70, 0.30, 0.90), SIMD3(0.95, 0.85, 0.95)]

        // The floor: flagstones in two greys on a slab.
        let wide: Float = 2.75, deep: Float = 2.2, high: Float = 2.9
        mesh.grain = 2.5
        mesh.addBox(center: SIMD3(0, -0.12, 0), half: SIMD3(wide + 0.24, 0.12, deep + 0.24), color: stone * 0.7, dice: &dice)
        mesh.grain = 1
        mesh.addFlagstones(corner: SIMD3(-wide, 0, -deep), across: 10, deep: 8, size: 0.55, stone * 0.85, stone * 1.02, dice: &dice)

        // The back wall and the left wall: big blocks in courses, a plinth along the foot and a coping on top.
        mesh.grain = 2.5            // the masonry behind the faces, seen only from outside
        mesh.addBox(center: SIMD3(-0.12, high / 2, -deep - 0.12), half: SIMD3(wide + 0.12, high / 2, 0.12), color: stone * 0.75, dice: &dice)
        mesh.addBox(center: SIMD3(-wide - 0.12, high / 2, 0), half: SIMD3(0.12, high / 2, deep), color: stone * 0.75, dice: &dice)
        mesh.grain = 1
        mesh.addBricks(origin: SIMD3(-wide, 0, -deep + 0.006), u: x * wide * 2, v: y * high, inside: SIMD3(0, 1, -50), color: stone,
                       course: 0.29, length: 0.62, variation: 0.11, dice: &dice)
        mesh.addBricks(origin: SIMD3(-wide + 0.006, 0, deep), u: -z * deep * 2, v: y * high, inside: SIMD3(-50, 1, 0), color: stone,
                       course: 0.29, length: 0.62, variation: 0.11, dice: &dice)
        mesh.addBox(center: SIMD3(0, 0.09, -deep + 0.04), half: SIMD3(wide, 0.09, 0.04), color: stone * 0.85, dice: &dice)
        mesh.addBox(center: SIMD3(-wide + 0.04, 0.09, 0), half: SIMD3(0.04, 0.09, deep), color: stone * 0.85, dice: &dice)
        mesh.addBox(center: SIMD3(-0.12, high + 0.06, -deep - 0.1), half: SIMD3(wide + 0.16, 0.06, 0.17), color: stone * 1.1, dice: &dice)
        mesh.addBox(center: SIMD3(-wide - 0.1, high + 0.06, 0), half: SIMD3(0.17, 0.06, deep + 0.02), color: stone * 1.1, dice: &dice)

        // The door in the back wall: dark oak in a stone frame, banded and studded with iron, with a great lock.
        let door = SIMD3<Float>(0.95, 0, -deep)
        mesh.addBox(center: door + SIMD3(0, 0.95, 0.03), half: SIMD3(0.5, 0.95, 0.03), color: wood * 0.75, dice: &dice)
        for side: Float in [-1, 1] {
            mesh.addBox(center: door + SIMD3(side * 0.58, 1.0, 0.06), half: SIMD3(0.09, 1.0, 0.06), color: stone * 1.15, dice: &dice)
        }
        mesh.addBox(center: door + SIMD3(0, 2.06, 0.07), half: SIMD3(0.76, 0.13, 0.07), color: stone * 1.2, dice: &dice)
        for band: Float in [0.35, 0.95, 1.55] {
            mesh.addBox(center: door + SIMD3(0, band, 0.065), half: SIMD3(0.5, 0.045, 0.01), color: iron, dice: &dice)
            for stud in 0..<5 {
                mesh.addBox(center: door + SIMD3(-0.4 + 0.2 * Float(stud), band, 0.08), half: SIMD3(0.018, 0.018, 0.012), color: steel * 0.7, dice: &dice)
            }
        }
        mesh.addBox(center: door + SIMD3(0.33, 1.2, 0.085), half: SIMD3(0.09, 0.12, 0.02), color: gold * 0.8, dice: &dice)
        mesh.addBox(center: door + SIMD3(0.33, 1.17, 0.108), half: SIMD3(0.018, 0.04, 0.004), color: iron * 0.5, dice: &dice)

        // The pedestal in the middle: steps, a shaft, a gold cup, and over it
        // the great gem, on a bone of its own so that it can turn and bob.
        mesh.addBox(center: SIMD3(0, 0.06, 0), half: SIMD3(0.5, 0.06, 0.5), color: stone * 1.1, dice: &dice)
        mesh.addBox(center: SIMD3(0, 0.17, 0), half: SIMD3(0.38, 0.05, 0.38), color: stone * 1.2, dice: &dice)
        mesh.addLoft([ring(y * 0.22, x * 0.24, z * 0.24, sides: 8), ring(y * 0.32, x * 0.16, z * 0.16, sides: 8),
                      ring(y * 0.88, x * 0.14, z * 0.14, sides: 8), ring(y * 0.96, x * 0.24, z * 0.24, sides: 8),
                      ring(y * 1.02, x * 0.24, z * 0.24, sides: 8)], color: stone * 1.25, variation: 0.07, dice: &dice)
        mesh.addLoft([ring(y * 1.02, x * 0.08, z * 0.08, sides: 8), ring(y * 1.1, x * 0.17, z * 0.17, sides: 8)], color: gold, caps: false, dice: &dice)
        let heart = SIMD3<Float>(0, 1.5, 0)
        // A bright heart inside a shell of glass.
        mesh.glow = 1
        mesh.addLoft([ring(heart - y * 0.24, .zero, .zero, sides: 8), ring(heart + y * 0.05, x * 0.17, z * 0.17, sides: 8, phase: 0.5),
                      ring(heart + y * 0.26, x * 0.09, z * 0.09, sides: 8, phase: 0.5)], color: SIMD3(0.55, 0.85, 1.0), variation: 0.22, dice: &dice, skin: rigid(gemBone))
        mesh.glow = 0
        mesh.addGem(at: heart - y * 0.34, size: 0.27, tall: 0.68, color: SIMD3(0.35, 0.65, 1.0), sides: 8, glow: 0.9, dice: &dice, skin: rigid(gemBone))

        // Heaps of gold: low mounds, with coins lying on them and spilt round them, and gems among the coins.
        func heap(_ at: SIMD3<Float>, radius: Float, tall: Float, coins: Int) {
            let turn = dice.roll()
            mesh.smoothing = 0.9
            mesh.addLoft([ring(at, x * radius, z * radius * 0.92, sides: 11, phase: turn),
                          ring(at + y * tall * 0.45, x * radius * 0.72, z * radius * 0.68, sides: 11, phase: turn + 0.5),
                          ring(at + y * tall * 0.85, x * radius * 0.38, z * radius * 0.36, sides: 11, phase: turn),
                          ring(at + y * tall, .zero, .zero, sides: 11)], color: gold * 0.86, caps: false, variation: 0.14, dice: &dice)
            mesh.smoothing = 0
            for _ in 0..<coins {
                // Where on the heap, and how the heap slopes there.
                let angle = Float.pi * dice.roll(), out = sqrt(abs(dice.roll())) * 1.5
                let away = SIMD3(cos(angle), 0, sin(angle))
                var height: Float = 0, slope: Float = 0
                if out < 0.38 { height = tall * (1 - 0.15 * out / 0.38); slope = 0.4 * tall / radius }
                else if out < 0.72 { height = tall * (0.85 - 0.4 * (out - 0.38) / 0.34); slope = 1.18 * tall / radius }
                else if out < 0.97 { height = tall * 0.45 * (1 - (out - 0.72) / 0.28); slope = 1.6 * tall / radius }
                let lying = out < 0.97 ? simd_normalize(y + away * slope + SIMD3(dice.roll(), 0, dice.roll()) * 0.25) : y
                let place = at + away * out * radius * 0.95 + y * (height + 0.012)
                guard abs(place.x) < wide - 0.1, abs(place.z) < deep - 0.1 else { continue }
                mesh.addCoin(at: place, facing: lying, color: gold * (1.05 + 0.2 * dice.roll()), dice: &dice)
            }
            for _ in 0..<max(coins / 16, 3) {
                let angle = Float.pi * dice.roll(), out = 0.25 + 0.5 * abs(dice.roll())
                let place = at + SIMD3(cos(angle), 0, sin(angle)) * out * radius + y * tall * (1.0 - out * 0.95)
                mesh.addGem(at: place, size: 0.04 + 0.015 * dice.roll(), tall: 0.07, color: jewels[Int(abs(dice.roll()) * 4.99)], dice: &dice)
            }
        }
        heap(SIMD3(-1.75, 0, -1.3), radius: 0.95, tall: 0.62, coins: 260)
        heap(SIMD3(1.7, 0, 0.55), radius: 0.8, tall: 0.46, coins: 200)
        heap(SIMD3(-0.95, 0, 1.45), radius: 0.6, tall: 0.26, coins: 120)
        heap(SIMD3(2.2, 0, -1.5), radius: 0.5, tall: 0.3, coins: 80)

        // Chests: two open and brimming, two shut.
        mesh.addChest(at: SIMD3(-0.55, 0, -1.55), turn: 0.15, half: SIMD3(0.42, 0.42, 0.27), open: 1.9, wood: wood, iron: iron, gold: gold, jewels: jewels, dice: &dice)
        mesh.addChest(at: SIMD3(0.75, 0, 1.35), turn: 1.2, half: SIMD3(0.36, 0.36, 0.24), open: 1.7, wood: wood * 1.1, iron: iron, gold: gold, jewels: jewels, dice: &dice)
        mesh.addChest(at: SIMD3(-2.3, 0, 0.35), turn: .pi / 2, half: SIMD3(0.4, 0.4, 0.26), open: 0, wood: wood, iron: iron, gold: gold, jewels: jewels, dice: &dice)
        mesh.addChest(at: SIMD3(-2.32, 0.56, 0.4), turn: .pi / 2 - 0.2, half: SIMD3(0.24, 0.22, 0.16), open: 0, wood: wood * 0.8, iron: iron, gold: gold, jewels: jewels, dice: &dice)

        // A crown on the second heap: a band, points with a jewel between each pair, and a velvet cap.
        let crown = SIMD3<Float>(1.7, 0.47, 0.55)
        mesh.addLoft([ring(crown, x * 0.14, z * 0.14, sides: 10), ring(crown + y * 0.08, x * 0.15, z * 0.15, sides: 10)], color: gold * 1.1, caps: false, dice: &dice)
        mesh.addBlob(center: crown + y * 0.08, radii: SIMD3(0.12, 0.07, 0.12), color: SIMD3(0.65, 0.08, 0.14), detail: 0, jitter: 0.05, dice: &dice)
        for point in 0..<5 {
            let angle = Float(point) / 5 * 2 * .pi, out = SIMD3(cos(angle), 0, sin(angle)), across = SIMD3(-sin(angle), 0, cos(angle))
            mesh.addLoft([ring(crown + out * 0.15 + y * 0.08, across * 0.045, out * 0.012, sides: 4), ring(crown + out * 0.16 + y * 0.2, .zero, .zero, sides: 4)],
                         color: gold * 1.15, caps: false, dice: &dice)
            let between = Float(point) / 5 * 2 * .pi + .pi / 5
            mesh.addGem(at: crown + SIMD3(cos(between), 0, sin(between)) * 0.155 + y * 0.02, size: 0.022, tall: 0.045, color: jewels[point % 3], dice: &dice)
        }

        // Goblets, standing and fallen, and a stack of gold bars.
        mesh.addGoblet(at: SIMD3(0.75, 0, -1.2), up: y, color: gold, dice: &dice)
        mesh.addGoblet(at: SIMD3(1.0, 0, -1.0), up: y, color: steel * 1.2, dice: &dice)
        mesh.addGoblet(at: SIMD3(-1.0, 0.055, 0.4), up: simd_normalize(SIMD3(0.9, 0.05, 0.4)), color: gold, dice: &dice)
        mesh.addGoblet(at: SIMD3(-1.45, 0.48, -1.0), up: simd_normalize(SIMD3(0.3, 1, 0.3)), color: gold * 1.1, dice: &dice)
        mesh.addGoblet(at: SIMD3(2.25, 0.055, 1.5), up: simd_normalize(SIMD3(-0.4, 0.05, 0.9)), color: steel * 1.2, dice: &dice)
        mesh.addGoblet(at: SIMD3(0.42, 0.22, 0.42), up: y, tall: 0.2, color: gold, dice: &dice)
        for (level, count) in [3, 2, 1].enumerated() {
            for bar in 0..<count {
                mesh.addSlab(center: SIMD3(0.25 + (Float(bar) - Float(count - 1) / 2) * 0.2, 0.045 + 0.085 * Float(level), 1.75),
                             x * 0.085, y * 0.04, simd_normalize(SIMD3(0.15, 0, 1)) * 0.17, color: gold * 1.05, dice: &dice)
            }
        }
        // A barrel brimming with coins, by the open side.
        mesh.addBarrel(at: SIMD3(2.3, 0, 1.75) - x * 0.3, dice: &dice)
        mesh.addFace(ring(SIMD3(2.0, 0.725, 1.75), x * 0.2, z * 0.2, sides: 10), color: gold * 0.9, awayFrom: SIMD3(2.0, 0, 1.75))
        for _ in 0..<26 {
            let angle = Float.pi * dice.roll(), out = 0.17 * sqrt(abs(dice.roll()))
            mesh.addCoin(at: SIMD3(2.0 + cos(angle) * out, 0.74 + 0.03 * abs(dice.roll()), 1.75 + sin(angle) * out),
                         facing: simd_normalize(y + SIMD3(dice.roll(), 0, dice.roll()) * 0.4), color: gold * (1.05 + 0.2 * dice.roll()), dice: &dice)
        }
        // Loose coins and gems over the floor.
        for index in 0..<150 {
            let place = SIMD3((wide - 0.2) * dice.roll(), 0.016, (deep - 0.2) * dice.roll())
            guard simd_length(place) > 0.75 else { continue }
            if index % 12 == 0 {
                mesh.addGem(at: place, size: 0.045, tall: 0.07, color: jewels[index / 12 % jewels.count], dice: &dice)
            } else {
                mesh.addCoin(at: place, facing: y, color: (index % 9 == 0 ? steel * 1.25 : gold) * (1.05 + 0.2 * dice.roll()), dice: &dice)
            }
        }

        // A suit of armour on a stand by the left wall, facing into the room.
        let stand = SIMD3<Float>(-2.3, 0, 1.45)
        mesh.addBox(center: stand + y * 0.03, half: SIMD3(0.26, 0.03, 0.3), color: wood, dice: &dice)
        mesh.smoothing = 1.0
        for side: Float in [-1, 1] {
            // A leg: greave and cuisse, with a knee cop; and a boot.
            let leg = stand + z * side * 0.12
            mesh.addLoft([ring(leg + y * 0.06, x * 0.065, z * 0.06, sides: 7), ring(leg + y * 0.42, x * 0.075, z * 0.07, sides: 7),
                          ring(leg + y * 0.8, x * 0.095, z * 0.09, sides: 7)], color: steel, variation: 0.08, dice: &dice)
            mesh.addBlob(center: leg + SIMD3(0.05, 0.43, 0), radii: SIMD3(0.06, 0.06, 0.07), color: steel * 1.1, detail: 0, jitter: 0.05, dice: &dice)
            mesh.addBox(center: leg + SIMD3(0.06, 0.09, 0), half: SIMD3(0.11, 0.035, 0.06), color: steel * 0.85, dice: &dice)
            // An arm hanging at its side, a pauldron on the shoulder, a gauntlet.
            let shoulder = stand + SIMD3(0, 1.36, side * 0.3)
            mesh.addLoft([ring(shoulder, x * 0.065, z * 0.06, sides: 6), ring(shoulder + SIMD3(0.02, -0.3, side * 0.04), x * 0.055, z * 0.05, sides: 6),
                          ring(shoulder + SIMD3(0.07, -0.58, side * 0.03), x * 0.05, z * 0.045, sides: 6)], color: steel * 0.95, variation: 0.08, dice: &dice)
            mesh.addBlob(center: shoulder + y * 0.02, radii: SIMD3(0.12, 0.09, 0.11), color: steel * 1.1, detail: 0, jitter: 0.05, dice: &dice)
            mesh.addBlob(center: shoulder + SIMD3(0.08, -0.63, side * 0.03), radii: SIMD3(0.055, 0.07, 0.05), color: steel * 0.8, detail: 0, jitter: 0.05, dice: &dice)
        }
        // The cuirass, a skirt of plates under it, the gorget and the helm with its slit and plume.
        mesh.addLoft([ring(stand + y * 0.74, x * 0.17, z * 0.24, sides: 9), ring(stand + y * 0.88, x * 0.15, z * 0.2, sides: 9)],
                     color: steel * 0.85, variation: 0.1, dice: &dice)
        mesh.addLoft([ring(stand + y * 0.88, x * 0.14, z * 0.19, sides: 9), ring(stand + y * 1.2, x * 0.19, z * 0.25, sides: 9),
                      ring(stand + y * 1.4, x * 0.15, z * 0.24, sides: 9), ring(stand + y * 1.46, x * 0.08, z * 0.09, sides: 9)],
                     color: steel * 1.05, variation: 0.06, dice: &dice)
        mesh.addLoft([ring(stand + y * 1.46, x * 0.1, z * 0.1, sides: 8), ring(stand + y * 1.6, x * 0.125, z * 0.12, sides: 8),
                      ring(stand + y * 1.74, x * 0.11, z * 0.105, sides: 8), ring(stand + y * 1.81, x * 0.04, z * 0.04, sides: 8)],
                     color: steel, variation: 0.06, dice: &dice)
        mesh.smoothing = 0
        mesh.addBox(center: stand + SIMD3(0.118, 1.64, 0), half: SIMD3(0.012, 0.014, 0.085), color: iron * 0.3, dice: &dice)
        mesh.addBox(center: stand + SIMD3(0.125, 1.56, 0), half: SIMD3(0.008, 0.06, 0.008), color: iron * 0.3, dice: &dice)
        mesh.addLoft([ring(stand + y * 1.8, x * 0.03, z * 0.02, sides: 5), ring(stand + SIMD3(-0.08, 1.98, 0), x * 0.07, z * 0.03, sides: 5),
                      ring(stand + SIMD3(-0.22, 1.86, 0), .zero, .zero, sides: 5)], color: SIMD3(0.75, 0.10, 0.12), variation: 0.15, dice: &dice)
        // A sword stood point down in front of it, under its hands.
        mesh.addBox(center: stand + SIMD3(0.22, 0.45, 0), half: SIMD3(0.008, 0.4, 0.03), color: steel * 1.25, dice: &dice)
        mesh.addBox(center: stand + SIMD3(0.22, 0.86, 0), half: SIMD3(0.02, 0.018, 0.13), color: gold, dice: &dice)
        mesh.addBox(center: stand + SIMD3(0.22, 0.95, 0), half: SIMD3(0.016, 0.08, 0.016), color: wood * 0.6, dice: &dice)

        // On the back wall, a round shield over crossed swords; on the left wall a kite shield.
        let round = SIMD3<Float>(-1.75, 1.95, -deep + 0.03)
        for lean: Float in [-1, 1] {
            let along = simd_normalize(SIMD3(lean * 0.75, 1, 0)), across = simd_cross(z, along)
            mesh.addSlab(center: round + along * 0.05, across * 0.028, z * 0.008, along * 0.6, color: steel * 1.2, dice: &dice)
            mesh.addSlab(center: round - along * 0.52, across * 0.11, z * 0.014, along * 0.018, color: gold, dice: &dice)
            mesh.addSlab(center: round - along * 0.62, across * 0.018, z * 0.014, along * 0.09, color: wood * 0.6, dice: &dice)
        }
        mesh.addLoft([ring(round + z * 0.02, x * 0.4, y * 0.4, sides: 12), ring(round + z * 0.06, x * 0.38, y * 0.38, sides: 12)], color: gold * 0.9, dice: &dice)
        mesh.addLoft([ring(round + z * 0.06, x * 0.33, y * 0.33, sides: 12), ring(round + z * 0.085, x * 0.3, y * 0.3, sides: 12)],
                     color: SIMD3(0.62, 0.10, 0.12), variation: 0.1, dice: &dice)
        mesh.addBlob(center: round + z * 0.09, radii: SIMD3(0.09, 0.09, 0.05), color: gold * 1.1, detail: 0, jitter: 0.03, dice: &dice)
        let kite = SIMD3<Float>(-wide + 0.03, 1.85, -0.95)
        let outline: [SIMD2<Float>] = [SIMD2(-0.3, 0.38), SIMD2(0.3, 0.38), SIMD2(0.3, 0), SIMD2(0, -0.5), SIMD2(-0.3, 0)]
        mesh.addLoft([outline.map { kite + z * $0.x * 1.1 + y * ($0.y * 1.08 - 0.005) }, outline.map { kite + x * 0.03 + z * $0.x * 1.1 + y * ($0.y * 1.08 - 0.005) }],
                     color: gold * 0.9, dice: &dice)
        mesh.addLoft([outline.map { kite + x * 0.03 + z * $0.x * 0.92 + y * $0.y * 0.9 }, outline.map { kite + x * 0.055 + z * $0.x * 0.88 + y * $0.y * 0.86 }],
                     color: SIMD3(0.14, 0.24, 0.62), dice: &dice)
        mesh.addBox(center: kite + SIMD3(0.06, 0, 0), half: SIMD3(0.008, 0.36, 0.035), color: gold * 1.1, dice: &dice)
        mesh.addBox(center: kite + SIMD3(0.06, 0.12, 0), half: SIMD3(0.008, 0.035, 0.24), color: gold * 1.1, dice: &dice)

        // Two torches, one on each wall; their flames dance on bones of their own.
        let torches: [(at: SIMD3<Float>, out: SIMD3<Float>)] = [(SIMD3(-0.45, 1.7, -deep + 0.006), z), (SIMD3(-wide + 0.006, 1.7, 0.45), x)]
        var lights: [SIMD3<Float>] = []
        for (index, torch) in torches.enumerated() {
            lights.append(mesh.addTorch(at: torch.at, out: torch.out, dice: &dice, flameSkin: rigid(flameBone + index)))
        }

        var model = BoundModel(mesh: mesh, spacing: LowPoly.spacing)
        model.doubleSided = true        // the goblets and the crown are open shells
        model.framing = (SIMD3(0, 0.9, 0), 3.5)
        var demo = DemoModel(name: "vault", model: model, isAnimated: true, pose: { time in
            var bones = [simd_float4x4](repeating: matrix_identity_float4x4, count: 4)
            guard let time else { return bones }
            // The great gem turns slowly and rises and falls a little.
            bones[gemBone] = .translation(y * 0.04 * sin(time * 1.5)) * .turn(time * 0.5, about: y, through: heart)
            for (index, torch) in torches.enumerated() {
                bones[flameBone + index] = Flame.bone(root: torch.at + torch.out * 0.2 + y * 0.2, time: time, seed: Float(index))
            }
            return bones
        })
        demo.lamps = { time in
            // The gem's light swells and fades; the torches waver.
            let pulse = time.map { 1 + 0.3 * sin($0 * 1.5) } ?? 1
            return [Lamp(kind: .point, position: heart, color: SIMD3(0.40, 0.70, 1.0) * 1.8 * pulse, range: 3.6, absolute: true),
                    Flame.lamp(at: lights[0] + z * 0.5, strength: 1.8, range: 6.5, time: time, seed: 0),
                    Flame.lamp(at: lights[1] + x * 0.5, strength: 1.8, range: 6.5, time: time, seed: 1)]
        }
        return demo
    }
}

fileprivate extension SkinnedMesh {
    /// A box turned any way: `a`, `b` and `c` are its half-extents, as vectors.
    mutating func addSlab(center: SIMD3<Float>, _ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, color: SIMD3<Float>,
                          dice: inout Dice, skin: Skin = rigid(0)) {
        addLoft([[center - c - a - b, center - c + a - b, center - c + a + b, center - c - a + b],
                 [center + c - a - b, center + c + a - b, center + c + a + b, center + c - a + b]], color: color, dice: &dice, skin: skin)
    }

    /// A coin: a thin six-sided disc lying with its face towards `facing`.
    mutating func addCoin(at: SIMD3<Float>, facing: SIMD3<Float>, radius: Float = 0.04, color: SIMD3<Float>, dice: inout Dice) {
        let u = simd_normalize(simd_cross(facing, abs(facing.x) > 0.9 ? SIMD3(0, 0, 1) : SIMD3(1, 0, 0))), v = simd_cross(facing, u)
        let turn = dice.roll()
        addLoft([ring(at - facing * 0.006, u * radius, v * radius, sides: 6, phase: turn), ring(at + facing * 0.006, u * radius, v * radius, sides: 6, phase: turn)],
                color: color, variation: 0.1, dice: &dice)
    }

    /// A cut gem standing on its point at `at`: glass that glows a little.
    mutating func addGem(at: SIMD3<Float>, size: Float, tall: Float, color: SIMD3<Float>, sides: Int = 6, glow shine: Float = 0.45,
                         dice: inout Dice, skin: Skin = rigid(0)) {
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        let turn = dice.roll()
        opacity = 0.45
        glow = shine
        addLoft([ring(at, .zero, .zero, sides: sides), ring(at + y * tall * 0.6, x * size, z * size, sides: sides, phase: turn),
                 ring(at + y * tall, x * size * 0.55, z * size * 0.55, sides: sides, phase: turn)], color: color, variation: 0.18, dice: &dice, skin: skin)
        opacity = 1
        glow = 0
    }

    /// A goblet standing on its foot at `at`, its stem along `up`.
    mutating func addGoblet(at: SIMD3<Float>, up: SIMD3<Float>, tall: Float = 0.24, color: SIMD3<Float>, dice: inout Dice) {
        let u = simd_normalize(simd_cross(up, abs(up.x) > 0.9 ? SIMD3(0, 0, 1) : SIMD3(1, 0, 0))), v = simd_cross(up, u)
        let wide = tall * 0.24
        let before = smoothing
        smoothing = 1.0
        addLoft([ring(at, u * wide, v * wide, sides: 8), ring(at + up * tall * 0.08, u * wide * 0.3, v * wide * 0.3, sides: 8),
                 ring(at + up * tall * 0.45, u * wide * 0.25, v * wide * 0.25, sides: 8), ring(at + up * tall * 0.62, u * wide * 0.9, v * wide * 0.9, sides: 8),
                 ring(at + up * tall, u * wide * 1.1, v * wide * 1.1, sides: 8)], color: color, caps: false, variation: 0.1, dice: &dice)
        smoothing = before
    }

    /// A chest standing at `at`, turned by `turn` about the vertical: a box
    /// banded with iron, with an arched lid hinged along its back. `open` is
    /// how far the lid is thrown back, in radians; an open chest is full of
    /// gold and gems. `half` is half its width, its body's height, and half its depth.
    mutating func addChest(at: SIMD3<Float>, turn: Float, half: SIMD3<Float>, open: Float, wood: SIMD3<Float>, iron: SIMD3<Float>, gold: SIMD3<Float>,
                           jewels: [SIMD3<Float>], dice: inout Dice) {
        let y = SIMD3<Float>(0, 1, 0)
        let side = SIMD3(cos(turn), 0, -sin(turn)), front = SIMD3(sin(turn), 0, cos(turn))
        let tall = half.y, arch = half.z * 0.75
        addSlab(center: at + y * tall / 2, side * half.x, y * tall / 2, front * half.z, color: wood, dice: &dice)
        for band: Float in [-0.72, 0.72] {
            addSlab(center: at + side * half.x * band + y * tall / 2, side * 0.035, y * (tall / 2 + 0.004), front * (half.z + 0.008), color: iron, dice: &dice)
        }
        // The lid: an arch in profile, swung about the hinge.
        let hinge = at + y * tall - front * half.z
        func profile(_ grow: Float) -> [SIMD2<Float>] {
            [SIMD2(0, 0), SIMD2(0, 0.55), SIMD2(0.45, 1), SIMD2(1.55, 1), SIMD2(2, 0.55), SIMD2(2, 0)].map {
                SIMD2((1 + ($0.x - 1) * grow) * half.z, $0.y * arch * grow)
            }
        }
        func swung(_ points: [SIMD2<Float>], _ along: Float) -> [SIMD3<Float>] {
            points.map { hinge + side * along + front * ($0.x * cos(open) - $0.y * sin(open)) + y * ($0.x * sin(open) + $0.y * cos(open)) }
        }
        addLoft([swung(profile(1), -half.x), swung(profile(1), half.x)], color: wood * 1.08, dice: &dice)
        for band: Float in [-0.72, 0.72] {
            addLoft([swung(profile(1.05), half.x * band - 0.035), swung(profile(1.05), half.x * band + 0.035)], color: iron, dice: &dice)
        }
        // The lock on the front.
        addSlab(center: at + front * (half.z + 0.012) + y * tall * 0.82, side * 0.055, y * 0.07, front * 0.012, color: gold * 0.85, dice: &dice)
        guard open > 0.2 else { return }
        // Its hoard: a dark inside, gold heaped to the brim, coins and gems on top.
        let brim = at + y * (tall + 0.002)
        addFace([brim - side * half.x * 0.9 - front * half.z * 0.84, brim + side * half.x * 0.9 - front * half.z * 0.84,
                 brim + side * half.x * 0.9 + front * half.z * 0.84, brim - side * half.x * 0.9 + front * half.z * 0.84], color: wood * 0.35, awayFrom: at)
        addLoft([ring(brim, side * half.x * 0.86, front * half.z * 0.8, sides: 8, phase: 0.5), ring(brim + y * 0.07, side * half.x * 0.5, front * half.z * 0.45, sides: 8),
                 ring(brim + y * 0.1, .zero, .zero, sides: 8)], color: gold * 0.86, caps: false, variation: 0.14, dice: &dice)
        for index in 0..<34 {
            let across = dice.roll() * 0.78, forward = dice.roll() * 0.7
            let height = 0.02 + 0.08 * (1 - max(abs(across), abs(forward)))
            let place = brim + side * half.x * across + front * half.z * forward + y * height
            if index % 6 == 0 {
                addGem(at: place, size: 0.04, tall: 0.07, color: jewels[index / 6 % jewels.count], dice: &dice)
            } else {
                addCoin(at: place + y * 0.01, facing: simd_normalize(y + SIMD3(dice.roll(), 0, dice.roll()) * 0.5), color: gold * (1.05 + 0.2 * dice.roll()), dice: &dice)
            }
        }
        // A few coins spilt down its front.
        for _ in 0..<6 {
            addCoin(at: at + front * (half.z + 0.1 + 0.25 * abs(dice.roll())) + side * half.x * dice.roll() + y * 0.016, facing: y,
                    color: gold * (1.05 + 0.2 * dice.roll()), dice: &dice)
        }
    }
}
