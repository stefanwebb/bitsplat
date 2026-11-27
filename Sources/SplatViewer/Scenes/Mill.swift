import Foundation
import simd

extension SceneDefaults {
    static let mill = "--lit --ambient 0.62 --sun-position 320,50"
}

/// A windmill on a rise, seen from one side like a stage: a path winds up to
/// its door past a pond with two ducks, a field of wheat stands behind a
/// fence with a scarecrow in it, and hills, peaks and clouds close the view.
/// Everything is one of the sixteen colours of the EGA (see `Sixteen`), so
/// that under that palette the light divides each form into two flat tones.
/// The sails turn, the clouds drift, and the ducks paddle about.
extension LowPoly {
    static func mill() -> DemoModel {
        typealias C = Sixteen
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        let sails = 1, sky = 2, ducks = 3, ripples = 4          // bones; 0 is everything that stands still
        var mesh = SkinnedMesh()
        mesh.boneCount = 5
        var dice = Dice(1984)
        let below = SIMD3<Float>(0, -100, 0)

        /// A flat rectangle laid as a grid of small faces, since one large face is covered coarsely.
        func tile(_ origin: SIMD3<Float>, _ u: SIMD3<Float>, _ v: SIMD3<Float>, color: SIMD3<Float>, away: SIMD3<Float>) {
            let across = max(Int(simd_length(u).rounded(.up)), 1), up = max(Int(simd_length(v).rounded(.up)), 1)
            for i in 0..<across {
                for j in 0..<up {
                    let a = origin + u * (Float(i) / Float(across)) + v * (Float(j) / Float(up))
                    mesh.addFace([a, a + u / Float(across), a + u / Float(across) + v / Float(up), a + v / Float(up)], color: color, awayFrom: away)
                }
            }
        }
        /// A flat shape with `sides` corners lying on the ground.
        func patch(_ centre: SIMD3<Float>, _ wide: Float, _ deep: Float, sides: Int = 12, color: SIMD3<Float>, skin: @escaping Skin = rigid(0)) {
            mesh.addFace(ring(centre, x * wide, z * deep, sides: sides), color: color, awayFrom: below, skin: skin)
        }

        // The ground, and the rise the mill stands on, which catches the light.
        mesh.addPlain(color: C.green)
        let rise = SIMD2<Float>(3.0, -6.0), riseWide: Float = 4.2, riseTall: Float = 0.7
        func lift(_ p: SIMD2<Float>) -> Float {
            let far = simd_distance(p, rise) / riseWide
            return far < 1 ? riseTall * (0.5 + 0.5 * cos(.pi * far)) : 0
        }
        func onGround(_ px: Float, _ pz: Float, _ up: Float = 0) -> SIMD3<Float> { SIMD3(px, lift(SIMD2(px, pz)) + up, pz) }
        mesh.smoothing = 1.2
        let bands = 8, around = 18
        for band in 0..<bands {
            let inner = riseWide * Float(band) / Float(bands), outer = riseWide * Float(band + 1) / Float(bands)
            for index in 0..<around {
                let from = Float(index) / Float(around) * 2 * .pi, to = Float(index + 1) / Float(around) * 2 * .pi
                func at(_ r: Float, _ a: Float) -> SIMD3<Float> { onGround(rise.x + cos(a) * r, rise.y + sin(a) * r * 0.8, 0.012) }
                mesh.addFace([at(inner, from), at(outer, from), at(outer, to), at(inner, to)], color: C.lightGreen, awayFrom: below)
            }
        }
        mesh.smoothing = 0

        // Streaks of brighter grass, lying flat: seen from the side they are thin lines across the green.
        mesh.glow = 1
        for _ in 0..<70 {
            let at = SIMD2(13 * dice.roll(), -4 + 11 * dice.roll())
            if simd_distance(at, rise) < riseWide * 1.05 { continue }
            patch(SIMD3(at.x, 0.008, at.y), 0.45 + 0.7 * abs(dice.roll()), 0.1 + 0.12 * abs(dice.roll()), sides: 6, color: C.lightGreen)
        }
        mesh.glow = 0

        // The mill: a stone footing, an eight-sided white tower, and a red cap.
        let base = SIMD3<Float>(rise.x, riseTall - 0.1, rise.y), towerTall: Float = 3.5
        let top = base + y * towerTall
        mesh.addLoft([ring(base, x * 1.22, z * 1.22, sides: 8, phase: 0.5), ring(base + y * 0.6, x * 1.14, z * 1.14, sides: 8, phase: 0.5)],
                     color: C.lightGrey, caps: false, variation: 0, dice: &dice)
        mesh.addLoft([ring(base + y * 0.6, x * 1.06, z * 1.06, sides: 8, phase: 0.5), ring(top, x * 0.72, z * 0.72, sides: 8, phase: 0.5)],
                     color: C.white, caps: false, variation: 0, dice: &dice)
        mesh.addLoft([ring(top, x * 0.9, z * 0.9, sides: 8, phase: 0.5), ring(top + y * 0.12, x * 0.9, z * 0.9, sides: 8, phase: 0.5)],
                     color: C.brown, variation: 0, dice: &dice)
        mesh.addLoft([ring(top + y * 0.12, x * 0.84, z * 0.84, sides: 8, phase: 0.5), ring(top + y * 0.7, x * 0.5, z * 0.5, sides: 8, phase: 0.5),
                      ring(top + y * 1.05, .zero, .zero, sides: 8)], color: C.lightRed, caps: false, variation: 0, dice: &dice)
        // A door at the foot, facing the path, and two small windows up the tower.
        let face = { (height: Float) -> Float in (1.06 + (0.72 - 1.06) * (height - 0.6) / (towerTall - 0.6)) * 0.924 }    // how far out the wall is
        mesh.addBox(center: base + SIMD3(0, 0.6 + 0.5, face(1.1) + 0.02), half: SIMD3(0.3, 0.5, 0.07), color: C.brown, dice: &dice)
        mesh.addBox(center: base + SIMD3(0, 0.3, 1.2), half: SIMD3(0.42, 0.3, 0.14), color: C.lightGrey, dice: &dice)
        for height: Float in [2.0, 2.9] {
            mesh.addBox(center: base + SIMD3(0, height, face(height) + 0.01), half: SIMD3(0.16, 0.2, 0.04), color: C.black, dice: &dice)
        }

        // The sails: four spars on a shaft that leans up a little, each with a sheet of cloth along one side. They turn on a bone.
        let axis = simd_normalize(SIMD3<Float>(0.16, 0.1, 1)), hub = top + SIMD3(0, -0.2, 0.95)
        let e1 = simd_normalize(simd_cross(y, axis)), e2 = simd_cross(axis, e1)
        mesh.addLoft([ring(hub - axis * 0.7, e1 * 0.1, e2 * 0.1, sides: 6), ring(hub + axis * 0.12, e1 * 0.1, e2 * 0.1, sides: 6)],
                     color: C.darkGrey, variation: 0, dice: &dice, skin: rigid(sails))
        for arm in 0..<4 {
            let angle = Float(arm) * .pi / 2 + 0.35
            let out = e1 * cos(angle) + e2 * sin(angle), side = e2 * cos(angle) - e1 * sin(angle)
            mesh.addLoft([ring(hub, side * 0.07, axis * 0.07, sides: 4), ring(hub + out * 2.35, side * 0.055, axis * 0.055, sides: 4)],
                         color: C.brown, variation: 0, dice: &dice, skin: rigid(sails))
            mesh.glow = 1
            mesh.addFin([hub + out * 0.5 + side * 0.07, hub + out * 2.3 + side * 0.07, hub + out * 2.3 + side * 0.6, hub + out * 0.5 + side * 0.6],
                        color: C.white, skin: rigid(sails))
            mesh.glow = 0
        }

        // The path: a ribbon of earth from the front of the stage up the rise to the door.
        func pathAt(_ t: Float) -> SIMD2<Float> {
            let from = SIMD2<Float>(0.4, 9.5), to = SIMD2<Float>(rise.x, rise.y + 1.3)
            return simd_mix(from, to, SIMD2(repeating: t)) + SIMD2(1.5 * sin(t * .pi * 1.7) * (1 - t), 0)
        }
        func offPath(_ p: SIMD2<Float>) -> Float { (0...40).map { simd_distance(p, pathAt(Float($0) / 40)) }.min()! }
        var rows: [[SIMD3<Float>]] = []
        for step in 0...48 {
            let t = Float(step) / 48
            let middle = pathAt(t), ahead = simd_normalize(pathAt(min(t + 0.01, 1)) - pathAt(max(t - 0.01, 0)))
            let across = SIMD2(-ahead.y, ahead.x) * (0.46 + 0.07 * dice.roll())
            rows.append([onGround(middle.x - across.x, middle.y - across.y, 0.05), onGround(middle.x + across.x, middle.y + across.y, 0.05)])
        }
        for (near, far) in zip(rows, rows.dropFirst()) { mesh.addFace([near[0], near[1], far[1], far[0]], color: C.brown, awayFrom: below) }

        // The wheat: a low block of gold, in rows with earth between them, behind a fence.
        let fieldLeft: Float = -11.5, fieldRight: Float = -2.4, fieldBack: Float = -11.5, fieldFront: Float = -3.6, wheat: Float = 0.5
        let fieldMiddle = SIMD3<Float>((fieldLeft + fieldRight) / 2, 0, (fieldBack + fieldFront) / 2)
        var row = fieldLeft
        while row < fieldRight - 1e-3 {
            let wide = min(1.3, fieldRight - row)
            tile(SIMD3(row, wheat, fieldBack), x * (wide - 0.42), z * (fieldFront - fieldBack), color: C.yellow, away: below)
            if wide > 0.9 { tile(SIMD3(row + wide - 0.42, wheat, fieldBack), x * 0.42, z * (fieldFront - fieldBack), color: C.brown, away: below) }
            row += wide
        }
        tile(SIMD3(fieldLeft, 0, fieldFront), x * (fieldRight - fieldLeft), y * wheat, color: C.yellow, away: fieldMiddle)
        tile(SIMD3(fieldRight, 0, fieldBack), z * (fieldFront - fieldBack), y * wheat, color: C.yellow, away: fieldMiddle)
        func fence(from: SIMD3<Float>, to: SIMD3<Float>) {
            let posts = Int((simd_distance(from, to) / 1.25).rounded())
            let along = simd_normalize(to - from), turned = abs(along.x) > 0.5
            for post in 0...posts {
                let at = simd_mix(from, to, SIMD3(repeating: Float(post) / Float(posts)))
                mesh.addBox(center: at + y * 0.42, half: SIMD3(0.075, 0.42, 0.075), color: C.brown, dice: &dice)
            }
            let middle = (from + to) / 2, half = simd_distance(from, to) / 2
            for height: Float in [0.3, 0.62] {
                mesh.addBox(center: middle + y * height, half: turned ? SIMD3(half, 0.05, 0.035) : SIMD3(0.035, 0.05, half), color: C.brown, dice: &dice)
            }
        }
        fence(from: SIMD3(fieldLeft, 0, fieldFront + 0.45), to: SIMD3(fieldRight + 0.45, 0, fieldFront + 0.45))
        fence(from: SIMD3(fieldRight + 0.45, 0, fieldFront + 0.45), to: SIMD3(fieldRight + 0.45, 0, fieldBack))
        // Three sheaves stood up beside it.
        for (at, size) in [(SIMD2<Float>(-0.9, -3.3), Float(1)), (SIMD2(-0.1, -4.5), 0.9), (SIMD2(-1.2, -5.0), 0.85)] {
            let foot = onGround(at.x, at.y)
            mesh.addLoft([ring(foot, x * 0.36 * size, z * 0.36 * size, sides: 7), ring(foot + y * 0.55 * size, x * 0.12 * size, z * 0.12 * size, sides: 7),
                          ring(foot + y * 0.95 * size, x * 0.26 * size, z * 0.26 * size, sides: 7)], color: C.yellow, variation: 0, dice: &dice)
            mesh.addLoft([ring(foot + y * 0.5 * size, x * 0.15 * size, z * 0.15 * size, sides: 7), ring(foot + y * 0.6 * size, x * 0.15 * size, z * 0.15 * size, sides: 7)],
                         color: C.brown, caps: false, variation: 0, dice: &dice)
        }
        // The scarecrow: a pole and a crossbar, a red shirt, a straw head and a hat.
        let crow = SIMD3<Float>(-6.4, wheat, -5.6)
        mesh.addBox(center: crow + y * 0.9, half: SIMD3(0.06, 0.9, 0.06), color: C.brown, dice: &dice)
        mesh.addBox(center: crow + y * 1.42, half: SIMD3(0.8, 0.055, 0.055), color: C.brown, dice: &dice)
        mesh.addBox(center: crow + y * 1.2, half: SIMD3(0.3, 0.36, 0.13), color: C.lightRed, dice: &dice)
        for side: Float in [-1, 1] {
            mesh.addBox(center: crow + SIMD3(side * 0.52, 1.42, 0), half: SIMD3(0.22, 0.11, 0.11), color: C.lightRed, dice: &dice)
            mesh.addBlob(center: crow + SIMD3(side * 0.84, 1.4, 0), radii: SIMD3(0.1, 0.12, 0.08), color: C.yellow, detail: 0, jitter: 0.2, variation: 0, dice: &dice)
        }
        mesh.addBlob(center: crow + y * 1.82, radii: SIMD3(0.2, 0.22, 0.2), color: C.yellow, detail: 0, jitter: 0.05, variation: 0, dice: &dice)
        mesh.addLoft([ring(crow + y * 1.96, x * 0.34, z * 0.34, sides: 8), ring(crow + y * 2.0, x * 0.2, z * 0.2, sides: 8), ring(crow + y * 2.34, .zero, .zero, sides: 8)],
                     color: C.brown, variation: 0, dice: &dice)

        // The pond: still blue water in a bank of earth, with paler streaks on it, reeds at one end, a few stones, and two ducks.
        let pond = SIMD3<Float>(-3.3, 0, 2.5), pondWide: Float = 2.1, pondDeep: Float = 1.25
        patch(pond + y * 0.012, pondWide * 1.08, pondDeep * 1.12, sides: 20, color: C.brown)
        mesh.glow = 1
        patch(pond + y * 0.024, pondWide, pondDeep, sides: 20, color: C.blue)
        for (dx, dz, wide) in [(Float(-0.5), Float(0.35), Float(0.5)), (0.7, -0.2, 0.42), (0.1, 0.75, 0.36), (-1.0, -0.4, 0.3), (0.9, 0.55, 0.28)] {
            patch(pond + SIMD3(dx, 0.034, dz), wide, 0.045, sides: 4, color: C.lightBlue, skin: rigid(ripples))
        }
        mesh.glow = 0
        for reed in 0..<9 {
            let angle = 3.2 + 0.14 * Float(reed) + 0.05 * dice.roll()
            let foot = pond + SIMD3(cos(angle) * pondWide * 0.98, 0, sin(angle) * pondDeep * 0.98)
            let tall = 0.75 + 0.3 * abs(dice.roll()), lean = SIMD3(0.12 * dice.roll(), 0, 0)
            mesh.addFin([foot - x * 0.05, foot + x * 0.05, foot + lean + y * tall + x * 0.03, foot + lean + y * tall - x * 0.03], color: C.green)
            if reed % 2 == 0 { mesh.addBox(center: foot + lean + y * (tall + 0.02), half: SIMD3(0.055, 0.14, 0.055), color: C.brown, dice: &dice) }
        }
        for (dx, dz, size) in [(Float(2.2), Float(0.5), Float(0.34)), (2.5, -0.1, 0.2), (-0.9, 1.45, 0.26), (0.4, -1.45, 0.22)] {
            mesh.addBlob(center: pond + SIMD3(dx, size * 0.4, dz), radii: SIMD3(size * 1.2, size * 0.75, size), color: C.lightGrey, detail: 0, jitter: 0.2,
                         variation: 0, dice: &dice)
        }
        for (dx, dz, heading) in [(Float(0.5), Float(0.1), Float(1)), (-0.6, 0.45, -1)] {
            let at = pond + SIMD3(dx, 0.12, dz)
            mesh.addBlob(center: at, radii: SIMD3(0.24, 0.13, 0.15), color: C.white, detail: 0, jitter: 0.05, variation: 0, dice: &dice, skin: rigid(ducks))
            mesh.addBlob(center: at + SIMD3(heading * 0.2, 0.17, 0), radii: SIMD3(0.09, 0.1, 0.09), color: C.white, detail: 0, jitter: 0.05, variation: 0, dice: &dice, skin: rigid(ducks))
            mesh.addBox(center: at + SIMD3(heading * 0.32, 0.15, 0), half: SIMD3(0.05, 0.03, 0.04), color: C.yellow, dice: &dice, skin: rigid(ducks))
        }

        // A handcart by the path, loaded with sacks of flour.
        let cart = SIMD3<Float>(4.4, 0, 3.7)
        mesh.addBox(center: cart + y * 0.6, half: SIMD3(0.75, 0.07, 0.42), color: C.brown, dice: &dice)
        for side: Float in [-1, 1] {
            mesh.addBox(center: cart + SIMD3(0, 0.78, side * 0.42), half: SIMD3(0.75, 0.13, 0.035), color: C.brown, dice: &dice)
            mesh.addLoft([ring(cart + SIMD3(-0.1, 0.42, side * 0.5), x * 0.42, y * 0.42, sides: 10), ring(cart + SIMD3(-0.1, 0.42, side * 0.58), x * 0.42, y * 0.42, sides: 10)],
                         color: C.darkGrey, variation: 0, dice: &dice)
            mesh.addLoft([ring(cart + SIMD3(-0.1, 0.42, side * 0.585), x * 0.13, y * 0.13, sides: 6), ring(cart + SIMD3(-0.1, 0.42, side * 0.62), x * 0.13, y * 0.13, sides: 6)],
                         color: C.brown, variation: 0, dice: &dice)
            // The shafts run forward and down to rest on the ground.
            mesh.addLoft([ring(cart + SIMD3(0.7, 0.6, side * 0.36), y * 0.045, z * 0.045, sides: 4), ring(cart + SIMD3(1.9, 0.06, side * 0.36), y * 0.045, z * 0.045, sides: 4)],
                         color: C.brown, variation: 0, dice: &dice)
        }
        mesh.smoothing = 1.2
        for (dx, dz, size) in [(Float(-0.32), Float(0.05), Float(0.34)), (0.3, -0.08, 0.3), (0.02, 0.1, 0.27)] {
            mesh.addBlob(center: cart + SIMD3(dx, dx == 0.02 ? 1.2 : 0.92, dz), radii: SIMD3(size, size * 0.82, size * 0.9), color: C.white, detail: 1, jitter: 0.08,
                         variation: 0, dice: &dice)
        }
        mesh.smoothing = 0

        // Trees at the sides to frame the view, firs behind, bushes, and flowers by the path.
        mesh.addRoundTree(at: SIMD3(-7.1, 0, -1.0), tall: 5.6, dice: &dice)
        mesh.addRoundTree(at: SIMD3(8.4, 0, -2.6), tall: 5.4, dice: &dice)
        mesh.addRoundTree(at: SIMD3(7.2, 0, -11.5), tall: 4.2, dice: &dice)
        for (at, tall) in [(SIMD2<Float>(11.5, -9), Float(4.6)), (SIMD2(-0.6, -14.5), 4.4), (SIMD2(0.9, -16), 3.8), (SIMD2(-14, -13), 5), (SIMD2(13.5, -14), 4.2)] {
            mesh.addDarkFir(at: SIMD3(at.x, 0, at.y), tall: tall, dice: &dice)
        }
        mesh.smoothing = 1.2
        for (at, size) in [(SIMD2<Float>(5.3, 1.4), Float(0.75)), (SIMD2(-1.5, -2.6), 0.55), (SIMD2(8.2, 3.6), 0.85), (SIMD2(6.2, -3.4), 0.6)] {
            mesh.addBlob(center: SIMD3(at.x, size * 0.45, at.y), radii: SIMD3(size, size * 0.62, size * 0.8), color: C.lightGreen, detail: 1, jitter: 0.12,
                         variation: 0, dice: &dice)
        }
        mesh.smoothing = 0
        mesh.glow = 1
        let petals = [C.lightRed, C.yellow, C.white, C.lightMagenta]
        for drift in 0..<9 {
            var centre = SIMD2<Float>(8 * dice.roll(), 3.2 + 2.6 * dice.roll())
            if simd_distance(centre * SIMD2(1, 1.6), SIMD2(pond.x, pond.z * 1.6)) < 3.2 { centre.x += 5.5 }
            for _ in 0..<5 {
                let at = centre + SIMD2(0.6 * dice.roll(), 0.35 * dice.roll())
                if offPath(at) < 0.65 { continue }
                mesh.addBlob(center: SIMD3(at.x, 0.11, at.y), radii: SIMD3(0.085, 0.07, 0.07), color: petals[drift % petals.count], detail: 0, jitter: 0.1,
                             variation: 0, dice: &dice)
            }
        }

        // Far off: two lines of hills, the nearer the colour of the ground and the farther hazed to blue-green, and beyond them grey peaks under snow.
        mesh.grain = 6
        for hill in 0..<8 {
            mesh.addHill(at: SIMD3(-52 + 15 * Float(hill) + 4 * dice.roll(), -0.5, -34 - 4 * abs(dice.roll())), wide: 20 + 5 * dice.roll(), deep: 9,
                         tall: 3.6 + 1.2 * dice.roll(), color: C.green, dice: &dice)
        }
        for hill in 0..<9 {
            mesh.addHill(at: SIMD3(-60 + 15 * Float(hill) + 4 * dice.roll(), -0.5, -50 - 6 * abs(dice.roll())), wide: 22 + 6 * dice.roll(), deep: 11,
                         tall: 6.0 + 1.8 * dice.roll(), color: C.cyan, dice: &dice)
        }
        mesh.glow = 0
        mesh.grain = 8
        for peak in 0..<6 {
            mesh.addPeak(at: SIMD3(-85 + 34 * Float(peak) + 8 * dice.roll(), -1, -96 - 8 * abs(dice.roll())), wide: 36 + 8 * dice.roll(),
                         tall: 20 + 5 * dice.roll(), color: C.lightGrey, snow: C.white, dice: &dice)
        }
        // Clouds, on a bone that drifts.
        mesh.grain = 5
        for (at, wide) in [(SIMD3<Float>(-34, 19, -80), Float(17)), (SIMD3(6, 23, -84), 13), (SIMD3(38, 17.5, -78), 19), (SIMD3(-62, 24, -86), 12)] {
            mesh.addCloud(at: at, wide: wide, color: C.white, dice: &dice, skin: rigid(sky))
        }
        mesh.grain = 1

        // The stage is some twenty units across and seen whole, so its splats are twice as far apart as a small model's.
        var model = BoundModel(mesh: mesh, spacing: 2 * LowPoly.spacing)
        model.doubleSided = true        // the sails' cloth, the reeds and everything lying flat on the ground are sheets
        model.framing = (SIMD3(0.2, 2.5, -1.5), 4.9)
        var demo = DemoModel(name: "mill", model: model, isAnimated: true, pose: { time in
            var bones = [simd_float4x4](repeating: matrix_identity_float4x4, count: 5)
            guard let time else { return bones }
            bones[sails] = .turn(time * 0.8, about: axis, through: hub)
            bones[sky] = .translation(SIMD3(7 * sin(time * 0.05), 0, 0))
            bones[ducks] = .translation(SIMD3(0.4 * sin(time * 0.4), 0.012 * sin(time * 2.3), 0.12 * sin(time * 0.27)))
            bones[ripples] = .translation(SIMD3(0.14 * sin(time * 1.1), 0, 0))
            return bones
        })
        demo.sky = C.lightCyan
        return demo
    }
}
