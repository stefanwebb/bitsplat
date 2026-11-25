import Foundation
import simd

/// A tavern, cut away on two sides to see in: a plank floor, two timbered
/// walls, a hearth with a fire, a bar with shelves of bottles, barrels,
/// tables with mugs and candles, and a lantern hanging from a beam. The fire,
/// the candles and the lantern are lamps of the scene's own, and the fire
/// flickers; the window's panes and the bottles are glass, and the sun comes
/// in through the window behind.
extension LowPoly {
    static func tavern() -> DemoModel {
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        let flames = 3
        var mesh = SkinnedMesh()
        mesh.boneCount = 1 + flames
        var dice = Dice(97)
        let wood = SIMD3<Float>(0.52, 0.36, 0.22), darkWood = SIMD3<Float>(0.30, 0.20, 0.13), plaster = SIMD3<Float>(0.80, 0.74, 0.62)
        let stone = SIMD3<Float>(0.50, 0.49, 0.48), iron = SIMD3<Float>(0.14, 0.13, 0.14)
        let below = SIMD3<Float>(0, -100, 0)

        // The floor: planks along x in rows, each its own length and shade.
        mesh.addBox(center: SIMD3(0, -0.1, 0), half: SIMD3(2.65, 0.1, 2.15), color: darkWood, dice: &dice)
        var row: Float = -2
        while row < 2 - 1e-3 {
            var start: Float = -2.5 - 0.8 * abs(dice.roll())
            while start < 2.5 {
                let length = 1.2 + 0.8 * abs(dice.roll())
                let from = max(start, -2.5), to = min(start + length, 2.5)
                if to - from > 0.02 {
                    mesh.addFace([SIMD3(from + 0.008, 0.004, row + 0.008), SIMD3(to - 0.008, 0.004, row + 0.008),
                                  SIMD3(to - 0.008, 0.004, row + 0.242), SIMD3(from + 0.008, 0.004, row + 0.242)],
                                 color: wood, awayFrom: below, shade: 1 + 0.14 * dice.roll())
                }
                start += length
            }
            row += 0.25
        }

        // The back wall, round its window, and the left wall; timber posts and rails on the plaster.
        let high: Float = 2.7, back: Float = -2.0, left: Float = -2.5
        let windowX: ClosedRange<Float> = -1.7 ... -0.5, windowY: ClosedRange<Float> = 1.0 ... 2.05
        func wall(_ fromX: Float, _ toX: Float, _ fromY: Float, _ toY: Float) {
            mesh.addBox(center: SIMD3((fromX + toX) / 2, (fromY + toY) / 2, back - 0.08), half: SIMD3((toX - fromX) / 2, (toY - fromY) / 2, 0.08),
                        color: plaster, dice: &dice)
        }
        wall(left - 0.16, windowX.lowerBound, 0, high)
        wall(windowX.upperBound, 2.5, 0, high)
        wall(windowX.lowerBound, windowX.upperBound, 0, windowY.lowerBound)
        wall(windowX.lowerBound, windowX.upperBound, windowY.upperBound, high)
        mesh.addBox(center: SIMD3(left - 0.08, high / 2, 0.08), half: SIMD3(0.08, high / 2, 2.08), color: plaster, dice: &dice)
        for post: Float in [-2.42, -1.78, -0.42, 0.9, 2.42] {
            mesh.addBox(center: SIMD3(post, high / 2, back + 0.03), half: SIMD3(0.07, high / 2, 0.03), color: darkWood, dice: &dice)
        }
        for post: Float in [-1.9, -0.95, 0.95, 1.9] {
            mesh.addBox(center: SIMD3(left + 0.03, high / 2, post), half: SIMD3(0.03, high / 2, 0.07), color: darkWood, dice: &dice)
        }
        mesh.addBox(center: SIMD3(0, high - 0.08, back + 0.04), half: SIMD3(2.5, 0.08, 0.04), color: darkWood, dice: &dice)
        mesh.addBox(center: SIMD3(left + 0.04, high - 0.08, 0), half: SIMD3(0.04, 0.08, 2.0), color: darkWood, dice: &dice)
        // The window: small panes of bottle glass in a wooden frame, with a sill.
        let across = 4, up = 3
        let paneWide = (windowX.upperBound - windowX.lowerBound) / Float(across), paneHigh = (windowY.upperBound - windowY.lowerBound) / Float(up)
        mesh.opacity = 0.4
        mesh.glow = 0.6
        for i in 0..<across {
            for j in 0..<up {
                let low = SIMD3(windowX.lowerBound + Float(i) * paneWide, windowY.lowerBound + Float(j) * paneHigh, back - 0.08)
                let tint = (i + j) % 2 == 0 ? SIMD3<Float>(0.86, 0.80, 0.42) : SIMD3<Float>(0.62, 0.80, 0.50)
                mesh.addFin([low + x * 0.02 + y * 0.02, low + x * (paneWide - 0.02) + y * 0.02,
                             low + x * (paneWide - 0.02) + y * (paneHigh - 0.02), low + x * 0.02 + y * (paneHigh - 0.02)], color: tint)
            }
        }
        mesh.opacity = 1
        mesh.glow = 0
        for i in 0...across {
            mesh.addBox(center: SIMD3(windowX.lowerBound + Float(i) * paneWide, (windowY.lowerBound + windowY.upperBound) / 2, back - 0.08),
                        half: SIMD3(0.02, (windowY.upperBound - windowY.lowerBound) / 2, 0.03), color: darkWood, dice: &dice)
        }
        for j in 0...up {
            mesh.addBox(center: SIMD3((windowX.lowerBound + windowX.upperBound) / 2, windowY.lowerBound + Float(j) * paneHigh, back - 0.08),
                        half: SIMD3((windowX.upperBound - windowX.lowerBound) / 2, 0.02, 0.03), color: darkWood, dice: &dice)
        }
        mesh.addBox(center: SIMD3(-1.1, windowY.lowerBound - 0.03, back + 0.06), half: SIMD3(0.66, 0.03, 0.08), color: wood, dice: &dice)

        // The hearth on the left wall: stone piers, a lintel, the chimney
        // breast above, a dark fireback, logs, and flames that each dance on
        // a bone of their own.
        let fire = SIMD3<Float>(left + 0.32, 0.0, 0.1)
        for side: Float in [-1, 1] {
            mesh.addBox(center: SIMD3(left + 0.3, 0.5, fire.z + side * 0.72), half: SIMD3(0.3, 0.5, 0.14), color: stone, dice: &dice)
        }
        mesh.addBox(center: SIMD3(left + 0.33, 1.1, fire.z), half: SIMD3(0.33, 0.1, 0.92), color: stone * 1.08, dice: &dice)
        mesh.addBox(center: SIMD3(left + 0.2, 1.95, fire.z), half: SIMD3(0.2, 0.75, 0.62), color: stone * 0.95, dice: &dice)
        mesh.addBox(center: SIMD3(left + 0.02, 0.5, fire.z), half: SIMD3(0.02, 0.5, 0.58), color: iron, dice: &dice)
        mesh.addBox(center: SIMD3(left + 0.42, 0.03, fire.z), half: SIMD3(0.42, 0.03, 0.75), color: stone * 0.85, dice: &dice)
        for (offset, turn) in [(Float(-0.12), Float(0.3)), (0.12, -0.25)] {
            let along = SIMD3(sin(turn) * 0.3, 0, cos(turn))
            let side = simd_cross(y, along)
            mesh.addLoft([ring(fire + SIMD3(offset * 0.5, 0.12, 0) - along * 0.3, y * 0.06, side * 0.06, sides: 6),
                          ring(fire + SIMD3(offset * 0.5, 0.12, 0) + along * 0.3, y * 0.06, side * 0.06, sides: 6)],
                         color: darkWood * 0.8, dice: &dice)
        }
        mesh.glow = 1
        var flameRoots: [SIMD3<Float>] = []
        for index in 0..<flames {
            let root = fire + SIMD3(0.02 * Float(index - 1), 0.16, 0.16 * Float(index - 1))
            flameRoots.append(root)
            let tall: Float = index == 1 ? 0.46 : 0.32
            mesh.addLoft([ring(root, x * 0.08, z * 0.09, sides: 5), ring(root + y * tall * 0.4, x * 0.06, z * 0.07, sides: 5, phase: 0.4),
                          ring(root + y * tall, .zero, .zero, sides: 5)],
                         color: SIMD3(1.0, 0.55, 0.12), caps: false, variation: 0.2, dice: &dice, skin: rigid(1 + index))
            mesh.addLoft([ring(root + y * 0.02, x * 0.04, z * 0.045, sides: 4), ring(root + y * tall * 0.6, .zero, .zero, sides: 4)],
                         color: SIMD3(1.0, 0.9, 0.45), caps: false, dice: &dice, skin: rigid(1 + index))
        }
        mesh.glow = 0

        // The bar along the back wall, with shelves of bottles behind it.
        mesh.addBox(center: SIMD3(1.45, 0.5, back + 0.75), half: SIMD3(0.95, 0.5, 0.2), color: wood * 0.9, dice: &dice)
        mesh.addBox(center: SIMD3(1.45, 1.03, back + 0.75), half: SIMD3(1.02, 0.035, 0.27), color: darkWood, dice: &dice)
        let glass: [SIMD3<Float>] = [SIMD3(0.20, 0.60, 0.30), SIMD3(0.70, 0.40, 0.15), SIMD3(0.25, 0.40, 0.75), SIMD3(0.75, 0.20, 0.25)]
        for (shelf, height) in [Float(1.45), 1.95].enumerated() {
            mesh.addBox(center: SIMD3(1.5, height, back + 0.1), half: SIMD3(0.85, 0.025, 0.1), color: darkWood, dice: &dice)
            for bottle in 0..<7 {
                let at = SIMD3(0.8 + Float(bottle) * 0.23 + 0.03 * dice.roll(), height + 0.025, back + 0.1)
                let tall = 0.2 + 0.05 * dice.roll(), wide = 0.045 + 0.01 * dice.roll()
                mesh.opacity = 0.5
                mesh.glow = 0.3
                mesh.addLoft([ring(at, x * wide, z * wide, sides: 6), ring(at + y * tall * 0.6, x * wide, z * wide, sides: 6),
                              ring(at + y * tall * 0.75, x * 0.018, z * 0.018, sides: 6), ring(at + y * tall, x * 0.018, z * 0.018, sides: 6)],
                             color: glass[(bottle + shelf * 2) % glass.count], dice: &dice)
                mesh.opacity = 1
                mesh.glow = 0
            }
        }
        // Mugs on the bar.
        func mug(_ at: SIMD3<Float>) {
            mesh.addLoft([ring(at, x * 0.045, z * 0.045, sides: 7), ring(at + y * 0.11, x * 0.05, z * 0.05, sides: 7)],
                         color: SIMD3(0.62, 0.52, 0.38), dice: &dice)
            mesh.addFace(ring(at + y * 0.112, x * 0.04, z * 0.04, sides: 7), color: SIMD3(0.95, 0.9, 0.75), awayFrom: at)
        }
        mug(SIMD3(0.85, 1.065, back + 0.78))
        mug(SIMD3(1.7, 1.065, back + 0.7))

        // Barrels in the corner: two standing, one on its side.
        func barrel(_ at: SIMD3<Float>, along: SIMD3<Float>) {
            let u = simd_normalize(simd_cross(along, abs(along.y) > 0.9 ? x : y)), v = simd_cross(along, u)
            let radius: Float = 0.26, tall: Float = 0.72
            mesh.smoothing = 1.0
            mesh.addLoft([ring(at, u * radius * 0.84, v * radius * 0.84, sides: 10), ring(at + along * tall * 0.5, u * radius, v * radius, sides: 10),
                          ring(at + along * tall, u * radius * 0.84, v * radius * 0.84, sides: 10)], color: wood, variation: 0.12, dice: &dice)
            mesh.smoothing = 0
            for hoop: Float in [0.14, 0.86] {
                let wide = radius * (0.84 + 0.16 * (1 - abs(hoop * 2 - 1)) * 1.3) + 0.008
                mesh.addLoft([ring(at + along * tall * (hoop - 0.03), u * wide, v * wide, sides: 10),
                              ring(at + along * tall * (hoop + 0.03), u * wide, v * wide, sides: 10)], color: iron, caps: false, dice: &dice)
            }
        }
        barrel(SIMD3(2.1, 0.01, 1.2), along: y)
        barrel(SIMD3(1.5, 0.01, 1.55), along: y)
        barrel(SIMD3(1.85, 0.27, 0.45), along: simd_normalize(SIMD3(0.2, 0, -1)))

        // A round table with stools and a candle, and a long table with benches.
        var candles: [SIMD3<Float>] = []
        func candle(_ at: SIMD3<Float>) {
            mesh.addLoft([ring(at, x * 0.05, z * 0.05, sides: 6), ring(at + y * 0.015, x * 0.05, z * 0.05, sides: 6)], color: iron * 2, dice: &dice)
            mesh.addLoft([ring(at + y * 0.015, x * 0.018, z * 0.018, sides: 6), ring(at + y * 0.13, x * 0.018, z * 0.018, sides: 6)],
                         color: SIMD3(0.93, 0.9, 0.78), dice: &dice)
            mesh.glow = 1
            mesh.addLoft([ring(at + y * 0.135, x * 0.014, z * 0.014, sides: 4), ring(at + y * 0.2, .zero, .zero, sides: 4)],
                         color: SIMD3(1.0, 0.8, 0.35), caps: false, dice: &dice)
            mesh.glow = 0
            candles.append(at + y * 0.19)
        }
        let round = SIMD3<Float>(-0.75, 0, 0.85)
        mesh.addLoft([ring(round + y * 0.7, x * 0.52, z * 0.52, sides: 12), ring(round + y * 0.75, x * 0.52, z * 0.52, sides: 12)], color: wood, dice: &dice)
        mesh.addLoft([ring(round, x * 0.2, z * 0.2, sides: 6), ring(round + y * 0.08, x * 0.06, z * 0.06, sides: 6),
                      ring(round + y * 0.7, x * 0.06, z * 0.06, sides: 6)], color: darkWood, dice: &dice)
        for turn: Float in [0.5, 2.6, 4.4] {
            let seat = round + SIMD3(cos(turn), 0, sin(turn)) * 0.8
            mesh.addLoft([ring(seat + y * 0.4, x * 0.16, z * 0.16, sides: 8), ring(seat + y * 0.45, x * 0.16, z * 0.16, sides: 8)], color: wood * 0.9, dice: &dice)
            for leg in 0..<3 {
                let out = SIMD3(cos(Float(leg) * 2.09 + turn), 0, sin(Float(leg) * 2.09 + turn)) * 0.11
                mesh.addLoft([ring(seat + out * 1.3, x * 0.02, z * 0.02, sides: 4), ring(seat + out + y * 0.4, x * 0.02, z * 0.02, sides: 4)],
                             color: darkWood, dice: &dice)
            }
        }
        candle(round + SIMD3(0.05, 0.75, -0.05))
        mug(round + SIMD3(-0.25, 0.75, 0.15))
        mug(round + SIMD3(0.2, 0.75, 0.28))
        let long = SIMD3<Float>(0.55, 0, 0.35)
        mesh.addBox(center: long + y * 0.72, half: SIMD3(0.42, 0.03, 0.75), color: wood, dice: &dice)
        for (i, j) in [(Float(-1), Float(-1)), (1, -1), (-1, 1), (1, 1)] {
            mesh.addBox(center: long + SIMD3(i * 0.34, 0.345, j * 0.65), half: SIMD3(0.04, 0.345, 0.04), color: darkWood, dice: &dice)
        }
        for side: Float in [-1, 1] {
            mesh.addBox(center: long + SIMD3(side * 0.62, 0.42, 0), half: SIMD3(0.13, 0.025, 0.7), color: wood * 0.9, dice: &dice)
            for end: Float in [-1, 1] {
                mesh.addBox(center: long + SIMD3(side * 0.62, 0.2, end * 0.55), half: SIMD3(0.1, 0.2, 0.03), color: darkWood, dice: &dice)
            }
        }
        candle(long + SIMD3(0, 0.75, -0.3))
        mug(long + SIMD3(0.18, 0.75, 0.25))
        mug(long + SIMD3(-0.2, 0.75, 0.05))

        // A beam across the room, and a lantern hanging from it.
        mesh.addBox(center: SIMD3(0, high - 0.24, 1.1), half: SIMD3(2.5, 0.09, 0.08), color: darkWood, dice: &dice)
        let lantern = SIMD3<Float>(-0.2, 1.95, 1.1)
        mesh.addBox(center: lantern + y * 0.33, half: SIMD3(0.008, 0.2, 0.008), color: iron, dice: &dice)
        mesh.addBox(center: lantern + y * 0.12, half: SIMD3(0.08, 0.015, 0.08), color: iron, dice: &dice)
        mesh.addBox(center: lantern - y * 0.12, half: SIMD3(0.08, 0.015, 0.08), color: iron, dice: &dice)
        mesh.glow = 1
        mesh.addBox(center: lantern, half: SIMD3(0.06, 0.1, 0.06), color: SIMD3(1.0, 0.78, 0.4), dice: &dice)
        mesh.glow = 0

        var model = BoundModel(mesh: mesh, spacing: LowPoly.spacing)
        model.doubleSided = true        // the panes are seen from both sides
        let hearth = fire + SIMD3(0.25, 0.4, 0)
        return DemoModel(name: "tavern", model: model, isAnimated: true, pose: { time in
            var bones = [simd_float4x4](repeating: matrix_identity_float4x4, count: 1 + flames)
            guard let time else { return bones }
            for index in 0..<flames {
                // Each flame stretches, shrinks and leans at its own pace.
                let t = time * (7 + Float(index) * 1.7) + Float(index) * 2.1
                let tall = 1 + 0.25 * sin(t) + 0.12 * sin(t * 2.3 + 1)
                let root = flameRoots[index]
                bones[1 + index] = .translation(root) * .turn(0.12 * sin(t * 0.7), about: SIMD3(1, 0, 0), through: .zero)
                    * .scale(SIMD3(1 - 0.1 * sin(t), tall, 1)) * .translation(-root)
            }
            return bones
        }, lamps: { time in
            // The fire wavers; the candles and the lantern hardly do.
            let t = time ?? 0
            let waver = time == nil ? 1 : 0.86 + 0.09 * sin(t * 11) + 0.05 * sin(t * 23 + 1)
            var lamps = [Lamp(kind: .point, position: hearth, color: SIMD3(1.0, 0.5, 0.18) * 1.5 * waver, range: 4.5, absolute: true),
                         Lamp(kind: .point, position: lantern - SIMD3(0, 0.15, 0), color: SIMD3(1.0, 0.72, 0.38) * 0.8, range: 3.2, absolute: true)]
            for (index, candle) in candles.enumerated() {
                let small = time == nil ? 1 : 0.92 + 0.08 * sin(t * 9 + Float(index) * 2)
                lamps.append(Lamp(kind: .point, position: candle + SIMD3(0, 0.08, 0), color: SIMD3(1.0, 0.75, 0.4) * 0.55 * small, range: 1.7, absolute: true))
            }
            return lamps
        })
    }
}
