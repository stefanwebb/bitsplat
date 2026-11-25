import Foundation
import simd

extension SceneDefaults {
    static let forge = "--lit --shadows --sun 0.15 --ambient 0.15 --bloom 0.6 --bloom-threshold 0.6 --specular 0.5 --roughness 0.4 --ao 0.5 --contact-shadows 0.4 --bounce 0.6"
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

    /// The four upright sides of a box with its sides along the axes, and no top or bottom: a plinth under a floor laid separately.
    mutating func addCurb(center: SIMD3<Float>, half: SIMD3<Float>, color: SIMD3<Float>, dice: inout Dice) {
        for (out, across) in [(SIMD3<Float>(half.x, 0, 0), SIMD3<Float>(0, 0, half.z)), (SIMD3(0, 0, half.z), SIMD3(half.x, 0, 0))] {
            for side: Float in [-1, 1] {
                let pieces = min(max(Int((simd_length(across) / half.y).rounded()), 1), 16), shade = 1 + 0.05 * dice.roll(), up = SIMD3<Float>(0, half.y, 0)
                for piece in 0..<pieces {
                    let from = across * (Float(piece) / Float(pieces) * 2 - 1), to = across * (Float(piece + 1) / Float(pieces) * 2 - 1)
                    addFace([center + out * side + from - up, center + out * side + to - up, center + out * side + to + up, center + out * side + from + up],
                            color: color, awayFrom: center, shade: shade)
                }
            }
        }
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
/// A blacksmith's forge, open on two sides: a brick hearth of glowing coals
/// under an iron hood and a chimney, a bellows that pumps, an anvil on a
/// stump with a glowing bar under a tilt hammer that rises and falls and
/// throws sparks, a quench trough, a rack of tongs and hammers, horseshoes
/// and a shield on the wall, a grindstone that turns, and a stand of
/// finished swords. The fire is the scene's lamp: it flickers, and burns
/// brighter each time the bellows blow.
extension LowPoly {
    static func forge() -> DemoModel {
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        let flames = 3
        let bellows = 1 + flames, hammer = bellows + 1, sparks = hammer + 1, wheel = sparks + 1, boneCount = wheel + 1
        var mesh = SkinnedMesh()
        mesh.boneCount = boneCount
        var dice = Dice(419)
        let wood = SIMD3<Float>(0.50, 0.35, 0.22), darkWood = SIMD3<Float>(0.28, 0.19, 0.13), stone = SIMD3<Float>(0.46, 0.44, 0.42)
        let brick = SIMD3<Float>(0.56, 0.30, 0.22), iron = SIMD3<Float>(0.20, 0.20, 0.23), steel = SIMD3<Float>(0.66, 0.68, 0.74)
        let brass = SIMD3<Float>(0.80, 0.62, 0.25), leather = SIMD3<Float>(0.42, 0.26, 0.16), ember = SIMD3<Float>(1.0, 0.45, 0.10)
        let below = SIMD3<Float>(0, -100, 0)

        // MARK: The building

        // A flagged floor, a stone wall at the back, a boarded wall on the
        // left, and a timber frame: posts at the corners, beams round the
        // top, braces at the open corners.
        let high: Float = 2.8, back: Float = -2.0, left: Float = -2.5
        mesh.addCurb(center: SIMD3(-0.08, -0.1, -0.08), half: SIMD3(2.66, 0.1, 2.16), color: stone * 0.6, dice: &dice)
        mesh.grain = 1.5
        mesh.addFlagstones(corner: SIMD3(left, 0, back), across: 10, deep: 8, size: 0.5, SIMD3(0.40, 0.38, 0.36), SIMD3(0.33, 0.32, 0.31), dice: &dice)
        // The walls' outer faces, their heads and their ends: plain, and coarsely covered.
        mesh.grain = 3
        let thick: Float = 0.16, outer = SIMD3<Float>(left - thick, 0, back - thick)
        mesh.addFace([outer, SIMD3(2.5, 0, outer.z), SIMD3(2.5, high, outer.z), outer + y * high], color: stone * 0.8, awayFrom: SIMD3(0, 1, 0))
        mesh.addFace([outer, SIMD3(outer.x, 0, 2), SIMD3(outer.x, high, 2), outer + y * high], color: darkWood, awayFrom: SIMD3(0, 1, 0))
        mesh.addFace([SIMD3(2.5, 0, outer.z), SIMD3(2.5, 0, back), SIMD3(2.5, high, back), SIMD3(2.5, high, outer.z)], color: stone * 0.85, awayFrom: SIMD3(0, 1, 0))
        mesh.addFace([SIMD3(outer.x, 0, 2), SIMD3(left, 0, 2), SIMD3(left, high, 2), SIMD3(outer.x, high, 2)], color: darkWood * 1.1, awayFrom: SIMD3(0, 1, 0))
        mesh.grain = 1.3
        mesh.addBricks(origin: SIMD3(left, 0, back), u: x * 5, v: y * high, inside: SIMD3(0, 1, -6), color: stone, course: 0.2, length: 0.46, variation: 0.1, dice: &dice)
        // The boards stand upright: courses laid along the wall's height.
        mesh.addBricks(origin: SIMD3(left, 0, 2), u: y * high, v: z * -4, inside: SIMD3(-6, 1, 0), color: darkWood * 1.25, course: 0.25, length: 1.5, variation: 0.14, dice: &dice)
        mesh.grain = 1
        // Posts where the walls meet and end, a plate along each wall's
        // head, and the stubs of the beams that ran on over the open sides.
        for post in [SIMD3<Float>(left + 0.09, 0, back + 0.09), SIMD3(2.41, 0, back + 0.09), SIMD3(left + 0.09, 0, 1.91)] {
            mesh.addBlock(center: post + y * high / 2, half: SIMD3(0.09, high / 2, 0.09), color: darkWood, dice: &dice)
        }
        mesh.addBlock(center: SIMD3(-0.08, high + 0.08, back - 0.06), half: SIMD3(2.66, 0.08, 0.12), color: darkWood * 1.1, dice: &dice)
        mesh.addBlock(center: SIMD3(left - 0.06, high + 0.08, 0.06), half: SIMD3(0.12, 0.08, 2.02), color: darkWood * 1.1, dice: &dice)
        mesh.addBlock(center: SIMD3(2.41, high - 0.1, back + 0.5), half: SIMD3(0.07, 0.08, 0.42), color: darkWood * 1.1, dice: &dice)
        mesh.addBlock(center: SIMD3(left + 0.5, high - 0.1, 1.91), half: SIMD3(0.42, 0.08, 0.07), color: darkWood * 1.1, dice: &dice)
        mesh.addRod(SIMD3(2.41, high - 0.75, back + 0.12), SIMD3(2.41, high - 0.16, back + 0.7), radius: 0.05, sides: 4, color: darkWood, dice: &dice)
        mesh.addRod(SIMD3(left + 0.12, high - 0.75, 1.91), SIMD3(left + 0.7, high - 0.16, 1.91), radius: 0.05, sides: 4, color: darkWood, dice: &dice)

        // MARK: The hearth

        // A block of brick against the back wall with a fire bed let into its top.
        let hearthFrom: Float = -1.5, hearthTo: Float = 0.3, hearthFront: Float = -0.95, hearthTop: Float = 0.85
        let hearthMiddle = SIMD3<Float>((hearthFrom + hearthTo) / 2, 0.4, (back + hearthFront) / 2)
        mesh.addBricks(origin: SIMD3(hearthFrom, 0, hearthFront), u: x * (hearthTo - hearthFrom), v: y * hearthTop, inside: hearthMiddle, color: brick,
                       course: 0.14, length: 0.3, variation: 0.14, dice: &dice)
        for side in [hearthFrom, hearthTo] {
            mesh.addBricks(origin: SIMD3(side, 0, back), u: z * (hearthFront - back), v: y * hearthTop, inside: hearthMiddle, color: brick,
                           course: 0.14, length: 0.3, variation: 0.14, dice: &dice)
            mesh.addBlock(center: SIMD3(side + (side < 0 ? 0.08 : -0.08), hearthTop + 0.04, (back + hearthFront) / 2), half: SIMD3(0.1, 0.045, (hearthFront - back) / 2 + 0.02),
                          color: stone * 0.9, dice: &dice)
        }
        mesh.addBlock(center: SIMD3(hearthMiddle.x, hearthTop + 0.04, hearthFront - 0.08), half: SIMD3((hearthTo - hearthFrom) / 2 + 0.02, 0.045, 0.1), color: stone * 0.9, dice: &dice)
        mesh.addFace([SIMD3(hearthFrom, hearthTop + 0.01, back), SIMD3(hearthTo, hearthTop + 0.01, back), SIMD3(hearthTo, hearthTop + 0.01, hearthFront), SIMD3(hearthFrom, hearthTop + 0.01, hearthFront)],
                     color: SIMD3(0.08, 0.07, 0.07), awayFrom: below)
        // The coals: dark at the edges of the bed, glowing in its middle.
        let fire = SIMD3<Float>(hearthMiddle.x, hearthTop + 0.06, hearthMiddle.z - 0.02)
        for _ in 0..<46 {
            let offset = SIMD3(0.66 * dice.roll(), 0, 0.36 * dice.roll())
            let heat = 1 - simd_length(offset * SIMD3(1.3, 0, 2.4)) + 0.25 * dice.roll()
            mesh.glow = heat > 0.2 ? 1 : 0
            let color = heat > 0.65 ? SIMD3<Float>(1.0, 0.72, 0.22) : heat > 0.4 ? ember : heat > 0.2 ? SIMD3<Float>(0.85, 0.20, 0.06) : SIMD3<Float>(0.07, 0.06, 0.06)
            mesh.addBlob(center: fire + offset + y * 0.04 * max(heat, 0), radii: SIMD3(0.075, 0.055, 0.07) * (1 + 0.2 * dice.roll()), color: color, detail: 0, jitter: 0.2,
                         variation: 0.2, dice: &dice)
        }
        mesh.glow = 0
        // Flames over the coals, each on a bone of its own.
        var flameRoots: [SIMD3<Float>] = []
        for index in 0..<flames {
            let root = fire + SIMD3(0.24 * Float(index - 1), 0.07, 0.05 * Float(index % 2))
            flameRoots.append(root)
            mesh.addFlame(root: root, tall: index == 1 ? 0.4 : 0.28, wide: 0.09, dice: &dice, skin: rigid(1 + index))
        }
        // The hood: iron sheets drawing in to the chimney, which stands on the wall's head.
        let hoodLow: Float = 1.75, hoodHigh: Float = 2.5, flue = SIMD3<Float>(hearthMiddle.x, 0, back + 0.28)
        let mouth = [SIMD3(hearthFrom - 0.06, hoodLow, back), SIMD3(hearthTo + 0.06, hoodLow, back), SIMD3(hearthTo + 0.06, hoodLow, hearthFront + 0.1), SIMD3(hearthFrom - 0.06, hoodLow, hearthFront + 0.1)]
        let throat = [flue + SIMD3(-0.3, hoodHigh, -0.28), flue + SIMD3(0.3, hoodHigh, -0.28), flue + SIMD3(0.3, hoodHigh, 0.26), flue + SIMD3(-0.3, hoodHigh, 0.26)]
        mesh.addLoft([mouth.map { $0 - y * 0.12 }, mouth, throat], color: iron, caps: false, variation: 0.1, dice: &dice)
        for corner in [mouth[2], mouth[3]] {
            mesh.addRod(corner - y * 0.12, SIMD3(corner.x, hearthTop + 0.08, corner.z - 0.14), radius: 0.02, sides: 4, color: iron * 0.8, dice: &dice)
        }
        for face in 0..<4 {
            let from = throat[face], to = throat[(face + 1) % 4]
            mesh.addBricks(origin: from, u: to - from, v: y * 1.35, inside: flue + y * 3, color: brick * 0.9, course: 0.14, length: 0.3, variation: 0.14, dice: &dice)
        }
        mesh.addBlock(center: flue + y * (hoodHigh + 1.38), half: SIMD3(0.36, 0.04, 0.33), color: stone * 0.8, dice: &dice)

        // The bellows, on a trestle beside the hearth: two pear-shaped
        // boards hinged at the nozzle with leather between. The upper board
        // is on a bone; the leather follows it by its height between the two.
        let hinge = SIMD3<Float>(hearthFrom - 0.12, 1.0, -1.45), bellowsLong: Float = 0.9, open: Float = 0.46
        func outline(_ lift: Float) -> [SIMD3<Float>] {
            // From the nozzle round the back of the board: (how far back, half-width).
            let shape: [(Float, Float)] = [(0, 0.05), (0.3, 0.22), (0.66, 0.3), (bellowsLong, 0.22), (bellowsLong, -0.22), (0.66, -0.3), (0.3, -0.22), (0, -0.05)]
            return shape.map { hinge + SIMD3(-$0.0, $0.0 * lift, $0.1) }
        }
        let lower = outline(0), upper = outline(open)
        let pumped = rigid(bellows)
        mesh.addLoft([lower.map { $0 - y * 0.035 }, lower], color: wood, dice: &dice)
        mesh.addLoft([upper, upper.map { $0 + y * 0.035 }], color: wood, dice: &dice, skin: pumped)
        let fold: Skin = { p in
            let reach = max(hinge.x - p.x, 1e-3)
            let weight = min(max((p.y - hinge.y) / (reach * open), 0), 1)
            return (SIMD4(0, UInt32(bellows), 0, 0), SIMD4(1 - weight, weight, 0, 0))
        }
        let crease = zip(lower, upper).map { pair -> SIMD3<Float> in
            let middle = (pair.0 + pair.1) / 2
            return middle + SIMD3(0, 0, middle.z - hinge.z) * 0.12
        }
        mesh.addLoft([lower, crease, upper], color: leather, caps: false, variation: 0.12, dice: &dice, skin: fold)
        // The nozzle into the fire, a handle on the upper board, and the trestle.
        mesh.addLoft([ring(hinge + SIMD3(-0.02, 0, 0), y * 0.05, z * 0.05, sides: 6), ring(hinge + SIMD3(0.3, -0.02, 0), y * 0.025, z * 0.025, sides: 6)], color: iron, dice: &dice)
        mesh.addRod(upper[3] + SIMD3(0.1, 0.03, 0.2), upper[3] + SIMD3(-0.3, 0.11, 0.2), radius: 0.025, sides: 5, color: darkWood, dice: &dice, skin: pumped)
        for along in [Float(0.15), 0.7] {
            mesh.addBlock(center: hinge + SIMD3(-along, -0.07, 0), half: SIMD3(0.04, 0.035, 0.33), color: darkWood, dice: &dice)
            for side: Float in [-1, 1] {
                mesh.addRod(hinge + SIMD3(-along, -0.1, side * 0.28), SIMD3(hinge.x - along, 0, hinge.z + side * 0.4), radius: 0.035, sides: 4, color: darkWood, dice: &dice)
            }
        }

        // A box of coal by the hearth.
        let coal = SIMD3<Float>(0.82, 0, -1.6)
        for side: Float in [-1, 1] {
            mesh.addBlock(center: coal + SIMD3(side * 0.3, 0.16, 0), half: SIMD3(0.02, 0.16, 0.3), color: wood * 0.8, dice: &dice)
            mesh.addBlock(center: coal + SIMD3(0, 0.16, side * 0.3), half: SIMD3(0.3, 0.16, 0.02), color: wood * 0.8, dice: &dice)
        }
        for _ in 0..<22 {
            let offset = SIMD3(0.22 * dice.roll(), 0, 0.22 * dice.roll())
            mesh.addBlob(center: coal + offset + y * (0.3 - 0.25 * simd_length(offset)), radii: SIMD3(repeating: 0.07) * (1 + 0.25 * dice.roll()), color: SIMD3(0.09, 0.085, 0.09),
                         detail: 0, jitter: 0.25, variation: 0.3, dice: &dice)
        }

        // MARK: The anvil and the hammer

        // The anvil stands on a stump: a foot, a waist, a flat face with a heel at one end and a horn at the other.
        let block = SIMD3<Float>(0.8, 0, 0.5), a = simd_normalize(SIMD3<Float>(1, 0, -0.25)), b = simd_cross(y, a)
        mesh.smoothing = 1.0
        mesh.addLoft([ring(block, x * 0.34, z * 0.34, sides: 9), ring(block + y * 0.5, x * 0.3, z * 0.3, sides: 9)], color: SIMD3(0.40, 0.29, 0.20), caps: false, variation: 0.12, dice: &dice)
        mesh.smoothing = 0
        mesh.addFace(ring(block + y * 0.5, x * 0.3, z * 0.3, sides: 9), color: SIMD3(0.70, 0.56, 0.38), awayFrom: below)
        mesh.addFace(ring(block + y * 0.502, x * 0.17, z * 0.17, sides: 9, phase: 0.5), color: SIMD3(0.62, 0.48, 0.32), awayFrom: below)
        let dark = SIMD3<Float>(0.30, 0.31, 0.35)
        mesh.addSlab(block + y * 0.54, a * 0.2, y * 0.04, b * 0.13, color: dark, dice: &dice)
        mesh.addSlab(block + y * 0.65, a * 0.1, y * 0.07, b * 0.075, color: dark * 0.9, dice: &dice)
        mesh.addSlab(block + y * 0.79, a * 0.22, y * 0.07, b * 0.105, color: dark * 1.1, dice: &dice)
        mesh.addSlab(block + y * 0.815 - a * 0.28, a * 0.07, y * 0.045, b * 0.095, color: dark * 1.1, dice: &dice)
        mesh.smoothing = 1.0
        mesh.addLoft([ring(block + y * 0.795 + a * 0.22, b * 0.095, y * 0.065, sides: 6), ring(block + y * 0.82 + a * 0.38, b * 0.055, y * 0.04, sides: 6),
                      ring(block + y * 0.845 + a * 0.52, .zero, .zero, sides: 6)], color: dark * 1.1, caps: false, dice: &dice)
        mesh.smoothing = 0
        // The bar being worked lies across the face: white-hot where it is struck, cooling along its length.
        let face = block + y * 0.86, strike = face + y * 0.02
        for (from, to, color, glow) in [(Float(-0.1), Float(0.16), SIMD3<Float>(1.0, 0.80, 0.35), Float(1)), (0.16, 0.34, SIMD3(1.0, 0.42, 0.10), 1), (0.34, 0.5, SIMD3(0.55, 0.16, 0.08), 0.6),
                                        (0.5, 0.72, iron, 0)] {
            mesh.glow = glow
            mesh.addSlab(strike - b * (from + to) / 2, a * 0.03, y * 0.018, b * (to - from) / 2, color: color, dice: &dice)
        }
        mesh.glow = 0
        // The tilt hammer: a helve on an axle between two posts, its iron head over the anvil. It is on a bone that lifts it about the axle.
        let pivot = block + y * 1.16 + b * 0.95, struck = rigid(hammer)
        mesh.addSlab(pivot - b * 0.3, a * 0.04, y * 0.045, b * 0.68, color: wood * 1.1, dice: &dice, skin: struck)
        mesh.addSlab(block + y * 1.03, a * 0.065, y * 0.132, b * 0.07, color: dark * 1.2, dice: &dice, skin: struck)
        mesh.addSlab(block + y * 1.16, a * 0.075, y * 0.02, b * 0.08, color: iron, dice: &dice, skin: struck)
        for side: Float in [-1, 1] {
            let post = SIMD3(pivot.x, 0, pivot.z) + a * side * 0.14
            mesh.addSlab(post + y * 0.68, a * 0.04, y * 0.68, b * 0.055, color: darkWood * 1.2, dice: &dice)
            mesh.addRod(post + y * 0.5, post + b * 0.42 + y * 0.06, radius: 0.035, sides: 4, color: darkWood * 1.2, dice: &dice)
            mesh.addRod(post + y * 0.5, post - b * 0.42 + y * 0.06, radius: 0.035, sides: 4, color: darkWood * 1.2, dice: &dice)
            mesh.addSlab(post + y * 0.04, a * 0.05, y * 0.04, b * 0.5, color: darkWood, dice: &dice)
        }
        mesh.addRod(pivot - a * 0.22, pivot + a * 0.22, radius: 0.028, sides: 6, color: iron, dice: &dice)
        // Sparks, on a bone that flings them out from the blow.
        mesh.glow = 1
        for _ in 0..<12 {
            let way = simd_normalize(SIMD3(dice.roll(), 0.35 + 0.5 * abs(dice.roll()), dice.roll()))
            mesh.addBlob(center: strike + way * (0.18 + 0.2 * abs(dice.roll())), radii: SIMD3(repeating: 0.014), color: SIMD3(1.0, 0.82, 0.35), detail: 0, jitter: 0.1,
                         dice: &dice, skin: rigid(sparks))
        }
        mesh.glow = 0
        // A bucket by the stump.
        mesh.addLoft([ring(block + SIMD3(-0.55, 0, 0.35), x * 0.12, z * 0.12, sides: 8), ring(block + SIMD3(-0.55, 0.26, 0.35), x * 0.15, z * 0.15, sides: 8)], color: wood, variation: 0.12, dice: &dice)
        mesh.addLoft([ring(block + SIMD3(-0.55, 0.17, 0.35), x * 0.145, z * 0.145, sides: 8), ring(block + SIMD3(-0.55, 0.21, 0.35), x * 0.15, z * 0.15, sides: 8)], color: iron, caps: false, dice: &dice)

        // MARK: The quench trough

        // A wooden trough bound with iron, full of dark water, with a blade cooling in it.
        let trough = SIMD3<Float>(-1.3, 0, 1.3)
        mesh.addBlock(center: trough + y * 0.07, half: SIMD3(0.6, 0.02, 0.28), color: darkWood, dice: &dice)
        for side: Float in [-1, 1] {
            mesh.addBlock(center: trough + SIMD3(0, 0.27, side * 0.28), half: SIMD3(0.62, 0.2, 0.025), color: wood, dice: &dice)
            mesh.addBlock(center: trough + SIMD3(side * 0.6, 0.27, 0), half: SIMD3(0.025, 0.2, 0.28), color: wood * 0.9, dice: &dice)
            mesh.addBlock(center: trough + SIMD3(side * 0.4, 0.03, 0), half: SIMD3(0.05, 0.03, 0.32), color: darkWood, dice: &dice)
            for strap: Float in [-0.35, 0.35] {
                mesh.addBlock(center: trough + SIMD3(strap, 0.27, side * 0.307), half: SIMD3(0.025, 0.2, 0.004), color: iron, dice: &dice)
            }
        }
        mesh.sheen = 0.8
        mesh.addFace([trough + SIMD3(-0.58, 0.4, -0.26), trough + SIMD3(0.58, 0.4, -0.26), trough + SIMD3(0.58, 0.4, 0.26), trough + SIMD3(-0.58, 0.4, 0.26)],
                     color: SIMD3(0.07, 0.12, 0.15), awayFrom: below)
        mesh.sheen = 0

        // MARK: Tools and wares

        // A sword from its point to its pommel: a blade of diamond section, a brass guard, a bound grip.
        func sword(point: SIMD3<Float>, pommel: SIMD3<Float>, flat: SIMD3<Float>, skin: Skin = rigid(0)) {
            let along = simd_normalize(pommel - point), long = simd_distance(point, pommel)
            let across = simd_normalize(flat - along * simd_dot(flat, along)), thin = simd_cross(along, across)
            let hilt = point + along * long * 0.8
            mesh.addLoft([ring(point, .zero, .zero, sides: 4), ring(point + along * long * 0.1, across * 0.035, thin * 0.008, sides: 4), ring(hilt, across * 0.045, thin * 0.01, sides: 4)],
                         color: steel, caps: false, variation: 0.1, dice: &dice, skin: skin)
            mesh.addSlab(hilt, across * 0.12, along * 0.014, thin * 0.02, color: brass, dice: &dice, skin: skin)
            mesh.addRod(hilt, pommel, radius: 0.017, sides: 5, color: leather * 0.8, dice: &dice, skin: skin)
            mesh.addBlob(center: pommel, radii: SIMD3(repeating: 0.03), color: brass, detail: 0, jitter: 0.03, dice: &dice, skin: skin)
        }
        // The blade in the trough has no hilt yet: only a tang.
        let tip = trough + SIMD3(-0.2, 0.28, 0.02), tang = trough + SIMD3(0.5, 0.92, -0.1)
        let lie = simd_normalize(tang - tip)
        mesh.addLoft([ring(tip, .zero, .zero, sides: 4), ring(tip + lie * 0.1, z * 0.035, simd_cross(lie, z) * 0.008, sides: 4), ring(tip + lie * 0.72, z * 0.04, simd_cross(lie, z) * 0.01, sides: 4)],
                     color: steel * 0.8, caps: false, variation: 0.1, dice: &dice)
        mesh.addRod(tip + lie * 0.72, tang, radius: 0.012, sides: 4, color: iron, dice: &dice)

        // A rail on the boarded wall with tongs, hammers and a leather apron hanging from it.
        let rail = SIMD3<Float>(left + 0.05, 1.78, 0.05)
        mesh.addBlock(center: rail, half: SIMD3(0.025, 0.045, 0.98), color: wood, dice: &dice)
        func tongs(_ along: Float, long: Float) {
            let top = rail + SIMD3(0.04, -0.03, along), rivet = top - y * 0.26
            for side: Float in [-1, 1] {
                mesh.addRod(top + z * side * 0.035, rivet, radius: 0.012, sides: 4, color: iron * 1.3, dice: &dice)
                mesh.addRod(rivet, rivet - y * long - z * side * 0.07, radius: 0.011, sides: 4, color: iron * 1.3, dice: &dice)
            }
            mesh.addRod(rail + SIMD3(0.02, 0.0, along), rail + SIMD3(0.1, 0.0, along), radius: 0.012, sides: 4, color: iron, dice: &dice)
        }
        func hungHammer(_ along: Float, long: Float, heavy: Float) {
            let head = rail + SIMD3(0.07, -0.02, along)
            mesh.addSlab(head, x * 0.04 * heavy, y * 0.045 * heavy, z * 0.1 * heavy, color: SIMD3(0.30, 0.31, 0.35), dice: &dice)
            mesh.addRod(head, head - y * long, radius: 0.016, sides: 5, color: wood * 1.2, dice: &dice)
        }
        tongs(-0.78, long: 0.5)
        tongs(-0.52, long: 0.62)
        hungHammer(-0.2, long: 0.55, heavy: 1)
        hungHammer(0.12, long: 0.7, heavy: 1.3)
        tongs(0.4, long: 0.45)
        let apron = rail + SIMD3(0.045, 0, 0.72)
        mesh.addFin([apron + z * -0.1, apron + z * 0.1, apron + SIMD3(0.02, -0.3, 0.2), apron + SIMD3(0.03, -0.95, 0.17), apron + SIMD3(0.03, -0.95, -0.17), apron + SIMD3(0.02, -0.3, -0.2)],
                    color: leather)
        mesh.addBarrel(at: SIMD3(-2.1, 0.005, 0.2), dice: &dice)
        mesh.addCrate(center: SIMD3(-2.1, 0.22, -0.55), half: SIMD3(0.26, 0.22, 0.24), dice: &dice)

        // Horseshoes hung on nails in the back wall, on a board.
        func horseshoe(_ centre: SIMD3<Float>, radius: Float) {
            let parts = 8
            let arc = (0...parts).map { part -> SIMD3<Float> in
                let turn = -0.9 + (Float.pi + 1.8) * Float(part) / Float(parts)
                return centre + SIMD3(cos(turn) * radius * 0.88, sin(turn) * radius, 0)
            }
            for part in 0..<parts { mesh.addRod(arc[part], arc[part + 1], radius: 0.02, sides: 4, color: steel * 0.75, caps: part == 0 || part == parts - 1, dice: &dice) }
            mesh.addRod(centre + SIMD3(0, radius + 0.03, -0.03), centre + SIMD3(0, radius + 0.03, 0.035), radius: 0.008, sides: 4, color: iron, dice: &dice)
        }
        mesh.addBlock(center: SIMD3(0.98, 2.03, back + 0.015), half: SIMD3(0.42, 0.52, 0.015), color: wood * 0.85, dice: &dice)
        for row in 0..<3 {
            for column in 0..<2 {
                horseshoe(SIMD3(0.78 + 0.4 * Float(column), 2.34 - 0.33 * Float(row), back + 0.055), radius: 0.11)
            }
        }
        // A round shield on the wall: an iron rim, a field painted in quarters, a brass boss.
        let shield = SIMD3<Float>(1.92, 1.95, back + 0.02), around = 12
        let rings = [(Float(0.44), Float(0)), (0.38, 0.035), (0.13, 0.085), (0.09, 0.13)].map { ring(shield + z * $0.1, x * $0.0, y * $0.0, sides: around) }
        for index in 0..<around {
            let next = (index + 1) % around
            mesh.addFace([rings[0][index], rings[0][next], rings[1][next], rings[1][index]], color: steel * 0.7, awayFrom: shield - z, shade: 1 + 0.1 * dice.roll())
            mesh.addFace([rings[1][index], rings[1][next], rings[2][next], rings[2][index]], color: (index / 3) % 2 == 0 ? SIMD3(0.70, 0.14, 0.12) : SIMD3(0.90, 0.86, 0.74),
                         awayFrom: shield - z, shade: 1 + 0.06 * dice.roll())
            mesh.addFace([rings[2][index], rings[2][next], rings[3][next], rings[3][index]], color: brass, awayFrom: shield - z, shade: 1 + 0.1 * dice.roll())
        }
        mesh.addFace(rings[3], color: brass * 1.1, awayFrom: shield - z)

        // A stand of finished swords against the back wall, and a kite shield leaning beside it.
        let stand = SIMD3<Float>(1.55, 0, back + 0.42)
        for end: Float in [-1, 1] {
            mesh.addBlock(center: stand + SIMD3(end * 0.5, 0.5, 0), half: SIMD3(0.035, 0.5, 0.05), color: darkWood, dice: &dice)
            mesh.addBlock(center: stand + SIMD3(end * 0.5, 0.03, 0.05), half: SIMD3(0.05, 0.03, 0.24), color: darkWood, dice: &dice)
        }
        mesh.addBlock(center: stand + SIMD3(0, 0.95, 0), half: SIMD3(0.5, 0.03, 0.04), color: wood, dice: &dice)
        mesh.addBlock(center: stand + SIMD3(0, 0.12, 0.14), half: SIMD3(0.5, 0.03, 0.06), color: wood, dice: &dice)
        for blade in 0..<4 {
            let along = -0.36 + 0.24 * Float(blade)
            sword(point: stand + SIMD3(along, 0.16, 0.14), pommel: stand + SIMD3(along + 0.02 * dice.roll(), 1.22 + 0.1 * Float(blade % 2), -0.04), flat: x)
        }
        let lean = simd_normalize(SIMD3<Float>(0, 1, -0.32)), kite = SIMD3<Float>(2.28, 0.02, back + 0.42)
        let outlineKite: [(Float, Float)] = [(-0.26, 0.82), (0.26, 0.82), (0.26, 0.45), (0, 0), (-0.26, 0.45)]
        mesh.addFin(outlineKite.map { kite + x * $0.0 + lean * $0.1 }, color: SIMD3(0.20, 0.32, 0.58))
        mesh.addFace([(-0.26, 0.6), (0, 0.4), (0.26, 0.6), (0.26, 0.72), (0, 0.52), (-0.26, 0.72)].map { kite + x * $0.0 + lean * $0.1 + simd_cross(x, lean) * 0.006 } as [SIMD3<Float>],
                     color: SIMD3(0.90, 0.74, 0.25), awayFrom: kite - z * 3)
        for edge in 0..<5 {
            let from = outlineKite[edge], to = outlineKite[(edge + 1) % 5]
            mesh.addRod(kite + x * from.0 + lean * from.1, kite + x * to.0 + lean * to.1, radius: 0.014, sides: 4, color: steel * 0.7, dice: &dice)
        }

        // The grindstone: a wheel of sandstone on an axle between two
        // trestles, over a water box, with a crank. Wheel and crank turn on a bone.
        let axle = SIMD3<Float>(1.9, 0.66, 0.3), turning = rigid(wheel)
        mesh.smoothing = 1.0
        mesh.addLoft([ring(axle - x * 0.06, z * 0.36, y * 0.36, sides: 14), ring(axle + x * 0.06, z * 0.36, y * 0.36, sides: 14)], color: SIMD3(0.64, 0.60, 0.52), caps: false,
                     variation: 0.16, dice: &dice, skin: turning)
        mesh.smoothing = 0
        let rim = ring(axle, z * 0.36, y * 0.36, sides: 14), hub = ring(axle, z * 0.07, y * 0.07, sides: 14)
        for side: Float in [-1, 1] {
            for index in 0..<14 {
                mesh.addFace([rim[index] + x * side * 0.06, rim[(index + 1) % 14] + x * side * 0.06, hub[(index + 1) % 14] + x * side * 0.06, hub[index] + x * side * 0.06],
                             color: SIMD3(0.58, 0.54, 0.47), awayFrom: axle, shade: 1 + 0.14 * dice.roll(), skin: turning)
            }
            // A trestle either side.
            let stand = axle + x * side * 0.2
            for foot: Float in [-1, 1] {
                mesh.addRod(stand + y * 0.04, SIMD3(stand.x, 0, stand.z + foot * 0.34), radius: 0.035, sides: 4, color: darkWood * 1.2, dice: &dice)
            }
            mesh.addBlock(center: SIMD3(stand.x, 0.2, stand.z), half: SIMD3(0.025, 0.03, 0.26), color: darkWood * 1.2, dice: &dice)
        }
        mesh.addRod(axle - x * 0.27, axle + x * 0.3, radius: 0.03, sides: 6, color: iron, dice: &dice, skin: turning)
        mesh.addRod(axle + x * 0.29, axle + x * 0.29 + y * 0.2, radius: 0.016, sides: 4, color: iron, dice: &dice, skin: turning)
        mesh.addRod(axle + x * 0.27 + y * 0.2, axle + x * 0.45 + y * 0.2, radius: 0.022, sides: 5, color: wood * 1.2, dice: &dice, skin: turning)
        mesh.addBlock(center: SIMD3(axle.x, 0.2, axle.z), half: SIMD3(0.12, 0.06, 0.3), color: wood * 0.8, dice: &dice)

        var model = BoundModel(mesh: mesh, spacing: LowPoly.spacing)
        model.framing = (SIMD3(0, 1.15, -0.1), 3.5)
        model.doubleSided = true        // the hood is seen from below, the apron and the kite shield from both sides
        let pivotAxis = a, strikeAt = strike, roots = flameRoots
        /// How far through its beat the hammer is, from 0 as it lands to 1 as it lands again.
        func beat(_ time: Float) -> Float { (time / 1.15).truncatingRemainder(dividingBy: 1) }
        /// How hard the bellows are blowing, 0 to 1.
        func blast(_ time: Float) -> Float { max(sin(time * 2.2), 0) }
        var demo = DemoModel(name: "forge", model: model, isAnimated: true, pose: { time in
            var bones = [simd_float4x4](repeating: matrix_identity_float4x4, count: boneCount)
            guard let time else { return bones }
            for index in 0..<flames {
                bones[1 + index] = Flame.bone(root: roots[index], time: time, seed: Float(index))
            }
            // The upper board comes down and goes back up about the hinge at the nozzle.
            bones[bellows] = .turn(0.17 * (1 - cos(time * 2.2)), about: SIMD3(0, 0, 1), through: hinge)
            // The hammer is lifted slowly and falls fast.
            let phase = beat(time)
            let lift = phase < 0.78 ? sin(.pi / 2 * phase / 0.78) : 1 - pow((phase - 0.78) / 0.22, 2)
            bones[hammer] = .turn(-0.42 * lift, about: pivotAxis, through: pivot)
            // Sparks fly out from the blow, fall, and are gone until the next.
            let flight = phase / 0.3
            bones[sparks] = phase < 0.3
                ? .translation(SIMD3(0, -0.25 * flight * flight, 0)) * .translation(strikeAt) * .scale(SIMD3(repeating: 0.1 + 1.3 * flight)) * .translation(-strikeAt)
                : .translation(strikeAt - SIMD3(0, 0.03, 0)) * .scale(SIMD3(repeating: 0.001)) * .translation(-strikeAt)
            bones[wheel] = .turn(time * 1.3, about: SIMD3(1, 0, 0), through: axle)
            return bones
        })
        demo.lamps = { time in
            // The fire, brighter as the bellows blow; the glow of the bar; and a flash at each blow of the hammer.
            let blown = time.map { 1 + 0.35 * blast($0) } ?? 1
            let flash = time.map { max(1 - beat($0) / 0.12, 0) } ?? 0
            return [Flame.lamp(at: fire + SIMD3(0, 0.45, 0.15), color: SIMD3(1.0, 0.52, 0.18), strength: 2.3 * blown, range: 6.5, time: time),
                    Lamp(kind: .point, position: strikeAt + SIMD3(0, 0.3, 0), color: SIMD3(1.0, 0.6, 0.25) * (0.4 + 1.2 * flash), range: 1.5 + flash, absolute: true)]
        }
        return demo
    }
}
