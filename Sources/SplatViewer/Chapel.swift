import Foundation
import simd

/// The ruin of a chapel: a floor, the one wall left standing with three
/// stained-glass windows in it, columns that held the roof, fallen blocks
/// and a brazier. The panes are translucent (`mesh.opacity`), so with
/// `--glass-below` they are glass: the sun behind the wall shines through
/// them, and with `--sunbeams` throws coloured shafts across the floor.
extension LowPoly {
    static func chapel() -> DemoModel {
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        var mesh = SkinnedMesh()
        var dice = Dice(73)
        let stone = SIMD3<Float>(0.62, 0.60, 0.56), pale = SIMD3<Float>(0.72, 0.70, 0.64), dark = SIMD3<Float>(0.10, 0.09, 0.09)
        let moss = SIMD3<Float>(0.36, 0.50, 0.28)

        // The floor: flagstones, each a face in its own shade, on a slab.
        mesh.addBox(center: SIMD3(0, -0.12, 0.3), half: SIMD3(2.5, 0.12, 2.1), color: stone * 0.8, dice: &dice)
        for row in 0..<7 {
            for column in 0..<8 {
                let low = SIMD3(-2.4 + Float(column) * 0.6, 0.004, -1.6 + Float(row) * 0.57)
                let shade = 1 + 0.12 * dice.roll()
                let color = dice.roll() > 0.75 ? simd_mix(pale, moss, SIMD3(repeating: 0.5)) : pale
                mesh.addFace([low + x * 0.02 + z * 0.02, low + x * 0.58 + z * 0.02, low + x * 0.58 + z * 0.55, low + x * 0.02 + z * 0.55],
                             color: color, awayFrom: SIMD3(0, -10, 0), shade: shade)
            }
        }

        // The wall, built round its three windows: piers, sills, and the
        // masonry above, its top broken off unevenly.
        let wallZ: Float = -1.55, thick: Float = 0.16
        let windows: [Float] = [-1.3, 0, 1.3]
        let half: Float = 0.38, sill: Float = 0.8, head: Float = 2.5
        var edges: [Float] = [-2.4]
        for centre in windows { edges += [centre - half, centre + half] }
        edges.append(2.4)
        let tops: [Float] = [2.9, 3.3, 3.5, 3.05]
        for pier in 0..<4 {
            let from = edges[pier * 2], to = edges[pier * 2 + 1]
            mesh.addBox(center: SIMD3((from + to) / 2, tops[pier] / 2, wallZ), half: SIMD3((to - from) / 2, tops[pier] / 2, thick),
                        color: stone, dice: &dice)
        }
        for (index, centre) in windows.enumerated() {
            mesh.addBox(center: SIMD3(centre, sill / 2, wallZ), half: SIMD3(half, sill / 2, thick), color: stone * 0.95, dice: &dice)
            let top = min(tops[index], tops[index + 1]) - 0.1
            mesh.addBox(center: SIMD3(centre, (head + top) / 2, wallZ), half: SIMD3(half, (top - head) / 2, thick), color: stone * 1.04, dice: &dice)
            // A ledge under the window.
            mesh.addBox(center: SIMD3(centre, sill, wallZ + thick), half: SIMD3(half + 0.06, 0.04, 0.07), color: pale, dice: &dice)

            // The window: panes of coloured glass in a grid, each a sheet
            // seen from both sides, with dark leading between them.
            let colors: [SIMD3<Float>] = [SIMD3(0.90, 0.16, 0.14), SIMD3(0.15, 0.32, 0.90), SIMD3(0.98, 0.78, 0.16),
                                          SIMD3(0.14, 0.70, 0.36), SIMD3(0.62, 0.22, 0.80), SIMD3(0.95, 0.48, 0.12)]
            let across = 3, up = 6
            let width = 2 * half / Float(across), height = (head - sill) / Float(up)
            mesh.opacity = 0.42
            mesh.glow = 0.7
            for row in 0..<up {
                for column in 0..<across {
                    let low = SIMD3(centre - half + Float(column) * width, sill + Float(row) * height, wallZ)
                    // A pattern with some order in it: diamonds of one colour about the middle.
                    let color = colors[(abs(column - 1) + abs(row * 2 - up + 1) / 2 + index * 2) % colors.count]
                    mesh.addFin([low + x * 0.02 + y * 0.02, low + x * (width - 0.02) + y * 0.02,
                                 low + x * (width - 0.02) + y * (height - 0.02), low + x * 0.02 + y * (height - 0.02)], color: color)
                }
            }
            mesh.opacity = 1
            mesh.glow = 0
            for column in 1..<across {
                mesh.addBox(center: SIMD3(centre - half + Float(column) * width, (sill + head) / 2, wallZ),
                            half: SIMD3(0.015, (head - sill) / 2, 0.02), color: dark, dice: &dice)
            }
            for row in 1..<up {
                mesh.addBox(center: SIMD3(centre, sill + Float(row) * height, wallZ), half: SIMD3(half, 0.015, 0.02), color: dark, dice: &dice)
            }
        }

        // Columns in two rows; one has fallen.
        func column(_ at: SIMD3<Float>, tall: Float) {
            mesh.addBox(center: at + y * 0.08, half: SIMD3(0.24, 0.08, 0.24), color: pale, dice: &dice)
            mesh.smoothing = 1.0
            mesh.addLoft([ring(at + y * 0.16, x * 0.17, z * 0.17, sides: 10), ring(at + y * tall, x * 0.15, z * 0.15, sides: 10)],
                         color: pale, variation: 0.06, dice: &dice)
            mesh.smoothing = 0
        }
        column(SIMD3(-1.9, 0, -0.5), tall: 2.6)
        mesh.addBox(center: SIMD3(-1.9, 2.68, -0.5), half: SIMD3(0.24, 0.08, 0.24), color: pale, dice: &dice)
        column(SIMD3(1.9, 0, -0.5), tall: 1.7)
        column(SIMD3(-1.9, 0, 1.3), tall: 0.9)
        column(SIMD3(1.9, 0, 1.3), tall: 2.2)
        // The fallen one, in two drums on the floor, and blocks from the wall.
        mesh.smoothing = 1.0
        mesh.addLoft([ring(SIMD3(-1.5, 0.16, 1.7), y * 0.15, simd_normalize(SIMD3(0.3, 0, -1)) * 0.15, sides: 10),
                      ring(SIMD3(-0.6, 0.16, 1.95), y * 0.15, simd_normalize(SIMD3(0.3, 0, -1)) * 0.15, sides: 10)],
                     color: pale * 0.95, variation: 0.06, dice: &dice)
        mesh.smoothing = 0
        for (centre, size) in [(SIMD3<Float>(0.7, 0.1, 0.2), Float(0.1)), (SIMD3(1.15, 0.13, -0.6), 0.13), (SIMD3(-0.9, 0.09, -0.9), 0.09),
                               (SIMD3(0.2, 0.08, -1.1), 0.08)] {
            mesh.addBlob(center: centre, radii: SIMD3(size * 1.4, size, size * 1.1), color: stone, detail: 0, jitter: 0.25, variation: 0.1, dice: &dice)
        }

        // A brazier: an iron bowl on a stand, with embers that glow.
        let brazier = SIMD3<Float>(1.1, 0, 1.0)
        mesh.addLoft([ring(brazier, x * 0.12, z * 0.12, sides: 6), ring(brazier + y * 0.5, x * 0.04, z * 0.04, sides: 6)],
                     color: dark * 1.6, dice: &dice)
        mesh.addLoft([ring(brazier + y * 0.5, x * 0.08, z * 0.08, sides: 8), ring(brazier + y * 0.68, x * 0.22, z * 0.22, sides: 8)],
                     color: dark * 2, caps: false, dice: &dice)
        mesh.glow = 1
        mesh.addBlob(center: brazier + y * 0.68, radii: SIMD3(0.17, 0.07, 0.17), color: SIMD3(1.0, 0.55, 0.15), detail: 0, jitter: 0.2,
                     variation: 0.25, dice: &dice)
        mesh.glow = 0

        var model = BoundModel(mesh: mesh, spacing: LowPoly.spacing)
        model.doubleSided = true        // the panes are seen from both sides
        return DemoModel(name: "chapel", model: model, isAnimated: false, pose: { _ in [matrix_identity_float4x4] }, sky: SIMD3(0.55, 0.68, 0.85))
    }
}

