import Foundation
import simd

extension SceneDefaults {
    static let market = "--lit --shadows --sky --clouds 0.3 --horizon-bands 2 --ambient 0.36 --sun-position 62,46 --ao 0.5 --contact-shadows 0.5 --bounce 0.6"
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

/// A market square by day: flagstones, a stone well with a roof and a bucket
/// on its rope, four stalls under striped awnings (fruit, bread and cheese,
/// cloth, pots), a handcart, crates, barrels and sacks, and bunting strung
/// between poles that carry lanterns, with a row of houses along two sides.
/// The wind stirs it: each awning heaves and its fringe flaps on bones of its
/// own, each string of bunting swings between its poles, and the bucket sways.
extension LowPoly {
    static func market() -> DemoModel {
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        let stalls = 4, strings = 4
        let awningBone = 1, fringeBone = awningBone + stalls, stringBone = fringeBone + stalls, bucketBone = stringBone + strings
        var mesh = SkinnedMesh()
        mesh.boneCount = bucketBone + 1
        var dice = Dice(211)
        let wood = SIMD3<Float>(0.55, 0.39, 0.24), darkWood = SIMD3<Float>(0.32, 0.22, 0.14), stone = SIMD3<Float>(0.62, 0.60, 0.56)
        let paleStone = SIMD3<Float>(0.76, 0.73, 0.66), iron = SIMD3<Float>(0.14, 0.13, 0.14), cream = SIMD3<Float>(0.95, 0.91, 0.80)
        let below = SIMD3<Float>(0, -100, 0)

        // The ground: a slab of earth and stone, and the square's flagstones on it.
        mesh.grain = 2
        mesh.addCurb(center: SIMD3(-1.65, -0.15, -1.65), half: SIMD3(6.15, 0.15, 6.15), color: stone * 0.8, dice: &dice)
        // Its top shows only as a strip in front of the houses, the flagstones covering the rest.
        mesh.addFace([SIMD3(-4.75, -0.002, -4.75), SIMD3(4.5, -0.002, -4.75), SIMD3(4.5, -0.002, -4.5), SIMD3(-4.75, -0.002, -4.5)], color: stone * 0.8, awayFrom: below)
        mesh.addFace([SIMD3(-4.75, -0.002, -4.5), SIMD3(-4.5, -0.002, -4.5), SIMD3(-4.5, -0.002, 4.5), SIMD3(-4.75, -0.002, 4.5)], color: stone * 0.8, awayFrom: below)
        mesh.grain = 1.5
        mesh.addFlagstones(corner: SIMD3(-4.5, 0, -4.5), across: 12, deep: 12, size: 0.75, SIMD3(0.73, 0.70, 0.63), SIMD3(0.65, 0.63, 0.58), mossy: 0.05, dice: &dice)
        mesh.grain = 1

        // MARK: The well

        // A ring wall in three courses of blocks on a round step, open down to dark water.
        let wellOut: Float = 0.62, wellIn: Float = 0.46, wellTall: Float = 0.72, sides = 12
        mesh.addLoft([ring(.zero, x * 0.9, z * 0.9, sides: sides), ring(y * 0.07, x * 0.9, z * 0.9, sides: sides)], color: stone * 0.9, caps: false, variation: 0.08, dice: &dice)
        let stepOut = ring(y * 0.07, x * 0.9, z * 0.9, sides: sides), stepIn = ring(y * 0.07, x * wellOut, z * wellOut, sides: sides)
        for side in 0..<sides {
            mesh.addFace([stepOut[side], stepOut[(side + 1) % sides], stepIn[(side + 1) % sides], stepIn[side]], color: stone * 0.95, awayFrom: below, shade: 1 + 0.08 * dice.roll())
        }
        for course in 0..<3 {
            let low = 0.07 + (wellTall - 0.07) * Float(course) / 3, high = 0.07 + (wellTall - 0.07) * Float(course + 1) / 3
            mesh.addLoft([ring(y * low, x * wellOut, z * wellOut, sides: sides, phase: Float(course) * 0.5),
                          ring(y * high, x * wellOut, z * wellOut, sides: sides, phase: Float(course) * 0.5)],
                         color: paleStone, caps: false, variation: 0.14, dice: &dice)
        }
        let rimOut = ring(y * wellTall, x * (wellOut + 0.03), z * (wellOut + 0.03), sides: sides), rimIn = ring(y * wellTall, x * wellIn, z * wellIn, sides: sides)
        let rimLow = ring(y * (wellTall - 0.06), x * (wellOut + 0.03), z * (wellOut + 0.03), sides: sides), deepIn = ring(y * 0.2, x * wellIn, z * wellIn, sides: sides)
        for side in 0..<sides {
            let next = (side + 1) % sides, shade = 1 + 0.08 * dice.roll()
            mesh.addFace([rimOut[side], rimOut[next], rimIn[next], rimIn[side]], color: paleStone * 1.05, awayFrom: below, shade: shade)
            mesh.addFace([rimLow[side], rimLow[next], rimOut[next], rimOut[side]], color: paleStone * 0.95, awayFrom: .zero, shade: shade)
            // The inside of the shaft faces its middle.
            mesh.addFace([rimIn[side], rimIn[next], deepIn[next], deepIn[side]], color: stone * 0.7, awayFrom: (rimIn[side] + rimIn[next]) * 5, shade: shade)
        }
        mesh.sheen = 0.8
        mesh.addFace(ring(y * 0.42, x * wellIn, z * wellIn, sides: sides), color: SIMD3(0.10, 0.22, 0.28), awayFrom: below)
        mesh.sheen = 0
        // Two posts carry the windlass and a little shingled roof.
        for side: Float in [-1, 1] {
            mesh.addBlock(center: SIMD3(side * (wellOut + 0.07), 1.0, 0), half: SIMD3(0.05, 1.0, 0.06), color: darkWood, dice: &dice)
            mesh.addSlab(SIMD3(side * (wellOut + 0.07), 1.82, 0), x * 0.04, simd_normalize(SIMD3(0, 1, 1)) * 0.03, simd_normalize(SIMD3(0, -1, 1)) * 0.38, color: darkWood, dice: &dice)
            mesh.addSlab(SIMD3(side * (wellOut + 0.07), 1.82, 0), x * 0.04, simd_normalize(SIMD3(0, 1, -1)) * 0.03, simd_normalize(SIMD3(0, 1, 1)) * 0.38, color: darkWood, dice: &dice)
        }
        let windlass: Float = 1.42
        mesh.smoothing = 1.0
        mesh.addRod(SIMD3(-wellOut - 0.12, windlass, 0), SIMD3(wellOut + 0.12, windlass, 0), radius: 0.055, sides: 8, color: wood, dice: &dice)
        mesh.addRod(SIMD3(-0.16, windlass, 0), SIMD3(0.16, windlass, 0), radius: 0.075, sides: 8, color: SIMD3(0.78, 0.68, 0.48), dice: &dice)
        mesh.smoothing = 0
        mesh.addRod(SIMD3(wellOut + 0.12, windlass, 0), SIMD3(wellOut + 0.26, windlass, 0), radius: 0.02, color: iron, dice: &dice)
        mesh.addRod(SIMD3(wellOut + 0.26, windlass + 0.02, 0), SIMD3(wellOut + 0.26, windlass - 0.24, 0.1), radius: 0.02, color: iron, dice: &dice)
        mesh.addRod(SIMD3(wellOut + 0.24, windlass - 0.24, 0.1), SIMD3(wellOut + 0.42, windlass - 0.24, 0.1), radius: 0.028, color: darkWood, dice: &dice)
        let roofLow: Float = 1.95, roofHigh: Float = 2.45, roofWide: Float = 0.95, roofDeep: Float = 0.62
        let shingle = SIMD3<Float>(0.62, 0.30, 0.22)
        for side: Float in [-1, 1] {
            mesh.addBricks(origin: SIMD3(-roofWide, roofLow, side * roofDeep), u: x * roofWide * 2, v: SIMD3(0, roofHigh - roofLow, -side * roofDeep),
                           inside: SIMD3(0, roofLow - 1, 0), color: shingle, course: 0.2, length: 0.24, variation: 0.14, dice: &dice)
            // Its underside, and the gable ends.
            mesh.addFace([SIMD3(-roofWide, roofLow - 0.01, side * roofDeep), SIMD3(roofWide, roofLow - 0.01, side * roofDeep),
                          SIMD3(roofWide, roofHigh - 0.01, 0), SIMD3(-roofWide, roofHigh - 0.01, 0)], color: darkWood, awayFrom: SIMD3(0, 10, 0))
            mesh.addFin([SIMD3(side * (roofWide - 0.02), roofLow, -roofDeep), SIMD3(side * (roofWide - 0.02), roofLow, roofDeep), SIMD3(side * (roofWide - 0.02), roofHigh, 0)],
                        color: wood * 0.9)
        }
        mesh.addBlock(center: SIMD3(0, roofHigh, 0), half: SIMD3(roofWide + 0.03, 0.03, 0.035), color: darkWood, dice: &dice)
        // The rope and the bucket hang from the windlass, and sway on a bone.
        let hang = SIMD3<Float>(0, windlass - 0.07, 0), bucket = SIMD3<Float>(0, 0.8, 0)
        mesh.addRod(hang, bucket + y * 0.34, radius: 0.012, sides: 4, color: SIMD3(0.78, 0.68, 0.48), dice: &dice, skin: rigid(bucketBone))
        for side: Float in [-1, 1] {
            mesh.addRod(bucket + y * 0.34, bucket + SIMD3(side * 0.13, 0.22, 0), radius: 0.008, sides: 3, color: iron, dice: &dice, skin: rigid(bucketBone))
        }
        mesh.smoothing = 1.0
        mesh.addLoft([ring(bucket, x * 0.11, z * 0.11, sides: 8), ring(bucket + y * 0.24, x * 0.14, z * 0.14, sides: 8)], color: wood * 1.05, variation: 0.12,
                     dice: &dice, skin: rigid(bucketBone))
        mesh.smoothing = 0
        mesh.addLoft([ring(bucket + y * 0.15, x * 0.135, z * 0.135, sides: 8), ring(bucket + y * 0.19, x * 0.14, z * 0.14, sides: 8)], color: iron, caps: false,
                     dice: &dice, skin: rigid(bucketBone))
        mesh.addFace(ring(bucket + y * 0.242, x * 0.115, z * 0.115, sides: 8), color: SIMD3(0.12, 0.2, 0.25), awayFrom: below, skin: rigid(bucketBone))

        // MARK: Stalls

        // What a stall sells is laid out by a closure given the middle of its
        // counter's top, the way along the counter and the way to its front.
        typealias Goods = (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>) -> Void
        var rails: [SIMD3<Float>] = [], railAxes: [SIMD3<Float>] = []
        func stall(_ index: Int, at: SIMD3<Float>, front f: SIMD3<Float>, stripe: SIMD3<Float>, goods: Goods) {
            let s = simd_cross(y, f)
            let wide: Float = 0.95, deep: Float = 0.45, top: Float = 0.85
            mesh.grain = 1.5
            // The counter: a top on a boarded front and sides, with a shelf at the back.
            mesh.addSlab(at + y * top, s * (wide + 0.04), y * 0.03, f * (deep + 0.04), color: wood, dice: &dice)
            mesh.addSlab(at + y * 0.46 + f * (deep - 0.03), s * wide, y * 0.36, f * 0.02, color: wood * 0.85, dice: &dice)
            for side: Float in [-1, 1] {
                mesh.addSlab(at + y * 0.46 + s * side * (wide - 0.03), s * 0.02, y * 0.36, f * deep, color: wood * 0.8, dice: &dice)
                // Posts at the corners, the back pair taller, and an arm from each front post out to the awning's rail.
                mesh.addSlab(at + y * 0.98 + s * side * wide + f * deep, s * 0.04, y * 0.98, f * 0.04, color: darkWood, dice: &dice)
                mesh.addSlab(at + y * 1.16 + s * side * wide - f * deep, s * 0.04, y * 1.16, f * 0.04, color: darkWood, dice: &dice)
                mesh.addRod(at + y * 1.62 + s * side * wide + f * deep, at + y * 1.84 + s * side * wide + f * (deep + 0.42), radius: 0.022, sides: 4, color: darkWood, dice: &dice)
            }
            let back = at + y * 2.3 - f * (deep + 0.06), rail = at + y * 1.84 + f * (deep + 0.42)
            mesh.addRod(back - s * (wide + 0.08), back + s * (wide + 0.08), radius: 0.025, sides: 4, color: darkWood, dice: &dice)
            mesh.addRod(rail - s * (wide + 0.08), rail + s * (wide + 0.08), radius: 0.025, sides: 4, color: darkWood, dice: &dice)
            rails.append(rail)
            railAxes.append(s)

            // The awning: stripes of cloth from the back rail down to the
            // front one, sagging a little. Its middle follows the awning's
            // bone, its edges stay on the rails.
            let stripes = 8, spans = 4, half = wide + 0.1
            let slope = rail - back
            func cloth(_ i: Int, _ j: Int) -> SIMD3<Float> {
                let u = Float(i) / Float(stripes), v = Float(j) / Float(spans)
                return back + s * half * (u * 2 - 1) + slope * v - y * 0.07 * sin(.pi * v) + y * 0.012
            }
            let bone = UInt32(awningBone + index), length = simd_length(slope)
            let billow: Skin = { p in
                let u = simd_dot(p - back, s) / (2 * half) + 0.5, v = simd_dot(p - back, slope) / (length * length)
                let weight = sin(.pi * min(max(v, 0), 1)) * (0.45 + 0.55 * sin(.pi * min(max(u, 0), 1)))
                return (SIMD4(0, bone, 0, 0), SIMD4(1 - weight, weight, 0, 0))
            }
            for i in 0..<stripes {
                for j in 0..<spans {
                    mesh.addFin([cloth(i, j), cloth(i + 1, j), cloth(i + 1, j + 1), cloth(i, j + 1)], color: (i % 2 == 0 ? stripe : cream) * (1 - 0.03 * Float(j % 2)), skin: billow)
                }
            }
            // Its fringe: a row of scallops hanging from the front rail, which the wind lifts.
            let fringe = UInt32(fringeBone + index)
            let flap: Skin = { p in
                let weight = min(max((rail.y - p.y) / 0.2, 0), 1)
                return (SIMD4(0, fringe, 0, 0), SIMD4(1 - weight, weight, 0, 0))
            }
            for i in 0..<stripes {
                let a = rail + s * half * (Float(i) / Float(stripes) * 2 - 1), b = rail + s * half * (Float(i + 1) / Float(stripes) * 2 - 1)
                mesh.addFin([a, b, b - y * 0.13, (a + b) / 2 - y * 0.21, a - y * 0.13], color: i % 2 == 0 ? cream : stripe, skin: flap)
            }
            mesh.grain = 1
            goods(at + y * (top + 0.03), s, f)
        }

        // A shallow tray of round fruit, all of one kind.
        func tray(_ at: SIMD3<Float>, _ s: SIMD3<Float>, _ f: SIMD3<Float>, fruit: SIMD3<Float>, size: Float = 0.05) {
            mesh.addSlab(at + y * 0.012, s * 0.2, y * 0.012, f * 0.3, color: wood * 0.75, dice: &dice)
            for side: Float in [-1, 1] {
                mesh.addSlab(at + y * 0.04 + s * side * 0.2, s * 0.012, y * 0.04, f * 0.3, color: wood * 0.9, dice: &dice)
                mesh.addSlab(at + y * 0.04 + f * side * 0.3, s * 0.2, y * 0.04, f * 0.012, color: wood * 0.9, dice: &dice)
            }
            mesh.smoothing = 1.1
            let across = Int(0.36 / (size * 2)), along = Int(0.56 / (size * 2))
            for i in 0..<across {
                for j in 0..<along {
                    let spot = at + s * ((Float(i) + 0.5) / Float(across) - 0.5) * 0.36 + f * ((Float(j) + 0.5) / Float(along) - 0.5) * 0.56
                    mesh.addBlob(center: spot + y * (0.03 + size * 0.9) + s * 0.01 * dice.roll(), radii: SIMD3(repeating: size), color: fruit * (1 + 0.12 * dice.roll()),
                                 detail: 0, jitter: 0.06, dice: &dice)
                    if (i + j) % 3 == 0, i + 1 < across, j + 1 < along {
                        mesh.addBlob(center: spot + s * size + f * size + y * (0.03 + size * 2.3), radii: SIMD3(repeating: size), color: fruit * (1 + 0.12 * dice.roll()),
                                     detail: 0, jitter: 0.06, dice: &dice)
                    }
                }
            }
            mesh.smoothing = 0
        }
        // A wicker basket, and a pot turned to a profile of (radius, height) pairs.
        func basket(_ at: SIMD3<Float>, radius: Float = 0.16, tall: Float = 0.14) {
            mesh.addLoft([ring(at, x * radius * 0.75, z * radius * 0.75, sides: 9), ring(at + y * tall, x * radius, z * radius, sides: 9)],
                         color: SIMD3(0.72, 0.56, 0.32), variation: 0.14, dice: &dice)
            mesh.addLoft([ring(at + y * (tall - 0.02), x * (radius + 0.012), z * (radius + 0.012), sides: 9), ring(at + y * (tall + 0.012), x * (radius + 0.012), z * (radius + 0.012), sides: 9)],
                         color: SIMD3(0.60, 0.44, 0.24), caps: false, dice: &dice)
        }
        func pot(_ at: SIMD3<Float>, _ profile: [(Float, Float)], color: SIMD3<Float>, scale: Float = 1) {
            mesh.smoothing = 1.1
            mesh.addLoft(profile.map { ring(at + y * $0.1 * scale, x * $0.0 * scale, z * $0.0 * scale, sides: 8) }, color: color, variation: 0.06, dice: &dice)
            mesh.smoothing = 0
            if let mouth = profile.last {
                mesh.addFace(ring(at + y * (mouth.1 * scale + 0.003), x * mouth.0 * scale * 0.8, z * mouth.0 * scale * 0.8, sides: 8), color: color * 0.3, awayFrom: below)
            }
        }
        let jug: [(Float, Float)] = [(0.07, 0), (0.12, 0.1), (0.11, 0.2), (0.05, 0.28), (0.06, 0.36)]
        let vase: [(Float, Float)] = [(0.05, 0), (0.09, 0.12), (0.07, 0.3), (0.04, 0.4), (0.07, 0.46)]
        let bowl: [(Float, Float)] = [(0.05, 0), (0.12, 0.05), (0.15, 0.12)]
        let crock: [(Float, Float)] = [(0.1, 0), (0.13, 0.08), (0.13, 0.22), (0.1, 0.26)]
        let terracotta = SIMD3<Float>(0.76, 0.42, 0.26), glaze = SIMD3<Float>(0.24, 0.42, 0.66), ochre = SIMD3<Float>(0.82, 0.64, 0.30), celadon = SIMD3<Float>(0.52, 0.70, 0.58)

        // The fruit stall, at the back: trays of apples, oranges, pears and plums, and a pumpkin.
        stall(0, at: SIMD3(-1.75, 0, -3.3), front: z, stripe: SIMD3(0.80, 0.22, 0.20)) { top, s, f in
            let kinds: [SIMD3<Float>] = [SIMD3(0.82, 0.16, 0.14), SIMD3(0.95, 0.55, 0.12), SIMD3(0.56, 0.74, 0.24), SIMD3(0.46, 0.22, 0.52)]
            for (index, kind) in kinds.enumerated() {
                tray(top + s * (Float(index) - 1.5) * 0.45, s, f, fruit: kind, size: index == 3 ? 0.04 : 0.05)
            }
        }
        // The baker's, beside it: baskets of loaves, long loaves on end, and cheeses.
        stall(1, at: SIMD3(1.35, 0, -3.3), front: z, stripe: SIMD3(0.90, 0.68, 0.18)) { top, s, f in
            let crust = SIMD3<Float>(0.80, 0.56, 0.28)
            mesh.smoothing = 1.1
            for (index, along) in [Float(-0.68), -0.22].enumerated() {
                let at = top + s * along + f * 0.05
                mesh.smoothing = 0
                basket(at, radius: 0.2, tall: 0.12)
                mesh.smoothing = 1.1
                for loaf in 0..<5 {
                    let turn = Float(loaf) * 1.26 + Float(index)
                    let centre = at + SIMD3(cos(turn), 0, sin(turn)) * (loaf == 4 ? 0 : 0.09) + y * (loaf == 4 ? 0.2 : 0.14)
                    mesh.addBlob(center: centre, radii: index == 0 ? SIMD3(0.08, 0.055, 0.08) : SIMD3(0.11, 0.05, 0.06), color: crust * (1 + 0.1 * dice.roll()),
                                 detail: 0, jitter: 0.08, dice: &dice)
                }
            }
            // Long loaves standing in a tall basket at the back corner.
            mesh.smoothing = 0
            basket(top + s * 0.72 - f * 0.2, radius: 0.13, tall: 0.22)
            mesh.smoothing = 1.1
            for loaf in 0..<4 {
                let foot = top + s * (0.72 + 0.05 * Float(loaf % 2) - 0.025) - f * (0.2 + 0.05 * Float(loaf / 2) - 0.025) + y * 0.05
                mesh.addRod(foot, foot + y * (0.5 + 0.06 * dice.roll()) + s * 0.05 * dice.roll() + f * 0.04 * dice.roll(), radius: 0.035, sides: 6, color: crust * 1.08, dice: &dice)
            }
            // Cheeses: two wheels, one cut, and a wedge.
            let cheese = SIMD3<Float>(0.93, 0.78, 0.30), at = top + s * 0.3 + f * 0.12
            mesh.addLoft([ring(at, s * 0.15, f * 0.15, sides: 10), ring(at + y * 0.09, s * 0.15, f * 0.15, sides: 10)], color: cheese, dice: &dice)
            mesh.addLoft([ring(at + y * 0.09, s * 0.12, f * 0.12, sides: 10, phase: 0.5), ring(at + y * 0.17, s * 0.12, f * 0.12, sides: 10, phase: 0.5)], color: SIMD3(0.80, 0.30, 0.20), dice: &dice)
            mesh.smoothing = 0
            mesh.addLoft([[at + s * 0.3, at + s * 0.46 - f * 0.05, at + s * 0.44 + f * 0.08], [at + s * 0.3 + y * 0.08, at + s * 0.46 - f * 0.05 + y * 0.08, at + s * 0.44 + f * 0.08 + y * 0.08]],
                         color: cheese * 1.05, dice: &dice)
        }
        // The draper's, on the left: bolts of cloth stacked on the counter, and lengths hung over its front, which stir with the fringe.
        stall(2, at: SIMD3(-3.45, 0, -0.75), front: x, stripe: SIMD3(0.22, 0.42, 0.72)) { top, s, f in
            let dyes: [SIMD3<Float>] = [SIMD3(0.72, 0.20, 0.30), SIMD3(0.25, 0.50, 0.70), SIMD3(0.90, 0.75, 0.25), SIMD3(0.35, 0.62, 0.40), SIMD3(0.60, 0.35, 0.65),
                                        SIMD3(0.92, 0.50, 0.25), SIMD3(0.90, 0.88, 0.82)]
            mesh.smoothing = 1.0
            for (row, count) in [4, 3, 2].enumerated() {
                for bolt in 0..<count {
                    let centre = top + s * (-0.42 + (Float(bolt) - Float(count - 1) / 2) * 0.17) + y * (0.08 + Float(row) * 0.14)
                    let color = dyes[(row * 3 + bolt) % dyes.count]
                    mesh.addRod(centre - f * 0.33, centre + f * 0.33, radius: 0.082, sides: 8, color: color, dice: &dice)
                    mesh.addRod(centre - f * 0.35, centre + f * 0.35, radius: 0.025, sides: 5, color: wood, dice: &dice)
                }
            }
            mesh.smoothing = 0
            // Folded cloths in a pile, and three lengths hanging over the counter's front edge.
            for fold in 0..<5 {
                mesh.addSlab(top + s * 0.62 - f * 0.08 + y * (0.025 + 0.05 * Float(fold)), s * (0.2 - 0.008 * Float(fold)), y * 0.024, f * 0.26, color: dyes[(fold * 2 + 1) % dyes.count], dice: &dice)
            }
            let edge = top + f * 0.5, fringe = UInt32(fringeBone + 2)
            let stir: Skin = { p in
                let weight = min(max((edge.y - 0.05 - p.y) / 0.6, 0), 1) * 0.5
                return (SIMD4(0, fringe, 0, 0), SIMD4(1 - weight, weight, 0, 0))
            }
            for (index, along) in [Float(0.12), 0.36, 0.84].enumerated() {
                let a = edge + s * (along - 0.1), b = edge + s * (along + 0.1), color = dyes[(index * 2) % dyes.count]
                mesh.addFin([a - f * 0.3, b - f * 0.3, b, a], color: color, skin: stir)
                for part in 0..<3 {
                    let high = Float(part) * 0.17, low = Float(part + 1) * 0.17
                    mesh.addFin([a - y * high + f * 0.004, b - y * high + f * 0.004, b - y * low + f * 0.004, a - y * low + f * 0.004], color: color * (part == 2 ? 0.75 : 0.95), skin: stir)
                }
            }
        }
        // The potter's, further along: jugs, vases, bowls and crocks, with bigger ones on the ground.
        stall(3, at: SIMD3(-3.45, 0, 2.05), front: x, stripe: SIMD3(0.25, 0.60, 0.42)) { top, s, f in
            let wares: [([(Float, Float)], SIMD3<Float>, Float)] = [(jug, terracotta, 1), (vase, glaze, 1), (bowl, ochre, 1), (crock, celadon, 0.9), (jug, glaze, 0.8),
                                                                     (bowl, terracotta, 0.8), (vase, ochre, 0.85), (crock, terracotta, 1)]
            for (index, ware) in wares.enumerated() {
                let at = top + s * (-0.76 + Float(index % 4) * 0.5 + 0.04 * dice.roll()) + f * (index < 4 ? -0.18 : 0.2)
                pot(at, ware.0, color: ware.1 * (1 + 0.06 * dice.roll()), scale: ware.2)
            }
            mesh.addSlab(top + y * 0.01 + s * 0.0 + f * 0.2, s * 0.1, y * 0.01, f * 0.1, color: cream, dice: &dice)
        }
        pot(SIMD3(-2.6, 0, 3.35), jug, color: terracotta, scale: 2.2)
        pot(SIMD3(-2.95, 0, 3.75), crock, color: celadon, scale: 1.8)
        pot(SIMD3(-2.3, 0, 3.85), vase, color: glaze, scale: 1.6)

        // MARK: Things standing about the square

        // Barrels and crates by the stalls, and sacks slumped against them.
        mesh.grain = 1.3
        mesh.addBarrel(at: SIMD3(-3.15, 0.005, -3.4), dice: &dice)
        mesh.addBarrel(at: SIMD3(-3.7, 0.005, -3.0), dice: &dice)
        mesh.addBarrel(at: SIMD3(3.0, 0.005, -3.45), dice: &dice)
        mesh.addCrate(center: SIMD3(-0.2, 0.26, -3.55), half: SIMD3(0.3, 0.25, 0.26), dice: &dice)
        mesh.addCrate(center: SIMD3(-0.15, 0.7, -3.6), half: SIMD3(0.22, 0.18, 0.2), color: wood * 1.1, dice: &dice)
        mesh.addCrate(center: SIMD3(2.85, 0.24, -2.75), half: SIMD3(0.24, 0.23, 0.3), dice: &dice)
        mesh.addCrate(center: SIMD3(-3.4, 0.24, 0.65), half: SIMD3(0.3, 0.23, 0.24), dice: &dice)
        mesh.smoothing = 1.1
        for (at, turn) in [(SIMD3<Float>(0.45, 0.17, -3.3), Float(0.3)), (SIMD3(2.35, 0.17, -3.55), 1.2), (SIMD3(-3.75, 0.17, 0.25), 2.0)] {
            mesh.addBlob(center: at, radii: SIMD3(0.24 + 0.05 * cos(turn), 0.2, 0.22 + 0.05 * sin(turn)), color: SIMD3(0.74, 0.64, 0.46), detail: 1, jitter: 0.1, dice: &dice)
            mesh.addBlob(center: at + y * 0.2, radii: SIMD3(0.07, 0.06, 0.07), color: SIMD3(0.66, 0.56, 0.40), detail: 0, dice: &dice)
        }
        // A pumpkin and cabbages on the crate by the fruit stall.
        mesh.addBlob(center: SIMD3(-0.15, 0.99, -3.6), radii: SIMD3(0.14, 0.11, 0.14), color: SIMD3(0.92, 0.50, 0.12), detail: 1, jitter: 0.05, dice: &dice)
        mesh.addBlob(center: SIMD3(-0.75, 0.1, -2.75), radii: SIMD3(0.12, 0.1, 0.12), color: SIMD3(0.50, 0.72, 0.36), detail: 1, jitter: 0.1, dice: &dice)
        mesh.addBlob(center: SIMD3(-0.5, 0.1, -2.9), radii: SIMD3(0.11, 0.1, 0.11), color: SIMD3(0.44, 0.66, 0.32), detail: 1, jitter: 0.1, dice: &dice)
        mesh.smoothing = 0

        // A handcart at the front, loaded with sacks and a barrel: a bed on two wheels, with shafts that rest on a prop.
        let cart = SIMD3<Float>(2.5, 0, 2.2), along = simd_normalize(SIMD3<Float>(1, 0, -0.45)), across = simd_cross(y, along)
        mesh.addSlab(cart + y * 0.52, along * 0.75, y * 0.03, across * 0.42, color: wood, dice: &dice)
        for side: Float in [-1, 1] {
            mesh.addSlab(cart + y * 0.64 + across * side * 0.42, along * 0.75, y * 0.1, across * 0.02, color: wood * 0.88, dice: &dice)
            mesh.addSlab(cart + y * 0.5 + across * side * 0.36 + along * 0.95, along * 0.6, y * 0.025, across * 0.025, color: darkWood, dice: &dice)
            // A wheel: a rim, a hub and spokes.
            let hub = cart + y * 0.36 + across * side * 0.5
            mesh.smoothing = 1.0
            mesh.addLoft([ring(hub - across * 0.03, along * 0.36, y * 0.36, sides: 12), ring(hub + across * 0.03, along * 0.36, y * 0.36, sides: 12)], color: darkWood, caps: false, dice: &dice)
            mesh.addLoft([ring(hub - across * 0.03, along * 0.3, y * 0.3, sides: 12), ring(hub + across * 0.03, along * 0.3, y * 0.3, sides: 12)], color: darkWood * 0.8, caps: false, dice: &dice)
            mesh.smoothing = 0
            let rimOuter = ring(hub, along * 0.36, y * 0.36, sides: 12), rimInner = ring(hub, along * 0.3, y * 0.3, sides: 12)
            for face: Float in [-1, 1] {
                for spoke in 0..<12 {
                    let next = (spoke + 1) % 12, off = across * 0.03 * face
                    mesh.addFace([rimOuter[spoke] + off, rimOuter[next] + off, rimInner[next] + off, rimInner[spoke] + off], color: wood * 0.8, awayFrom: hub)
                }
            }
            for spoke in 0..<6 {
                let turn = Float(spoke) * .pi / 6
                let reach = (along * cos(turn) + y * sin(turn)) * 0.3
                mesh.addSlab(hub, reach, simd_cross(across, simd_normalize(reach)) * 0.02, across * 0.015, color: wood * 0.9, dice: &dice)
            }
            mesh.addRod(hub - across * 0.05, hub + across * 0.05, radius: 0.05, sides: 6, color: iron, dice: &dice)
        }
        mesh.addSlab(cart + y * 0.64 - along * 0.75, along * 0.02, y * 0.1, across * 0.42, color: wood * 0.88, dice: &dice)
        mesh.addSlab(cart + y * 0.24 + along * 1.4, along * 0.025, y * 0.24, across * 0.36, color: darkWood, dice: &dice)
        mesh.addBarrel(at: cart + y * 0.555 - along * 0.4, radius: 0.22, tall: 0.6, dice: &dice)
        mesh.smoothing = 1.1
        mesh.addBlob(center: cart + y * 0.7 + along * 0.2 + across * 0.12, radii: SIMD3(0.26, 0.17, 0.22), color: SIMD3(0.74, 0.64, 0.46), detail: 1, jitter: 0.1, dice: &dice)
        mesh.addBlob(center: cart + y * 0.7 + along * 0.45 - across * 0.15, radii: SIMD3(0.2, 0.16, 0.2), color: SIMD3(0.70, 0.60, 0.42), detail: 1, jitter: 0.1, dice: &dice)
        mesh.addBlob(center: cart + y * 0.95 + along * 0.3, radii: SIMD3(0.2, 0.14, 0.2), color: SIMD3(0.78, 0.68, 0.50), detail: 1, jitter: 0.1, dice: &dice)
        mesh.smoothing = 0
        // A bench by the well, with a basket of apples on it.
        mesh.addBlock(center: SIMD3(1.5, 0.4, 0.9), half: SIMD3(0.16, 0.025, 0.6), color: wood, dice: &dice)
        for end: Float in [-1, 1] { mesh.addBlock(center: SIMD3(1.5, 0.19, 0.9 + end * 0.48), half: SIMD3(0.13, 0.19, 0.03), color: darkWood, dice: &dice) }
        basket(SIMD3(1.5, 0.425, 1.2))
        mesh.smoothing = 1.1
        for apple in 0..<6 {
            let turn = Float(apple) * 1.05
            mesh.addBlob(center: SIMD3(1.5, 0.58, 1.2) + SIMD3(cos(turn), 0, sin(turn)) * (apple == 5 ? 0 : 0.08) + y * (apple == 5 ? 0.05 : 0), radii: SIMD3(repeating: 0.05),
                         color: SIMD3(0.82, 0.18, 0.14) * (1 + 0.12 * dice.roll()), detail: 0, jitter: 0.06, dice: &dice)
        }
        mesh.smoothing = 0

        // MARK: Poles, lanterns and bunting

        mesh.grain = 1
        // A pole at each corner, on a stone foot, with a lantern on a bracket turned towards the square.
        let poles: [SIMD3<Float>] = [SIMD3(-4.15, 0, -4.15), SIMD3(3.9, 0, -4.15), SIMD3(-4.15, 0, 3.9), SIMD3(3.9, 0, 3.9)]
        let poleTall: Float = 3.4
        var lanterns: [SIMD3<Float>] = []
        for pole in poles {
            mesh.addBlock(center: pole + y * 0.12, half: SIMD3(0.14, 0.12, 0.14), color: stone, dice: &dice)
            mesh.addLoft([ring(pole + y * 0.24, x * 0.06, z * 0.06, sides: 6), ring(pole + y * poleTall, x * 0.04, z * 0.04, sides: 6)], color: darkWood, dice: &dice)
            mesh.addBlob(center: pole + y * (poleTall + 0.05), radii: SIMD3(repeating: 0.07), color: SIMD3(0.85, 0.68, 0.25), detail: 0, jitter: 0.03, dice: &dice)
            let inward = simd_normalize(SIMD3(-pole.x, 0, -pole.z))
            mesh.addRod(pole + y * 2.35, pole + y * 2.35 + inward * 0.42, radius: 0.016, sides: 4, color: iron, dice: &dice)
            mesh.addRod(pole + y * 2.1, pole + y * 2.35 + inward * 0.3, radius: 0.012, sides: 4, color: iron, dice: &dice)
            lanterns.append(mesh.addLantern(top: pole + y * 2.35 + inward * 0.4, chain: 0.14, dice: &dice))
        }
        // Bunting: a sagging cord from pole to pole with a pennant on every
        // span, each string on a bone that swings it about the line between its ends.
        let pennants: [SIMD3<Float>] = [SIMD3(0.86, 0.22, 0.20), SIMD3(0.96, 0.78, 0.22), SIMD3(0.24, 0.50, 0.76), SIMD3(0.95, 0.93, 0.86), SIMD3(0.30, 0.64, 0.38)]
        mesh.grain = 1.5
        let runs = [(0, 1), (0, 2), (1, 3), (2, 3)]
        var stringEnds: [(SIMD3<Float>, SIMD3<Float>)] = []
        for (index, run) in runs.enumerated() {
            let a = poles[run.0] + y * (poleTall - 0.12), b = poles[run.1] + y * (poleTall - 0.12)
            let spans = Int(simd_distance(a, b) / 0.42), sag = 0.07 * simd_distance(a, b)
            let side = simd_normalize(b - a)
            func cord(_ i: Int) -> SIMD3<Float> {
                let t = Float(i) / Float(spans)
                return simd_mix(a, b, SIMD3(repeating: t)) - y * sag * 4 * t * (1 - t)
            }
            let skin = rigid(stringBone + index)
            for span in 0..<spans {
                let from = cord(span), to = cord(span + 1)
                mesh.addRod(from, to, radius: 0.007, sides: 3, color: darkWood, caps: false, dice: &dice, skin: skin)
                guard span > 0, span < spans - 1 else { continue }
                let middle = (from + to) / 2
                mesh.addFin([middle - side * 0.12, middle + side * 0.12, middle - y * 0.3], color: pennants[(span + index * 2) % pennants.count], skin: skin)
            }
            stringEnds.append((a, b))
        }

        // MARK: Houses along the back and the left of the square

        // A house whose front runs `wide` along `s` from `corner`, facing `f`:
        // plastered walls with timbers, a door, shuttered windows and a tiled
        // roof, its ridge along the front or (gabled) towards it.
        func house(_ corner: SIMD3<Float>, _ s: SIMD3<Float>, _ f: SIMD3<Float>, wide: Float, tall: Float, plaster: SIMD3<Float>, tiles: SIMD3<Float>,
                   gabled: Bool, shutters: SIMD3<Float>, door: Float) {
            let deep: Float = 3.0, rise = (gabled ? wide : deep) * 0.42
            let middle = corner + s * wide / 2 - f * deep / 2
            // Its walls are big plain faces: coarse splats do for them.
            let before = mesh.grain
            mesh.grain = 4
            for (out, half) in [(f * deep / 2, s * wide / 2), (-f * deep / 2, s * wide / 2), (s * wide / 2, f * deep / 2), (-s * wide / 2, f * deep / 2)] {
                mesh.addFace([middle + out - half, middle + out + half, middle + out + half + y * tall, middle + out - half + y * tall], color: plaster, awayFrom: middle + y * tall / 2,
                             shade: 1 + 0.04 * dice.roll())
            }
            mesh.grain = before
            // A stone footing, and the timbers on the front.
            mesh.addSlab(corner + s * wide / 2 + y * 0.2 + f * 0.02, s * (wide / 2 + 0.02), y * 0.2, f * 0.03, color: stone * 0.9, dice: &dice)
            let storey = tall * 0.52
            for post in stride(from: Float(0), through: wide, by: wide / Float(max(Int(wide / 1.1), 1))) {
                mesh.addSlab(corner + s * min(max(post, 0.07), wide - 0.07) + y * tall / 2 + f * 0.02, s * 0.07, y * tall / 2, f * 0.03, color: darkWood, dice: &dice)
            }
            for rail in [storey, tall - 0.08] {
                mesh.addSlab(corner + s * wide / 2 + y * rail + f * 0.03, s * wide / 2, y * 0.08, f * 0.035, color: darkWood, dice: &dice)
            }
            // The door, with a step and a lintel.
            let doorAt = corner + s * door
            mesh.addSlab(doorAt + y * 0.68 + f * 0.04, s * 0.3, y * 0.6, f * 0.03, color: shutters * 0.6, dice: &dice)
            mesh.addSlab(doorAt + y * 1.32 + f * 0.04, s * 0.38, y * 0.05, f * 0.04, color: darkWood, dice: &dice)
            mesh.addSlab(doorAt + y * 0.04 + f * 0.12, s * 0.4, y * 0.04, f * 0.12, color: stone, dice: &dice)
            mesh.addSlab(doorAt + y * 0.7 + f * 0.08 + s * 0.2, s * 0.02, y * 0.02, f * 0.02, color: SIMD3(0.8, 0.65, 0.25), dice: &dice)
            // Windows: dark panes behind a cross of glazing bars, shutters either side, and a box of flowers under the upper ones.
            func window(_ at: SIMD3<Float>, flowers: Bool) {
                mesh.addSlab(at + f * 0.03, s * 0.24, y * 0.3, f * 0.02, color: SIMD3(0.20, 0.27, 0.36), dice: &dice)
                mesh.addSlab(at + f * 0.05, s * 0.015, y * 0.3, f * 0.012, color: cream * 0.9, dice: &dice)
                mesh.addSlab(at + f * 0.05, s * 0.24, y * 0.015, f * 0.012, color: cream * 0.9, dice: &dice)
                for side: Float in [-1, 1] {
                    mesh.addSlab(at + s * side * 0.36 + f * 0.04, s * 0.11, y * 0.31, f * 0.02, color: shutters, dice: &dice)
                }
                guard flowers else { return }
                mesh.addSlab(at - y * 0.38 + f * 0.1, s * 0.3, y * 0.06, f * 0.07, color: wood * 0.8, dice: &dice)
                for flower in 0..<6 {
                    let spot = at - y * 0.3 + f * 0.1 + s * (Float(flower) - 2.5) * 0.1
                    mesh.addBlob(center: spot, radii: SIMD3(0.05, 0.045, 0.05), color: flower % 2 == 0 ? SIMD3(0.90, 0.30, 0.40) : SIMD3(0.35, 0.62, 0.30), detail: 0, jitter: 0.2, dice: &dice)
                }
            }
            let windows = max(Int(wide / 1.25), 1)
            for index in 0..<windows {
                let along = wide * (Float(index) + 0.5) / Float(windows)
                window(corner + s * along + y * (storey + (tall - storey) * 0.5), flowers: index % 2 == 0)
                if abs(along - door) > 0.75 { window(corner + s * along + y * storey * 0.55, flowers: false) }
            }
            // The roof.
            let over: Float = 0.18
            if gabled {
                // Ridge towards the square: two slopes falling to either side, and a timbered gable over the front.
                let ridge = corner + s * wide / 2 + y * (tall + rise)
                for side: Float in [-1, 1] {
                    let eave = corner + s * (wide / 2 + side * (wide / 2 + over)) + y * (tall - over * 0.84)
                    mesh.addBricks(origin: eave - f * (deep + over), u: f * (deep + 2 * over), v: ridge - (corner + s * (wide / 2 + side * (wide / 2 + over)) + y * (tall - over * 0.84)),
                                   inside: middle, color: tiles, course: 0.24, length: 0.3, variation: 0.12, dice: &dice)
                }
                for end: Float in [0, 1] {
                    let base = corner - f * deep * end
                    mesh.addFace([base + y * tall, base + s * wide + y * tall, base + s * wide / 2 + y * (tall + rise)], color: plaster * 0.97, awayFrom: middle)
                }
                mesh.addSlab(corner + s * wide / 2 + y * (tall + rise * 0.45) + f * 0.02, s * 0.06, y * rise * 0.45, f * 0.03, color: darkWood, dice: &dice)
                mesh.addSlab(corner + s * wide / 2 + y * (tall + rise * 0.4) + f * 0.03, s * wide * 0.28, y * 0.06, f * 0.03, color: darkWood, dice: &dice)
            } else {
                // Ridge along the front: the near slope falls towards the square.
                for side: Float in [-1, 1] {
                    let eave = corner - s * over - f * deep / 2 + f * side * (deep / 2 + over) + y * (tall - over * 0.84)
                    mesh.addBricks(origin: eave, u: s * (wide + 2 * over), v: SIMD3(0, rise + over * 0.84, 0) - f * side * (deep / 2 + over),
                                   inside: middle, color: tiles, course: 0.24, length: 0.3, variation: 0.12, dice: &dice)
                }
                for end: Float in [0, 1] {
                    let base = corner + s * wide * end
                    mesh.addFace([base + y * tall, base - f * deep + y * tall, base - f * deep / 2 + y * (tall + rise)], color: plaster * 0.97, awayFrom: middle)
                }
            }
            // A chimney.
            mesh.addSlab(middle + s * wide * 0.25 - f * 0.4 + y * (tall + rise * 0.9), s * 0.18, y * 0.5, f * 0.18, color: SIMD3(0.60, 0.40, 0.34), dice: &dice)
        }
        let plasters: [SIMD3<Float>] = [SIMD3(0.90, 0.86, 0.74), SIMD3(0.88, 0.78, 0.62), SIMD3(0.82, 0.84, 0.80), SIMD3(0.92, 0.82, 0.70)]
        let roofs: [SIMD3<Float>] = [SIMD3(0.68, 0.32, 0.22), SIMD3(0.42, 0.44, 0.52), SIMD3(0.60, 0.36, 0.20)]
        let paints: [SIMD3<Float>] = [SIMD3(0.24, 0.44, 0.36), SIMD3(0.62, 0.22, 0.20), SIMD3(0.25, 0.38, 0.62), SIMD3(0.70, 0.52, 0.20)]
        mesh.grain = 3
        // Along the back, facing +z.
        var from: Float = -7.6
        for (index, wide) in [Float(3.5), 2.9, 3.4, 2.4].enumerated() {
            house(SIMD3(from, 0, -4.75), x, z, wide: wide, tall: [3.0, 2.6, 3.3, 2.7][index], plaster: plasters[index % 4], tiles: roofs[index % 3], gabled: index % 2 == 1,
                  shutters: paints[index % 4], door: wide * (index % 2 == 0 ? 0.3 : 0.5))
            from += wide + 0.02
        }
        // Along the left, facing +x: `s` runs towards -z there.
        from = 4.5
        for (index, wide) in [Float(2.8), 3.3, 2.9].enumerated() {
            house(SIMD3(-4.75, 0, from), -z, x, wide: wide, tall: [2.8, 3.2, 2.6][index], plaster: plasters[(index + 2) % 4], tiles: roofs[(index + 1) % 3], gabled: index % 2 == 0,
                  shutters: paints[(index + 2) % 4], door: wide * (index % 2 == 0 ? 0.5 : 0.7))
            from -= wide + 0.02
        }
        mesh.grain = 1

        var model = BoundModel(mesh: mesh, spacing: LowPoly.spacing)
        model.doubleSided = true        // awnings, pennants and hung cloth are seen from both sides
        model.framing = (SIMD3(-0.4, 1.1, -0.4), 5.4)
        let railPoints = rails, railSides = railAxes, ends = stringEnds, count = mesh.boneCount
        var demo = DemoModel(name: "market", model: model, isAnimated: true, pose: { time in
            var bones = [simd_float4x4](repeating: matrix_identity_float4x4, count: count)
            guard let time else { return bones }
            for index in 0..<stalls {
                // Gusts lift each awning's middle and blow its fringe out and back, each stall a little after the last.
                let phase = Float(index) * 1.3
                let gust = sin(time * 1.7 + phase) + 0.5 * sin(time * 3.1 + phase * 2.2)
                bones[awningBone + index] = .translation(SIMD3(0, 0.07 * gust, 0))
                bones[fringeBone + index] = .turn(0.45 * sin(time * 2.3 + phase - 0.6) + 0.2 * sin(time * 5.3 + phase), about: railSides[index], through: railPoints[index])
            }
            for (index, end) in ends.enumerated() {
                let phase = Float(index) * 1.9
                bones[stringBone + index] = .turn(0.3 * sin(time * 1.4 + phase) + 0.12 * sin(time * 3.3 + phase * 1.7), about: end.1 - end.0, through: end.0)
            }
            bones[bucketBone] = .turn(0.1 * sin(time * 2.1), about: SIMD3(0, 0, 1), through: hang) * .turn(0.06 * sin(time * 1.6 + 1), about: SIMD3(1, 0, 0), through: hang)
            return bones
        })
        // The lanterns are lit, though by day they add little.
        demo.lamps = { _ in lanterns.map { Lamp(kind: .point, position: $0, color: SIMD3(1.0, 0.78, 0.4) * 0.6, range: 2.2, absolute: true) } }
        demo.sky = SIMD3(0.50, 0.70, 0.92)
        return demo
    }
}
