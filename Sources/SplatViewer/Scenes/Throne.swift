import Foundation
import simd

extension SceneDefaults {
    static let throne = "--lit --shadows --sun-position 186,28 --ambient 0.24 --glass-below 0.6 --sunbeams 0.45 --ao 0.5 --contact-shadows 0.4 --bounce 0.6 --bloom 0.45 --bloom-threshold 0.7"
}

/// A throne room, cut away on two sides: a long hall with a chequered floor
/// and a red carpet running up it to a dais, where a throne with a tall back
/// stands under three windows of stained glass. Two rows of columns carry
/// beams, and between the columns hang banners that sway on bones. The sun
/// comes in through the glass behind the throne; braziers and a chandelier
/// are lamps of the scene's own, and the braziers flicker.
extension LowPoly {
    static func throne() -> DemoModel {
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        let below = SIMD3<Float>(0, -100, 0)
        let flames = 4, banners = 5
        let firstFlame = 1, firstBanner = firstFlame + flames, boneCount = firstBanner + banners
        var mesh = SkinnedMesh()
        mesh.boneCount = boneCount
        var dice = Dice(1066)
        let stone = SIMD3<Float>(0.70, 0.67, 0.62), pale = SIMD3<Float>(0.84, 0.81, 0.74), slate = SIMD3<Float>(0.27, 0.28, 0.36)
        let gold = SIMD3<Float>(0.88, 0.66, 0.20), red = SIMD3<Float>(0.62, 0.07, 0.10), iron = SIMD3<Float>(0.14, 0.13, 0.14), dark = SIMD3<Float>(0.09, 0.08, 0.09)
        let long: Float = 4.2, wide: Float = 2.4, high: Float = 4.2

        // The floor: marble squares in cream and slate, on a slab.
        mesh.grain = 3
        mesh.addBox(center: SIMD3(0, -0.12, 0), half: SIMD3(long + 0.24, 0.12, wide + 0.24), color: stone * 0.7, dice: &dice)
        mesh.grain = 1.5
        mesh.addFlagstones(corner: SIMD3(-long, 0, -wide), across: 14, deep: 8, size: 0.6, pale, slate, dice: &dice)

        // The long wall at the back: blocks in courses, a dark plinth, a coping.
        mesh.grain = 3
        mesh.addBox(center: SIMD3(0, high / 2, -wide - 0.12), half: SIMD3(long, high / 2, 0.12), color: stone * 0.8, dice: &dice)
        mesh.grain = 2.2
        mesh.addBricks(origin: SIMD3(-long, 0, -wide + 0.006), u: x * long * 2, v: y * high, inside: SIMD3(0, 1, -50), color: stone,
                       course: 0.3, length: 0.7, variation: 0.07, dice: &dice)
        mesh.addBox(center: SIMD3(0, 0.2, -wide + 0.04), half: SIMD3(long, 0.2, 0.04), color: slate * 1.3, dice: &dice)
        mesh.addBox(center: SIMD3(0, high + 0.07, -wide - 0.08), half: SIMD3(long + 0.04, 0.07, 0.2), color: pale, dice: &dice)

        // The end wall behind the throne, built round three tall windows: piers
        // between them, masonry under their sills and over their pointed heads.
        let endHigh: Float = 4.5, thick: Float = 0.12, wallX = -long - thick
        let windows: [(at: Float, head: Float)] = [(-1.3, 2.9), (0, 3.4), (1.3, 2.9)]
        let half: Float = 0.38, sill: Float = 1.3, point: Float = 0.5
        var edges: [Float] = [-wide - 0.24]
        for window in windows { edges += [window.at - half, window.at + half] }
        edges.append(wide)
        mesh.grain = 2
        for pier in 0..<4 {
            let from = edges[pier * 2], to = edges[pier * 2 + 1]
            mesh.addBox(center: SIMD3(wallX, endHigh / 2, (from + to) / 2), half: SIMD3(thick, endHigh / 2, (to - from) / 2), color: stone, dice: &dice)
        }
        mesh.grain = 1
        let panes: [SIMD3<Float>] = [SIMD3(0.90, 0.16, 0.14), SIMD3(0.15, 0.32, 0.90), SIMD3(0.98, 0.78, 0.16),
                                     SIMD3(0.14, 0.70, 0.36), SIMD3(0.62, 0.22, 0.80), SIMD3(0.95, 0.48, 0.12)]
        for (index, window) in windows.enumerated() {
            let peak = window.head + point
            mesh.addBox(center: SIMD3(wallX, sill / 2, window.at), half: SIMD3(thick, sill / 2, half), color: stone * 0.96, dice: &dice)
            mesh.addBox(center: SIMD3(wallX, (peak + endHigh) / 2, window.at), half: SIMD3(thick, (endHigh - peak) / 2, half), color: stone * 1.03, dice: &dice)
            // The stone either side of the pointed head.
            for side: Float in [-1, 1] {
                let corners = [SIMD3(0, window.head, window.at + side * half), SIMD3(0, peak, window.at + side * half), SIMD3(0, peak, window.at)]
                mesh.addLoft([corners.map { $0 + x * (wallX - thick) }, corners.map { $0 + x * (wallX + thick) }], color: stone * 1.03, dice: &dice)
            }
            mesh.addBox(center: SIMD3(-long + 0.05, sill, window.at), half: SIMD3(0.07, 0.04, half + 0.06), color: pale, dice: &dice)
            // The glass: a grid of coloured panes with diamonds of one colour
            // about the middle, a pointed light above, and dark leading.
            let across = 3, up = 7
            let paneWide = 2 * half / Float(across), paneHigh = (window.head - sill) / Float(up)
            mesh.opacity = 0.42
            mesh.glow = 0.7
            for row in 0..<up {
                for column in 0..<across {
                    let low = SIMD3(wallX, sill + Float(row) * paneHigh, window.at - half + Float(column) * paneWide)
                    let color = panes[(abs(column - 1) + abs(row * 2 - up + 1) / 2 + index * 2) % panes.count]
                    mesh.addFin([low + z * 0.02 + y * 0.02, low + z * (paneWide - 0.02) + y * 0.02,
                                 low + z * (paneWide - 0.02) + y * (paneHigh - 0.02), low + z * 0.02 + y * (paneHigh - 0.02)], color: color)
                }
            }
            mesh.addFin([SIMD3(wallX, window.head + 0.02, window.at - half + 0.04), SIMD3(wallX, window.head + 0.02, window.at + half - 0.04),
                         SIMD3(wallX, peak - 0.04, window.at)], color: panes[(index * 2 + 2) % panes.count])
            mesh.opacity = 1
            mesh.glow = 0
            mesh.grain = 1.5
            for column in 1..<across {
                let at = SIMD3(wallX, 0, window.at - half + Float(column) * paneWide)
                mesh.addLoft([ring(at + y * sill, x * 0.02, z * 0.015, sides: 4), ring(at + y * window.head, x * 0.02, z * 0.015, sides: 4)], color: dark, dice: &dice)
            }
            for row in 1...up {
                let at = SIMD3(wallX, sill + Float(row) * paneHigh, window.at)
                mesh.addLoft([ring(at - z * half, x * 0.02, y * 0.015, sides: 4), ring(at + z * half, x * 0.02, y * 0.015, sides: 4)], color: dark, dice: &dice)
            }
            mesh.grain = 1
        }

        // The dais: two broad steps across the end of the hall.
        mesh.grain = 1.5
        mesh.addBox(center: SIMD3(-long + 0.9, 0.08, 0), half: SIMD3(0.9, 0.08, 1.7), color: pale * 0.95, dice: &dice)
        mesh.addBox(center: SIMD3(-long + 0.72, 0.24, 0), half: SIMD3(0.72, 0.08, 1.4), color: pale, dice: &dice)
        mesh.grain = 1
        let dais: Float = 0.32

        // The carpet: red with gold borders, down the middle of the hall and up the steps to the throne's foot.
        let run: [SIMD2<Float>] = [SIMD2(long, 0.012), SIMD2(-long + 1.812, 0.012), SIMD2(-long + 1.812, 0.172), SIMD2(-long + 1.452, 0.172),
                                   SIMD2(-long + 1.452, 0.332), SIMD2(-long + 0.95, 0.332)]
        for (from, to) in zip(run, run.dropFirst()) {
            let pieces = max(Int(simd_distance(from, to) / 0.6), 1)
            for piece in 0..<pieces {
                let a = simd_mix(from, to, SIMD2(repeating: Float(piece) / Float(pieces))), b = simd_mix(from, to, SIMD2(repeating: Float(piece + 1) / Float(pieces)))
                let shade = 1 + 0.04 * dice.roll()
                mesh.addFace([SIMD3(a.x, a.y, -0.46), SIMD3(b.x, b.y, -0.46), SIMD3(b.x, b.y, 0.46), SIMD3(a.x, a.y, 0.46)], color: red, awayFrom: below + x * 100, shade: shade)
                for side: Float in [-1, 1] {
                    mesh.addFace([SIMD3(a.x, a.y, side * 0.46), SIMD3(b.x, b.y, side * 0.46), SIMD3(b.x, b.y, side * 0.56), SIMD3(a.x, a.y, side * 0.56)],
                                 color: gold * 0.9, awayFrom: below + x * 100, shade: shade)
                }
            }
        }
        // Gold diamonds woven down its middle.
        var diamond: Float = long - 0.6
        while diamond > -long + 2.2 {
            mesh.addFace([SIMD3(diamond - 0.2, 0.016, 0), SIMD3(diamond, 0.016, 0.16), SIMD3(diamond + 0.2, 0.016, 0), SIMD3(diamond, 0.016, -0.16)],
                         color: gold * 0.85, awayFrom: below)
            diamond -= 1.2
        }

        // The throne: a plinth, a seat with a cushion, arms, and a tall
        // pointed back in gold with a red panel and a jewel at its head.
        let seat = SIMD3<Float>(-long + 0.62, dais, 0)
        mesh.addBox(center: seat + SIMD3(0.05, 0.05, 0), half: SIMD3(0.48, 0.05, 0.56), color: slate * 1.2, dice: &dice)
        mesh.addBox(center: seat + SIMD3(0.06, 0.32, 0), half: SIMD3(0.34, 0.22, 0.4), color: gold * 0.8, dice: &dice)
        mesh.addBox(center: seat + SIMD3(0.08, 0.57, 0), half: SIMD3(0.3, 0.035, 0.32), color: red * 1.15, dice: &dice)
        let back: [SIMD2<Float>] = [SIMD2(-0.44, 0.1), SIMD2(0.44, 0.1), SIMD2(0.44, 2.2), SIMD2(0, 2.85), SIMD2(-0.44, 2.2)]
        mesh.addLoft([back.map { seat + SIMD3(-0.34, $0.y, $0.x) }, back.map { seat + SIMD3(-0.2, $0.y, $0.x) }], color: gold, variation: 0.08, dice: &dice)
        mesh.addFace([SIMD2<Float>(-0.32, 0.62), SIMD2(0.32, 0.62), SIMD2(0.32, 2.1), SIMD2(0, 2.58), SIMD2(-0.32, 2.1)].map { seat + SIMD3(-0.194, $0.y, $0.x) },
                     color: red, awayFrom: seat - x * 10)
        for side: Float in [-1, 1] {
            mesh.addBox(center: seat + SIMD3(0.06, 0.82, side * 0.4), half: SIMD3(0.32, 0.05, 0.07), color: gold, dice: &dice)
            mesh.addBox(center: seat + SIMD3(0.3, 0.66, side * 0.4), half: SIMD3(0.05, 0.12, 0.05), color: gold * 0.85, dice: &dice)
            mesh.addBlob(center: seat + SIMD3(0.4, 0.84, side * 0.4), radii: SIMD3(0.075, 0.075, 0.085), color: gold * 1.1, detail: 0, jitter: 0.04, dice: &dice)
            mesh.addBlob(center: seat + SIMD3(-0.27, 2.3, side * 0.44), radii: SIMD3(0.08, 0.1, 0.08), color: gold * 1.1, detail: 0, jitter: 0.04, dice: &dice)
        }
        mesh.opacity = 0.45
        mesh.glow = 0.6
        mesh.addBlob(center: seat + SIMD3(-0.19, 2.42, 0), radii: SIMD3(0.04, 0.09, 0.07), color: SIMD3(0.2, 0.5, 0.95), detail: 0, jitter: 0.03, dice: &dice)
        mesh.opacity = 1
        mesh.glow = 0
        // The crown, left on the cushion.
        let crown = seat + SIMD3(0.1, 0.605, 0)
        mesh.addLoft([ring(crown, x * 0.1, z * 0.1, sides: 8), ring(crown + y * 0.06, x * 0.105, z * 0.105, sides: 8)], color: gold * 1.15, caps: false, dice: &dice)
        for spike in 0..<8 {
            let angle = (Float(spike) + 0.5) / 8 * 2 * .pi, out = SIMD3(cos(angle), 0, sin(angle)), across = SIMD3(-sin(angle), 0, cos(angle))
            mesh.addLoft([ring(crown + out * 0.103 + y * 0.06, across * 0.035, out * 0.01, sides: 4), ring(crown + out * 0.11 + y * 0.14, .zero, .zero, sides: 4)],
                         color: gold * 1.2, caps: false, dice: &dice)
        }

        // Two rows of columns down the hall.
        let stations: [Float] = [-1.75, 0.35, 2.45], aisle: Float = 1.62, tall: Float = 3.0
        mesh.grain = 1.4
        for station in stations {
            for side: Float in [-1, 1] {
                mesh.addColumn(at: SIMD3(station, 0, side * aisle), tall: tall, radius: 0.2, color: pale, dice: &dice)
            }
        }
        mesh.grain = 1

        // Banners between the columns, on poles from capital to capital, and two
        // on the end wall: each sways from its pole on a bone of its own, the
        // more the lower down the cloth. The row nearer the open side has only
        // one, and that shorter, so as not to hide the throne.
        var rods: [SIMD3<Float>] = [], rodAxes: [SIMD3<Float>] = []
        let cloths: [SIMD3<Float>] = [SIMD3(0.16, 0.22, 0.62), SIMD3(0.66, 0.08, 0.12), SIMD3(0.16, 0.22, 0.62)]
        mesh.grain = 1.4
        for row in 0..<2 {
            for bay in 0..<2 where row == 0 || bay > 0 {
                let side: Float = row == 0 ? -1 : 1
                let drop: Float = row == 0 ? 1.6 : 1.0
                let top = SIMD3((stations[bay] + stations[bay + 1]) / 2, tall + 0.05, side * aisle)
                let bone = UInt32(firstBanner + rods.count)
                rods.append(top)
                rodAxes.append(z)       // as it will lie once the hall is turned
                mesh.addLoft([ring(top + SIMD3(-1.05, 0.03, 0), y * 0.025, z * 0.025, sides: 5), ring(top + SIMD3(1.05, 0.03, 0), y * 0.025, z * 0.025, sides: 5)],
                             color: gold * 0.8, dice: &dice)
                mesh.addBanner(top: top, side: x, wide: 1.0, drop: drop, color: cloths[(bay + row) % cloths.count]) { p in
                    let weight = min(max((top.y - p.y) / drop, 0), 1)
                    return (SIMD4(0, bone, 0, 0), SIMD4(1 - weight, weight, 0, 0))
                }
                // Its device: a gold diamond on the cloth, a little off it on either face.
                for face: Float in [-1, 1] {
                    let centre = top + SIMD3(0, -drop * 0.62, face * 0.006)
                    mesh.addFace([centre - x * 0.15, centre - y * 0.2, centre + x * 0.15, centre + y * 0.2], color: gold, awayFrom: centre - z * face) { _ in
                        (SIMD4(0, bone, 0, 0), SIMD4(0.38, 0.62, 0, 0))
                    }
                }
            }
        }

        for side: Float in [-1, 1] {
            let top = SIMD3(-long + 0.07, 3.75, side * 2.04), drop: Float = 2.3
            let bone = UInt32(firstBanner + rods.count)
            rods.append(top)
            rodAxes.append(x)
            mesh.addLoft([ring(top + SIMD3(0, 0.03, -0.3), y * 0.022, x * 0.022, sides: 5), ring(top + SIMD3(0, 0.03, 0.3), y * 0.022, x * 0.022, sides: 5)],
                         color: gold * 0.8, dice: &dice)
            mesh.addBanner(top: top, side: z, wide: 0.5, drop: drop, color: cloths[1]) { p in
                let weight = min(max((top.y - p.y) / drop, 0), 1)
                return (SIMD4(0, bone, 0, 0), SIMD4(1 - weight, weight, 0, 0))
            }
        }
        mesh.grain = 1

        // Shields on the long wall, one in each bay behind the banners' feet.
        for (bay, color) in [SIMD3<Float>(0.66, 0.08, 0.12), SIMD3(0.14, 0.45, 0.25)].enumerated() {
            let at = SIMD3((stations[bay] + stations[bay + 1]) / 2, 1.25, -wide + 0.01)
            let outline: [SIMD2<Float>] = [SIMD2(-0.26, 0.3), SIMD2(0.26, 0.3), SIMD2(0.26, -0.05), SIMD2(0, -0.42), SIMD2(-0.26, -0.05)]
            mesh.addLoft([outline.map { at + SIMD3($0.x * 1.12, $0.y * 1.1, 0) }, outline.map { at + SIMD3($0.x * 1.12, $0.y * 1.1, 0.03) }], color: gold * 0.85, dice: &dice)
            mesh.addLoft([outline.map { at + SIMD3($0.x, $0.y, 0.03) }, outline.map { at + SIMD3($0.x * 0.95, $0.y * 0.95, 0.05) }], color: color, dice: &dice)
            mesh.addBox(center: at + SIMD3(0, -0.04, 0.055), half: SIMD3(0.035, 0.3, 0.006), color: gold, dice: &dice)
        }

        // Braziers: two on the dais either side of the throne, two by the door end. A bowl of coals on a tall stem, the flame on a bone.
        var fires: [SIMD3<Float>] = [], flameRoots: [SIMD3<Float>] = []
        for (index, at) in [SIMD3<Float>(-long + 0.75, dais, -1.05), SIMD3(-long + 0.75, dais, 1.05), SIMD3(3.6, 0, -2.0), SIMD3(3.6, 0, 0.95)].enumerated() {
            mesh.addLoft([ring(at, x * 0.17, z * 0.17, sides: 6), ring(at + y * 0.07, x * 0.05, z * 0.05, sides: 6),
                          ring(at + y * 0.95, x * 0.035, z * 0.035, sides: 6)], color: iron * 1.5, dice: &dice)
            mesh.addLoft([ring(at + y * 0.95, x * 0.06, z * 0.06, sides: 8), ring(at + y * 1.1, x * 0.19, z * 0.19, sides: 8),
                          ring(at + y * 1.14, x * 0.21, z * 0.21, sides: 8)], color: gold * 0.7, caps: false, dice: &dice)
            mesh.glow = 1
            mesh.addBlob(center: at + y * 1.12, radii: SIMD3(0.16, 0.05, 0.16), color: SIMD3(1.0, 0.45, 0.1), detail: 0, jitter: 0.2, variation: 0.25, dice: &dice)
            mesh.glow = 0
            flameRoots.append(at + y * 1.14)
            fires.append(mesh.addFlame(root: at + y * 1.14, tall: 0.4, wide: 0.11, dice: &dice, skin: rigid(firstFlame + index)))
        }

        // A chandelier on a long chain from the roof that is not there: an iron ring of candles on three stays.
        let hub = SIMD3<Float>(1.4, tall + 0.6, 0), wheel = hub - y * 0.95
        mesh.addLoft([ring(hub - y * 0.3, x * 0.014, z * 0.014, sides: 4), ring(hub + y * 4.5, x * 0.014, z * 0.014, sides: 4)], color: iron, dice: &dice)
        mesh.addLoft([ring(wheel - y * 0.03, x * 0.5, z * 0.5, sides: 12), ring(wheel + y * 0.03, x * 0.5, z * 0.5, sides: 12)], color: iron * 1.4, caps: false, dice: &dice)
        mesh.addLoft([ring(wheel - y * 0.03, x * 0.44, z * 0.44, sides: 12), ring(wheel + y * 0.03, x * 0.44, z * 0.44, sides: 12)], color: iron, caps: false, dice: &dice)
        for index in 0..<6 {
            let angle = Float(index) / 6 * 2 * .pi, at = wheel + SIMD3(cos(angle), 0, sin(angle)) * 0.47
            if index % 2 == 0 {
                mesh.addLoft([ring(at, x * 0.01, z * 0.01, sides: 4), ring(hub - y * 0.3, x * 0.01, z * 0.01, sides: 4)], color: iron, dice: &dice)
            }
            mesh.addLoft([ring(at + y * 0.03, x * 0.022, z * 0.022, sides: 6), ring(at + y * 0.17, x * 0.022, z * 0.022, sides: 6)], color: SIMD3(0.93, 0.9, 0.78), dice: &dice)
            mesh.glow = 1
            mesh.addLoft([ring(at + y * 0.175, x * 0.018, z * 0.018, sides: 4), ring(at + y * 0.26, .zero, .zero, sides: 4)], color: SIMD3(1.0, 0.8, 0.35), caps: false, dice: &dice)
            mesh.glow = 0
        }

        // Two great urns by the door end of the carpet.
        for side: Float in [-1, 1] {
            let at = SIMD3<Float>(3.7, 0, side * 0.95 - 0.02) + (side > 0 ? SIMD3(-0.9, 0, 0) : .zero)
            mesh.smoothing = 1.0
            mesh.addLoft([ring(at, x * 0.14, z * 0.14, sides: 9), ring(at + y * 0.3, x * 0.26, z * 0.26, sides: 9), ring(at + y * 0.55, x * 0.22, z * 0.22, sides: 9),
                          ring(at + y * 0.7, x * 0.1, z * 0.1, sides: 9), ring(at + y * 0.78, x * 0.15, z * 0.15, sides: 9)], color: SIMD3(0.20, 0.36, 0.52), variation: 0.08, dice: &dice)
            mesh.smoothing = 0
        }

        // All of that was laid out along x. Turn it to run back from the open
        // side, along z, with the throne at the far end: x and z change places,
        // which is a mirror, so every triangle is turned over as well.
        func turned(_ p: SIMD3<Float>) -> SIMD3<Float> { SIMD3(p.z, p.y, p.x) }
        mesh.positions = mesh.positions.map(turned)
        mesh.triangles = mesh.triangles.map { SIMD3($0.x, $0.z, $0.y) }
        rods = rods.map(turned)
        fires = fires.map(turned)
        flameRoots = flameRoots.map(turned)
        let light = turned(wheel + y * 0.1)

        var model = BoundModel(mesh: mesh, spacing: LowPoly.spacing)
        model.doubleSided = true        // the glass and the banners are seen from both sides
        model.framing = (SIMD3(0, 1.7, 0), 4.8)
        var demo = DemoModel(name: "throne", model: model, isAnimated: true, pose: { time in
            var bones = [simd_float4x4](repeating: matrix_identity_float4x4, count: boneCount)
            guard let time else { return bones }
            for flame in 0..<flames { bones[firstFlame + flame] = Flame.bone(root: flameRoots[flame], time: time, seed: Float(flame)) }
            // A draught down the hall: each banner swings about its rod, a beat after its neighbour.
            for (index, rod) in rods.enumerated() {
                let t = time * 1.3 - Float(index) * 0.9
                // Those on the end wall can only swing out from it.
                let swing = index < 3 ? 0.22 * sin(t) + 0.07 * sin(t * 2.7 + 1) : -0.06 - 0.05 * sin(t) - 0.02 * sin(t * 2.7 + 1)
                bones[firstBanner + index] = .turn(swing, about: rodAxes[index], through: rod) * .turn(index < 3 ? 0.1 * sin(t * 0.8 + 2) : 0, about: y, through: rod)
            }
            return bones
        })
        demo.sky = SIMD3(0.52, 0.64, 0.82)      // daylight outside, for the glass to colour
        demo.lamps = { time in
            var lamps = [Lamp(kind: .point, position: light, color: SIMD3(1.0, 0.78, 0.45) * 1.1, range: 4.5, absolute: true)]
            for (index, fire) in fires.enumerated() {
                lamps.append(Flame.lamp(at: fire + y * 0.1, strength: 1.1, range: 4.0, time: time, seed: Float(index)))
            }
            return lamps
        }
        return demo
    }
}