/// An opal on a stand: a ball of flat splats whose colour changes with the
/// direction it is seen from, by spherical harmonics. Each splat's first two
/// bands are set so that its colour runs from one hue where it faces the
/// camera to another at the rim, the pair of hues drifting over the surface,
/// which gives the stone its fire as the camera turns. A cloud, not a mesh:
/// only model files (and this) carry harmonics.
enum Opal {
    static func cloud() -> SplatCloud {
        var cloud = SplatCloud()
        var dice = Dice(19)
        let c1: Float = 0.4886025119, c2: Float = 0.3153915653
        func hue(_ turn: Float) -> SIMD3<Float> {
            SIMD3(0.5 + 0.5 * cos(2 * .pi * turn), 0.5 + 0.5 * cos(2 * .pi * (turn + 0.33)), 0.5 + 0.5 * cos(2 * .pi * (turn + 0.67)))
        }
        // The stone: discs on a ball, evenly spread by the golden angle.
        let count = 60_000
        for index in 0..<count {
            let up = 1 - 2 * (Float(index) + 0.5) / Float(count), round = sqrt(max(1 - up * up, 0))
            let angle = Float(index) * 2.39996323
            let n = SIMD3(round * cos(angle), up, round * sin(angle))
            let rotation = simd_quatf(from: SIMD3(0, 0, 1), to: n)
            cloud.append(position: n + SIMD3(0, 1.35, 0), scale: SIMD3(0.012, 0.012, 0.0005), rotation: rotation,
                         color: SIMD4(0.55, 0.62, 0.66, 1))
            // Patches of fire, a few to the stone, each with hues of its own.
            let patch = sin(3.1 * n.x + 1.3) * sin(2.7 * n.y + 0.4) + sin(3.7 * n.z - 2.0) * 0.6 + 0.15 * dice.roll()
            let facing = hue(0.25 * patch + 0.1) - 0.5, rim = hue(0.25 * patch + 0.55) - 0.5
            // Seen along d (from the camera), d.n is -1 face on and 0 at the
            // rim. Band 1 gives a term in d.n, band 2 one in (d.n)^2 where
            // the normal is along an axis; together they swing the colour
            // from `facing` to `rim`.
            let strength: Float = 0.9
            cloud.appendSH(bands: 8, flip: false) { k, channel in
                let swing = (rim[channel] - facing[channel]) * strength
                switch k {
                case 0: return -swing * n.y / c1
                case 1: return swing * n.z / c1
                case 2: return -swing * n.x / c1
                case 5: return facing[channel] * strength * 0.5 / c2
                default: return 0
                }
            }
        }
        // The stand: a dark dish and a stem, plain splats.
        for index in 0..<24_000 {
            let t = (Float(index) + 0.5) / 24_000, angle = Float(index) * 2.39996323
            let radius = t < 0.5 ? 0.12 + 0.02 * sin(t * 40) : 0.12 + (t - 0.5) * 2 * 0.9
            let height = t < 0.5 ? 0.02 + t * 2 * 0.36 : 0.02
            let outward = SIMD3(cos(angle), 0, sin(angle))
            let n = t < 0.5 ? outward : SIMD3<Float>(0, 1, 0)
            cloud.append(position: outward * radius * (t < 0.5 ? 1 : sqrt((t - 0.5) * 2 + 0.02)) + SIMD3(0, height, 0),
                         scale: SIMD3(0.014, 0.014, 0.0005), rotation: simd_quatf(from: SIMD3(0, 0, 1), to: n),
                         color: SIMD4(0.16, 0.15, 0.18, 1))
            cloud.appendSH(bands: 0, flip: false) { _, _ in 0 }
        }
        return cloud
    }
}

