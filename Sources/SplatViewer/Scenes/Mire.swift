import Foundation
import simd

extension SceneDefaults {
    static let mire = "--lit --ambient 0.6 --sun-position 325,48 --sky --sky-colors 0,0,0.67,0,0,0.67 --sun-disc 0 --sun-glow 0 --sky-ground 0,0,0.67"
}

/// A mire by moonlight, seen from one side like a stage: still water with
/// grassy islets in it, one of them carrying a crooked tree; a ferryman
/// poling a punt with a lantern at its prow; a heron; and two great trees
/// hung with moss, whose leaves close the top of the view, under a low moon.
/// Everything is one of the sixteen colours of the EGA (see `Sixteen`), and
/// few of those: the picture is built from black, blue, cyan and the two
/// greens, in three depths (black in front, the lit islets between, blue
/// behind), and the lantern is its one warm thing and the scene's own lamp.
extension LowPoly {
    static func mire() -> DemoModel {
        typealias C = Sixteen
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        let boat = 1, ripples = 2                               // bones; 0 is everything that stands still
        var mesh = SkinnedMesh()
        mesh.boneCount = 3
        var dice = Dice(1990)
        let below = SIMD3<Float>(0, -100, 0)

        // The water: cyan in front and blue far off where it meets the sky; between, streaks of the near water thin out into the far.
        // It is one layer, in pieces that are covered more coarsely the farther they are from the middle of the stage.
        func sheet(from near: Float, to far: Float, left: Float, right: Float, tile: Float, color: SIMD3<Float>) {
            let up: Float = 0
            var pz = far
            while pz < near {
                var px = left
                while px < right {
                    mesh.addFace([SIMD3(px, up, pz), SIMD3(min(px + tile, right), up, pz), SIMD3(min(px + tile, right), up, min(pz + tile, near)), SIMD3(px, up, min(pz + tile, near))],
                                 color: color, awayFrom: below)
                    px += tile
                }
                pz += tile
            }
        }
        mesh.grain = 8
        sheet(from: -19, to: -75, left: -100, right: 100, tile: 12, color: C.blue)
        mesh.grain = 4
        sheet(from: -8, to: -19, left: -48, right: 48, tile: 4, color: C.blue)
        sheet(from: 30, to: 9, left: -30, right: 30, tile: 4, color: C.cyan)
        mesh.grain = 2
        sheet(from: 9, to: -8, left: -30, right: -13, tile: 3, color: C.cyan)
        sheet(from: 9, to: -8, left: 13, right: 30, tile: 3, color: C.cyan)
        mesh.grain = 1
        sheet(from: 9, to: -8, left: -13, right: 13, tile: 2, color: C.cyan)

        /// A flat patch lying on the water or the ground.
        func patch(_ at: SIMD3<Float>, _ wide: Float, _ deep: Float, sides: Int = 12, color: SIMD3<Float>, skin: Skin = rigid(0)) {
            mesh.addFace(ring(at, x * wide, z * deep, sides: sides), color: color, awayFrom: below, skin: skin)
        }
        // The streaks: broad and close together at the near edge of the blue, thin and sparse farther in.
        mesh.grain = 2
        for row in 0..<9 {
            let depth = Float(row) / 8
            let pz = -8.3 - 9.5 * depth * depth - 0.25 * Float(row)
            var px: Float = -34 + 3 * dice.roll()
            while px < 34 {
                let wide = (5 - 3.2 * depth) * (0.6 + 0.6 * abs(dice.roll()))
                patch(SIMD3(px + wide, 0.03, pz), wide, 0.16 - 0.1 * depth, sides: 4, color: C.cyan)
                px += 2 * wide + (0.6 + 5 * depth) * (0.5 + abs(dice.roll()))
            }
        }
        mesh.grain = 1

        // Islets: low mounds of grass with ragged shores, no two alike, each with a dark bank on the near side and its shadow on the water.
        // Those far off are in the darker green, so that the lit ones stand between the black in front and the blue behind.
        var islets: [(centre: SIMD2<Float>, wide: Float, deep: Float, tall: Float, phases: SIMD3<Float>)] = []
        func shore(_ phases: SIMD3<Float>, _ angle: Float) -> Float {
            1 + 0.16 * sin(2 * angle + phases.x) + 0.1 * sin(3 * angle + phases.y) + 0.06 * sin(5 * angle + phases.z)
        }
        func lift(_ p: SIMD2<Float>) -> Float {
            var height: Float = 0
            for islet in islets {
                let off = (p - islet.centre) / SIMD2(islet.wide, islet.deep)
                let far = simd_length(off) / shore(islet.phases, atan2(off.y, off.x))
                if far < 1 { height = max(height, islet.tall * (0.5 + 0.5 * cos(.pi * far))) }
            }
            return height
        }
        func onGround(_ px: Float, _ pz: Float, _ up: Float = 0) -> SIMD3<Float> { SIMD3(px, lift(SIMD2(px, pz)) + up + 0.04, pz) }
        func islet(_ centre: SIMD2<Float>, wide: Float, deep: Float, tall: Float) {
            let phases = SIMD3(dice.roll(), dice.roll(), dice.roll()) * Float.pi
            islets.append((centre, wide, deep, tall, phases))
            let far = centre.y < -7
            let around = 22
            func at(_ r: Float, _ index: Int, up: Float, toward: Float = 0, grow: Float = 1) -> SIMD3<Float> {
                let a = Float(index % around) / Float(around) * 2 * .pi
                let out = r * shore(phases, a) * grow
                return SIMD3(centre.x + cos(a) * out * wide, up, centre.y + sin(a) * out * deep + toward)
            }
            // The shadow and the bank lie flat, each reaching a little farther towards the viewer than what is above it.
            for (up, toward, grow, color) in [(Float(far ? 0.06 : 0.02), 0.3 * deep + 0.1, Float(1.1), far ? C.black : C.blue), (far ? 0.12 : 0.03, 0.13 * deep + 0.04, 1.05, far ? C.black : C.green)] {
                for index in 0..<around {
                    mesh.addFace([SIMD3(centre.x, up, centre.y + toward), at(1, index, up: up, toward: toward, grow: grow), at(1, index + 1, up: up, toward: toward, grow: grow)],
                                 color: color, awayFrom: below)
                }
            }
            mesh.smoothing = 1.2
            let bands = 6
            for band in 0..<bands {
                let inner = Float(band) / Float(bands), outer = Float(band + 1) / Float(bands)
                func height(_ r: Float) -> Float { tall * (0.5 + 0.5 * cos(.pi * r)) + (far ? 0.18 : 0.04) }
                for index in 0..<around {
                    mesh.addFace([at(inner, index, up: height(inner)), at(outer, index, up: height(outer)), at(outer, index + 1, up: height(outer)),
                                  at(inner, index + 1, up: height(inner))], color: far ? C.green : C.lightGreen, awayFrom: below)
                }
            }
            mesh.smoothing = 0
        }
        let home = SIMD2<Float>(-2.6, -4.2)                     // the islet with the tree
        islet(home, wide: 3.4, deep: 1.6, tall: 0.5)
        islet(SIMD2(-3.2, 3.4), wide: 1.5, deep: 0.65, tall: 0.22)      // the heron's
        islet(SIMD2(0.4, 5.0), wide: 1.0, deep: 0.4, tall: 0.16)
        islet(SIMD2(4.9, -1.9), wide: 2.1, deep: 0.8, tall: 0.3)
        islet(SIMD2(1.5, -0.4), wide: 0.7, deep: 0.3, tall: 0.14)
        islet(SIMD2(5.6, 5.0), wide: 1.2, deep: 0.5, tall: 0.2)
        islet(SIMD2(3.6, -11.5), wide: 4.6, deep: 1.1, tall: 0.35)
        islet(SIMD2(-10.5, -9.5), wide: 3.4, deep: 0.9, tall: 0.3)
        islet(SIMD2(12.5, -8.0), wide: 2.8, deep: 0.8, tall: 0.3)
        islet(SIMD2(-3.5, -16.0), wide: 5.5, deep: 0.9, tall: 0.3)

        /// A limb of a tree, from one point to another, wandering off the straight line on the way so that no two are alike.
        func limb(_ from: SIMD3<Float>, _ to: SIMD3<Float>, _ wide: Float, color: SIMD3<Float> = C.black, taper: Float = 0.6, wander: Float = 0.07) -> [SIMD3<Float>] {
            let along = simd_normalize(to - from), length = simd_distance(from, to)
            let u = simd_normalize(simd_cross(along, abs(along.y) > 0.9 ? x : y)), v = simd_cross(along, u)
            let bends = 5
            var spine: [SIMD3<Float>] = [], rings: [[SIMD3<Float>]] = []
            for bend in 0...bends {
                let t = Float(bend) / Float(bends)
                let off = bend == 0 || bend == bends ? SIMD3<Float>.zero : SIMD3(dice.roll(), dice.roll(), 0.3 * dice.roll()) * wander * length
                let centre = simd_mix(from, to, SIMD3(repeating: t)) + off, radius = wide * (1 + (taper - 1) * t)
                spine.append(centre)
                rings.append(ring(centre, u * radius, v * radius, sides: 6))
            }
            mesh.addLoft(rings, color: color, variation: 0, dice: &dice)
            return spine
        }
        /// A reed: a thin leaning blade, with a dark seed head if it is a bulrush.
        func reed(_ foot: SIMD3<Float>, tall: Float, head: Bool, color: SIMD3<Float>) {
            let top = foot + SIMD3(0.16 * dice.roll(), 1, 0.05 * dice.roll()) * tall
            mesh.addFin([foot - x * 0.03, foot + x * 0.03, top], color: color)
            if head { mesh.addBox(center: top, half: SIMD3(0.035, 0.11, 0.035), color: C.black, dice: &dice) }
        }
        /// A tuft of grass: a fan of blades.
        func tuft(_ foot: SIMD3<Float>, tall: Float, color: SIMD3<Float>) {
            for blade in 0..<5 {
                let lean = (Float(blade) - 2) * 0.16 + 0.05 * dice.roll()
                let base = foot + x * lean * tall * 0.4
                mesh.addFin([base - x * 0.035, base + x * 0.035, foot + SIMD3(lean * 1.5, 0.75 + 0.25 * abs(dice.roll()), 0) * tall], color: color)
            }
        }
        /// Moss hanging from a point on a bough: a few strands, each of its own width and length, now and then a long one.
        func moss(_ from: SIMD3<Float>, long: Float) {
            for _ in 0..<(1 + Int(3 * abs(dice.roll()))) {
                let top = from + x * 0.25 * dice.roll()
                let wide = 0.04 + 0.09 * abs(dice.roll())
                let drop = long * (0.3 + 0.7 * abs(dice.roll())) * (abs(dice.roll()) > 0.85 ? 1.8 : 1)
                let sway = 0.1 * dice.roll()
                let waist = top + SIMD3(sway, -drop * 0.55, 0)
                let color = abs(dice.roll()) > 0.3 ? C.green : C.black
                mesh.addFin([top - x * wide, top + x * wide, waist + x * wide * 0.7, waist - x * wide * 0.7], color: color)
                mesh.addFin([waist - x * wide * 0.7, waist + x * wide * 0.7, top + SIMD3(sway * 2.2, -drop, 0)], color: color)
            }
        }

        // The crooked tree on its islet.
        let tree = onGround(home.x + 0.4, home.y)
        _ = limb(tree - y * 0.15, tree + SIMD3(-0.3, 0.9, 0), 0.2, taper: 0.7, wander: 0.1)
        _ = limb(tree + SIMD3(-0.3, 0.9, 0), tree + SIMD3(0.35, 1.7, 0), 0.14, taper: 0.7, wander: 0.1)
        _ = limb(tree + SIMD3(0.35, 1.7, 0), tree + SIMD3(1.3, 2.1, 0), 0.09)
        _ = limb(tree + SIMD3(-0.15, 1.2, 0), tree + SIMD3(-1.2, 1.8, 0.1), 0.09)
        _ = limb(tree + SIMD3(0.35, 1.7, 0), tree + SIMD3(0.0, 2.6, -0.1), 0.08)
        mesh.smoothing = 1.2
        for (offset, size) in [(SIMD3<Float>(1.4, 2.25, 0), Float(0.75)), (SIMD3(-1.3, 1.95, 0.1), 0.6), (SIMD3(0.0, 2.8, -0.1), 0.8), (SIMD3(0.7, 2.6, 0.2), 0.5)] {
            mesh.addBlob(center: tree + offset, radii: SIMD3(size, size * 0.55, size * 0.8), color: C.lightGreen, detail: 1, jitter: 0.18, variation: 0, dice: &dice)
            // Its underside, in the dark green whatever the light.
            mesh.addBlob(center: tree + offset - y * size * 0.3 - z * 0.05, radii: SIMD3(size * 0.9, size * 0.4, size * 0.8), color: C.green, detail: 1, jitter: 0.18,
                         variation: 0, dice: &dice)
        }
        mesh.smoothing = 0

        // Reeds and bulrushes in clumps on the shores, and tufts on the islets.
        for islet in islets {
            let far = islet.centre.y < -7
            if far { continue }
            for _ in 0..<max(Int(islet.wide * 1.2), 1) {
                let angle = Float.pi * dice.roll()
                for index in 0..<(3 + Int(4 * abs(dice.roll()))) {
                    let a = angle + 0.12 * Float(index) + 0.05 * dice.roll()
                    let out = (0.84 + 0.2 * abs(dice.roll())) * shore(islet.phases, a)
                    let foot = SIMD3(islet.centre.x + cos(a) * islet.wide * out, 0.02, islet.centre.y + sin(a) * islet.deep * out)
                    reed(foot, tall: 0.45 + 0.5 * abs(dice.roll()), head: index % 3 == 0, color: far ? C.black : sin(a) > 0 ? C.lightGreen : C.green)
                }
            }
            for _ in 0..<Int(islet.wide * 2) {
                let at = islet.centre + SIMD2(dice.roll() * islet.wide * 0.5, dice.roll() * islet.deep * 0.45)
                if simd_distance(at, SIMD2(tree.x, tree.z)) < 0.5 { continue }
                tuft(onGround(at.x, at.y), tall: 0.26 + 0.16 * abs(dice.roll()), color: C.green)
            }
        }

        // Lily pads, in two or three drifts.
        for (drift, count) in [(SIMD2<Float>(-0.9, 2.6), 9), (SIMD2(4.6, 1.2), 6), (SIMD2(-5.0, -0.6), 7)] {
            for pad in 0..<count {
                let at = drift + SIMD2(1.3 * dice.roll(), 0.6 * dice.roll())
                if lift(at) > 0 || simd_distance(at, SIMD2(2.5, 2.7)) < 2.1 { continue }
                let size = 0.13 + 0.1 * abs(dice.roll())
                patch(SIMD3(at.x, 0.05, at.y), size * 1.3, size * 0.75, sides: 7, color: pad % 3 == 0 ? C.lightGreen : C.green)
            }
        }

        // A heron standing in the shallows.
        let heron = SIMD3<Float>(-3.7, 0, 4.0)
        for leg: Float in [-0.05, 0.07] {
            mesh.addBox(center: heron + SIMD3(leg, 0.3, 0), half: SIMD3(0.014, 0.3, 0.014), color: C.black, dice: &dice)
        }
        mesh.smoothing = 1.0
        mesh.addBlob(center: heron + SIMD3(0, 0.72, 0), radii: SIMD3(0.27, 0.16, 0.13), color: C.white, detail: 1, jitter: 0.05, variation: 0, dice: &dice)
        mesh.smoothing = 0
        mesh.addLoft([ring(heron + SIMD3(0.2, 0.78, 0), z * 0.045, x * 0.045, sides: 5), ring(heron + SIMD3(0.3, 1.12, 0), z * 0.035, x * 0.035, sides: 5)],
                     color: C.white, variation: 0, dice: &dice)
        mesh.addBlob(center: heron + SIMD3(0.33, 1.17, 0), radii: SIMD3(0.075, 0.06, 0.055), color: C.white, detail: 0, jitter: 0, variation: 0, dice: &dice)
        mesh.addFin([heron + SIMD3(0.38, 1.2, 0), heron + SIMD3(0.38, 1.13, 0), heron + SIMD3(0.64, 1.12, 0)], color: C.black)
        mesh.addFin([heron + SIMD3(-0.05, 0.8, 0.14), heron + SIMD3(-0.42, 0.62, 0.14), heron + SIMD3(-0.02, 0.62, 0.14)], color: C.lightGrey)

        // The punt: a flat boat, a ferryman in a dark cloak and a straw hat poling it, and a lantern on a post at the prow.
        let punt = SIMD3<Float>(2.5, 0.03, 2.7)
        let afloat = rigid(boat)
        func section(_ along: Float, _ wide: Float, _ low: Float) -> [SIMD3<Float>] {
            [SIMD3(along, low, -wide), SIMD3(along, 0.3, -wide * 1.15), SIMD3(along, 0.3, wide * 1.15), SIMD3(along, low, wide)].map { punt + $0 }
        }
        mesh.addLoft([section(1.7, 0.16, 0.2), section(1.2, 0.36, 0.02), section(-1.2, 0.36, 0.02), section(-1.7, 0.16, 0.2)], color: C.brown, variation: 0,
                     dice: &dice, skin: afloat)
        patch(punt * SIMD3(1, 0, 1) + SIMD3(0, 0.035, 0.42), 1.75, 0.2, sides: 10, color: C.blue, skin: afloat)        // its shadow on the water
        let feet = punt + SIMD3(0.95, 0.28, 0)
        mesh.smoothing = 1.0
        mesh.addLoft([ring(feet, x * 0.25, z * 0.22, sides: 7), ring(feet + y * 0.7, x * 0.2, z * 0.18, sides: 7), ring(feet + y * 1.12, x * 0.13, z * 0.13, sides: 7)],
                     color: C.blue, variation: 0, dice: &dice, skin: afloat)
        mesh.addBlob(center: feet + y * 1.27, radii: SIMD3(0.13, 0.14, 0.13), color: C.black, detail: 0, jitter: 0, variation: 0, dice: &dice, skin: afloat)
        mesh.smoothing = 0
        mesh.addLoft([ring(feet + y * 1.36, x * 0.34, z * 0.34, sides: 8), ring(feet + y * 1.58, .zero, .zero, sides: 8)], color: C.yellow, variation: 0,
                     dice: &dice, skin: afloat)
        // Arms out to the pole, which slants down into the water behind the boat.
        let grip = feet + SIMD3(0.42, 0.85, 0.3)
        for shoulder: Float in [0.75, 1.0] {
            let from = feet + SIMD3(0.1, shoulder, 0.12), to = grip + y * (shoulder - 0.85) * 1.2
            mesh.addLoft([ring(from, y * 0.06, z * 0.06, sides: 4), ring(to, y * 0.05, z * 0.05, sides: 4)], color: C.blue, variation: 0, dice: &dice, skin: afloat)
        }
        let poleFoot = punt + SIMD3(1.9, -0.05, 0.42), poleTop = poleFoot + (grip - poleFoot) * 2.1
        mesh.addLoft([ring(poleFoot, x * 0.03, z * 0.03, sides: 4), ring(poleTop, x * 0.03, z * 0.03, sides: 4)], color: C.black, variation: 0, dice: &dice, skin: afloat)
        let post = punt + SIMD3(-1.45, 0.3, 0)
        mesh.addBox(center: post + y * 0.45, half: SIMD3(0.03, 0.45, 0.03), color: C.black, dice: &dice, skin: afloat)
        mesh.addBox(center: post + SIMD3(-0.14, 0.88, 0), half: SIMD3(0.17, 0.025, 0.025), color: C.black, dice: &dice, skin: afloat)
        let lantern = post + SIMD3(-0.28, 0.66, 0)
        mesh.glow = 1
        mesh.addBox(center: lantern, half: SIMD3(0.1, 0.13, 0.1), color: C.yellow, dice: &dice, skin: afloat)
        mesh.glow = 0
        mesh.addBox(center: lantern + y * 0.16, half: SIMD3(0.13, 0.03, 0.13), color: C.black, dice: &dice, skin: afloat)
        // The lantern's light on the water, and the boat's wake.
        mesh.glow = 1
        for (dx, dz, wide) in [(Float(-0.3), Float(0.75), Float(0.3)), (-0.15, 1.0, 0.22), (-0.4, 1.25, 0.16)] {
            patch(lantern * SIMD3(1, 0, 1) + SIMD3(dx, 0.055, dz), wide, 0.04, sides: 4, color: C.yellow, skin: rigid(ripples))
        }
        mesh.glow = 0
        for (dx, dz, wide) in [(Float(2.4), Float(0.25), Float(0.5)), (2.9, -0.2, 0.4), (3.5, 0.3, 0.3), (-2.1, 0.5, 0.3)] {
            patch(punt * SIMD3(1, 0, 1) + SIMD3(dx, 0.05, dz), wide, 0.04, sides: 4, color: C.lightCyan, skin: rigid(ripples))
        }

        // The two great trees that frame the view, in black whatever the light: one near and broad, one farther and slighter,
        // each with spreading roots and boughs that reach in over the water with moss hanging from them.
        func giant(_ foot: SIMD3<Float>, towards: Float, girth: Float, limbs: [(Float, Float, Float, Float)]) {
            for root in 0..<5 {
                let angle = Float(root) / 5 * 2 * .pi + 0.4 + 0.3 * dice.roll()
                _ = limb(foot + SIMD3(cos(angle) * 2.4 * girth, -0.1, sin(angle) * 1.5 * girth), foot + y * (1.2 + 0.6 * abs(dice.roll())), 0.42 * girth, taper: 1, wander: 0.1)
            }
            let waist = foot + SIMD3(towards * 0.45, 3.2, 0)
            _ = limb(foot - y * 0.2, waist, girth, taper: 0.8, wander: 0.04)
            _ = limb(waist, foot + SIMD3(-towards * 0.3, 9.5, 0), girth * 0.8, taper: 0.8, wander: 0.03)
            for (low, reach, high, wide) in limbs {            // from this height; out this far, to this height; this thick
                let from = foot + SIMD3(towards * 0.3, low, 0), end = foot + SIMD3(towards * reach, high, -0.4)
                let spine = limb(from, end, wide, taper: 0.3, wander: 0.09)
                for (near, far) in zip(spine.dropFirst(), spine.dropFirst(2)) {
                    for _ in 0..<2 where abs(dice.roll()) > 0.25 {
                        moss(simd_mix(near, far, SIMD3(repeating: abs(dice.roll()))) + z * 0.1, long: 0.5 + 1.3 * abs(dice.roll()))
                    }
                }
                // A twig or two off the end.
                _ = limb(spine[4], spine[4] + SIMD3(towards * 0.8, -0.5 + 0.4 * dice.roll(), 0), wide * 0.3, taper: 0.3)
            }
        }
        mesh.grain = 2          // silhouettes need no finer cover
        giant(SIMD3(-6.2, 0, 1.6), towards: 1, girth: 0.78, limbs: [(4.6, 5.6, 5.6, 0.3), (3.2, 3.0, 4.2, 0.17), (5.4, 8.5, 6.6, 0.26)])
        giant(SIMD3(7.5, 0, -0.6), towards: -1, girth: 0.5, limbs: [(4.1, 4.2, 5.3, 0.2), (5.2, 6.0, 6.7, 0.2)])
        // Their leaves, closing the top third of the view: a black mass, lower at the sides, with clumps of dark green on it and moss from its edge.
        mesh.grain = 3
        mesh.smoothing = 1.2
        func eaves(_ along: Float) -> Float { 5.7 - 1.5 * (along / 9) * (along / 9) + 0.35 * sin(along * 1.9) }
        var along: Float = -12
        while along < 12 {
            var high = eaves(along) + 0.55
            while high < 9.5 {
                mesh.addBlob(center: SIMD3(along + 0.5 * dice.roll(), high + 0.25 * dice.roll(), 1.2 + 0.4 * dice.roll()), radii: SIMD3(1.2, 0.7, 0.8), color: C.black,
                             detail: 1, jitter: 0.25, variation: 0, dice: &dice)
                high += 0.95
            }
            if abs(dice.roll()) > 0.35 {
                mesh.addBlob(center: SIMD3(along + 0.5 * dice.roll(), eaves(along) + 0.15 + 0.4 * abs(dice.roll()), 2.1), radii: SIMD3(0.45 + 0.3 * abs(dice.roll()), 0.36, 0.3),
                             color: C.green, detail: 1, jitter: 0.3, variation: 0, dice: &dice)
            }
            if abs(dice.roll()) > 0.5 { moss(SIMD3(along, eaves(along) + 0.2, 1.9), long: 0.5 + 0.9 * abs(dice.roll())) }
            along += 1.1
        }
        mesh.smoothing = 0
        mesh.grain = 1

        // Far off: a shore of trees in silhouette, the moon low over it with its light on the water, and a few stars.
        mesh.glow = 1
        mesh.grain = 6
        for hill in 0..<12 {
            mesh.addHill(at: SIMD3(-66 + 12 * Float(hill) + 4 * dice.roll(), -0.5, -46 - 6 * abs(dice.roll())), wide: 20 + 6 * dice.roll(), deep: 9,
                         tall: 2.6 + 1.6 * dice.roll(), color: C.black, dice: &dice)
        }
        mesh.grain = 3
        let moon = SIMD3<Float>(-9, 11, -95)
        mesh.addFace(ring(moon, x * 2.5, y * 2.5, sides: 20), color: C.white)
        for _ in 0..<16 {
            let at = SIMD3(55 * dice.roll(), 7 + 9 * abs(dice.roll()), -96)
            if simd_distance(at, moon) < 5 { continue }
            mesh.addFace(ring(at, x * 0.22, y * 0.22, sides: 4), color: C.white)
        }
        mesh.grain = 2
        for streak in 0..<7 {
            let pz = -9 - 4.5 * Float(streak)
            let px = 0.2 + (moon.x - 0.2) * (15 - pz) / (15 - moon.z) + 0.4 * dice.roll()
            patch(SIMD3(px, 0.05, pz), 1.4 - 0.12 * Float(streak) + 0.4 * dice.roll(), 0.09, sides: 4, color: C.white, skin: rigid(ripples))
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
            return [Flame.lamp(at: lamp + drift, color: SIMD3(1.0, 0.8, 0.3), strength: 0.8, range: 2.4, time: time)]
        }
        demo.sky = C.blue
        return demo
    }
}
