import Foundation
import simd

/// A temple half under water, in a lake: a tiled platform just clear of the
/// surface, steps going down into the water to a sunken court, columns (some
/// broken, one lying on the bottom), a bronze statue on a dais, lily pads and
/// reeds. The scene has water of its own, at height 0: the court's tiles,
/// the lower steps and the fallen column are seen through it, bent by the
/// ripples, bluer the deeper they lie, with caustics playing over them.
extension LowPoly {
    static func temple() -> DemoModel {
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        var mesh = SkinnedMesh()
        var dice = Dice(131)
        let stone = SIMD3<Float>(0.74, 0.72, 0.66), pale = SIMD3<Float>(0.86, 0.84, 0.76), moss = SIMD3<Float>(0.40, 0.55, 0.30)
        let sand = SIMD3<Float>(0.72, 0.66, 0.48), teal = SIMD3<Float>(0.25, 0.55, 0.55), bronze = SIMD3<Float>(0.30, 0.52, 0.44)
        let below = SIMD3<Float>(0, -100, 0)

        // The lake bed: a broad sandy mound that shelves away into the deep.
        mesh.smoothing = 1.2
        mesh.addLoft([ring(y * -2.4, x * 6.2, z * 6.2, sides: 14), ring(y * -1.25, x * 5.0, z * 5.0, sides: 14, phase: 0.3),
                      ring(y * -0.95, x * 3.4, z * 3.6, sides: 14), ring(y * -0.9, .zero, .zero, sides: 14)],
                     color: sand, caps: false, variation: 0.08, dice: &dice)
        mesh.smoothing = 0

        // A floor of tiles from `low`, `across` by `deep`, in two colours, some mossy.
        func tiles(_ low: SIMD3<Float>, across: Int, deep: Int, size: Float, _ first: SIMD3<Float>, _ second: SIMD3<Float>, mossy: Float) {
            for i in 0..<across {
                for j in 0..<deep {
                    let corner = low + x * Float(i) * size + z * Float(j) * size
                    var color = (i + j) % 2 == 0 ? first : second
                    if dice.roll() > 1 - 2 * mossy { color = simd_mix(color, moss, SIMD3(repeating: 0.6)) }
                    mesh.addFace([corner + x * 0.012 + z * 0.012, corner + x * (size - 0.012) + z * 0.012,
                                  corner + x * (size - 0.012) + z * (size - 0.012), corner + x * 0.012 + z * (size - 0.012)],
                                 color: color, awayFrom: below, shade: 1 + 0.08 * dice.roll())
                }
            }
        }

        // The platform, its top a little above the water, and the dais at its back.
        let top: Float = 0.22
        mesh.addBox(center: SIMD3(0, (top - 1.0) / 2 - 0.004, -0.6), half: SIMD3(2.4, (top + 1.0) / 2, 1.6), color: stone * 0.9, dice: &dice)
        tiles(SIMD3(-2.4, top, -2.2), across: 12, deep: 8, size: 0.4, pale, stone, mossy: 0.12)
        mesh.addBox(center: SIMD3(0, top + 0.15, -1.6), half: SIMD3(1.0, 0.15, 0.5), color: stone, dice: &dice)

        // Steps down from the platform's front into the water, the lower ones under it.
        for step in 0..<5 {
            let height = top - 0.2 * Float(step + 1)
            let front = 1.0 + 0.32 * Float(step + 1)
            mesh.addBox(center: SIMD3(0, (height - 1.0) / 2, front - 0.16), half: SIMD3(2.4 - 0.0 * Float(step), (height + 1.0) / 2, 0.16),
                        color: step % 2 == 0 ? pale * 0.96 : stone, dice: &dice)
        }
        // The sunken court beyond them: a floor of pale and teal tiles under the water.
        let court: Float = -0.8
        mesh.addBox(center: SIMD3(0, court - 0.1, 3.9), half: SIMD3(2.4, 0.1, 1.3), color: stone * 0.8, dice: &dice)
        tiles(SIMD3(-2.4, court + 0.004, 2.6), across: 12, deep: 6, size: 0.4, pale, teal, mossy: 0.08)
        // A low broken wall along the court's far side, partly above the water.
        for (index, tall) in [Float(0.55), 0.95, 0.3, 1.1, 0.7, 0.25].enumerated() {
            mesh.addBox(center: SIMD3(-2.0 + Float(index) * 0.8, court + tall / 2, 5.05), half: SIMD3(0.4, tall / 2, 0.15),
                        color: stone * (0.95 + 0.05 * dice.roll()), dice: &dice)
        }

        // Columns: fluted enough for eight sides, on square bases, with capitals where they still stand whole.
        func column(_ at: SIMD3<Float>, tall: Float, whole: Bool) {
            mesh.addBox(center: at + y * 0.06, half: SIMD3(0.24, 0.06, 0.24), color: pale, dice: &dice)
            mesh.smoothing = 1.0
            mesh.addLoft([ring(at + y * 0.12, x * 0.18, z * 0.18, sides: 10), ring(at + y * tall * 0.5, x * 0.165, z * 0.165, sides: 10),
                          ring(at + y * tall, x * 0.15, z * 0.15, sides: 10)], color: pale, variation: 0.05, dice: &dice)
            mesh.smoothing = 0
            if whole { mesh.addBox(center: at + y * (tall + 0.07), half: SIMD3(0.23, 0.07, 0.23), color: pale, dice: &dice) }
        }
        let tall: Float = 2.5
        for (index, along) in [Float(-1.9), 0, 1.9].enumerated() {
            column(SIMD3(along, top, -2.0), tall: tall, whole: true)
            column(SIMD3(along, top, 0.7), tall: [tall, 1.3, 1.9][index], whole: index == 0)
        }
        // The lintel that the back row still carries, with a broken end.
        mesh.addBox(center: SIMD3(-0.2, top + tall + 0.3, -2.0), half: SIMD3(2.0, 0.16, 0.26), color: stone, dice: &dice)
        mesh.addBox(center: SIMD3(-0.9, top + tall + 0.56, -2.0), half: SIMD3(1.0, 0.1, 0.22), color: pale * 0.95, dice: &dice)
        // In the court, two columns stand in the water, and one lies on the bottom in drums.
        column(SIMD3(-1.6, court, 3.2), tall: 1.7, whole: false)
        column(SIMD3(1.7, court, 4.3), tall: 2.3, whole: true)
        let lying = simd_normalize(SIMD3<Float>(1, 0, 0.35)), across = simd_cross(y, lying)
        for (start, length) in [(Float(0), Float(0.7)), (0.82, 0.55), (1.5, 0.4)] {
            let from = SIMD3<Float>(-0.6, court + 0.17, 3.3) + lying * start
            mesh.smoothing = 1.0
            mesh.addLoft([ring(from, y * 0.16, across * 0.16, sides: 10), ring(from + lying * length, y * 0.16, across * 0.16, sides: 10)],
                         color: pale * 0.92, variation: 0.06, dice: &dice)
            mesh.smoothing = 0
        }
        for (centre, size) in [(SIMD3<Float>(1.0, court + 0.1, 3.0), Float(0.14)), (SIMD3(0.4, court + 0.08, 4.4), 0.11), (SIMD3(-1.9, court + 0.1, 4.5), 0.13),
                               (SIMD3(2.0, -0.55, 1.5), 0.12)] {
            mesh.addBlob(center: centre, radii: SIMD3(size * 1.5, size, size * 1.2), color: stone, detail: 0, jitter: 0.25, variation: 0.1, dice: &dice)
        }

        // The statue on the dais: a robed figure in weathered bronze, one arm raised.
        let foot = SIMD3<Float>(0, top + 0.3, -1.6)
        mesh.addBox(center: foot + y * 0.1, half: SIMD3(0.3, 0.1, 0.3), color: stone * 1.05, dice: &dice)
        mesh.smoothing = 1.1
        mesh.addLoft([ring(foot + y * 0.2, x * 0.24, z * 0.2, sides: 8), ring(foot + y * 0.8, x * 0.17, z * 0.15, sides: 8),
                      ring(foot + y * 1.2, x * 0.2, z * 0.14, sides: 8), ring(foot + y * 1.38, x * 0.09, z * 0.08, sides: 8)],
                     color: bronze, variation: 0.08, dice: &dice)
        mesh.addBlob(center: foot + y * 1.5, radii: SIMD3(0.11, 0.13, 0.11), color: bronze * 1.05, detail: 1, jitter: 0.03, dice: &dice)
        mesh.addLoft([ring(foot + SIMD3(0.2, 1.2, 0), y * 0.05, z * 0.05, sides: 6), ring(foot + SIMD3(0.42, 1.5, 0.08), y * 0.045, z * 0.045, sides: 6),
                      ring(foot + SIMD3(0.5, 1.85, 0.1), y * 0.04, z * 0.04, sides: 6)], color: bronze, dice: &dice)
        mesh.addLoft([ring(foot + SIMD3(-0.2, 1.2, 0), y * 0.05, z * 0.05, sides: 6), ring(foot + SIMD3(-0.28, 0.8, 0.12), y * 0.045, z * 0.045, sides: 6)],
                     color: bronze, dice: &dice)
        mesh.smoothing = 0
        // What it holds up: a bowl that catches the light.
        mesh.addLoft([ring(foot + SIMD3(0.5, 1.86, 0.1), x * 0.04, z * 0.04, sides: 8), ring(foot + SIMD3(0.5, 1.96, 0.1), x * 0.15, z * 0.15, sides: 8)],
                     color: SIMD3(0.80, 0.62, 0.25), caps: false, dice: &dice)

        // Lily pads on the water, a few in flower, and reeds at the platform's corner.
        for _ in 0..<16 {
            let at = SIMD3(2.3 * dice.roll(), 0.012, 2.0 + 2.6 * abs(dice.roll()))
            let size = 0.13 + 0.05 * dice.roll()
            let pad = ring(at, x * size, z * size, sides: 9, phase: dice.roll())
            mesh.addFace(Array(pad.dropLast()), color: SIMD3(0.24, 0.52, 0.26), awayFrom: below, shade: 1 + 0.12 * dice.roll())
            if dice.roll() > 0.45 {
                mesh.addBlob(center: at + y * 0.04, radii: SIMD3(0.05, 0.04, 0.05), color: SIMD3(0.96, 0.70, 0.82), detail: 0, jitter: 0.2, dice: &dice)
            }
        }
        for _ in 0..<22 {
            let at = SIMD3(-2.6 - 0.35 * abs(dice.roll()), -0.9, 1.2 + 0.8 * dice.roll())
            let height = 1.5 + 0.5 * dice.roll(), lean = SIMD3(0.12 * dice.roll(), 0, 0.12 * dice.roll())
            mesh.addLoft([ring(at, x * 0.014, z * 0.014, sides: 3), ring(at + y * height + lean, .zero, .zero, sides: 3)],
                         color: SIMD3(0.36, 0.56, 0.26), caps: false, variation: 0.15, dice: &dice)
        }

        var model = BoundModel(mesh: mesh, spacing: LowPoly.spacing)
        model.framing = (SIMD3(0, 0.6, 1.2), 4.4)
        return DemoModel(name: "temple", model: model, isAnimated: false, pose: { _ in [matrix_identity_float4x4] }, water: 0)
    }
}
