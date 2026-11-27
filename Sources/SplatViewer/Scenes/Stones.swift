import Foundation
import simd

extension SceneDefaults {
    static let stones = "--lit --ambient 0.55 --sun-position 201,10.2 --sun-color 1,0.75,0.5 --sky --sky-bands 8 --sky-colors -2,-0.67,1.33,2.42,0.7,-0.16 --sun-disc 2.4 --sun-disc-color 1,1,0.33 --sun-glow 0 --sky-ground 0,0.67,0"
}

/// A ring of standing stones on a rise at dusk, seen from one side like a
/// stage, with the sun going down behind it: a traveller's camp in front (a
/// fire under a kettle, a bedroll and a pack), a dead tree, heather in
/// flower, and hills in silhouette under a sky that runs from red at the
/// horizon to blue overhead. Everything is one of the sixteen colours of the
/// EGA (see `Sixteen`); this scene is meant for a checkerboard dither, which
/// mixes pairs of them in the dusk and round the fire, as the later 16-colour
/// adventure games mixed their fills. The fire is the scene's own lamp.
extension LowPoly {
    static func stones() -> DemoModel {
        typealias C = Sixteen
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        let flame = 1, birds = 2                                // bones; 0 is everything that stands still
        var mesh = SkinnedMesh()
        mesh.boneCount = 3
        var dice = Dice(1988)
        let below = SIMD3<Float>(0, -100, 0)

        // The moor, and the rise the ring stands on.
        // (Its colour lies between two of the sixteen, so that the dither mixes them into a darker green than either.)
        mesh.addPlain(color: (C.green + C.brown) / 2)
        let rise = SIMD2<Float>(1.2, -7.5), riseWide: Float = 7.5, riseTall: Float = 0.9
        func lift(_ p: SIMD2<Float>) -> Float {
            let far = simd_distance(p, rise) / riseWide
            return far < 1 ? riseTall * (0.5 + 0.5 * cos(.pi * far)) : 0
        }
        func onGround(_ px: Float, _ pz: Float, _ up: Float = 0) -> SIMD3<Float> { SIMD3(px, lift(SIMD2(px, pz)) + up, pz) }
        mesh.smoothing = 1.2
        let bands = 10, around = 22
        for band in 0..<bands {
            let inner = riseWide * Float(band) / Float(bands), outer = riseWide * Float(band + 1) / Float(bands)
            for index in 0..<around {
                let from = Float(index) / Float(around) * 2 * .pi, to = Float(index + 1) / Float(around) * 2 * .pi
                func at(_ r: Float, _ a: Float) -> SIMD3<Float> { onGround(rise.x + cos(a) * r, rise.y + sin(a) * r, 0.012) }
                mesh.addFace([at(inner, from), at(outer, from), at(outer, to), at(inner, to)], color: C.lightGreen, awayFrom: below)
            }
        }
        mesh.smoothing = 0

        /// A standing stone: a rough slab that narrows and leans a little.
        // (A little short of white: in the dusk that is a mix of the two greys, and light grey where the low sun catches a side.)
        let rock = C.white * 0.86
        func stone(_ at: SIMD3<Float>, tall: Float, wide: Float, deep: Float, turn: Float, color: SIMD3<Float> = C.white * 0.86) {
            let u = SIMD3(cos(turn), 0, sin(turn)), v = SIMD3(-sin(turn), 0, cos(turn))
            let lean = SIMD3(0.07 * dice.roll(), 0, 0.07 * dice.roll()) * tall
            mesh.addLoft([ring(at - y * 0.2, u * wide * 0.6, v * deep * 0.6, sides: 5, phase: 0.1),
                          ring(at + y * tall * 0.55 + lean * 0.5, u * wide * 0.55, v * deep * 0.55, sides: 5, phase: 0.2),
                          ring(at + y * tall * 0.9 + lean, u * wide * 0.42, v * deep * 0.45, sides: 5, phase: 0.3),
                          ring(at + y * tall + lean, u * wide * 0.2, v * deep * 0.25, sides: 5, phase: 0.3)], color: color, variation: 0, dice: &dice)
        }

        // The ring: nine stones, two of them at the back carrying a lintel.
        let ringWide: Float = 4.6
        var crowns: [SIMD3<Float>] = []
        for index in 0..<9 {
            let angle = Float(index) / 9 * 2 * .pi + 0.35
            let at = onGround(rise.x + cos(angle) * ringWide, rise.y + sin(angle) * ringWide * 0.9)
            let gate = index == 6 || index == 7               // the pair at the back
            let tall: Float = gate ? 3.3 : 2.5 + 0.7 * abs(dice.roll())
            if gate {
                // Upright and square, to carry the lintel.
                let u = SIMD3(cos(angle + .pi / 2), 0, sin(angle + .pi / 2)), v = SIMD3(cos(angle), 0, sin(angle))
                mesh.addLoft([ring(at - y * 0.2, u * 0.62, v * 0.42, sides: 4, phase: 0.5), ring(at + y * tall, u * 0.5, v * 0.36, sides: 4, phase: 0.5)],
                             color: rock, variation: 0, dice: &dice)
                crowns.append(at + y * tall)
            } else {
                stone(at, tall: tall, wide: 1.0 + 0.25 * dice.roll(), deep: 0.6, turn: angle + .pi / 2 + 0.2 * dice.roll())
            }
        }
        if crowns.count == 2 {
            let along = crowns[1] - crowns[0], middle = (crowns[0] + crowns[1]) / 2 + y * 0.22
            let u = simd_normalize(along) * (simd_length(along) / 2 + 0.75), v = simd_normalize(simd_cross(y, along)) * 0.45
            mesh.addLoft([[middle - u - v - y * 0.22, middle + u - v - y * 0.22, middle + u + v - y * 0.22, middle - u + v - y * 0.22],
                          [middle - u * 0.96 - v * 0.9 + y * 0.22, middle + u * 0.96 - v * 0.9 + y * 0.22, middle + u * 0.96 + v * 0.9 + y * 0.22, middle - u * 0.96 + v * 0.9 + y * 0.22]],
                         color: rock, variation: 0, dice: &dice)
        }
        // A fallen stone in the middle of the ring, and one standing alone in front.
        mesh.addBox(center: onGround(rise.x - 0.4, rise.y + 0.6, 0.22), half: SIMD3(1.3, 0.24, 0.5), color: rock, dice: &dice)
        stone(SIMD3(6.4, 0, 0.6), tall: 2.3, wide: 1.1, deep: 0.6, turn: 0.4)
        for (at, size) in [(SIMD2<Float>(5.2, 1.8), Float(0.34)), (SIMD2(7.4, 2.2), 0.24), (SIMD2(-5.6, 3.6), 0.3), (SIMD2(1.6, 4.4), 0.22), (SIMD2(-8.2, -3.4), 0.5)] {
            mesh.addBlob(center: SIMD3(at.x, size * 0.4, at.y), radii: SIMD3(size * 1.25, size * 0.75, size), color: C.lightGrey, detail: 0, jitter: 0.2,
                         variation: 0, dice: &dice)
        }

        // A track worn through the grass, from the front of the stage up into the ring.
        func trackAt(_ t: Float) -> SIMD2<Float> {
            let from = SIMD2<Float>(3.4, 9.5), to = SIMD2<Float>(rise.x + 0.6, rise.y + ringWide * 0.75)
            return simd_mix(from, to, SIMD2(repeating: t)) + SIMD2(-1.3 * sin(t * .pi * 1.5) * (1 - t), 0)
        }
        func offTrack(_ p: SIMD2<Float>) -> Float { (0...40).map { simd_distance(p, trackAt(Float($0) / 40)) }.min()! }
        var rows: [[SIMD3<Float>]] = []
        for step in 0...44 {
            let t = Float(step) / 44
            let middle = trackAt(t), ahead = simd_normalize(trackAt(min(t + 0.01, 1)) - trackAt(max(t - 0.01, 0)))
            let across = SIMD2(-ahead.y, ahead.x) * (0.4 + 0.07 * dice.roll())
            rows.append([onGround(middle.x - across.x, middle.y - across.y, 0.05), onGround(middle.x + across.x, middle.y + across.y, 0.05)])
        }
        for (near, far) in zip(rows, rows.dropFirst()) { mesh.addFace([near[0], near[1], far[1], far[0]], color: C.brown, awayFrom: below) }

        // The camp: a fire in a ring of stones under a kettle on three poles, a log to sit on, a bedroll and a pack.
        let fire = SIMD3<Float>(-2.3, 0, 2.6)
        for index in 0..<8 {
            let angle = Float(index) / 8 * 2 * .pi
            mesh.addBlob(center: fire + SIMD3(cos(angle) * 0.5, 0.08, sin(angle) * 0.42), radii: SIMD3(0.15, 0.11, 0.13), color: C.lightGrey, detail: 0,
                         jitter: 0.2, variation: 0, dice: &dice)
        }
        for turn: Float in [0.3, 1.4, 2.5] {
            let along = SIMD3(cos(turn), 0, sin(turn)) * 0.36
            mesh.addLoft([ring(fire - along + y * 0.07, y * 0.06, simd_cross(y, simd_normalize(along)) * 0.06, sides: 5),
                          ring(fire + along + y * 0.07, y * 0.06, simd_cross(y, simd_normalize(along)) * 0.06, sides: 5)], color: C.brown, variation: 0, dice: &dice)
        }
        var flames: [SIMD3<Float>] = []
        for (dx, dz, tall) in [(Float(0), Float(0), Float(0.75)), (-0.16, 0.06, 0.5), (0.17, -0.04, 0.55)] {
            let root = fire + SIMD3(dx, 0.1, dz)
            flames.append(root)
            // Red outside and yellow at the heart, each shining by itself.
            mesh.glow = 1
            mesh.addLoft([ring(root, x * 0.19, z * 0.19, sides: 6), ring(root + y * tall * 0.4, x * 0.14, z * 0.14, sides: 6, phase: 0.4), ring(root + y * tall, .zero, .zero, sides: 6)],
                         color: C.lightRed, caps: false, variation: 0, dice: &dice, skin: rigid(flame))
            mesh.addLoft([ring(root + z * 0.15, x * 0.1, z * 0.1, sides: 5), ring(root + y * tall * 0.62 + z * 0.15, .zero, .zero, sides: 5)],
                         color: C.yellow, caps: false, variation: 0, dice: &dice, skin: rigid(flame))
            mesh.glow = 0
        }
        let light = fire + y * 0.55
        for index in 0..<3 {
            let angle = Float(index) / 3 * 2 * .pi + 0.5
            let foot = fire + SIMD3(cos(angle) * 0.85, 0, sin(angle) * 0.7), head = fire + y * 1.7
            let u = simd_normalize(simd_cross(head - foot, y)), v = simd_normalize(simd_cross(head - foot, u))
            mesh.addLoft([ring(foot, u * 0.04, v * 0.04, sides: 4), ring(head, u * 0.035, v * 0.035, sides: 4)], color: C.brown, variation: 0, dice: &dice)
        }
        mesh.addBox(center: fire + y * 1.42, half: SIMD3(0.015, 0.27, 0.015), color: C.darkGrey, dice: &dice)
        mesh.smoothing = 1.0
        mesh.addLoft([ring(fire + y * 0.92, x * 0.14, z * 0.14, sides: 8), ring(fire + y * 1.05, x * 0.2, z * 0.2, sides: 8), ring(fire + y * 1.18, x * 0.15, z * 0.15, sides: 8)],
                     color: C.darkGrey, variation: 0, dice: &dice)
        mesh.smoothing = 0
        mesh.addLoft([ring(fire + SIMD3(1.1, 0.16, 0.9), y * 0.16, z * 0.16, sides: 7), ring(fire + SIMD3(2.3, 0.16, 0.7), y * 0.15, z * 0.15, sides: 7)],
                     color: C.brown, variation: 0, dice: &dice)
        let bed = fire + SIMD3(-1.7, 0, 0.5)
        mesh.smoothing = 1.0
        mesh.addLoft([ring(bed + SIMD3(-0.55, 0.17, 0), y * 0.17, z * 0.17, sides: 8), ring(bed + SIMD3(0.55, 0.17, 0), y * 0.17, z * 0.17, sides: 8)],
                     color: C.lightRed, variation: 0, dice: &dice)
        for band: Float in [-0.3, 0.3] {
            mesh.addLoft([ring(bed + SIMD3(band - 0.04, 0.17, 0), y * 0.18, z * 0.18, sides: 8), ring(bed + SIMD3(band + 0.04, 0.17, 0), y * 0.18, z * 0.18, sides: 8)],
                         color: C.brown, caps: false, variation: 0, dice: &dice)
        }
        mesh.smoothing = 0
        mesh.addBox(center: bed + SIMD3(0.2, 0.26, -0.75), half: SIMD3(0.28, 0.26, 0.2), color: C.brown, dice: &dice)
        mesh.addBox(center: bed + SIMD3(0.2, 0.5, -0.75), half: SIMD3(0.3, 0.06, 0.22), color: C.yellow, dice: &dice)
        // A staff leaning on the pack.
        mesh.addLoft([ring(bed + SIMD3(0.75, 0, -0.5), x * 0.035, z * 0.035, sides: 4), ring(bed + SIMD3(0.5, 1.5, -0.8), x * 0.03, z * 0.03, sides: 4)],
                     color: C.brown, variation: 0, dice: &dice)

        // A dead tree: a leaning trunk and bare boughs against the sky.
        func bough(_ from: SIMD3<Float>, _ to: SIMD3<Float>, _ wide: Float) {
            let along = simd_normalize(to - from)
            let u = simd_normalize(simd_cross(along, abs(along.y) > 0.9 ? x : y)), v = simd_cross(along, u)
            mesh.addLoft([ring(from, u * wide, v * wide, sides: 5), ring(to, u * wide * 0.55, v * wide * 0.55, sides: 5)], color: C.brown, variation: 0, dice: &dice)
        }
        let tree = SIMD3<Float>(-6.9, 0, -0.4)
        bough(tree, tree + SIMD3(0.3, 2.3, 0), 0.3)
        bough(tree + SIMD3(0.3, 2.3, 0), tree + SIMD3(0.9, 4.0, -0.1), 0.2)
        bough(tree + SIMD3(0.9, 4.0, -0.1), tree + SIMD3(0.7, 5.4, 0), 0.11)
        bough(tree + SIMD3(0.3, 2.2, 0), tree + SIMD3(-1.3, 3.5, 0.1), 0.15)
        bough(tree + SIMD3(-1.3, 3.5, 0.1), tree + SIMD3(-1.5, 4.6, 0), 0.08)
        bough(tree + SIMD3(-0.8, 3.1, 0.05), tree + SIMD3(-2.1, 3.4, 0), 0.07)
        bough(tree + SIMD3(0.7, 3.4, -0.05), tree + SIMD3(2.0, 4.3, 0), 0.11)
        bough(tree + SIMD3(2.0, 4.3, 0), tree + SIMD3(2.5, 5.2, 0), 0.06)
        bough(tree + SIMD3(1.5, 3.95, 0), tree + SIMD3(2.6, 3.9, 0.1), 0.06)
        bough(tree + SIMD3(0.85, 4.6, 0), tree + SIMD3(0.1, 5.3, 0), 0.06)

        // Heather in flower, in drifts, and a few tufts of longer grass.
        for drift in 0..<26 {
            var centre = SIMD2(10 * dice.roll(), 2.2 + 5.2 * dice.roll())
            if simd_distance(centre, SIMD2(fire.x, fire.z)) < 1.6 { centre.x -= 3.2 }
            if offTrack(centre) < 0.9 { continue }
            for _ in 0..<5 {
                let at = centre + SIMD2(0.7 * dice.roll(), 0.4 * dice.roll())
                let size = 0.13 + 0.07 * abs(dice.roll())
                mesh.addBlob(center: onGround(at.x, at.y, size * 0.5), radii: SIMD3(size * 1.3, size * 0.8, size), color: drift % 3 == 0 ? C.lightGreen : C.lightMagenta,
                             detail: 0, jitter: 0.2, variation: 0, dice: &dice)
            }
        }

        // Far off: blue hills, and beyond them violet peaks, both in silhouette against the sunset.
        mesh.glow = 1
        mesh.grain = 6
        for hill in 0..<9 {
            mesh.addHill(at: SIMD3(-60 + 15 * Float(hill) + 4 * dice.roll(), -0.5, -46 - 6 * abs(dice.roll())), wide: 24 + 6 * dice.roll(), deep: 11,
                         tall: 5.2 + 1.6 * dice.roll(), color: C.blue, dice: &dice)
        }
        mesh.grain = 8
        for peak in 0..<6 {
            mesh.addPeak(at: SIMD3(-85 + 34 * Float(peak) + 8 * dice.roll(), -1, -96 - 8 * abs(dice.roll())), wide: 38 + 8 * dice.roll(),
                         tall: 14 + 5 * dice.roll(), color: C.magenta, dice: &dice)
        }
        // Birds going home, on a bone.
        mesh.grain = 3
        for (dx, dy, size) in [(Float(0), Float(0), Float(0.9)), (2.4, 0.9, 0.8), (4.6, -0.3, 0.7), (-2.2, 1.2, 0.75), (6.9, 1.1, 0.65)] {
            let at = SIMD3<Float>(-26 + dx * 1.5, 19 + dy, -60)
            mesh.addFin([at, at + SIMD3(-size, size * 0.45, 0), at + SIMD3(-size * 0.5, size * 0.1, 0)], color: C.black, skin: rigid(birds))
            mesh.addFin([at, at + SIMD3(size, size * 0.45, 0), at + SIMD3(size * 0.5, size * 0.1, 0)], color: C.black, skin: rigid(birds))
        }
        mesh.glow = 0
        mesh.grain = 1

        var model = BoundModel(mesh: mesh, spacing: 2 * LowPoly.spacing)
        model.doubleSided = true        // the birds, and everything lying flat on the ground
        model.framing = (SIMD3(0.2, 2.5, -1.5), 4.9)
        var demo = DemoModel(name: "stones", model: model, isAnimated: true, pose: { time in
            var bones = [simd_float4x4](repeating: matrix_identity_float4x4, count: 3)
            guard let time else { return bones }
            bones[flame] = Flame.bone(root: flames[0], time: time)
            bones[birds] = .translation(SIMD3(1.1 * time, 0.4 * sin(time * 0.7), 0))
            return bones
        })
        demo.lamps = { time in [Flame.lamp(at: light, color: SIMD3(1.0, 0.6, 0.25), strength: 1.1, range: 5, time: time)] }
        demo.sky = C.blue
        return demo
    }
}
