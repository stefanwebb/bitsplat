import Foundation
import simd

extension SceneDefaults {
    static let mire = "--lit --ambient 0.6 --sun-position 325,48 --sky --sky-bands 6 --sky-colors 0,0,0.1,0,0.2,1.1 --sun-disc 0 --sun-glow 0 --sky-ground 0,0.67,0.67"
}

/// A mire by moonlight, seen from one side like a stage: still water with
/// grassy islets in it, one of them carrying a crooked tree in blossom; a
/// ferryman poling a punt with a lantern at its prow; a heron; a hut on
/// stilts with a lit window; and two great trees hung with moss framing the
/// view, under a full moon. Everything is one of the sixteen colours of the
/// EGA (see `Sixteen`); like `stones`, the scene is meant for a checkerboard
/// dither, which mixes pairs of them. The lantern is the scene's own lamp.
extension LowPoly {
    static func mire() -> DemoModel {
        typealias C = Sixteen
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        let boat = 1, ripples = 2                               // bones; 0 is everything that stands still
        var mesh = SkinnedMesh()
        mesh.boneCount = 3
        var dice = Dice(1990)
        let below = SIMD3<Float>(0, -100, 0)

        // The water, out to the horizon.
        mesh.addPlain(color: C.cyan)

        /// A flat patch lying on the water or the ground.
        func patch(_ at: SIMD3<Float>, _ wide: Float, _ deep: Float, sides: Int = 12, color: SIMD3<Float>, skin: Skin = rigid(0)) {
            mesh.addFace(ring(at, x * wide, z * deep, sides: sides), color: color, awayFrom: below, skin: skin)
        }

        // Islets: low mounds of grass, each with a darker bank at the waterline.
        var islets: [(centre: SIMD2<Float>, wide: Float, deep: Float, tall: Float)] = []
        func lift(_ p: SIMD2<Float>) -> Float {
            var height: Float = 0
            for islet in islets {
                let far = simd_length((p - islet.centre) / SIMD2(islet.wide, islet.deep))
                if far < 1 { height = max(height, islet.tall * (0.5 + 0.5 * cos(.pi * far))) }
            }
            return height
        }
        func onGround(_ px: Float, _ pz: Float, _ up: Float = 0) -> SIMD3<Float> { SIMD3(px, lift(SIMD2(px, pz)) + up, pz) }
        func islet(_ centre: SIMD2<Float>, wide: Float, deep: Float, tall: Float) {
            islets.append((centre, wide, deep, tall))
            patch(SIMD3(centre.x, 0.012, centre.y), wide * 1.07, deep * 1.12, sides: 18, color: C.green)
            mesh.smoothing = 1.2
            let bands = 6, around = 18
            for band in 0..<bands {
                let inner = Float(band) / Float(bands), outer = Float(band + 1) / Float(bands)
                for index in 0..<around {
                    let from = Float(index) / Float(around) * 2 * .pi, to = Float(index + 1) / Float(around) * 2 * .pi
                    func at(_ r: Float, _ a: Float) -> SIMD3<Float> {
                        let h = tall * (0.5 + 0.5 * cos(.pi * r))
                        return SIMD3(centre.x + cos(a) * r * wide, h + 0.024, centre.y + sin(a) * r * deep)
                    }
                    mesh.addFace([at(inner, from), at(outer, from), at(outer, to), at(inner, to)], color: C.lightGreen, awayFrom: below)
                }
            }
            mesh.smoothing = 0
        }
        let home = SIMD2<Float>(-2.9, -4.2)                     // the islet with the tree
        islet(home, wide: 3.6, deep: 1.7, tall: 0.5)
        islet(SIMD2(-3.4, 3.3), wide: 1.5, deep: 0.7, tall: 0.22)       // the heron's
        islet(SIMD2(0.6, 4.6), wide: 1.1, deep: 0.45, tall: 0.16)
        islet(SIMD2(5.6, -1.6), wide: 2.0, deep: 0.8, tall: 0.3)
        islet(SIMD2(1.9, -0.6), wide: 0.8, deep: 0.36, tall: 0.14)
        islet(SIMD2(-8.6, -3.4), wide: 1.7, deep: 0.7, tall: 0.26)
        islet(SIMD2(5.9, 4.9), wide: 1.3, deep: 0.6, tall: 0.2)
        islet(SIMD2(2.6, -10.5), wide: 4.2, deep: 1.2, tall: 0.35)
        islet(SIMD2(-9.5, -9.0), wide: 3.4, deep: 1.0, tall: 0.3)
        islet(SIMD2(11.5, -7.0), wide: 2.6, deep: 0.9, tall: 0.3)

        /// A limb of a tree, from one point to another.
        func bough(_ from: SIMD3<Float>, _ to: SIMD3<Float>, _ wide: Float, color: SIMD3<Float> = C.brown, taper: Float = 0.6) {
            let along = simd_normalize(to - from)
            let u = simd_normalize(simd_cross(along, abs(along.y) > 0.9 ? x : y)), v = simd_cross(along, u)
            mesh.addLoft([ring(from, u * wide, v * wide, sides: 6), ring(to, u * wide * taper, v * wide * taper, sides: 6)], color: color, variation: 0, dice: &dice)
        }
        /// A reed: a thin leaning blade, with a seed head if it is a bulrush.
        func reed(_ foot: SIMD3<Float>, tall: Float, head: Bool) {
            let top = foot + SIMD3(0.12 * dice.roll(), 1, 0.05 * dice.roll()) * tall
            mesh.addFin([foot - x * 0.03, foot + x * 0.03, top], color: C.lightGreen)
            if head { mesh.addBox(center: top, half: SIMD3(0.035, 0.11, 0.035), color: C.brown, dice: &dice) }
        }
        /// A tuft of grass: a fan of blades.
        func tuft(_ foot: SIMD3<Float>, tall: Float, color: SIMD3<Float> = C.lightGreen) {
            for blade in 0..<5 {
                let lean = (Float(blade) - 2) * 0.16 + 0.05 * dice.roll()
                let base = foot + x * lean * tall * 0.4
                mesh.addFin([base - x * 0.035, base + x * 0.035, foot + SIMD3(lean * 1.5, 0.75 + 0.25 * abs(dice.roll()), 0) * tall], color: color)
            }
        }
        /// Moss hanging from a point on a bough.
        func moss(_ from: SIMD3<Float>, long: Float) {
            for strand in 0..<3 {
                let top = from + x * (Float(strand) - 1) * 0.1
                let drop = long * (0.6 + 0.4 * abs(dice.roll()))
                mesh.addFin([top - x * 0.07, top + x * 0.07, top + SIMD3(0.06 * dice.roll(), -drop, 0)], color: C.green)
            }
        }

        // The crooked tree on its islet, in blossom.
        let tree = onGround(home.x + 0.5, home.y)
        bough(tree - y * 0.1, tree + SIMD3(-0.25, 0.9, 0), 0.2)
        bough(tree + SIMD3(-0.25, 0.9, 0), tree + SIMD3(0.3, 1.7, 0), 0.14)
        bough(tree + SIMD3(0.3, 1.7, 0), tree + SIMD3(1.2, 2.2, 0), 0.09)
        bough(tree + SIMD3(-0.1, 1.2, 0), tree + SIMD3(-1.1, 1.9, 0.1), 0.09)
        bough(tree + SIMD3(0.3, 1.7, 0), tree + SIMD3(0.0, 2.6, -0.1), 0.08)
        mesh.smoothing = 1.2
        for (offset, size) in [(SIMD3<Float>(1.3, 2.35, 0), Float(0.7)), (SIMD3(-1.2, 2.05, 0.1), 0.6), (SIMD3(0.0, 2.8, -0.1), 0.75), (SIMD3(0.6, 2.6, 0.2), 0.5)] {
            mesh.addBlob(center: tree + offset, radii: SIMD3(size, size * 0.6, size * 0.8), color: C.lightGreen, detail: 1, jitter: 0.1, variation: 0, dice: &dice)
            for _ in 0..<5 {
                let on = simd_normalize(SIMD3(dice.roll(), 0.2 + abs(dice.roll()), 0.6 + abs(dice.roll())))
                mesh.addBlob(center: tree + offset + on * SIMD3(size, size * 0.6, size * 0.8), radii: SIMD3(repeating: 0.085), color: C.lightMagenta, detail: 0,
                             jitter: 0.1, variation: 0, dice: &dice)
            }
        }
        mesh.smoothing = 0

        // Reeds and bulrushes round the islets, tufts on them, and stones.
        for islet in islets {
            let count = Int(islet.wide * 5)
            for index in 0..<count {
                let angle = Float(index) / Float(count) * 2 * .pi + dice.roll()
                let out = 0.86 + 0.2 * abs(dice.roll())
                let foot = SIMD3(islet.centre.x + cos(angle) * islet.wide * out, 0, islet.centre.y + sin(angle) * islet.deep * out)
                reed(foot, tall: 0.55 + 0.35 * abs(dice.roll()), head: index % 3 == 0)
            }
            for _ in 0..<Int(islet.wide * 2) {
                let at = islet.centre + SIMD2(dice.roll() * islet.wide * 0.55, dice.roll() * islet.deep * 0.5)
                if simd_distance(at, SIMD2(tree.x, tree.z)) < 0.5 { continue }
                tuft(onGround(at.x, at.y), tall: 0.3 + 0.12 * abs(dice.roll()), color: C.green)
            }
        }
        for (at, size) in [(SIMD2<Float>(-1.2, -3.6), Float(0.3)), (SIMD2(6.6, -1.3), 0.26), (SIMD2(-1.6, 5.3), 0.22), (SIMD2(4.3, 5.2), 0.3)] {
            mesh.addBlob(center: onGround(at.x, at.y, size * 0.35), radii: SIMD3(size * 1.3, size * 0.7, size), color: C.lightGrey, detail: 0, jitter: 0.2,
                         variation: 0, dice: &dice)
        }

        // Lily pads, some in flower.
        for pad in 0..<34 {
            let at = SIMD2(9 * dice.roll(), 1.5 + 5 * dice.roll())
            if lift(at) > 0 || simd_distance(at, SIMD2(2.5, 2.7)) < 2.2 { continue }
            let size = 0.16 + 0.07 * abs(dice.roll())
            patch(SIMD3(at.x, 0.03, at.y), size * 1.3, size * 0.8, sides: 7, color: C.lightGreen)
            if pad % 4 == 0 {
                mesh.addBlob(center: SIMD3(at.x, 0.09, at.y), radii: SIMD3(repeating: 0.075), color: pad % 8 == 0 ? C.white : C.lightMagenta, detail: 0, jitter: 0.1,
                             variation: 0, dice: &dice)
            }
        }

        // A heron standing in the shallows.
        let heron = SIMD3<Float>(-3.8, 0, 3.95)
        for leg: Float in [-0.05, 0.07] {
            mesh.addBox(center: heron + SIMD3(leg, 0.3, 0), half: SIMD3(0.014, 0.3, 0.014), color: C.darkGrey, dice: &dice)
        }
        mesh.smoothing = 1.0
        mesh.addBlob(center: heron + SIMD3(0, 0.72, 0), radii: SIMD3(0.27, 0.16, 0.13), color: C.white, detail: 1, jitter: 0.05, variation: 0, dice: &dice)
        mesh.smoothing = 0
        mesh.addLoft([ring(heron + SIMD3(0.2, 0.78, 0), z * 0.045, x * 0.045, sides: 5), ring(heron + SIMD3(0.3, 1.12, 0), z * 0.035, x * 0.035, sides: 5)],
                     color: C.white, variation: 0, dice: &dice)
        mesh.addBlob(center: heron + SIMD3(0.33, 1.17, 0), radii: SIMD3(0.075, 0.06, 0.055), color: C.white, detail: 0, jitter: 0, variation: 0, dice: &dice)
        mesh.addFin([heron + SIMD3(0.38, 1.2, 0), heron + SIMD3(0.38, 1.13, 0), heron + SIMD3(0.64, 1.12, 0)], color: C.yellow)
        mesh.addFin([heron + SIMD3(-0.05, 0.8, 0.14), heron + SIMD3(-0.42, 0.62, 0.14), heron + SIMD3(-0.02, 0.62, 0.14)], color: C.lightGrey)

        // The punt: a flat boat, a ferryman in a cloak and a straw hat poling it, and a lantern on a post at the prow.
        let punt = SIMD3<Float>(2.5, 0.02, 2.7)
        let afloat = rigid(boat)
        func section(_ along: Float, _ wide: Float, _ low: Float) -> [SIMD3<Float>] {
            [SIMD3(along, low, -wide), SIMD3(along, 0.3, -wide * 1.15), SIMD3(along, 0.3, wide * 1.15), SIMD3(along, low, wide)].map { punt + $0 }
        }
        mesh.addLoft([section(1.7, 0.16, 0.2), section(1.2, 0.36, 0.02), section(-1.2, 0.36, 0.02), section(-1.7, 0.16, 0.2)], color: C.brown, variation: 0,
                     dice: &dice, skin: afloat)
        mesh.addBox(center: punt + SIMD3(0.4, 0.31, 0), half: SIMD3(0.09, 0.02, 0.38), color: C.yellow, dice: &dice, skin: afloat)        // a thwart
        let feet = punt + SIMD3(0.95, 0.28, 0)
        mesh.smoothing = 1.0
        mesh.addLoft([ring(feet, x * 0.25, z * 0.22, sides: 7), ring(feet + y * 0.7, x * 0.2, z * 0.18, sides: 7), ring(feet + y * 1.12, x * 0.13, z * 0.13, sides: 7)],
                     color: C.lightBlue, variation: 0, dice: &dice, skin: afloat)
        mesh.addBlob(center: feet + y * 1.27, radii: SIMD3(0.13, 0.14, 0.13), color: C.brown, detail: 0, jitter: 0, variation: 0, dice: &dice, skin: afloat)
        mesh.smoothing = 0
        mesh.addLoft([ring(feet + y * 1.36, x * 0.34, z * 0.34, sides: 8), ring(feet + y * 1.58, .zero, .zero, sides: 8)], color: C.yellow, variation: 0,
                     dice: &dice, skin: afloat)
        // Arms out to the pole, which slants down into the water behind the boat.
        let grip = feet + SIMD3(0.42, 0.85, 0.3)
        for shoulder: Float in [0.75, 1.0] {
            let from = feet + SIMD3(0.1, shoulder, 0.12), to = grip + y * (shoulder - 0.85) * 1.2
            mesh.addLoft([ring(from, y * 0.06, z * 0.06, sides: 4), ring(to, y * 0.05, z * 0.05, sides: 4)], color: C.lightBlue, variation: 0, dice: &dice, skin: afloat)
        }
        let poleFoot = punt + SIMD3(1.9, -0.05, 0.42), poleTop = poleFoot + (grip - poleFoot) * 2.1
        mesh.addLoft([ring(poleFoot, x * 0.03, z * 0.03, sides: 4), ring(poleTop, x * 0.03, z * 0.03, sides: 4)], color: C.brown, variation: 0, dice: &dice, skin: afloat)
        let post = punt + SIMD3(-1.45, 0.3, 0)
        mesh.addBox(center: post + y * 0.45, half: SIMD3(0.03, 0.45, 0.03), color: C.brown, dice: &dice, skin: afloat)
        mesh.addBox(center: post + SIMD3(-0.14, 0.88, 0), half: SIMD3(0.17, 0.025, 0.025), color: C.brown, dice: &dice, skin: afloat)
        let lantern = post + SIMD3(-0.28, 0.66, 0)
        mesh.glow = 1
        mesh.addBox(center: lantern, half: SIMD3(0.1, 0.13, 0.1), color: C.yellow, dice: &dice, skin: afloat)
        mesh.glow = 0
        mesh.addBox(center: lantern + y * 0.16, half: SIMD3(0.13, 0.03, 0.13), color: C.darkGrey, dice: &dice, skin: afloat)
        // The lantern's light on the water, and the boat's wake.
        mesh.glow = 1
        for (dx, dz, wide) in [(Float(-0.3), Float(0.75), Float(0.3)), (-0.15, 1.0, 0.22), (-0.4, 1.25, 0.16)] {
            patch(lantern * SIMD3(1, 0, 1) + SIMD3(dx, 0.04, dz), wide, 0.04, sides: 4, color: C.yellow, skin: rigid(ripples))
        }
        mesh.glow = 0
        for (dx, dz, wide) in [(Float(2.4), Float(0.25), Float(0.5)), (2.9, -0.2, 0.4), (3.5, 0.3, 0.3), (-2.1, 0.5, 0.3)] {
            patch(punt * SIMD3(1, 0, 1) + SIMD3(dx, 0.035, dz), wide, 0.04, sides: 4, color: C.lightCyan, skin: rigid(ripples))
        }

        // The hut on stilts, far back, with a lit window, a ladder and a smoking chimney left out: only its light says someone is home.
        let hut = SIMD3<Float>(6.3, 0, -10.2)
        for (dx, dz) in [(Float(-1.0), Float(-0.7)), (1.0, -0.7), (-1.0, 0.7), (1.0, 0.7)] {
            mesh.addBox(center: hut + SIMD3(dx, 0.7, dz), half: SIMD3(0.07, 0.75, 0.07), color: C.brown, dice: &dice)
        }
        mesh.addBox(center: hut + y * 1.45, half: SIMD3(1.35, 0.07, 1.0), color: C.brown, dice: &dice)
        mesh.addBox(center: hut + y * 2.15, half: SIMD3(1.05, 0.65, 0.75), color: C.brown, dice: &dice)
        mesh.addLoft([ring(hut + y * 2.8, x * 1.75, z * 1.3, sides: 4, phase: 0.5), ring(hut + y * 3.75, x * 0.3, z * 0.05, sides: 4, phase: 0.5)],
                     color: C.red, variation: 0, dice: &dice)
        mesh.glow = 1
        mesh.addFace([SIMD3(-0.55, 1.95, 0.76), SIMD3(-0.05, 1.95, 0.76), SIMD3(-0.05, 2.5, 0.76), SIMD3(-0.55, 2.5, 0.76)].map { hut + $0 }, color: C.yellow)
        patch(hut * SIMD3(1, 0, 1) + SIMD3(-0.3, 0.04, 2.0), 0.4, 0.05, sides: 4, color: C.yellow, skin: rigid(ripples))
        mesh.glow = 0
        mesh.addBox(center: hut + SIMD3(0.5, 2.0, 0.76), half: SIMD3(0.2, 0.5, 0.02), color: C.black, dice: &dice)            // the door
        for rung in 0..<5 {
            mesh.addBox(center: hut + SIMD3(0.5, 0.2 + 0.28 * Float(rung), 1.05), half: SIMD3(0.2, 0.025, 0.025), color: C.brown, dice: &dice)
        }

        // The two great trees that frame the view: dark trunks with spreading roots, boughs meeting overhead, and moss hanging from them.
        let bark = (C.black + C.brown) / 2
        func giant(_ foot: SIMD3<Float>, towards: Float) {
            for root in 0..<5 {
                let angle = Float(root) / 5 * 2 * .pi + 0.4
                bough(foot + SIMD3(cos(angle) * 1.5, -0.1, sin(angle) * 1.0), foot + y * 1.5, 0.3, color: bark, taper: 1)
            }
            bough(foot - y * 0.2, foot + SIMD3(towards * 0.3, 3.2, 0), 0.62, color: bark, taper: 0.8)
            bough(foot + SIMD3(towards * 0.3, 3.2, 0), foot + SIMD3(towards * 0.1, 9, 0), 0.5, color: bark, taper: 0.8)
            // The boughs that reach in over the water.
            let limbs: [(Float, Float, Float, Float)] = [(4.6, 5.2, 6.6, 0.26), (5.8, 8.0, 7.4, 0.3), (3.7, 2.6, 4.6, 0.16)]      // from this height; out this far, to this height; this thick
            for (low, reach, high, wide) in limbs {
                let from = foot + SIMD3(towards * 0.3, low, 0), middle = foot + SIMD3(towards * reach * 0.55, high + 0.35, -0.3)
                let end = foot + SIMD3(towards * reach, high, -0.5)
                bough(from, middle, wide, color: bark, taper: 0.75)
                bough(middle, end, wide * 0.75, color: bark, taper: 0.4)
                for hang in 0..<Int(reach * 1.6) {
                    let t = 0.12 + 0.88 * Float(hang) / Float(Int(reach * 1.6))
                    let at = t < 0.55 ? simd_mix(from, middle, SIMD3(repeating: t / 0.55)) : simd_mix(middle, end, SIMD3(repeating: (t - 0.55) / 0.45))
                    moss(at - y * wide * 0.5 + z * 0.1, long: 0.5 + 1.1 * abs(dice.roll()))
                }
            }
        }
        giant(SIMD3(-6.5, 0, 1.0), towards: 1)
        giant(SIMD3(7.0, 0, 0.4), towards: -1)
        // Their leaves, closing the top of the view.
        mesh.smoothing = 1.2
        for clump in 0..<16 {
            let along = -10.5 + 21 * Float(clump) / 15
            let high = 8.1 - 1.0 * cos(along * 0.3) + 0.3 * dice.roll()        // lower at the sides, where the trunks are
            mesh.addBlob(center: SIMD3(along + 0.4 * dice.roll(), high, 1.2 + 0.4 * dice.roll()), radii: SIMD3(1.5, 0.75, 1.0), color: clump % 3 == 1 ? (C.black + C.green) / 2 : C.green,
                         detail: 1, jitter: 0.15, variation: 0, dice: &dice)
        }
        mesh.smoothing = 0

        // Far off: islands of trees in silhouette, the moon and its light on the water, and stars.
        mesh.glow = 1
        mesh.grain = 6
        for hill in 0..<9 {
            mesh.addHill(at: SIMD3(-60 + 15 * Float(hill) + 4 * dice.roll(), -0.5, -46 - 6 * abs(dice.roll())), wide: 20 + 6 * dice.roll(), deep: 9,
                         tall: 3.4 + 1.4 * dice.roll(), color: hill % 2 == 0 ? C.black : C.green, dice: &dice)
        }
        mesh.grain = 3
        let moon = SIMD3<Float>(-16, 23, -95)
        mesh.addFace(ring(moon, x * 3.6, y * 3.6, sides: 20), color: C.white)
        for (dx, dy) in [(Float(-1.2), Float(0.9)), (0.9, -1.1), (1.3, 1.2)] {
            mesh.addFace(ring(moon + SIMD3(dx, dy, 0.3), x * 0.7, y * 0.6, sides: 8), color: C.lightGrey)
        }
        for _ in 0..<40 {
            let at = SIMD3(60 * dice.roll(), 16 + 13 * abs(dice.roll()), -96)
            if simd_distance(at, moon) < 6 { continue }
            mesh.addFace(ring(at, x * 0.22, y * 0.22, sides: 4), color: dice.roll() > 0.4 ? C.yellow : C.white)
        }
        mesh.grain = 2
        for streak in 0..<9 {
            let pz = -1.5 - 4.5 * Float(streak)
            let px = 0.2 + (moon.x - 0.2) * (15 - pz) / (15 - moon.z) + 0.5 * dice.roll()
            patch(SIMD3(px, 0.04, pz), 1.5 - 0.1 * Float(streak) + 0.4 * dice.roll(), 0.09, sides: 4, color: C.white, skin: rigid(ripples))
        }
        mesh.glow = 0
        mesh.grain = 1

        var model = BoundModel(mesh: mesh, spacing: 2 * LowPoly.spacing)
        model.doubleSided = true        // the reeds, the moss and everything lying flat on the water are sheets
        model.framing = (SIMD3(0.2, 2.5, -1.5), 4.9)
        let lamp = lantern
        var demo = DemoModel(name: "mire", model: model, isAnimated: true, pose: { time in
            var bones = [simd_float4x4](repeating: matrix_identity_float4x4, count: 3)
            guard let time else { return bones }
            bones[boat] = .translation(SIMD3(-0.12 * time, 0.015 * sin(time * 1.7), 0)) * .turn(0.02 * sin(time * 1.1), about: SIMD3(1, 0, 0), through: punt)
            bones[ripples] = .translation(SIMD3(0.12 * sin(time * 1.1), 0, 0))
            return bones
        })
        demo.lamps = { time in
            let drift = SIMD3<Float>(-0.12 * (time ?? 0), 0, 0)
            return [Flame.lamp(at: lamp + drift, color: SIMD3(1.0, 0.8, 0.3), strength: 1.0, range: 3.5, time: time)]
        }
        demo.sky = C.blue
        return demo
    }
}
