import Foundation
import simd

extension SceneDefaults {
    static let campsite = "--lit --shadows --sky --sky-colors 0.02,0.03,0.09,0.07,0.09,0.16 --horizon-bands 2 --sun 0.1 --ambient 0.15 --contact-shadows 0.4 --ao 0.4 --bloom 0.6 --bloom-threshold 0.55 --fog 0.8 --fog-falloff 0.6 --fog-color 0.03,0.04,0.08"
}

/// A camp at night: a canvas tent with its flap tied open and a lantern
/// inside, a campfire in a ring of stones with a pot hanging over it from a
/// tripod, logs to sit on, bedrolls, a pack, a shield and a sword stuck in
/// the ground, a chopping block with an axe, and firs and rocks at the edge
/// of the light. The flames dance on four bones and the fire is a lamp that
/// flickers.
extension LowPoly {
    static func campsite() -> DemoModel {
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        let flames = 4
        var mesh = SkinnedMesh()
        mesh.boneCount = 1 + flames
        var dice = Dice(523)
        let grass = SIMD3<Float>(0.30, 0.44, 0.24), earth = SIMD3<Float>(0.42, 0.34, 0.24), stone = SIMD3<Float>(0.55, 0.54, 0.55)
        let bark = SIMD3<Float>(0.40, 0.28, 0.19), heart = SIMD3<Float>(0.72, 0.58, 0.38), canvas = SIMD3<Float>(0.82, 0.76, 0.60)
        let iron = SIMD3<Float>(0.14, 0.13, 0.14), steel = SIMD3<Float>(0.74, 0.76, 0.80), leather = SIMD3<Float>(0.48, 0.31, 0.18)
        let below = SIMD3<Float>(0, -100, 0)

        // The ground: trodden earth round the fire, grass beyond, coarser towards the dark.
        let rings = 10, step: Float = 0.62
        for band in 0..<rings {
            let inner = Float(band) * step, outer = inner + step
            let count = max(Int(2 * Float.pi * outer / 0.7), 6)
            mesh.grain = band < 5 ? 1.5 : 3
            for index in 0..<count {
                let from = Float(index) / Float(count) * 2 * .pi, to = Float(index + 1) / Float(count) * 2 * .pi
                let worn = band < 2 || (band == 2 && dice.roll() > 0)
                mesh.addFace([SIMD3(cos(from) * inner, 0, sin(from) * inner), SIMD3(cos(from) * outer, 0, sin(from) * outer),
                              SIMD3(cos(to) * outer, 0, sin(to) * outer), SIMD3(cos(to) * inner, 0, sin(to) * inner)],
                             color: worn ? earth : simd_mix(grass, earth, SIMD3(repeating: 0.25 * abs(dice.roll()))), awayFrom: below, shade: 1 + 0.07 * dice.roll())
            }
        }
        let edge = Float(rings) * step
        mesh.addLoft([ring(SIMD3(0, -0.5, 0), x * edge * 0.94, z * edge * 0.94, sides: 24), ring(.zero, x * edge, z * edge, sides: 24)],
                     color: earth * 0.7, caps: false, variation: 0.1, dice: &dice)
        mesh.grain = 1
        // Tufts of grass.
        for _ in 0..<70 {
            let angle = dice.roll() * .pi, far = 1.7 + 3.6 * abs(dice.roll())
            let at = SIMD3(cos(angle) * far, 0, sin(angle) * far)
            for _ in 0..<4 {
                let lean = SIMD3(0.08 * dice.roll(), 0, 0.08 * dice.roll())
                mesh.addLoft([ring(at + lean * 0.5, x * 0.016, z * 0.016, sides: 3), ring(at + y * (0.14 + 0.07 * dice.roll()) + lean * 1.6, .zero, .zero, sides: 3)],
                             color: grass * 1.25, caps: false, variation: 0.2, dice: &dice)
            }
        }

        // The fire: a ring of stones, a bed of ash and embers, logs leaning
        // together, and flames that each dance on a bone of their own.
        for index in 0..<10 {
            let angle = Float(index) / 10 * 2 * .pi
            mesh.addRock(at: SIMD3(cos(angle) * 0.5, 0.05, sin(angle) * 0.5), size: 0.105 + 0.02 * dice.roll(), color: stone * (0.9 + 0.1 * dice.roll()), dice: &dice)
        }
        mesh.addFace(ring(y * 0.012, x * 0.44, z * 0.44, sides: 10), color: SIMD3(0.16, 0.14, 0.13), awayFrom: below)
        for index in 0..<5 {
            let angle = Float(index) * 1.257 + 0.3
            mesh.addCampBar(from: SIMD3(cos(angle) * 0.34, 0.05, sin(angle) * 0.34), to: SIMD3(-cos(angle) * 0.05, 0.3, -sin(angle) * 0.05), wide: 0.05, thick: 0.05,
                            sides: 6, color: bark * 0.6, dice: &dice)
        }
        mesh.glow = 1
        for _ in 0..<7 {
            mesh.addBlob(center: SIMD3(0.2 * dice.roll(), 0.05, 0.2 * dice.roll()), radii: SIMD3(0.05, 0.035, 0.05), color: SIMD3(1.0, 0.36, 0.08), detail: 0, jitter: 0.2, dice: &dice)
        }
        mesh.glow = 0
        var flameRoots: [SIMD3<Float>] = []
        for index in 0..<flames {
            let angle = Float(index) * 2.1
            let root = index == 0 ? SIMD3<Float>(0, 0.1, 0) : SIMD3(cos(angle) * 0.15, 0.08, sin(angle) * 0.15)
            flameRoots.append(root)
            mesh.addFlame(root: root, tall: index == 0 ? 0.6 : 0.4, wide: index == 0 ? 0.15 : 0.11, dice: &dice, skin: rigid(1 + index))
        }
        let fire = SIMD3<Float>(0, 0.45, 0)

        // The tripod over the fire: three poles lashed at the top, a chain, and an iron pot of stew.
        let apex = SIMD3<Float>(0, 1.55, 0)
        for leg in 0..<3 {
            let angle = Float(leg) * 2.094 + 0.5
            let foot = SIMD3(cos(angle) * 0.85, 0, sin(angle) * 0.85)
            mesh.addCampBar(from: foot, to: apex + (apex - foot) * 0.09, wide: 0.03, thick: 0.03, sides: 5, color: bark, dice: &dice)
        }
        mesh.addLoft([ring(apex - y * 0.05, x * 0.05, z * 0.05, sides: 6), ring(apex + y * 0.04, x * 0.05, z * 0.05, sides: 6)], color: heart * 0.9, dice: &dice)
        mesh.addBox(center: SIMD3(0, 1.3, 0), half: SIMD3(0.01, 0.22, 0.01), color: iron, dice: &dice)
        let pot = SIMD3<Float>(0, 0.72, 0)
        mesh.smoothing = 1.0
        mesh.addLoft([ring(pot, x * 0.1, z * 0.1, sides: 9), ring(pot + y * 0.06, x * 0.19, z * 0.19, sides: 9), ring(pot + y * 0.2, x * 0.21, z * 0.21, sides: 9),
                      ring(pot + y * 0.27, x * 0.17, z * 0.17, sides: 9)], color: iron * 1.3, caps: false, dice: &dice)
        mesh.smoothing = 0
        mesh.addFace(ring(pot, x * 0.1, z * 0.1, sides: 9), color: iron, awayFrom: pot + y)
        mesh.addLoft([ring(pot + y * 0.27, x * 0.185, z * 0.185, sides: 9), ring(pot + y * 0.295, x * 0.185, z * 0.185, sides: 9)], color: iron * 1.6, caps: false, dice: &dice)
        mesh.addFace(ring(pot + y * 0.26, x * 0.165, z * 0.165, sides: 9), color: SIMD3(0.55, 0.36, 0.16), awayFrom: pot)
        for side: Float in [-1, 1] {
            mesh.addCampBar(from: pot + SIMD3(side * 0.18, 0.28, 0), to: SIMD3(0, 1.09, 0), wide: 0.01, thick: 0.01, color: iron, dice: &dice)
        }
        // A ladle in the pot.
        mesh.addCampBar(from: pot + SIMD3(0.05, 0.25, 0.05), to: pot + SIMD3(0.27, 0.48, 0.2), wide: 0.012, thick: 0.012, color: heart, dice: &dice)

        // The tent: two sloping sheets of canvas over a ridge pole, closed at
        // the back, its front flaps tied open towards the fire. `tent` puts a
        // point given along the ridge, up, and across.
        let home = SIMD3<Float>(-2.95, 0, -0.75)
        let ahead = simd_normalize(SIMD3<Float>(0.96, 0, 0.28)), across = SIMD3(-ahead.z, 0, ahead.x)
        func tent(_ along: Float, _ up: Float, _ side: Float) -> SIMD3<Float> { home + ahead * along + y * up + across * side }
        let front: Float = 1.35, back: Float = -1.35, high: Float = 1.6, spread: Float = 1.2
        for side: Float in [-1, 1] {
            // Each slope in three widths of cloth, sagging a little between ridge and ground.
            for panel in 0..<3 {
                let from = back + (front - back) * Float(panel) / 3, to = back + (front - back) * Float(panel + 1) / 3
                let shade = canvas * (1 + 0.05 * dice.roll())
                mesh.addFin([tent(from, high, 0), tent(to, high, 0), tent(to, high * 0.5, side * spread * 0.47), tent(from, high * 0.5, side * spread * 0.47)], color: shade)
                mesh.addFin([tent(from, high * 0.5, side * spread * 0.47), tent(to, high * 0.5, side * spread * 0.47), tent(to, 0, side * spread), tent(from, 0, side * spread)],
                            color: shade * 0.95)
            }
            // The back, and the front flap drawn aside.
            mesh.addFin([tent(back, high, 0), tent(back, 0, side * spread), tent(back, 0, 0)], color: canvas * 0.88)
            mesh.addFin([tent(front, high, 0), tent(front, 0, side * spread), tent(front + 0.14, 0, side * spread * 0.8), tent(front + 0.12, high * 0.5, side * spread * 0.47)],
                        color: canvas * 0.9)
            // Pegs at the corners, and a guy rope from each pole.
            for end in [back, front] {
                mesh.addCampBar(from: tent(end, -0.03, side * (spread + 0.04)), to: tent(end, 0.12, side * (spread + 0.1)), wide: 0.018, thick: 0.018, color: heart, dice: &dice)
            }
        }
        for end: Float in [-1, 1] {
            let pole = end > 0 ? front : back
            mesh.addCampBar(from: tent(pole, 0, 0), to: tent(pole, high + 0.12, 0), wide: 0.028, thick: 0.028, sides: 5, color: bark * 1.1, dice: &dice)
            mesh.addCampBar(from: tent(pole, high + 0.02, 0), to: tent(pole + end * 0.95, 0.02, 0), wide: 0.008, thick: 0.008, sides: 3, color: heart, dice: &dice)
            mesh.addCampBar(from: tent(pole + end * 0.95, -0.03, 0), to: tent(pole + end * 1.0, 0.13, 0), wide: 0.018, thick: 0.018, color: heart, dice: &dice)
        }
        mesh.addCampBar(from: tent(back - 0.08, high + 0.01, 0), to: tent(front + 0.08, high + 0.01, 0), wide: 0.022, thick: 0.022, sides: 5, color: bark * 1.1, dice: &dice)
        // Inside: a groundsheet, a bedroll with a pillow, and a lantern hanging from the ridge.
        mesh.addFace([tent(back, 0.012, -spread * 0.95), tent(front, 0.012, -spread * 0.95), tent(front, 0.012, spread * 0.95), tent(back, 0.012, spread * 0.95)],
                     color: canvas * 0.6, awayFrom: below)
        func bedroll(_ place: (Float, Float, Float) -> SIMD3<Float>, blanket: SIMD3<Float>) {
            // A mattress, a blanket folded back over it, and a pillow at the head.
            mesh.addLoft([[place(-0.8, 0.015, -0.3), place(-0.8, 0.015, 0.3), place(-0.8, 0.08, 0.3), place(-0.8, 0.08, -0.3)],
                          [place(0.8, 0.015, -0.3), place(0.8, 0.015, 0.3), place(0.8, 0.08, 0.3), place(0.8, 0.08, -0.3)]], color: SIMD3(0.70, 0.66, 0.56), dice: &dice)
            mesh.addLoft([[place(-0.82, 0.02, -0.32), place(-0.82, 0.02, 0.32), place(-0.82, 0.11, 0.32), place(-0.82, 0.11, -0.32)],
                          [place(0.3, 0.02, -0.32), place(0.3, 0.02, 0.32), place(0.3, 0.11, 0.32), place(0.3, 0.11, -0.32)]], color: blanket, variation: 0.1, dice: &dice)
            mesh.addLoft([[place(0.3, 0.1, -0.32), place(0.3, 0.1, 0.32), place(0.3, 0.14, 0.32), place(0.3, 0.14, -0.32)],
                          [place(0.12, 0.1, -0.32), place(0.12, 0.1, 0.32), place(0.12, 0.14, 0.32), place(0.12, 0.14, -0.32)]], color: blanket * 0.75, dice: &dice)
            mesh.smoothing = 1.0
            mesh.addBlob(center: place(0.62, 0.13, 0), radii: SIMD3(0.16, 0.07, 0.16), color: SIMD3(0.86, 0.84, 0.78), detail: 1, jitter: 0.06, dice: &dice)
            mesh.smoothing = 0
        }
        bedroll({ tent($0 - 0.1, $1, $2 - 0.5) }, blanket: SIMD3(0.62, 0.22, 0.18))
        let lantern = mesh.addLantern(top: tent(front - 0.35, high - 0.01, 0), chain: 0.14, dice: &dice)

        // Logs to sit on, one each side of the fire, their cut ends pale.
        func log(from: SIMD3<Float>, to: SIMD3<Float>, wide: Float) {
            let along = simd_normalize(to - from)
            let u = simd_normalize(simd_cross(along, y)), v = simd_cross(along, u)
            mesh.smoothing = 1.0
            mesh.addLoft([ring(from, u * wide, v * wide, sides: 8), ring((from + to) / 2, u * wide * 1.04, v * wide * 1.04, sides: 8), ring(to, u * wide * 0.96, v * wide * 0.96, sides: 8)],
                         color: bark, caps: false, variation: 0.12, dice: &dice)
            mesh.smoothing = 0
            mesh.addFace(ring(from, u * wide, v * wide, sides: 8), color: heart, awayFrom: to)
            mesh.addFace(ring(to, u * wide * 0.96, v * wide * 0.96, sides: 8), color: heart, awayFrom: from)
            mesh.addFace(ring(from - along * 0.002, u * wide * 0.5, v * wide * 0.5, sides: 8), color: heart * 0.8, awayFrom: to)
            mesh.addFace(ring(to + along * 0.002, u * wide * 0.5, v * wide * 0.5, sides: 8), color: heart * 0.8, awayFrom: from)
        }
        log(from: SIMD3(1.55, 0.2, -1.45), to: SIMD3(2.0, 0.2, 0.35), wide: 0.2)
        log(from: SIMD3(-1.95, 0.18, 0.75), to: SIMD3(-0.55, 0.18, 1.75), wide: 0.18)
        // A mug and a bowl on the ground by the nearer log.
        mesh.addLoft([ring(SIMD3(1.45, 0, 0.35), x * 0.045, z * 0.045, sides: 7), ring(SIMD3(1.45, 0.11, 0.35), x * 0.05, z * 0.05, sides: 7)], color: SIMD3(0.62, 0.52, 0.38), dice: &dice)
        mesh.addLoft([ring(SIMD3(1.3, 0, 0.62), x * 0.05, z * 0.05, sides: 8), ring(SIMD3(1.3, 0.06, 0.62), x * 0.1, z * 0.1, sides: 8)], color: heart, dice: &dice)

        // A pack against the far log with a rolled blanket strapped on top, and a round shield beside it.
        let pack = SIMD3<Float>(1.35, 0, -1.0)
        mesh.smoothing = 1.0
        mesh.addBlob(center: pack + y * 0.25, radii: SIMD3(0.2, 0.27, 0.24), color: leather, detail: 1, jitter: 0.06, dice: &dice)
        mesh.addBlob(center: pack + SIMD3(-0.17, 0.18, 0), radii: SIMD3(0.08, 0.12, 0.15), color: leather * 0.8, detail: 0, jitter: 0.06, dice: &dice)
        mesh.addCampBar(from: pack + SIMD3(0, 0.55, -0.28), to: pack + SIMD3(0, 0.55, 0.28), wide: 0.1, thick: 0.1, sides: 8, color: SIMD3(0.28, 0.42, 0.50), dice: &dice)
        mesh.smoothing = 0
        for strap: Float in [-0.14, 0.14] {
            mesh.addLoft([ring(pack + SIMD3(0, 0.55, strap - 0.02), x * 0.108, y * 0.108, sides: 8), ring(pack + SIMD3(0, 0.55, strap + 0.02), x * 0.108, y * 0.108, sides: 8)],
                         color: leather * 0.6, caps: false, dice: &dice)
        }
        let boss = SIMD3<Float>(1.42, 0.36, -0.42), facing = simd_normalize(SIMD3<Float>(-0.75, 0.5, 0.3))
        mesh.addCampBar(from: boss - facing * 0.02, to: boss + facing * 0.02, wide: 0.36, thick: 0.36, sides: 12, color: SIMD3(0.30, 0.42, 0.62), dice: &dice)
        mesh.addCampBar(from: boss - facing * 0.03, to: boss + facing * 0.03, wide: 0.385, thick: 0.385, sides: 12, color: steel * 0.8, caps: false, dice: &dice)
        mesh.addBlob(center: boss + facing * 0.03, radii: SIMD3(repeating: 0.075), color: steel, detail: 1, jitter: 0.03, dice: &dice)

        // A sword stuck in the ground by the other log, and a bedroll laid out near the fire.
        let point = SIMD3<Float>(-1.35, -0.05, 0.3), up = simd_normalize(SIMD3<Float>(0.1, 1, 0.14))
        let flat = simd_normalize(simd_cross(up, SIMD3<Float>(0.7, 0, -0.7)))
        mesh.addCampBar(from: point, to: point + up * 0.78, wide: 0.045, thick: 0.012, color: steel, facing: flat, dice: &dice)
        mesh.addCampBar(from: point + up * 0.78 - simd_cross(up, flat) * 0.15, to: point + up * 0.78 + simd_cross(up, flat) * 0.15, wide: 0.028, thick: 0.028,
                        color: SIMD3(0.80, 0.62, 0.25), dice: &dice)
        mesh.addCampBar(from: point + up * 0.79, to: point + up * 0.98, wide: 0.022, thick: 0.022, sides: 6, color: leather * 0.7, dice: &dice)
        mesh.addBlob(center: point + up * 1.0, radii: SIMD3(repeating: 0.038), color: SIMD3(0.80, 0.62, 0.25), detail: 0, jitter: 0.05, dice: &dice)
        let lie = simd_normalize(SIMD3<Float>(0.92, 0, -0.4)), beside = SIMD3(-lie.z, 0, lie.x)
        bedroll({ SIMD3<Float>(0.75, 0, 1.75) + lie * $0 + y * $1 + beside * $2 }, blanket: SIMD3(0.24, 0.36, 0.50))

        // A chopping block with an axe in it, and a stack of split firewood.
        let block = SIMD3<Float>(2.75, 0, 1.5)
        mesh.addLoft([ring(block, x * 0.27, z * 0.27, sides: 9), ring(block + y * 0.36, x * 0.25, z * 0.25, sides: 9)], color: bark, caps: false, variation: 0.1, dice: &dice)
        mesh.addFace(ring(block + y * 0.36, x * 0.25, z * 0.25, sides: 9), color: heart, awayFrom: block)
        let bite = block + SIMD3(0.02, 0.36, 0)
        mesh.addCampBar(from: bite + SIMD3(-0.04, 0.05, 0), to: bite + SIMD3(-0.42, 0.52, 0.1), wide: 0.022, thick: 0.022, sides: 5, color: heart * 0.9, dice: &dice)
        mesh.addLoft([[bite + SIMD3(-0.1, 0.16, -0.012), bite + SIMD3(-0.02, 0.06, -0.012), bite + SIMD3(-0.02, 0.06, 0.012), bite + SIMD3(-0.1, 0.16, 0.012)],
                      [bite + SIMD3(0.12, 0.09, -0.003), bite + SIMD3(0.06, -0.04, -0.003), bite + SIMD3(0.06, -0.04, 0.003), bite + SIMD3(0.12, 0.09, 0.003)]], color: steel * 0.8, dice: &dice)
        for (index, place) in [SIMD3<Float>(0, 0.07, 0), SIMD3(0, 0.07, 0.15), SIMD3(0, 0.07, 0.3), SIMD3(0, 0.2, 0.075), SIMD3(0, 0.2, 0.225), SIMD3(0, 0.33, 0.15)].enumerated() {
            let from = SIMD3<Float>(3.0, 0, -0.9) + place + SIMD3(0.04 * dice.roll(), 0, 0)
            mesh.addCampBar(from: from, to: from + SIMD3(0.62, 0, 0.05 * dice.roll()), wide: 0.075, thick: 0.075, sides: 5 + index % 2, color: index % 2 == 0 ? bark : heart * 0.9, dice: &dice)
        }

        // Firs and rocks at the edge of the firelight, covered coarsely.
        mesh.grain = 2
        for (at, tall) in [(SIMD3<Float>(-4.3, 0, -3.3), Float(4.8)), (SIMD3(-4.6, 0, 2.3), 3.9), (SIMD3(0.4, 0, -4.8), 4.4), (SIMD3(-2.6, 0, -4.7), 3.4), (SIMD3(3.9, 0, -3.9), 3.6)] {
            mesh.addConifer(at: at, tall: tall, color: SIMD3(0.15, 0.34, 0.24) * (1 + 0.1 * dice.roll()), dice: &dice)
        }
        mesh.grain = 1.5
        for (at, size) in [(SIMD3<Float>(-2.9, 0.2, 3.3), Float(0.6)), (SIMD3(-3.6, 0.1, 3.9), 0.35), (SIMD3(4.3, 0.15, -1.6), 0.5), (SIMD3(2.3, 0.1, -3.9), 0.42), (SIMD3(-0.6, 0.08, -3.9), 0.3),
                           (SIMD3(0.6, 0.06, 4.6), 0.3)] {
            mesh.addRock(at: at, size: size, color: stone * 0.9, dice: &dice)
        }
        mesh.grain = 1

        var model = BoundModel(mesh: mesh, spacing: LowPoly.spacing)
        model.doubleSided = true        // the tent's canvas is seen from inside and out
        model.framing = (SIMD3(-0.6, 0.9, -0.3), 3.3)
        var demo = DemoModel(name: "campsite", model: model, isAnimated: true, pose: { time in
            var bones = [simd_float4x4](repeating: matrix_identity_float4x4, count: 1 + flames)
            guard let time else { return bones }
            for index in 0..<flames { bones[1 + index] = Flame.bone(root: flameRoots[index], time: time, seed: Float(index)) }
            return bones
        })
        demo.lamps = { time in
            // The fire flickers; the lantern in the tent hardly does.
            let steady = time.map { 0.95 + 0.05 * sin($0 * 9) } ?? 1
            return [Flame.lamp(at: fire, color: SIMD3(1.0, 0.52, 0.2), strength: 3.0, range: 8, time: time),
                    Lamp(kind: .point, position: lantern - SIMD3(0, 0.1, 0), color: SIMD3(1.0, 0.74, 0.4) * 0.9 * steady, range: 2.6, absolute: true)]
        }
        return demo
    }
}

fileprivate extension SkinnedMesh {
    /// A bar from one point to another: round, or flat with its broad side towards `facing`.
    mutating func addCampBar(from: SIMD3<Float>, to: SIMD3<Float>, wide: Float, thick: Float, sides: Int = 4, color: SIMD3<Float>, caps: Bool = true,
                             facing: SIMD3<Float>? = nil, dice: inout Dice, skin: Skin = rigid(0)) {
        let along = simd_normalize(to - from)
        let toward = facing ?? (abs(along.y) > 0.9 ? SIMD3(1, 0, 0) : SIMD3(0, 1, 0))
        let u = simd_normalize(simd_cross(along, toward)), v = simd_cross(along, u)
        addLoft([ring(from, u * wide, v * thick, sides: sides), ring(to, u * wide, v * thick, sides: sides)], color: color, caps: caps, variation: 0.08, dice: &dice, skin: skin)
    }
}
