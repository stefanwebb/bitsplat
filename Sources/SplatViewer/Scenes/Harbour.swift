import Foundation
import simd

extension SceneDefaults {
    static let harbour = "--lit --shadows --sky --clouds 0.35 --horizon-bands 3 --sun-position 245,6 --sun 0.6 --ambient 0.26 --fog 0.3 --fog-falloff 0.5 --bloom 0.5 --bloom-threshold 0.7 --ao 0.4 --water-clarity 0.35"
}

fileprivate extension SkinnedMesh {
    /// A box turned any way: its centre and its three half-edges. Each side
    /// is laid as a row of near-square faces, so a long thin side is not
    /// covered as wastefully as one long face would be.
    mutating func addSlab(_ c: SIMD3<Float>, _ u: SIMD3<Float>, _ v: SIMD3<Float>, _ w: SIMD3<Float>, color: SIMD3<Float>,
                          dice: inout Dice, skin: Skin = rigid(0)) {
        for (normal, p, q) in [(u, v, w), (v, w, u), (w, u, v)] {
            for side: Float in [-1, 1] {
                let (long, short) = simd_length(p) >= simd_length(q) ? (p, q) : (q, p)
                let pieces = min(max(Int((simd_length(long) / max(simd_length(short), 1e-4)).rounded()), 1), 16)
                let shade = 1 + 0.05 * dice.roll(), middle = c + normal * side
                for piece in 0..<pieces {
                    let from = long * (Float(piece) / Float(pieces) * 2 - 1), to = long * (Float(piece + 1) / Float(pieces) * 2 - 1)
                    addFace([middle + from - short, middle + to - short, middle + to + short, middle + from + short], color: color, awayFrom: c, shade: shade, skin: skin)
                }
            }
        }
    }

    /// A box with its sides along the axes.
    mutating func addBlock(center: SIMD3<Float>, half: SIMD3<Float>, color: SIMD3<Float>, dice: inout Dice, skin: Skin = rigid(0)) {
        addSlab(center, SIMD3(half.x, 0, 0), SIMD3(0, half.y, 0), SIMD3(0, 0, half.z), color: color, dice: &dice, skin: skin)
    }

    /// A round rod from one point to another, in as many lengths as keep its faces near square.
    mutating func addRod(_ a: SIMD3<Float>, _ b: SIMD3<Float>, radius: Float, sides: Int = 5, color: SIMD3<Float>, caps: Bool = true,
                         dice: inout Dice, skin: Skin = rigid(0)) {
        let along = simd_normalize(b - a)
        let u = simd_normalize(simd_cross(along, abs(along.y) > 0.9 ? SIMD3(1, 0, 0) : SIMD3(0, 1, 0))), v = simd_cross(along, u)
        let pieces = min(max(Int(simd_distance(a, b) / (radius * 6 / Float(sides) * 8)), 1), 3)
        addLoft((0...pieces).map { ring(simd_mix(a, b, SIMD3(repeating: Float($0) / Float(pieces))), u * radius, v * radius, sides: sides) },
                color: color, caps: caps, dice: &dice, skin: skin)
    }
}
/// A small harbour at dusk: a stone quay with a net loft, a wooden jetty on
/// piles standing in the scene's own water, a rowing boat and a fishing boat
/// moored to it, nets drying on a rack, crates, barrels and coiled rope, and
/// a lighthouse on a rock beyond the quay's end. The boats bob and rock on
/// bones of their own and their mooring ropes follow them; a buoy nods, and
/// the fishing boat's pennant flutters. The lighthouse's lamp is a spot lamp
/// that turns round the tower, with a faint cone of light that turns with it.
extension LowPoly {
    static func harbour() -> DemoModel {
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        let rowboat = 1, smack = 2, beam = 3, buoy = 4, pennant = 5, boneCount = 6
        var mesh = SkinnedMesh()
        mesh.boneCount = boneCount
        var dice = Dice(307)
        let wood = SIMD3<Float>(0.52, 0.38, 0.25), darkWood = SIMD3<Float>(0.30, 0.22, 0.15), stone = SIMD3<Float>(0.56, 0.55, 0.54)
        let paleStone = SIMD3<Float>(0.68, 0.66, 0.62), iron = SIMD3<Float>(0.14, 0.13, 0.14), hemp = SIMD3<Float>(0.76, 0.66, 0.46)
        let weed = SIMD3<Float>(0.22, 0.36, 0.24), lampLight = SIMD3<Float>(1.0, 0.78, 0.4)

        // There is no sea bed: the water is deep, and what stands in it fades into the blue.

        // MARK: The quay

        // A block of masonry along the back, its seaward faces laid in courses
        // (weedy below the tide line), its top flagged, with a paler coping along the edge.
        let quayTop: Float = 0.7, quayFront: Float = -1.5, quayEnd: Float = 2.2, quayLeft: Float = -5.5, quayBack: Float = -5.7, quayFoot: Float = -1.7
        mesh.grain = 2
        mesh.addBricks(origin: SIMD3(quayLeft, 0.12, quayFront), u: x * (quayEnd - quayLeft), v: y * (quayTop - 0.12), inside: SIMD3(0, 0, -4), color: stone,
                       course: 0.2, length: 0.5, variation: 0.1, dice: &dice)
        mesh.addBricks(origin: SIMD3(quayEnd, 0.12, quayBack), u: z * (quayFront - quayBack), v: y * (quayTop - 0.12), inside: SIMD3(0, 0, -4), color: stone,
                       course: 0.2, length: 0.5, variation: 0.1, dice: &dice)
        mesh.grain = 2.5
        mesh.addBricks(origin: SIMD3(quayLeft, quayFoot, quayFront), u: x * (quayEnd - quayLeft), v: y * (0.12 - quayFoot), inside: SIMD3(0, 0, -4),
                       color: simd_mix(stone, weed, SIMD3(repeating: 0.55)), course: 0.3, length: 0.6, variation: 0.14, dice: &dice)
        mesh.addBricks(origin: SIMD3(quayEnd, quayFoot, quayBack), u: z * (quayFront - quayBack), v: y * (0.12 - quayFoot), inside: SIMD3(0, 0, -4),
                       color: simd_mix(stone, weed, SIMD3(repeating: 0.55)), course: 0.3, length: 0.6, variation: 0.14, dice: &dice)
        mesh.grain = 4
        mesh.addFace([SIMD3(quayLeft, quayFoot, quayBack), SIMD3(quayLeft, quayFoot, quayFront), SIMD3(quayLeft, quayTop, quayFront), SIMD3(quayLeft, quayTop, quayBack)],
                     color: stone * 0.9, awayFrom: SIMD3(0, 0, -4))
        mesh.addFace([SIMD3(quayLeft, quayFoot, quayBack), SIMD3(quayEnd, quayFoot, quayBack), SIMD3(quayEnd, quayTop, quayBack), SIMD3(quayLeft, quayTop, quayBack)],
                     color: stone * 0.9, awayFrom: SIMD3(0, 0, -4))
        mesh.grain = 2
        mesh.addFlagstones(corner: SIMD3(quayLeft, quayTop - 0.004, quayBack), across: 11, deep: 6, size: 0.7, paleStone * 0.92, stone, mossy: 0.04, dice: &dice)
        mesh.grain = 1.3
        for slab in 0..<11 {
            mesh.addBlock(center: SIMD3(quayLeft + 0.35 + 0.7 * Float(slab), quayTop + 0.02, quayFront - 0.16), half: SIMD3(0.34, 0.035, 0.18),
                          color: paleStone * (1 + 0.06 * dice.roll()), dice: &dice)
        }
        for slab in 0..<5 {
            mesh.addBlock(center: SIMD3(quayEnd - 0.16, quayTop + 0.02, quayBack + 0.35 + 0.7 * Float(slab)), half: SIMD3(0.18, 0.035, 0.34),
                          color: paleStone * (1 + 0.06 * dice.roll()), dice: &dice)
        }
        // Iron mooring bollards along the edge, and a ladder down to the water.
        func bollard(_ at: SIMD3<Float>) {
            mesh.smoothing = 1.0
            mesh.addLoft([ring(at, x * 0.1, z * 0.1, sides: 8), ring(at + y * 0.24, x * 0.075, z * 0.075, sides: 8), ring(at + y * 0.28, x * 0.13, z * 0.13, sides: 8),
                          ring(at + y * 0.34, x * 0.11, z * 0.11, sides: 8)], color: iron * 1.6, dice: &dice)
            mesh.smoothing = 0
        }
        let bollards: [SIMD3<Float>] = [SIMD3(-4.3, quayTop + 0.055, quayFront - 0.2), SIMD3(-2.6, quayTop + 0.055, quayFront - 0.2), SIMD3(1.3, quayTop + 0.055, quayFront - 0.2)]
        bollards.forEach(bollard)
        for side: Float in [-1, 1] {
            mesh.addRod(SIMD3(-3.5 + side * 0.17, -0.5, quayFront + 0.05), SIMD3(-3.5 + side * 0.17, quayTop + 0.4, quayFront + 0.05), radius: 0.02, sides: 4, color: iron * 1.5, dice: &dice)
        }
        for rung in 0..<6 {
            mesh.addRod(SIMD3(-3.67, -0.4 + 0.24 * Float(rung), quayFront + 0.05), SIMD3(-3.33, -0.4 + 0.24 * Float(rung), quayFront + 0.05), radius: 0.015, sides: 4, color: iron * 1.5, dice: &dice)
        }

        // The net loft at the back of the quay: a stone shed with a slate roof, a door, and a lit window.
        let shed = SIMD3<Float>(-4.2, quayTop, -4.7), shedHalf = SIMD3<Float>(1.1, 0.95, 0.8)
        mesh.grain = 1.6
        mesh.addBricks(origin: shed + SIMD3(-shedHalf.x, 0, shedHalf.z), u: x * shedHalf.x * 2, v: y * shedHalf.y * 2, inside: shed + y, color: paleStone * 0.9,
                       course: 0.19, length: 0.4, variation: 0.1, dice: &dice)
        mesh.addBricks(origin: shed + SIMD3(shedHalf.x, 0, -shedHalf.z), u: z * shedHalf.z * 2, v: y * shedHalf.y * 2, inside: shed + y, color: paleStone * 0.9,
                       course: 0.19, length: 0.4, variation: 0.1, dice: &dice)
        mesh.grain = 3
        mesh.addFace([shed + SIMD3(-shedHalf.x, 0, -shedHalf.z), shed + SIMD3(-shedHalf.x, 0, shedHalf.z), shed + SIMD3(-shedHalf.x, shedHalf.y * 2, shedHalf.z), shed + SIMD3(-shedHalf.x, shedHalf.y * 2, -shedHalf.z)],
                     color: paleStone * 0.85, awayFrom: shed + y)
        mesh.addFace([shed + SIMD3(-shedHalf.x, 0, -shedHalf.z), shed + SIMD3(shedHalf.x, 0, -shedHalf.z), shed + SIMD3(shedHalf.x, shedHalf.y * 2, -shedHalf.z), shed + SIMD3(-shedHalf.x, shedHalf.y * 2, -shedHalf.z)],
                     color: paleStone * 0.85, awayFrom: shed + y)
        mesh.grain = 1.6
        let eave = shed + y * shedHalf.y * 2, ridge: Float = 0.75
        for side: Float in [-1, 1] {
            mesh.addBricks(origin: eave + SIMD3(-shedHalf.x - 0.15, -0.1, side * (shedHalf.z + 0.15)), u: x * (shedHalf.x * 2 + 0.3), v: SIMD3(0, ridge + 0.1, -side * (shedHalf.z + 0.15)),
                           inside: shed + y, color: SIMD3(0.36, 0.38, 0.46), course: 0.22, length: 0.3, variation: 0.14, dice: &dice)
            mesh.addFace([eave + SIMD3(side * shedHalf.x, 0, -shedHalf.z), eave + SIMD3(side * shedHalf.x, 0, shedHalf.z), eave + SIMD3(side * shedHalf.x, ridge, 0)],
                         color: paleStone * 0.88, awayFrom: shed + y)
        }
        mesh.grain = 1
        mesh.addBlock(center: shed + SIMD3(-0.45, 0.6, shedHalf.z + 0.02), half: SIMD3(0.3, 0.6, 0.03), color: SIMD3(0.22, 0.36, 0.40), dice: &dice)
        mesh.addBlock(center: shed + SIMD3(-0.45, 1.24, shedHalf.z + 0.03), half: SIMD3(0.38, 0.05, 0.05), color: darkWood, dice: &dice)
        mesh.glow = 1
        let window = shed + SIMD3(0.5, 1.15, shedHalf.z + 0.02)
        mesh.addBlock(center: window, half: SIMD3(0.24, 0.26, 0.02), color: SIMD3(1.0, 0.80, 0.42), dice: &dice)
        mesh.glow = 0
        mesh.addBlock(center: window + z * 0.03, half: SIMD3(0.015, 0.26, 0.012), color: darkWood, dice: &dice)
        mesh.addBlock(center: window + z * 0.03, half: SIMD3(0.24, 0.015, 0.012), color: darkWood, dice: &dice)
        mesh.addBlock(center: window + SIMD3(0, -0.29, 0.04), half: SIMD3(0.3, 0.03, 0.05), color: paleStone, dice: &dice)
        mesh.addBlock(center: shed + SIMD3(0.6, shedHalf.y * 2 + 0.75, -0.3), half: SIMD3(0.15, 0.4, 0.15), color: SIMD3(0.52, 0.36, 0.30), dice: &dice)

        // An anchor leaning on the shed wall.
        let fluke = shed + SIMD3(0.95, 0.06, shedHalf.z + 0.42), ring0 = shed + SIMD3(0.95, 1.2, shedHalf.z + 0.06)
        let shank = simd_normalize(ring0 - fluke)
        mesh.addRod(fluke, ring0, radius: 0.03, sides: 5, color: iron * 1.4, dice: &dice)
        mesh.addRod(ring0 - shank * 0.14 - x * 0.3, ring0 - shank * 0.14 + x * 0.3, radius: 0.025, sides: 5, color: darkWood, dice: &dice)
        for side: Float in [-1, 1] {
            let tip = fluke + x * side * 0.34 + shank * 0.3
            mesh.addRod(fluke, fluke + x * side * 0.22 + shank * 0.06, radius: 0.03, sides: 5, color: iron * 1.4, dice: &dice)
            mesh.addRod(fluke + x * side * 0.22 + shank * 0.06, tip, radius: 0.028, sides: 5, color: iron * 1.4, dice: &dice)
            mesh.addFin([tip + shank * 0.06, tip - x * side * 0.12 - shank * 0.04, tip - shank * 0.14 + x * side * 0.02], color: iron * 1.4)
        }
        mesh.addLoft([ring(ring0 + shank * 0.06, x * 0.07, shank * 0.07, sides: 8), ring(ring0 + shank * 0.06 + simd_cross(x, shank) * 0.02, x * 0.07, shank * 0.07, sides: 8)],
                     color: iron * 1.4, caps: false, dice: &dice)

        // MARK: Goods on the quay

        // Barrels and crates stacked for loading, fish boxes, and coils of rope.
        mesh.grain = 1.2
        mesh.addBarrel(at: SIMD3(-1.9, quayTop, -3.9), dice: &dice)
        mesh.addBarrel(at: SIMD3(-1.3, quayTop, -4.15), dice: &dice)
        mesh.addBarrel(at: SIMD3(-1.55, quayTop, -3.4), color: SIMD3(0.46, 0.32, 0.2), dice: &dice)
        mesh.addBarrel(at: SIMD3(-0.9, quayTop + 0.27, -3.3), along: simd_normalize(SIMD3(1, 0, 0.3)), dice: &dice)
        mesh.addCrate(center: SIMD3(0.9, quayTop + 0.3, -4.3), half: SIMD3(0.36, 0.3, 0.32), dice: &dice)
        mesh.addCrate(center: SIMD3(1.55, quayTop + 0.25, -3.8), half: SIMD3(0.28, 0.25, 0.28), color: wood * 1.1, dice: &dice)
        mesh.addCrate(center: SIMD3(0.95, quayTop + 0.8, -4.3), half: SIMD3(0.26, 0.2, 0.24), color: wood * 1.15, dice: &dice)
        mesh.addCrate(center: SIMD3(0.2, quayTop + 0.2, -3.3), half: SIMD3(0.3, 0.2, 0.22), dice: &dice)
        mesh.grain = 1
        // A fish box: an open tray of silver fish.
        func fishBox(_ at: SIMD3<Float>, turn: Float, skin: @escaping Skin = rigid(0)) {
            let u = SIMD3(cos(turn), 0, sin(turn)), w = SIMD3(-sin(turn), 0, cos(turn))
            mesh.addSlab(at + y * 0.015, u * 0.26, y * 0.015, w * 0.18, color: wood * 0.8, dice: &dice, skin: skin)
            for side: Float in [-1, 1] {
                mesh.addSlab(at + y * 0.07 + u * side * 0.26, u * 0.012, y * 0.07, w * 0.18, color: wood, dice: &dice, skin: skin)
                mesh.addSlab(at + y * 0.07 + w * side * 0.18, u * 0.26, y * 0.07, w * 0.012, color: wood, dice: &dice, skin: skin)
            }
            mesh.smoothing = 1.1
            for fish in 0..<7 {
                let centre = at + y * (0.09 + 0.02 * Float(fish % 3)) + u * (Float(fish % 4) - 1.5) * 0.1 + w * (Float(fish / 4) - 0.5) * 0.14
                mesh.addBlob(center: centre, radii: SIMD3(0.045, 0.03, 0.045) + abs(w) * 0.07, color: SIMD3(0.66, 0.72, 0.78) * (1 + 0.1 * dice.roll()), detail: 0, jitter: 0.05,
                             dice: &dice, skin: skin)
            }
            mesh.smoothing = 0
        }
        fishBox(SIMD3(-2.6, quayTop, -2.6), turn: 0.3)
        fishBox(SIMD3(-2.0, quayTop, -2.3), turn: -0.2)
        fishBox(SIMD3(-2.5, quayTop + 0.145, -2.55), turn: 0.5)
        // A coil of rope: a few turns laid one on another.
        func coil(_ at: SIMD3<Float>, radius: Float = 0.2, turns: Int = 3, skin: @escaping Skin = rigid(0)) {
            mesh.smoothing = 1.0
            for turn in 0..<turns {
                let wide = radius - 0.02 * Float(turn), around = ring(at + y * (0.035 + 0.06 * Float(turn)), x * wide, z * wide, sides: 10, phase: Float(turn) * 0.5)
                for index in 0..<10 {
                    mesh.addRod(around[index], around[(index + 1) % 10], radius: 0.035, sides: 5, color: hemp * (1 + 0.08 * dice.roll()), caps: false, dice: &dice, skin: skin)
                }
            }
            mesh.smoothing = 0
        }
        coil(SIMD3(1.25, quayTop + 0.05, -2.3))
        coil(SIMD3(-4.7, quayTop, -2.4), radius: 0.24, turns: 4)
        // Nets: one hung to dry on a rack, its meshes shown as a chequer of
        // small holes, with cork floats along its foot; another in a heap.
        let rackFrom = SIMD3<Float>(-1.0, quayTop, -2.35), rackTo = SIMD3<Float>(0.8, quayTop, -2.6)
        let rackAlong = simd_normalize(rackTo - rackFrom), netColor = SIMD3<Float>(0.34, 0.46, 0.42)
        for foot in [rackFrom, rackTo] { mesh.addRod(foot, foot + y * 1.35, radius: 0.035, sides: 5, color: darkWood, dice: &dice) }
        mesh.addRod(rackFrom + y * 1.3 - rackAlong * 0.12, rackTo + y * 1.3 + rackAlong * 0.12, radius: 0.028, sides: 5, color: darkWood, dice: &dice)
        let cells = Int(simd_distance(rackFrom, rackTo) / 0.09), rows = 11
        // The net hangs in a slight belly, fuller towards its foot.
        func knot(_ i: Int, _ j: Int) -> SIMD3<Float> {
            let across = Float(i) / Float(cells), down = Float(j) / Float(rows)
            return simd_mix(rackFrom, rackTo, SIMD3(repeating: across)) + y * (1.28 - down * 1.05) + simd_cross(y, rackAlong) * 0.12 * down * sin(.pi * across)
        }
        for i in 0..<cells {
            for j in 0..<rows where (i + j) % 2 == 0 {
                mesh.addFin([knot(i, j), knot(i + 1, j), knot(i + 1, j + 1), knot(i, j + 1)], color: netColor * (1 + 0.1 * dice.roll()))
            }
        }
        for float in stride(from: 0, through: cells, by: 2) {
            mesh.addBlob(center: knot(float, rows) - y * 0.03, radii: SIMD3(repeating: 0.04), color: SIMD3(0.90, 0.45, 0.15), detail: 0, jitter: 0.05, dice: &dice)
        }
        mesh.addBlob(center: SIMD3(-3.2, quayTop + 0.12, -3.2), radii: SIMD3(0.45, 0.16, 0.36), color: netColor * 0.9, detail: 1, jitter: 0.25, variation: 0.16, dice: &dice)
        for float in 0..<5 {
            mesh.addBlob(center: SIMD3(-3.2 + 0.3 * cos(Float(float) * 1.4), quayTop + 0.2, -3.2 + 0.25 * sin(Float(float) * 1.4)), radii: SIMD3(repeating: 0.04),
                         color: SIMD3(0.90, 0.45, 0.15), detail: 0, jitter: 0.05, dice: &dice)
        }
        // Lamp posts on the quay: an iron post with an arm and a lantern.
        var lanterns: [SIMD3<Float>] = []
        func lampPost(_ at: SIMD3<Float>, arm: SIMD3<Float>, tall: Float = 2.1) {
            mesh.addLoft([ring(at, x * 0.07, z * 0.07, sides: 6), ring(at + y * 0.25, x * 0.035, z * 0.035, sides: 6), ring(at + y * tall, x * 0.028, z * 0.028, sides: 6)],
                         color: iron * 1.3, dice: &dice)
            mesh.addRod(at + y * (tall - 0.05), at + y * (tall - 0.05) + arm * 0.36, radius: 0.016, sides: 4, color: iron * 1.3, dice: &dice)
            mesh.addRod(at + y * (tall - 0.3), at + y * (tall - 0.05) + arm * 0.26, radius: 0.012, sides: 4, color: iron * 1.3, dice: &dice)
            lanterns.append(mesh.addLantern(top: at + y * (tall - 0.05) + arm * 0.33, chain: 0.1, dice: &dice))
        }
        lampPost(SIMD3(1.75, quayTop + 0.05, -1.9), arm: simd_normalize(SIMD3(-1, 0, 0.4)))
        lampPost(SIMD3(-0.3, quayTop, -5.2), arm: z)

        // MARK: The jetty

        // Cross planks on two stringers, carried on pairs of piles that stand
        // in the water, dark and weedy below the tide line. A lamp post
        // stands at its far end.
        let jettyX: Float = -0.6, jettyWide: Float = 0.68, deck: Float = 0.58, jettyEnd: Float = 3.4
        var plank = quayFront
        while plank < jettyEnd - 0.05 {
            let deep = min(0.21, jettyEnd - plank)
            mesh.addBlock(center: SIMD3(jettyX + 0.02 * dice.roll(), deck - 0.025, plank + deep / 2), half: SIMD3(jettyWide + 0.02 * dice.roll(), 0.025, deep / 2 - 0.008),
                          color: wood * (1 + 0.14 * dice.roll()), dice: &dice)
            plank += 0.21
        }
        mesh.addBlock(center: SIMD3(jettyX, quayTop - 0.06, quayFront + 0.12), half: SIMD3(jettyWide, 0.03, 0.12), color: wood * 0.9, dice: &dice)
        for side: Float in [-1, 1] {
            mesh.addBlock(center: SIMD3(jettyX + side * (jettyWide - 0.12), deck - 0.12, (quayFront + jettyEnd) / 2), half: SIMD3(0.05, 0.07, (jettyEnd - quayFront) / 2), color: darkWood, dice: &dice)
        }
        var piles: [SIMD3<Float>] = []
        func pile(_ at: SIMD3<Float>, top: Float) {
            mesh.smoothing = 1.0
            mesh.grain = 2
            mesh.addLoft([ring(SIMD3(at.x, -1.7, at.z), x * 0.1, z * 0.1, sides: 7), ring(SIMD3(at.x, -0.05, at.z), x * 0.095, z * 0.095, sides: 7)],
                         color: simd_mix(darkWood, weed, SIMD3(repeating: 0.5)), caps: false, variation: 0.12, dice: &dice)
            mesh.grain = 1
            mesh.addLoft([ring(SIMD3(at.x, -0.05, at.z), x * 0.095, z * 0.095, sides: 7), ring(SIMD3(at.x, 0.14, at.z), x * 0.092, z * 0.092, sides: 7)],
                         color: darkWood * 0.75, caps: false, variation: 0.12, dice: &dice)
            mesh.addLoft([ring(SIMD3(at.x, 0.14, at.z), x * 0.092, z * 0.092, sides: 7), ring(SIMD3(at.x, top, at.z), x * 0.085, z * 0.085, sides: 7)],
                         color: wood * 0.85, variation: 0.12, dice: &dice)
            mesh.smoothing = 0
        }
        for along in [Float(-0.75), 0.6, 2.0, 3.3] {
            for side: Float in [-1, 1] {
                let at = SIMD3(jettyX + side * (jettyWide + 0.05), 0, along)
                pile(at, top: deck + 0.34 + 0.06 * dice.roll())
                piles.append(at)
            }
            mesh.addBlock(center: SIMD3(jettyX, deck - 0.24, along), half: SIMD3(jettyWide + 0.05, 0.05, 0.04), color: darkWood, dice: &dice)
            mesh.addRod(SIMD3(jettyX - jettyWide, 0.12, along + 0.05), SIMD3(jettyX + jettyWide, deck - 0.3, along + 0.05), radius: 0.03, sides: 4, color: darkWood * 0.9, dice: &dice)
        }
        lampPost(SIMD3(jettyX + 0.45, deck, 3.2), arm: simd_normalize(SIMD3(-1, 0, 0.3)), tall: 1.75)
        // On the deck: a coil of rope, a crate, a bucket and a fish box.
        coil(SIMD3(jettyX + 0.3, deck, 2.6), radius: 0.17)
        mesh.addCrate(center: SIMD3(jettyX - 0.3, deck + 0.18, 0.1), half: SIMD3(0.22, 0.18, 0.2), dice: &dice)
        fishBox(SIMD3(jettyX + 0.25, deck, 1.0), turn: 1.5)
        mesh.addLoft([ring(SIMD3(jettyX - 0.35, deck, 1.9), x * 0.09, z * 0.09, sides: 8), ring(SIMD3(jettyX - 0.35, deck + 0.2, 1.9), x * 0.11, z * 0.11, sides: 8)],
                     color: wood * 1.1, dice: &dice)

        // MARK: Boats

        // A boat is a row of sections from stern to bow, each a gunwale, a
        // bilge and the keel, skinned inside and out, with a floor above the
        // waterline (the water is drawn wherever a ray meets its plane first,
        // so nothing a boat shows inside may lie below it).
        func hull(_ boat: Hull, bone: Int, paint: SIMD3<Float>, bottom: SIMD3<Float>, trim: SIMD3<Float>) {
            let skin = rigid(bone), stations = 9, floor: Float = 0.1
            func section(_ index: Int) -> [SIMD3<Float>] {
                let t = Float(index) / Float(stations), along = (t - 0.5) * boat.long, half = boat.half(t), top = boat.gunwale(t), low = boat.keel(t)
                let bilge = low + (top - low) * 0.28
                return [boat.place(along, -half, top), boat.place(along, -half * 0.74, bilge), boat.place(along, 0, low),
                        boat.place(along, half * 0.74, bilge), boat.place(along, half, top)]
            }
            let middle = boat.place(0, 0, 0.15)
            for index in 0..<stations {
                let near = section(index), far = section(index + 1)
                for strake in 0..<4 {
                    let corners = [near[strake], near[strake + 1], far[strake + 1], far[strake]]
                    let centre = corners.reduce(.zero, +) / 4, axis = boat.place((Float(index) + 0.5) / Float(stations) * boat.long - boat.long / 2, 0, 0.3)
                    let shade = 1 + 0.07 * dice.roll()
                    mesh.addFace(corners, color: strake == 0 || strake == 3 ? paint : bottom, awayFrom: axis, shade: shade, skin: skin)
                    mesh.addFace(corners, color: wood * 0.9, awayFrom: centre + (centre - axis) * 10, shade: shade, skin: skin)
                }
                // The floor boards, and the gunwale's rail.
                let t0 = Float(index) / Float(stations), t1 = Float(index + 1) / Float(stations)
                let a0 = (t0 - 0.5) * boat.long, a1 = (t1 - 0.5) * boat.long, w0 = boat.half(t0) * 0.84, w1 = boat.half(t1) * 0.84
                let h0 = max(floor, boat.keel(t0) + 0.2), h1 = max(floor, boat.keel(t1) + 0.2)
                mesh.addFace([boat.place(a0, -w0, h0), boat.place(a0, w0, h0), boat.place(a1, w1, h1), boat.place(a1, -w1, h1)], color: wood * 1.05, awayFrom: boat.place(a0, 0, -50),
                             shade: 1 + 0.1 * dice.roll(), skin: skin)
                for edge in [0, 4] {
                    mesh.addRod(near[edge] + y * 0.01, far[edge] + y * 0.01, radius: 0.022, sides: 4, color: trim, caps: false, dice: &dice, skin: skin)
                }
            }
            // The transom closes the stern; a stem post stands at the bow.
            let stern = section(0)
            mesh.addFace(stern, color: paint * 0.95, awayFrom: middle, skin: skin)
            mesh.addFace(stern, color: wood * 0.85, awayFrom: boat.place(-boat.long, 0, 0.15), skin: skin)
            mesh.addRod(boat.place(boat.long / 2, 0, boat.keel(1)), boat.place(boat.long / 2 + 0.02, 0, boat.gunwale(1) + 0.1), radius: 0.03, sides: 4, color: trim, dice: &dice, skin: skin)
        }
        // A thwart across the boat at `t`.
        func thwart(_ boat: Hull, _ t: Float, bone: Int) {
            mesh.addSlab(boat.place((t - 0.5) * boat.long, 0, boat.gunwale(t) - 0.1), boat.fore * 0.09, y * 0.018, boat.side * boat.half(t) * 0.97, color: wood * 1.1, dice: &dice, skin: rigid(bone))
        }
        // A rope from a fixed point to a point on a boat: it sags, and each part follows the boat the more the nearer it is to it.
        func mooring(from: SIMD3<Float>, to: SIMD3<Float>, bone: Int) {
            let follow: Skin = { p in
                let t = min(max(simd_dot(p - from, to - from) / simd_length_squared(to - from), 0), 1)
                return (SIMD4(0, UInt32(bone), 0, 0), SIMD4(1 - t, t, 0, 0))
            }
            let parts = 7
            func point(_ index: Int) -> SIMD3<Float> {
                let t = Float(index) / Float(parts)
                return simd_mix(from, to, SIMD3(repeating: t)) - y * 0.6 * simd_distance(from, to) * 0.3 * t * (1 - t)
            }
            for part in 0..<parts { mesh.addRod(point(part), point(part + 1), radius: 0.014, sides: 4, color: hemp, caps: false, dice: &dice, skin: follow) }
        }

        // The rowing boat, on the jetty's seaward side: thwarts, a pair of oars shipped across them, and a fish box.
        let skiff = Hull(at: SIMD3(1.05, 0, 1.25), fore: simd_normalize(SIMD3(0.12, 0, 1)), side: simd_normalize(SIMD3(1, 0, -0.12)), long: 1.9, wide: 0.86)
        hull(skiff, bone: rowboat, paint: SIMD3(0.20, 0.42, 0.50), bottom: SIMD3(0.48, 0.20, 0.16), trim: SIMD3(0.90, 0.86, 0.74))
        thwart(skiff, 0.14, bone: rowboat)
        thwart(skiff, 0.45, bone: rowboat)
        thwart(skiff, 0.72, bone: rowboat)
        for side: Float in [-1, 1] {
            let grip = skiff.place(-0.75, side * 0.12, 0.3), blade = skiff.place(0.6, side * 0.2, 0.42)
            mesh.addRod(grip, blade, radius: 0.02, sides: 5, color: wood * 1.2, dice: &dice, skin: rigid(rowboat))
            mesh.addSlab(blade + skiff.fore * 0.16, skiff.fore * 0.17, y * 0.008, skiff.side * 0.06, color: wood * 1.2, dice: &dice, skin: rigid(rowboat))
        }
        fishBox(skiff.place(-0.28, 0, 0.1), turn: 1.45, skin: rigid(rowboat))
        mooring(from: SIMD3(piles[5].x, deck + 0.3, piles[5].z), to: skiff.place(0.93, 0, skiff.gunwale(1) + 0.02), bone: rowboat)
        mooring(from: SIMD3(piles[3].x, deck + 0.3, piles[3].z), to: skiff.place(-0.93, -0.2, skiff.gunwale(0)), bone: rowboat)

        // The fishing smack, on the other side: bigger, with a short
        // foredeck, a mast with its sail furled on the yard, a lantern at
        // the mast, a pennant, nets and a barrel aboard.
        let boat = Hull(at: SIMD3(-2.75, 0, 0.85), fore: simd_normalize(SIMD3(-0.1, 0, -1)), side: simd_normalize(SIMD3(-1, 0, 0.1)), long: 2.9, wide: 1.2)
        let aboard = rigid(smack)
        hull(boat, bone: smack, paint: SIMD3(0.62, 0.20, 0.16), bottom: SIMD3(0.16, 0.20, 0.22), trim: SIMD3(0.90, 0.80, 0.50))
        thwart(boat, 0.2, bone: smack)
        thwart(boat, 0.5, bone: smack)
        for index in 0..<3 {
            let t0 = 0.76 + 0.08 * Float(index), t1 = t0 + 0.08
            mesh.addFace([boat.place((t0 - 0.5) * boat.long, -boat.half(t0), boat.gunwale(t0) - 0.02), boat.place((t0 - 0.5) * boat.long, boat.half(t0), boat.gunwale(t0) - 0.02),
                          boat.place((t1 - 0.5) * boat.long, boat.half(t1), boat.gunwale(t1) - 0.02), boat.place((t1 - 0.5) * boat.long, -boat.half(t1), boat.gunwale(t1) - 0.02)],
                         color: wood * 1.1, awayFrom: boat.place(0, 0, -50), shade: 1 + 0.08 * dice.roll(), skin: aboard)
        }
        let step = boat.place(0.25, 0, 0.1), masthead = boat.place(0.25, 0, 2.7)
        mesh.addLoft([ring(step, boat.fore * 0.05, boat.side * 0.05, sides: 6), ring(masthead, boat.fore * 0.03, boat.side * 0.03, sides: 6)], color: wood * 1.1, dice: &dice, skin: aboard)
        // The yard, lowered and lashed along the boat, with the sail rolled on it.
        let yardAft = boat.place(-1.2, 0.05, 0.95), yardFore = boat.place(1.1, 0.05, 1.5)
        mesh.addRod(yardAft, yardFore, radius: 0.028, sides: 5, color: wood, dice: &dice, skin: aboard)
        mesh.smoothing = 1.0
        let roll = simd_normalize(yardFore - yardAft)
        for bundle in 0..<6 {
            let from = yardAft + roll * (0.15 + 0.36 * Float(bundle)) - y * 0.07, to = from + roll * 0.34
            mesh.addLoft([ring(from, boat.side * 0.05, y * 0.05, sides: 7), ring((from + to) / 2, boat.side * 0.085, y * 0.085, sides: 7), ring(to, boat.side * 0.05, y * 0.05, sides: 7)],
                         color: SIMD3(0.88, 0.82, 0.68) * (1 + 0.05 * dice.roll()), caps: false, dice: &dice, skin: aboard)
        }
        mesh.smoothing = 0
        // Stays from the masthead to bow and stern.
        mesh.addRod(masthead - y * 0.1, boat.place(boat.long / 2, 0, boat.gunwale(1) + 0.08), radius: 0.008, sides: 3, color: hemp * 0.8, caps: false, dice: &dice, skin: aboard)
        mesh.addRod(masthead - y * 0.1, boat.place(-boat.long / 2, 0, boat.gunwale(0)), radius: 0.008, sides: 3, color: hemp * 0.8, caps: false, dice: &dice, skin: aboard)
        // The pennant at the masthead, on a bone of its own.
        let flagAt = masthead - y * 0.04
        mesh.addFin([flagAt, flagAt - y * 0.2, flagAt - boat.fore * 0.5 - y * 0.1], color: SIMD3(0.90, 0.75, 0.20), skin: rigid(pennant))
        // The lantern, on a hook on the mast.
        let hook = boat.place(0.25, 0, 1.75)
        mesh.addRod(hook, hook + boat.side * 0.2, radius: 0.012, sides: 4, color: iron, dice: &dice, skin: aboard)
        let mastLamp = mesh.addLantern(top: hook + boat.side * 0.18, chain: 0.08, dice: &dice, skin: aboard)
        // Aboard: a heap of net with floats, a barrel and a fish box.
        mesh.addBlob(center: boat.place(-0.75, 0.05, 0.22), radii: SIMD3(0.3, 0.14, 0.3), color: netColor, detail: 1, jitter: 0.25, variation: 0.16, dice: &dice, skin: aboard)
        for float in 0..<4 {
            mesh.addBlob(center: boat.place(-0.75 + 0.2 * cos(Float(float) * 1.7), 0.05 + 0.2 * sin(Float(float) * 1.7), 0.32), radii: SIMD3(repeating: 0.04),
                         color: SIMD3(0.90, 0.45, 0.15), detail: 0, jitter: 0.05, dice: &dice, skin: aboard)
        }
        mesh.addBarrel(at: boat.place(0.72, 0.1, 0.1), radius: 0.17, tall: 0.45, dice: &dice, skin: aboard)
        fishBox(boat.place(-0.1, -0.12, 0.1), turn: 1.5, skin: aboard)
        mooring(from: SIMD3(piles[2].x, deck + 0.3, piles[2].z), to: boat.place(-1.42, 0.2, boat.gunwale(0)), bone: smack)
        mooring(from: bollards[1] + y * 0.26, to: boat.place(1.45, 0, boat.gunwale(1) + 0.02), bone: smack)

        // A buoy out in the water: a red cone on a float, nodding.
        let buoyAt = SIMD3<Float>(2.9, 0, 3.2)
        mesh.smoothing = 1.0
        mesh.addLoft([ring(buoyAt - y * 0.2, x * 0.12, z * 0.12, sides: 8), ring(buoyAt - y * 0.02, x * 0.22, z * 0.22, sides: 8), ring(buoyAt + y * 0.1, x * 0.2, z * 0.2, sides: 8),
                      ring(buoyAt + y * 0.5, x * 0.05, z * 0.05, sides: 8)], color: SIMD3(0.80, 0.18, 0.14), dice: &dice, skin: rigid(buoy))
        mesh.smoothing = 0
        mesh.addLoft([ring(buoyAt + y * 0.2, x * 0.165, z * 0.165, sides: 8), ring(buoyAt + y * 0.28, x * 0.135, z * 0.135, sides: 8)], color: SIMD3(0.92, 0.90, 0.84), caps: false,
                     dice: &dice, skin: rigid(buoy))
        mesh.addRod(buoyAt + y * 0.5, buoyAt + y * 0.66, radius: 0.012, sides: 4, color: iron, dice: &dice, skin: rigid(buoy))

        // MARK: The lighthouse

        // The rock it stands on, and a tumble of boulders from there to the quay's end.
        let rock = SIMD3<Float>(4.5, 0, -4.0)
        mesh.grain = 2
        mesh.addBlob(center: rock - y * 0.5, radii: SIMD3(1.7, 1.25, 1.5), color: SIMD3(0.40, 0.40, 0.44), detail: 1, jitter: 0.14, variation: 0.12, dice: &dice)
        for (offset, size) in [(SIMD3<Float>(-1.5, -0.1, 0.5), Float(0.55)), (SIMD3(-1.9, 0, -0.5), 0.5), (SIMD3(0.4, -0.1, 1.5), 0.6), (SIMD3(1.5, -0.1, 0.6), 0.5),
                               (SIMD3(-0.7, -0.1, 1.4), 0.45), (SIMD3(-1.0, -0.2, -1.4), 0.6), (SIMD3(1.2, -0.2, -1.2), 0.7)] {
            mesh.addBlob(center: rock + offset, radii: SIMD3(size * 1.25, size * 0.8, size), color: SIMD3(0.36, 0.37, 0.42) * (1 + 0.1 * dice.roll()), detail: 0, jitter: 0.22,
                         variation: 0.12, dice: &dice)
        }
        mesh.grain = 1.3
        // The tower: a stone plinth, a tapering shaft in red and white bands, with a door and small windows.
        let foot = rock + y * 0.6, towerTall: Float = 3.1, sides = 10
        func wide(_ height: Float) -> Float { 0.62 - 0.2 * height / towerTall }
        mesh.addLoft([ring(foot - y * 0.3, x * 0.82, z * 0.82, sides: sides), ring(foot + y * 0.14, x * 0.78, z * 0.78, sides: sides)], color: stone, variation: 0.1, dice: &dice)
        mesh.smoothing = 1.0
        for band in 0..<4 {
            let low = 0.14 + (towerTall - 0.14) * Float(band) / 4, high = 0.14 + (towerTall - 0.14) * Float(band + 1) / 4
            mesh.addLoft([ring(foot + y * low, x * wide(low), z * wide(low), sides: sides), ring(foot + y * high, x * wide(high), z * wide(high), sides: sides)],
                         color: band % 2 == 0 ? SIMD3(0.92, 0.90, 0.84) : SIMD3(0.78, 0.20, 0.16), caps: false, variation: 0.04, dice: &dice)
        }
        mesh.smoothing = 0
        let doorWay = simd_normalize(SIMD3<Float>(-0.6, 0, 1))
        let doorSide = simd_cross(y, doorWay)
        mesh.addSlab(foot + doorWay * wide(0.5) + y * 0.5, doorSide * 0.16, y * 0.36, doorWay * 0.04, color: SIMD3(0.22, 0.30, 0.36), dice: &dice)
        mesh.addSlab(foot + doorWay * (wide(0.9) + 0.03) + y * 0.9, doorSide * 0.21, y * 0.04, doorWay * 0.05, color: stone, dice: &dice)
        for (height, turn) in [(Float(1.45), Float(0.9)), (2.25, 2.0), (2.25, -0.3)] {
            let out = SIMD3(cos(turn), 0, sin(turn))
            mesh.addSlab(foot + out * (wide(height) - 0.015) + y * height, simd_cross(y, out) * 0.07, y * 0.12, out * 0.03, color: SIMD3(0.16, 0.20, 0.26), dice: &dice)
        }
        // The gallery, with a railing; the lamp room, glazed all round and
        // glowing; and a conical roof with a ball on top.
        let gallery = foot + y * towerTall
        mesh.addLoft([ring(gallery, x * 0.5, z * 0.5, sides: sides), ring(gallery + y * 0.07, x * 0.68, z * 0.68, sides: sides), ring(gallery + y * 0.13, x * 0.68, z * 0.68, sides: sides)],
                     color: stone * 0.8, dice: &dice)
        let posts = ring(gallery + y * 0.13, x * 0.65, z * 0.65, sides: sides)
        for index in 0..<sides {
            mesh.addRod(posts[index], posts[index] + y * 0.26, radius: 0.012, sides: 4, color: iron, dice: &dice)
            mesh.addRod(posts[index] + y * 0.26, posts[(index + 1) % sides] + y * 0.26, radius: 0.012, sides: 4, color: iron, caps: false, dice: &dice)
        }
        let lampRoom = gallery + y * 0.13, lampHigh: Float = 0.62, lampAt = lampRoom + y * lampHigh * 0.5
        mesh.addLoft([ring(lampRoom, x * 0.36, z * 0.36, sides: 8), ring(lampRoom + y * 0.1, x * 0.36, z * 0.36, sides: 8)], color: stone * 0.6, dice: &dice)
        mesh.glow = 1
        mesh.addLoft([ring(lampRoom + y * 0.1, x * 0.33, z * 0.33, sides: 8), ring(lampRoom + y * lampHigh, x * 0.33, z * 0.33, sides: 8)], color: SIMD3(1.0, 0.92, 0.62), caps: false,
                     variation: 0.03, dice: &dice)
        mesh.glow = 0
        for corner in ring(lampRoom + y * 0.1, x * 0.34, z * 0.34, sides: 8) {
            mesh.addRod(corner, corner + y * (lampHigh - 0.1), radius: 0.014, sides: 4, color: iron, dice: &dice)
        }
        mesh.addLoft([ring(lampRoom + y * lampHigh, x * 0.44, z * 0.44, sides: 8), ring(lampRoom + y * (lampHigh + 0.1), x * 0.38, z * 0.38, sides: 8),
                      ring(lampRoom + y * (lampHigh + 0.48), x * 0.04, z * 0.04, sides: 8)], color: SIMD3(0.66, 0.18, 0.15), variation: 0.08, dice: &dice)
        mesh.addBlob(center: lampRoom + y * (lampHigh + 0.54), radii: SIMD3(repeating: 0.06), color: SIMD3(0.85, 0.70, 0.30), detail: 0, jitter: 0.03, dice: &dice)
        // The beam: a faint cone of light from the lamp, on a bone that turns it round the tower.
        let restTurn: Float = 2.5, dip: Float = 0.16
        let restWay = simd_normalize(SIMD3(cos(restTurn), -dip, sin(restTurn)))
        let across = simd_normalize(simd_cross(y, restWay)), over = simd_cross(restWay, across)
        mesh.glow = 1
        mesh.opacity = 0.03
        mesh.grain = 2
        mesh.addLoft([ring(lampAt + restWay * 0.36, across * 0.1, over * 0.1, sides: 7), ring(lampAt + restWay * 3, across * 0.42, over * 0.42, sides: 7),
                      ring(lampAt + restWay * 5.5, across * 0.78, over * 0.78, sides: 7)], color: SIMD3(1.0, 0.94, 0.70), caps: false, variation: 0, dice: &dice, skin: rigid(beam))
        mesh.opacity = 1
        mesh.glow = 0
        mesh.grain = 1

        /// The bones at a moment: nil is the rest pose.
        func bones(at time: Float?) -> [simd_float4x4] {
            var bones = [simd_float4x4](repeating: matrix_identity_float4x4, count: boneCount)
            guard let time else { return bones }
            // Each boat rises and falls on the swell, rolls about its keel and pitches a little, at paces of its own.
            for (bone, craft, pace) in [(rowboat, skiff, Float(1.0)), (smack, boat, 0.8)] {
                let phase = Float(bone) * 1.7
                bones[bone] = .translation(SIMD3(0, 0.035 * sin(time * 1.5 * pace + phase), 0))
                    * .turn(0.09 * pace * sin(time * 1.2 * pace + phase * 2), about: craft.fore, through: craft.at)
                    * .turn(0.035 * sin(time * 1.5 * pace + phase + 1.2), about: craft.side, through: craft.at)
            }
            bones[pennant] = bones[smack] * .turn(0.5 * sin(time * 4.1) + 0.2 * sin(time * 9.3), about: SIMD3(0, 1, 0), through: flagAt)
            bones[buoy] = .translation(SIMD3(0, 0.04 * sin(time * 1.7), 0)) * .turn(0.16 * sin(time * 1.3), about: SIMD3(1, 0, 0.4), through: buoyAt)
            bones[beam] = .turn(-0.9 * time, about: SIMD3(0, 1, 0), through: lampAt)
            return bones
        }

        var model = BoundModel(mesh: mesh, spacing: LowPoly.spacing)
        model.doubleSided = true        // hulls, nets and the pennant are seen from both sides
        model.framing = (SIMD3(0, 1.1, -0.9), 4.8)
        var demo = DemoModel(name: "harbour", model: model, isAnimated: true, pose: bones(at:))
        demo.water = 0
        demo.sky = SIMD3(0.36, 0.42, 0.62)
        demo.lamps = { time in
            // The lighthouse: a glow round its lamp room, and the beam, a spot whose target circles the tower.
            let turn = restTurn + 0.9 * (time ?? 0)
            let way = SIMD3(cos(turn), -0.35, sin(turn))
            var lamps = [Lamp(kind: .point, position: lampAt, color: SIMD3(1.0, 0.88, 0.55) * 1.2, range: 3.5, absolute: true),
                         Lamp(kind: .spot, position: lampAt, color: SIMD3(1.0, 0.92, 0.65) * 1.7, range: 16, target: lampAt + way * 6, angle: 0.45, absolute: true)]
            // The lanterns on the quay and the jetty, the window of the net loft, and the lantern at the smack's mast, which rides with the boat.
            for (index, lantern) in lanterns.enumerated() {
                let waver = time.map { 0.94 + 0.06 * sin($0 * 9 + Float(index) * 2) } ?? 1
                lamps.append(Lamp(kind: .point, position: lantern, color: lampLight * 1.0 * waver, range: 3.4, absolute: true))
            }
            lamps.append(Lamp(kind: .point, position: window + SIMD3(0, 0, 0.4), color: lampLight * 0.9, range: 2.6, absolute: true))
            let carried = bones(at: time)[smack] * SIMD4(mastLamp, 1)
            lamps.append(Lamp(kind: .point, position: SIMD3(carried.x, carried.y, carried.z), color: lampLight * 1.2, range: 2.8, absolute: true))
            return lamps
        }
        return demo
    }
}

/// A boat's lines: where it floats, which way it heads, and its size.
/// `place` turns the boat's own (along, across, up) into the scene's space.
fileprivate struct Hull {
    let at: SIMD3<Float>, fore: SIMD3<Float>, side: SIMD3<Float>, long: Float, wide: Float
    func place(_ along: Float, _ across: Float, _ up: Float) -> SIMD3<Float> { at + fore * along + side * across + SIMD3(0, up, 0) }
    /// Half the breadth at `t`, from 0 at the stern to 1 at the bow.
    func half(_ t: Float) -> Float {
        wide / 2 * (t <= 0.45 ? 0.66 + 0.34 * sin(.pi / 2 * t / 0.45) : pow(max(cos(.pi / 2 * (t - 0.45) / 0.55), 0), 0.7))
    }
    func gunwale(_ t: Float) -> Float { 0.34 + 0.2 * t * t + 0.05 * (1 - t) * (1 - t) }
    func keel(_ t: Float) -> Float { -0.17 + 0.2 * pow(max(t - 0.6, 0) / 0.4, 2) + 0.06 * pow(max(0.25 - t, 0) / 0.25, 2) }
}