/// A little galaxy: a few thousand round splats, well apart, in two spiral
/// arms about a bright core. Sparse on purpose: each splat is seen whole, so
/// splat shapes read as shapes (a round splat's shape is drawn square to the
/// screen), and procedural motion as the motion of single things.
enum Galaxy {
    static func cloud() -> SplatCloud {
        var cloud = SplatCloud()
        var dice = Dice(29)
        for index in 0..<5000 {
            let t = (Float(index) + 0.5) / 5000
            let core = index % 5 == 0
            let reach = core ? 0.35 * abs(dice.roll()) : 0.25 + 1.5 * t
            let arm: Float = index % 2 == 0 ? 0 : .pi
            let angle = core ? .pi * dice.roll() : arm + 3.2 * reach + 0.35 * dice.roll() * (1.2 - 0.5 * t)
            let position = SIMD3(reach * cos(angle), 0.08 * dice.roll() * (core ? 3 : 1), reach * sin(angle))
            let size = (core ? 0.022 : 0.016) * (1 + 0.6 * dice.roll())
            let warm = SIMD3<Float>(1.0, 0.85, 0.55), blue = SIMD3<Float>(0.45, 0.65, 1.0), pink = SIMD3<Float>(1.0, 0.5, 0.75)
            let roll = dice.roll()
            let color = core ? warm : roll > 0.6 ? pink : simd_mix(blue, SIMD3(repeating: 1), SIMD3(repeating: max(roll, 0) * 0.6))
            cloud.append(position: position, scale: SIMD3(repeating: size), rotation: simd_quatf(angle: 0, axis: SIMD3(0, 1, 0)),
                         color: SIMD4(color, 1))
        }
        return cloud
    }
}
