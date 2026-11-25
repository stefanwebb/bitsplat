import Foundation
import simd

extension SceneDefaults {
    static let swamp = "--lit --shadows --sky --sky-colors 0.14,0.19,0.24,0.66,0.52,0.34 --horizon-bands 2 --sun 0.8 --sun-position 305,11 --ambient 0.34 --ao 0.4 --fog 2.2 --fog-falloff 0.4 --fog-bands 4 --fog-color 0.33,0.42,0.30 --water-clarity 0.12 --water-foam 0.01 --bloom 0.55 --bloom-threshold 0.65"
}

/// A swamp at dusk, standing in its own murky water: a hut on stilts with a
/// lit window and a lantern by its door, a zigzag boardwalk on posts leading
/// away from it, dead trees hung with moss, a rowing boat half sunk, reeds,
/// lily pads and banks of mud. A will-o'-the-wisp drifts over the water on a
/// bone of its own, and a pale green lamp travels with it.
extension LowPoly {
    static func swamp() -> DemoModel {
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        var mesh = SkinnedMesh()
        mesh.boneCount = 2
        var dice = Dice(733)
        let mud = SIMD3<Float>(0.30, 0.25, 0.17), plank = SIMD3<Float>(0.40, 0.33, 0.25), darkWood = SIMD3<Float>(0.24, 0.19, 0.15)
        let dead = SIMD3<Float>(0.33, 0.30, 0.27), reed = SIMD3<Float>(0.42, 0.50, 0.24), thatch = SIMD3<Float>(0.46, 0.41, 0.24)
        let below = SIMD3<Float>(0, -100, 0)

        // The bottom: a broad dish of mud under the water, covered coarsely since little of it shows.
        mesh.grain = 4
        // Its rim wanders in and out: the mist lies only over what has a bottom, so this is the shape of the mist bank too.
        let rim = ring(SIMD3(0, -0.78, 0), x * 9.5, z * 9.5, sides: 18).map { $0 * SIMD3(repeating: 0.8 + 0.2 * dice.roll()) + SIMD3(0, -0.78, 0) * 0.2 }
        mesh.addLoft([rim, ring(SIMD3(0, -0.66, 0), x * 6.0, z * 6.0, sides: 18, phase: 0.5),
                      ring(SIMD3(0, -0.55, 0), x * 3.0, z * 3.0, sides: 18), ring(SIMD3(0, -0.5, 0), .zero, .zero, sides: 18)],
                     color: mud * 0.8, caps: false, variation: 0.1, dice: &dice)
        mesh.grain = 1
        // Banks of mud just breaking the surface, with tufts of grass on them.
        let banks: [(SIMD3<Float>, Float)] = [(SIMD3(-1.7, 0, -1.6), 1.9), (SIMD3(-3.9, 0, 1.3), 1.2), (SIMD3(0.4, 0, -4.0), 1.1), (SIMD3(3.9, 0, -1.8), 1.3),
                                              (SIMD3(-1.0, 0, 3.6), 0.9), (SIMD3(2.1, 0, 1.5), 0.7), (SIMD3(4.9, 0, 1.2), 0.8)]
        for (at, size) in banks {
            mesh.grain = 3
            mesh.addBlob(center: at - y * 0.22, radii: SIMD3(size, 0.36, size * 0.8), color: mud, detail: 1, jitter: 0.12, variation: 0.1, dice: &dice)
            mesh.grain = 1
            for _ in 0..<Int(size * 9) {
                let spot = at + SIMD3(size * 0.6 * dice.roll(), 0.08, size * 0.5 * dice.roll())
                for _ in 0..<4 {
                    let lean = SIMD3(0.07 * dice.roll(), 0, 0.07 * dice.roll())
                    mesh.addLoft([ring(spot + lean * 0.3, x * 0.015, z * 0.015, sides: 3), ring(spot + y * (0.16 + 0.08 * dice.roll()) + lean * 1.5, .zero, .zero, sides: 3)],
                                 color: SIMD3(0.36, 0.44, 0.22), caps: false, variation: 0.2, dice: &dice)
                }
            }
        }

        // The hut on its stilts: a platform of boards, walls of weathered
        // planks, a thatched roof that sags over the eaves, a door on the
        // porch side and a window with a light behind it.
        let hut = SIMD3<Float>(-1.7, 0, -1.6), deck: Float = 1.0
        for (i, j) in [(Float(-1.0), Float(-0.95)), (0.25, -0.95), (1.5, -0.95), (-1.0, 0.95), (0.25, 0.95), (1.5, 0.95)] {
            let foot = hut + SIMD3(i + 0.08 * dice.roll(), -0.6, j + 0.08 * dice.roll())
            mesh.addSwampPole(from: foot, to: hut + SIMD3(i, deck - 0.06, j), wide: 0.075, color: darkWood, dice: &dice)
        }
        for side: Float in [-1, 1] {
            mesh.addSwampPole(from: hut + SIMD3(-1.0, 0.25, side * 0.95), to: hut + SIMD3(0.25, deck - 0.1, side * 0.95), wide: 0.04, color: darkWood, dice: &dice)
        }
        mesh.addBox(center: hut + SIMD3(0.25, deck - 0.05, 0), half: SIMD3(1.38, 0.035, 1.05), color: darkWood, dice: &dice)
        mesh.addPlanks(corner: hut + SIMD3(-1.15, deck - 0.015, -1.08), across: 2.8, deep: 2.16, color: plank, width: 0.18, dice: &dice)
        let wallLow = deck, wallHigh = deck + 1.15, wide: Float = 0.9, deep: Float = 0.78
        let corners = [SIMD3<Float>(-wide, wallLow, -deep), SIMD3(wide, wallLow, -deep), SIMD3(wide, wallLow, deep), SIMD3(-wide, wallLow, deep)]
        for index in 0..<4 {
            let from = hut + corners[index], to = hut + corners[(index + 1) % 4]
            mesh.addBricks(origin: from, u: to - from, v: y * (wallHigh - wallLow), inside: hut + y * 1.5, color: plank * 0.95, course: 0.145, length: 1.1,
                           variation: 0.13, dice: &dice)
            mesh.addBox(center: from + y * (wallHigh - wallLow) / 2, half: SIMD3(0.045, (wallHigh - wallLow) / 2, 0.045), color: darkWood, dice: &dice)
        }
        // The door (on +x, by the porch) and the windows.
        mesh.addBox(center: hut + SIMD3(wide + 0.012, deck + 0.45, 0.2), half: SIMD3(0.012, 0.45, 0.23), color: darkWood * 0.8, dice: &dice)
        mesh.addBox(center: hut + SIMD3(wide + 0.03, deck + 0.45, 0.2), half: SIMD3(0.01, 0.42, 0.2), color: SIMD3(0.36, 0.27, 0.18), dice: &dice)
        mesh.addBox(center: hut + SIMD3(wide + 0.045, deck + 0.45, 0.34), half: SIMD3(0.012, 0.02, 0.02), color: SIMD3(0.12, 0.11, 0.11), dice: &dice)
        func window(_ centre: SIMD3<Float>, across: SIMD3<Float>, out: SIMD3<Float>, half: Float) {
            mesh.glow = 1
            mesh.addFace([centre - across * half - y * 0.17 + out * 0.012, centre + across * half - y * 0.17 + out * 0.012,
                          centre + across * half + y * 0.17 + out * 0.012, centre - across * half + y * 0.17 + out * 0.012],
                         color: SIMD3(1.0, 0.80, 0.38), awayFrom: centre - out)
            mesh.glow = 0
            for bar: Float in [-1, 0, 1] {
                let middle = centre + across * half * bar + out * 0.02
                let thick = across * 0.018 + y * 0.19 + out * 0.012
                mesh.addBox(center: middle, half: SIMD3(abs(thick.x), abs(thick.y), abs(thick.z)), color: darkWood * 0.8, dice: &dice)
                let level = centre + y * 0.17 * bar + out * 0.02
                let long = across * (half + 0.02) + y * 0.018 + out * 0.012
                mesh.addBox(center: level, half: SIMD3(abs(long.x), abs(long.y), abs(long.z)), color: darkWood * 0.8, dice: &dice)
            }
        }
        let pane = hut + SIMD3(-0.1, deck + 0.68, deep)
        window(pane, across: x, out: z, half: 0.24)
        window(hut + SIMD3(wide, deck + 0.7, -0.42), across: z, out: x, half: 0.14)
        // The roof: thatch over a gable, its ridge along x, overhanging all round.
        let eaves = wallHigh - 0.06, ridge = wallHigh + 0.85
        for end: Float in [-1, 1] {
            mesh.addFace([hut + SIMD3(end * wide, wallHigh, -deep), hut + SIMD3(end * wide, wallHigh, deep), hut + SIMD3(end * wide, ridge - 0.08, 0)],
                         color: plank * 0.8, awayFrom: hut + y * 2)
        }
        let roof = { (height: Float, out: Float, sag: Float) -> [SIMD3<Float>] in
            [hut + SIMD3(-wide - 0.28, height - sag, -out), hut + SIMD3(wide + 0.28, height, -out), hut + SIMD3(wide + 0.28, height - sag * 0.5, out), hut + SIMD3(-wide - 0.28, height, out)]
        }
        mesh.addLoft([roof(eaves, deep + 0.3, 0.06), roof(eaves + 0.42, deep * 0.55, 0.03), roof(ridge, 0.03, 0.05)], color: thatch, variation: 0.14, dice: &dice)
        mesh.addLoft([roof(eaves - 0.05, deep + 0.3, 0.06), roof(eaves, deep + 0.3, 0.06)], color: thatch * 0.7, caps: false, variation: 0.1, dice: &dice)
        mesh.addBox(center: hut + SIMD3(0, ridge + 0.02, 0), half: SIMD3(wide + 0.32, 0.035, 0.07), color: thatch * 0.75, dice: &dice)
        // A crooked stove pipe, and a lantern on a bracket by the door.
        mesh.addSwampPole(from: hut + SIMD3(-0.45, ridge - 0.5, -0.35), to: hut + SIMD3(-0.48, ridge + 0.35, -0.38), wide: 0.055, sides: 6, color: SIMD3(0.16, 0.15, 0.15), dice: &dice)
        mesh.addLoft([ring(hut + SIMD3(-0.48, ridge + 0.35, -0.38), x * 0.1, z * 0.1, sides: 6), ring(hut + SIMD3(-0.48, ridge + 0.43, -0.38), .zero, .zero, sides: 6)],
                     color: SIMD3(0.16, 0.15, 0.15), dice: &dice)
        let bracket = hut + SIMD3(wide, deck + 1.02, 0.62)
        mesh.addBox(center: bracket + x * 0.14, half: SIMD3(0.14, 0.015, 0.015), color: SIMD3(0.12, 0.11, 0.11), dice: &dice)
        let lantern = mesh.addLantern(top: bracket + x * 0.25, chain: 0.1, color: SIMD3(1.0, 0.74, 0.36), dice: &dice)
        // On the porch: a barrel, a crate and a fish trap; a ladder down to the boardwalk.
        mesh.addBarrel(at: hut + SIMD3(1.35, deck, -0.7), radius: 0.17, tall: 0.46, color: plank * 1.05, dice: &dice)
        mesh.addCrate(center: hut + SIMD3(1.33, deck + 0.13, 0.78), half: SIMD3(0.15, 0.13, 0.17), color: plank * 1.2, dice: &dice)
        let walk: Float = 0.42
        for rail: Float in [-1, 1] {
            mesh.addSwampPole(from: hut + SIMD3(1.95, walk, -0.05 + rail * 0.2), to: hut + SIMD3(1.62, deck + 0.05, -0.05 + rail * 0.2), wide: 0.03, color: darkWood, dice: &dice)
        }
        for rung in 0..<3 {
            let part = 0.2 + 0.3 * Float(rung)
            mesh.addBox(center: hut + SIMD3(1.95 - 0.33 * part, walk + (deck + 0.05 - walk) * part, -0.05), half: SIMD3(0.025, 0.02, 0.24), color: plank, dice: &dice)
        }

        // The boardwalk: boards across two stringers, on posts, turning back
        // and forth; some boards are missing and the posts lean.
        let turns: [SIMD3<Float>] = [hut + SIMD3(1.85, walk, -0.05), SIMD3(1.6, walk, -1.65), SIMD3(1.6, walk, 0.3), SIMD3(3.2, walk, 0.3), SIMD3(3.2, walk, 2.3), SIMD3(4.9, walk, 2.3)]
        mesh.grain = 1.4
        for (from, to) in zip(turns, turns.dropFirst()) {
            let length = simd_distance(from, to), along = (to - from) / length
            let across = SIMD3(-along.z, 0, along.x)
            for side: Float in [-1, 1] {
                mesh.addSwampPole(from: from - along * 0.3 + across * side * 0.24 - y * 0.05, to: to + along * 0.3 + across * side * 0.24 - y * 0.05,
                                  wide: 0.035, color: darkWood, dice: &dice)
            }
            var at: Float = -0.28
            while at < length + 0.28 {
                if dice.roll() > -0.86 || at < 0.1 {
                    let reach = 0.33 + 0.04 * dice.roll(), shift = 0.03 * dice.roll()
                    let centre = from + along * at + across * shift + y * (0.005 * dice.roll())
                    let half = SIMD3(abs(along.x) * 0.065 + abs(across.x) * reach, 0.018, abs(along.z) * 0.065 + abs(across.z) * reach)
                    mesh.addBox(center: centre, half: half, color: plank * (1 + 0.16 * dice.roll()), dice: &dice)
                }
                at += 0.155
            }
            // Posts in pairs, standing proud of the boards.
            let pairs = max(Int(length / 0.9), 1)
            for pair in 0...pairs {
                let place = from + along * (length * Float(pair) / Float(pairs))
                for side: Float in [-1, 1] {
                    if pair == 0 && from.z != to.z && side < 0 { continue }
                    let top = place + across * side * 0.4 + y * (0.22 + 0.1 * dice.roll())
                    let foot = SIMD3(top.x + 0.07 * dice.roll(), -0.6, top.z + 0.07 * dice.roll())
                    mesh.addSwampPole(from: foot, to: top, wide: 0.05, color: darkWood * (1 + 0.15 * dice.roll()), dice: &dice)
                }
            }
        }
        mesh.grain = 1
        // A coil of rope and a bucket at the end of the walk.
        mesh.addLoft([ring(SIMD3(4.75, walk + 0.02, 2.15), x * 0.07, z * 0.07, sides: 7), ring(SIMD3(4.75, walk + 0.2, 2.15), x * 0.09, z * 0.09, sides: 7)],
                     color: plank * 1.15, dice: &dice)
        mesh.addLoft([ring(SIMD3(4.6, walk + 0.02, 2.48), x * 0.1, z * 0.1, sides: 8), ring(SIMD3(4.6, walk + 0.07, 2.48), x * 0.1, z * 0.1, sides: 8)],
                     color: SIMD3(0.62, 0.54, 0.36), dice: &dice)

        // Dead trees: leaning trunks that fork into bare branches, hung with grey moss.
        func branch(_ from: SIMD3<Float>, _ heading: SIMD3<Float>, length: Float, wide: Float, depth: Int) {
            let bend = simd_normalize(heading + SIMD3(0.18 * dice.roll(), 0.05, 0.18 * dice.roll()))
            let middle = from + heading * length * 0.5, end = middle + bend * length * 0.5
            let sides = depth > 1 ? 6 : 4
            let u = simd_normalize(simd_cross(heading, abs(heading.y) > 0.9 ? x : y)), v = simd_cross(heading, u)
            mesh.addLoft([ring(from, u * wide, v * wide, sides: sides), ring(middle, u * wide * 0.8, v * wide * 0.8, sides: sides, phase: 0.2),
                          ring(end, u * wide * 0.6, v * wide * 0.6, sides: sides, phase: 0.4)], color: dead * (1 + 0.1 * dice.roll()), variation: 0.1, dice: &dice)
            if depth == 0 {
                if dice.roll() > 0.1 {
                    // A beard of moss hanging from the twig.
                    let drop = 0.25 + 0.2 * abs(dice.roll()), side = simd_normalize(SIMD3(dice.roll(), 0, dice.roll())) * 0.04
                    mesh.addFin([middle - side, middle + side, middle + side * 0.6 - y * drop * 0.6, middle - y * drop, middle - side * 0.6 - y * drop * 0.5],
                                color: SIMD3(0.40, 0.46, 0.34))
                }
                return
            }
            for fork in 0..<(depth > 2 ? 2 : 3) {
                let angle = Float(fork) * 2.2 + dice.roll() * 1.2, spread: Float = 0.75
                let out = simd_normalize(bend + (u * cos(angle) + v * sin(angle)) * spread + y * 0.25)
                branch(fork == 0 ? end : simd_mix(middle, end, SIMD3(repeating: 0.5 + 0.4 * abs(dice.roll()))), out,
                       length: length * (0.62 + 0.1 * dice.roll()), wide: wide * 0.55, depth: depth - 1)
            }
        }
        let trees: [(SIMD3<Float>, SIMD3<Float>, Float)] = [
            (SIMD3(-4.0, -0.4, 1.2), SIMD3(0.22, 1, 0.1), 2.4), (SIMD3(0.4, -0.4, -4.1), SIMD3(-0.15, 1, 0.2), 2.8), (SIMD3(4.0, -0.4, -1.9), SIMD3(-0.25, 1, -0.1), 2.2),
            (SIMD3(-4.3, -0.5, -3.6), SIMD3(0.1, 1, 0.15), 3.0), (SIMD3(-1.1, -0.4, 3.7), SIMD3(-0.3, 1, -0.12), 1.7), (SIMD3(5.0, -0.4, 1.2), SIMD3(0.2, 1, -0.2), 1.5),
            (SIMD3(2.6, -0.5, -4.6), SIMD3(0.2, 1, 0.1), 2.6),
        ]
        mesh.grain = 2.1
        for (foot, lean, tall) in trees {
            let heading = simd_normalize(lean)
            // Roots spreading into the mud.
            for root in 0..<5 {
                let angle = Float(root) * 1.26 + dice.roll() * 0.4
                mesh.addSwampPole(from: foot + SIMD3(cos(angle), 0, sin(angle)) * tall * 0.2 + y * 0.25, to: foot + heading * tall * 0.3,
                                  wide: tall * 0.035, sides: 4, color: dead * 0.9, dice: &dice)
            }
            mesh.smoothing = 0.8
            branch(foot, heading, length: tall, wide: tall * 0.075, depth: 3)
            mesh.smoothing = 0
        }
        mesh.grain = 1
        // Stumps and a fallen trunk lying in the water.
        for (at, tall) in [(SIMD3<Float>(1.0, -0.5, 3.4), Float(0.75)), (SIMD3(-2.9, -0.5, 2.9), 0.9), (SIMD3(3.4, -0.5, -3.3), 0.7)] {
            mesh.addLoft([ring(at, x * 0.2, z * 0.2, sides: 6), ring(at + y * tall, x * 0.13, z * 0.13, sides: 6, phase: 0.3),
                          ring(at + SIMD3(0.04, tall + 0.18, 0.02), x * 0.03, z * 0.05, sides: 6)], color: dead * 0.9, variation: 0.12, dice: &dice)
        }
        mesh.addSwampPole(from: SIMD3(-3.3, -0.08, -0.3), to: SIMD3(-4.9, 0.12, -1.6), wide: 0.16, sides: 6, color: dead * 0.85, dice: &dice)

        // The rowing boat, down by the stern with water in it: ribs of points
        // joined into strakes, two thwarts and an oar still in it.
        let afloat = simd_float4x4.translation(SIMD3(1.2, -0.02, 2.6)) * simd_float4x4(simd_quatf(angle: 0.5, axis: y))
            * simd_float4x4(simd_quatf(angle: 0.22, axis: z)) * simd_float4x4(simd_quatf(angle: 0.3, axis: x))
        func placed(_ point: SIMD3<Float>) -> SIMD3<Float> { let p = afloat * SIMD4(point, 1); return SIMD3(p.x, p.y, p.z) }
        let stations: [(at: Float, beam: Float, sheer: Float)] = [(-0.85, 0.24, 0.27), (-0.5, 0.31, 0.25), (0, 0.33, 0.24), (0.45, 0.27, 0.26), (0.78, 0.15, 0.3), (1.0, 0.0, 0.36)]
        func rib(_ station: (at: Float, beam: Float, sheer: Float)) -> [SIMD3<Float>] {
            let rise: Float = station.beam == 0 ? 0.1 : 0
            return [SIMD3(station.at, station.sheer, -station.beam), SIMD3(station.at, 0.07 + rise, -station.beam * 0.72), SIMD3(station.at - rise * 1.2, rise * 0.4, 0),
                    SIMD3(station.at, 0.07 + rise, station.beam * 0.72), SIMD3(station.at, station.sheer, station.beam)].map(placed)
        }
        let hull = SIMD3<Float>(0.34, 0.42, 0.40)
        for (aft, fore) in zip(stations, stations.dropFirst()) {
            let a = rib(aft), b = rib(fore)
            for strake in 0..<4 {
                mesh.addFin([a[strake], b[strake], b[strake + 1], a[strake + 1]], color: (strake == 0 || strake == 3 ? hull : hull * 0.8) * (1 + 0.08 * dice.roll()))
            }
        }
        mesh.addFin(rib(stations[0]), color: hull * 0.9)
        for seat: Float in [-0.35, 0.4] {
            let reach: Float = seat < 0 ? 0.3 : 0.27
            mesh.addFin([placed(SIMD3(seat - 0.07, 0.19, -reach)), placed(SIMD3(seat + 0.07, 0.19, -reach)), placed(SIMD3(seat + 0.07, 0.19, reach)), placed(SIMD3(seat - 0.07, 0.19, reach))],
                        color: plank * 1.1)
        }
        mesh.addSwampPole(from: placed(SIMD3(-0.6, 0.12, 0.1)), to: placed(SIMD3(0.75, 0.42, -0.36)), wide: 0.02, sides: 5, color: plank * 1.2, dice: &dice)
        mesh.addFin([placed(SIMD3(0.75, 0.42, -0.36)), placed(SIMD3(0.8, 0.47, -0.33)), placed(SIMD3(1.08, 0.5, -0.47)), placed(SIMD3(1.04, 0.44, -0.52))], color: plank * 1.2)

        // Reeds in clumps round the banks and the stilts, some with brown heads.
        let clumps: [SIMD3<Float>] = [SIMD3(-0.3, 0, -0.3), SIMD3(-3.0, 0, -0.4), SIMD3(-3.4, 0, 1.9), SIMD3(0.9, 0, -3.3), SIMD3(3.2, 0, -1.3), SIMD3(2.3, 0, 1.6),
                                      SIMD3(-0.5, 0, 3.4), SIMD3(4.6, 0, 0.8), SIMD3(-1.9, 0, 0.4), SIMD3(3.9, 0, 3.4), SIMD3(-1.3, 0, 1.9), SIMD3(-4.6, 0, -2.2)]
        for clump in clumps {
            for _ in 0..<11 {
                let at = clump + SIMD3(0.4 * dice.roll(), -0.3, 0.4 * dice.roll())
                let tall = 1.0 + 0.4 * dice.roll(), lean = SIMD3(0.14 * dice.roll(), 0, 0.14 * dice.roll())
                let head = dice.roll() > 0.3
                mesh.addLoft([ring(at, x * 0.016, z * 0.016, sides: 3), ring(at + y * tall + lean, x * 0.006, z * 0.006, sides: 3)],
                             color: reed * (1 + 0.15 * dice.roll()), caps: false, variation: 0.15, dice: &dice)
                if head {
                    let top = at + y * tall + lean
                    mesh.addLoft([ring(top - y * 0.16, x * 0.022, z * 0.022, sides: 5), ring(top - y * 0.02, x * 0.022, z * 0.022, sides: 5)],
                                 color: SIMD3(0.34, 0.22, 0.13), dice: &dice)
                }
            }
        }
        // Lily pads, a few in flower.
        for _ in 0..<26 {
            let at = SIMD3(0.8 + 3.4 * dice.roll(), 0.012, 1.6 + 3.2 * dice.roll())
            if at.x > 2.8 && at.x < 5.2 && at.z > 1.9 && at.z < 2.7 { continue }
            let size = 0.13 + 0.05 * dice.roll()
            let pad = ring(at, x * size, z * size, sides: 9, phase: dice.roll())
            mesh.addFace(Array(pad.dropLast()), color: SIMD3(0.26, 0.46, 0.24), awayFrom: below, shade: 1 + 0.12 * dice.roll())
            if dice.roll() > 0.55 {
                mesh.addBlob(center: at + y * 0.04, radii: SIMD3(0.045, 0.035, 0.045), color: SIMD3(0.92, 0.90, 0.74), detail: 0, jitter: 0.2, dice: &dice)
            }
        }

        // The will-o'-the-wisp: a pale flame round a bright core, on a bone of its own.
        let wisp = SIMD3<Float>(0.3, 0.42, 1.2)
        mesh.addFlame(root: wisp - y * 0.1, tall: 0.3, wide: 0.075, color: SIMD3(0.45, 1.0, 0.62), dice: &dice, skin: rigid(1))
        mesh.glow = 1
        mesh.addBlob(center: wisp, radii: SIMD3(repeating: 0.06), color: SIMD3(0.86, 1.0, 0.88), detail: 1, jitter: 0.05, dice: &dice, skin: rigid(1))
        for spark in 0..<3 {
            mesh.addBlob(center: wisp + SIMD3(0.1 * dice.roll(), -0.16 - 0.07 * Float(spark), 0.1 * dice.roll()), radii: SIMD3(repeating: 0.022 - 0.004 * Float(spark)),
                         color: SIMD3(0.6, 1.0, 0.7), detail: 0, jitter: 0.05, dice: &dice, skin: rigid(1))
        }
        mesh.glow = 0

        /// Where the wisp has wandered: a slow figure of eight over the open water, bobbing.
        func wander(_ time: Float) -> SIMD3<Float> {
            SIMD3(1.1 * sin(time * 0.45), 0.1 * sin(time * 1.7), 0.6 * sin(time * 0.9))
        }
        var model = BoundModel(mesh: mesh, spacing: LowPoly.spacing)
        model.doubleSided = true        // the boat's strakes and the hanging moss are sheets
        model.framing = (SIMD3(0.7, 0.9, 0.3), 4.4)
        var demo = DemoModel(name: "swamp", model: model, isAnimated: true, pose: { time in
            guard let time else { return [matrix_identity_float4x4, matrix_identity_float4x4] }
            return [matrix_identity_float4x4, .translation(wander(time)) * Flame.bone(root: wisp - SIMD3(0, 0.1, 0), time: time * 0.5)]
        })
        demo.water = 0
        demo.lamps = { time in
            // The wisp's green light goes where it goes, pulsing slowly; the window and the lantern are steady.
            let place = wisp + (time.map(wander) ?? .zero)
            let pulse = time.map { 0.85 + 0.15 * sin($0 * 2.3) } ?? 1
            return [Lamp(kind: .point, position: place + SIMD3(0, 0.1, 0), color: SIMD3(0.50, 1.0, 0.62) * 1.5 * pulse, range: 3.4, absolute: true),
                    Lamp(kind: .point, position: pane + SIMD3(0, -0.05, 0.3), color: SIMD3(1.0, 0.72, 0.36) * 1.1, range: 2.6, absolute: true),
                    Lamp(kind: .point, position: lantern + SIMD3(0.12, -0.05, 0), color: SIMD3(1.0, 0.70, 0.34) * 1.2, range: 2.8, absolute: true)]
        }
        return demo
    }
}

fileprivate extension SkinnedMesh {
    /// A pole or bough from one point to another, of one thickness.
    mutating func addSwampPole(from: SIMD3<Float>, to: SIMD3<Float>, wide: Float, sides: Int = 5, color: SIMD3<Float>,
                               dice: inout Dice, skin: Skin = rigid(0)) {
        let along = simd_normalize(to - from)
        let u = simd_normalize(simd_cross(along, abs(along.y) > 0.9 ? SIMD3(1, 0, 0) : SIMD3(0, 1, 0))), v = simd_cross(along, u)
        addLoft([ring(from, u * wide, v * wide, sides: sides), ring(to, u * wide, v * wide, sides: sides)], color: color, variation: 0.1, dice: &dice, skin: skin)
    }
}
