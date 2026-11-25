import Foundation
import simd

extension LowPoly {
    /// A stone castle on an island in a square moat: curtain walls between
    /// crenellated corner towers, a gatehouse with a drawbridge on chains,
    /// and a keep with a tiled roof between two round towers, set in grass
    /// with low hills and a few trees. Stonework is laid brick by brick, each
    /// brick a face in a shade of its own.
    static func castle() -> DemoModel {
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        let below = SIMD3<Float>(0, -100, 0)
        var mesh = SkinnedMesh()
        var dice = Dice(41)

        let stone = SIMD3<Float>(0.72, 0.66, 0.53), pale = SIMD3<Float>(0.80, 0.75, 0.62)
        let grass = SIMD3<Float>(0.45, 0.66, 0.28), wood = SIMD3<Float>(0.62, 0.40, 0.20)
        let roof = SIMD3<Float>(0.76, 0.43, 0.18), glass = SIMD3<Float>(0.30, 0.55, 0.32)
        let dirt = SIMD3<Float>(0.50, 0.35, 0.22), water = SIMD3<Float>(0.22, 0.45, 0.78)
        let dark = SIMD3<Float>(0.13, 0.11, 0.11)

        // A flat rectangle from `o`, `u` along and `v` up, laid as courses of
        // bricks, every other course shifted by half a brick.
        func bricks(_ o: SIMD3<Float>, _ u: SIMD3<Float>, _ v: SIMD3<Float>, inside: SIMD3<Float>, color: SIMD3<Float>,
                    course: Float = 0.17, length: Float = 0.36, variation: Float = 0.08) {
            let width = simd_length(u), height = simd_length(v)
            guard width > 1e-4, height > 1e-4 else { return }
            let rows = max(Int((height / course).rounded()), 1), along = u / width
            for row in 0..<rows {
                let low = v * (Float(row) / Float(rows)), high = v * (Float(row + 1) / Float(rows))
                var start: Float = row % 2 == 0 ? 0 : -length / 2
                while start < width - 1e-4 {
                    let from = max(start, 0), to = min(start + length, width)
                    if to - from > 1e-4 {
                        mesh.addFace([o + along * from + low, o + along * to + low, o + along * to + high, o + along * from + high],
                                     color: color, awayFrom: inside, shade: 1 + variation * dice.roll())
                    }
                    start += length
                }
            }
        }

        // A pointed arch standing just proud of a wall: a window, a door or a
        // gateway, with a frame of paler stone around it.
        func opening(_ base: SIMD3<Float>, right: SIMD3<Float>, out: SIMD3<Float>, width: Float, height: Float,
                     color: SIMD3<Float>, framed: Bool = true) {
            let outline: [(Float, Float)] = [(-0.5, 0), (0.5, 0), (0.5, 0.6), (0.27, 0.88), (0, 1), (-0.27, 0.88), (-0.5, 0.6)]
            func shape(_ wide: Float, _ tall: Float, _ lift: Float) -> [SIMD3<Float>] {
                outline.map { base + right * ($0.0 * wide) + y * ($0.1 * tall) + out * lift }
            }
            if framed { mesh.addFace(shape(width + 0.14, height + 0.1, 0.03), color: pale * 1.05, awayFrom: base - out) }
            mesh.addFace(shape(width, height, 0.06), color: color, awayFrom: base - out)
        }

        // A row of merlons from one point to another.
        func merlons(_ a: SIMD3<Float>, _ b: SIMD3<Float>, ends: Bool = true) {
            let count = max(Int((simd_distance(a, b) / 0.42).rounded()), 1)
            for step in (ends ? 0 : 1)...(ends ? count : max(count - 1, 1)) {
                let at = simd_mix(a, b, SIMD3(repeating: Float(step) / Float(count)))
                mesh.addBox(center: at + y * 0.11, half: SIMD3(0.1, 0.11, 0.1), color: pale * 0.97, dice: &dice)
            }
        }

        // A square tower with an overhanging, crenellated top.
        func tower(_ c: SIMD2<Float>, half: Float, height: Float) {
            let centre = SIMD3(c.x, height / 2, c.y)
            func corners(_ half: Float, _ level: Float) -> [SIMD3<Float>] {
                [SIMD2<Float>(-1, -1), SIMD2(1, -1), SIMD2(1, 1), SIMD2(-1, 1)].map { SIMD3(c.x + $0.x * half, level, c.y + $0.y * half) }
            }
            let body = corners(half, 0), wide = corners(half + 0.1, height), inner = corners(half - 0.06, height + 0.25)
            let rim = corners(half + 0.02, height + 0.5)
            for side in 0..<4 {
                let next = (side + 1) % 4
                bricks(body[side], body[next] - body[side], y * height, inside: centre, color: stone)
                bricks(wide[side], wide[next] - wide[side], y * 0.5, inside: centre, color: stone * 1.04)
                mesh.addFace([body[side] + y * height, body[next] + y * height, wide[next], wide[side]],
                             color: stone * 0.6, awayFrom: centre + y * height)
                let middle = (inner[side] + inner[next]) / 2
                mesh.addFace([inner[side], inner[next], inner[next] + y * 0.25, inner[side] + y * 0.25], color: stone * 0.85,
                             awayFrom: middle * 2 - SIMD3(c.x, middle.y, c.y))
                mesh.addFace([inner[side] + y * 0.25, inner[next] + y * 0.25, wide[next] + y * 0.5, wide[side] + y * 0.5],
                             color: pale, awayFrom: below)
                merlons(rim[side], rim[next], ends: side % 2 == 0)
            }
            mesh.addFace(inner, color: pale * 0.93, awayFrom: below)
        }

        // A curtain wall between two points, along x or along z, with a
        // walkway on top and merlons on both edges.
        func wall(_ a: SIMD2<Float>, _ b: SIMD2<Float>, height: Float, thick: Float = 0.5) {
            let along = simd_normalize(b - a), across = SIMD2(-along.y, along.x) * (thick / 2)
            let centre = SIMD3((a.x + b.x) / 2, height / 2, (a.y + b.y) / 2)
            func point(_ p: SIMD2<Float>, _ level: Float) -> SIMD3<Float> { SIMD3(p.x, level, p.y) }
            for side: Float in [1, -1] {
                let from = a + across * side, to = b + across * side
                bricks(point(from, 0), point(to, 0) - point(from, 0), y * height, inside: centre, color: stone)
                let edge = across * side * (1 - 0.2 / thick)
                merlons(point(a + edge, height), point(b + edge, height))
            }
            mesh.addFace([point(a + across, height), point(b + across, height), point(b - across, height), point(a - across, height)],
                         color: pale * 0.95, awayFrom: below)
        }

        // A round tower with a conical roof.
        func roundTower(_ c: SIMD2<Float>, radius: Float, height: Float) {
            let base = SIMD3(c.x, 0, c.y), rows = Int((height / 0.17).rounded())
            let courses = (0...rows).map { ring(base + y * (height * Float($0) / Float(rows)), x * radius, z * radius, sides: 12, phase: 0.5) }
            mesh.addLoft(courses, color: stone, caps: false, variation: 0.08, dice: &dice)
            let eave = radius + 0.16
            mesh.addLoft([ring(base + y * (height - 0.1), x * radius, z * radius, sides: 12, phase: 0.5),
                          ring(base + y * height, x * eave, z * eave, sides: 12, phase: 0.5)],
                         color: roof * 0.6, caps: false, dice: &dice)
            mesh.addLoft([ring(base + y * height, x * eave, z * eave, sides: 12, phase: 0.5),
                          ring(base + y * (height + 0.6), x * eave * 0.55, z * eave * 0.55, sides: 12, phase: 0.5),
                          ring(base + y * (height + 1.3), .zero, .zero, sides: 12)],
                         color: roof, caps: false, variation: 0.12, dice: &dice)
            opening(SIMD3(c.x, height - 0.9, c.y + radius * 0.966), right: x, out: z, width: 0.16, height: 0.4, color: dark)
        }

        // A small tree: a trunk and two tiers of needles.
        func conifer(_ at: SIMD3<Float>, size: Float) {
            let green = SIMD3<Float>(0.22, 0.50, 0.25) * (1 + 0.12 * dice.roll())
            mesh.addLoft([ring(at - y * 0.05, x * 0.06 * size, z * 0.06 * size, sides: 5),
                          ring(at + y * 0.35 * size, x * 0.05 * size, z * 0.05 * size, sides: 5)],
                         color: SIMD3(0.45, 0.30, 0.20), caps: false, dice: &dice)
            for (from, to, wide) in [(Float(0.25), Float(0.8), Float(0.34)), (0.6, 1.1, 0.25)] {
                mesh.addLoft([ring(at + y * from * size, x * wide * size, z * wide * size, sides: 7),
                              ring(at + y * to * size, .zero, .zero, sides: 7)],
                             color: green, variation: 0.1, dice: &dice)
            }
        }

        // MARK: Land and water

        // The land outside the moat: level near the water, rising to hills at the corners.
        let cell: Float = 0.6, island = 7, moat = 9, edge = 14         // in cells from the middle
        func ground(_ p: SIMD2<Float>) -> SIMD3<Float> {
            let far = simd_reduce_max(simd_abs(p))
            let rise = simd_smoothstep(Float(moat) * cell + 0.3, Float(moat) * cell + 2.2, far)
            func hill(_ at: SIMD2<Float>, _ tall: Float, _ wide: Float) -> Float { tall * exp(-simd_length_squared(p - at) / (wide * wide)) }
            let hills = hill(SIMD2(-7, -7), 1.1, 2.6) + hill(SIMD2(7.4, -6), 0.8, 2.2) + hill(SIMD2(-7.6, 2), 0.5, 2.0) + hill(SIMD2(6.5, 7), 0.45, 2.4)
            return SIMD3(p.x, hills * rise, p.y)
        }
        for j in -edge..<edge {
            for i in -edge..<edge {
                let ring = max(i < 0 ? -i : i + 1, j < 0 ? -j : j + 1)     // which square ring of cells this one is in
                let corner = SIMD2(Float(i), Float(j)) * cell
                let quad = [corner, corner + SIMD2(cell, 0), corner + SIMD2(cell, cell), corner + SIMD2(0, cell)]
                if ring <= island || ring > moat {
                    let patch = 0.5 + 0.5 * sin(0.9 * corner.x + 0.3) * sin(0.8 * corner.y + 1.1)
                    let color = simd_mix(grass, SIMD3(0.36, 0.56, 0.26), SIMD3(repeating: patch * 0.6))
                    for triangle in (i + j) % 2 == 0 ? [[0, 1, 2], [0, 2, 3]] : [[0, 1, 3], [1, 2, 3]] {
                        mesh.addFace(triangle.map { ground(quad[$0]) }, color: color, awayFrom: below, shade: 1 + 0.05 * dice.roll())
                    }
                } else {
                    mesh.addFace(quad.map { SIMD3($0.x, -0.16, $0.y) }, color: water, awayFrom: below, shade: 1 + 0.05 * dice.roll())
                }
            }
        }
        // The banks, in earth, and glints on the water.
        for (half, outward) in [(Float(island) * cell, true), (Float(moat) * cell, false)] {
            let corners = [SIMD3<Float>(-half, -0.16, -half), SIMD3(half, -0.16, -half), SIMD3(half, -0.16, half), SIMD3(-half, -0.16, half)]
            for side in 0..<4 {
                let a = corners[side], b = corners[(side + 1) % 4]
                bricks(a, b - a, y * 0.16, inside: outward ? .zero : (a + b), color: dirt, course: 0.16, length: 0.6, variation: 0.1)
            }
        }
        for _ in 0..<70 {
            let across = (Float(island) + 1 + 0.75 * dice.roll()) * cell, along = dice.roll() * Float(moat) * cell
            let turn = dice.roll(), flip: Float = dice.roll() > 0 ? 1 : -1
            let at = turn > 0 ? SIMD3(along, -0.14, across * flip) : SIMD3(across * flip, -0.14, along)
            let reach = (turn > 0 ? x : z) * (0.1 + 0.05 * dice.roll()), wide = (turn > 0 ? z : x) * 0.025
            mesh.addFace([at - reach - wide, at + reach - wide, at + reach + wide, at - reach + wide],
                         color: SIMD3(0.62, 0.80, 0.96), awayFrom: below)
        }

        // MARK: The castle

        // Curtain walls and corner towers; the front wall (towards +z) is broken by the gatehouse.
        let ward: Float = 3.3, wallHeight: Float = 2.1
        for corner in [SIMD2<Float>(-1, -1), SIMD2(1, -1), SIMD2(1, 1), SIMD2(-1, 1)] {
            tower(corner * ward, half: 0.7, height: 3.1)
            // A window on each face that looks outwards.
            opening(SIMD3(corner.x * (ward + 0.7), 1.5, corner.y * ward), right: z, out: x * corner.x, width: 0.26, height: 0.6, color: glass)
            opening(SIMD3(corner.x * ward, 1.5, corner.y * (ward + 0.7)), right: x, out: z * corner.y, width: 0.26, height: 0.6, color: glass)
        }
        wall(SIMD2(-ward + 0.7, -ward), SIMD2(ward - 0.7, -ward), height: wallHeight)
        wall(SIMD2(-ward, -ward + 0.7), SIMD2(-ward, ward - 0.7), height: wallHeight)
        wall(SIMD2(ward, -ward + 0.7), SIMD2(ward, ward - 0.7), height: wallHeight)
        wall(SIMD2(-ward + 0.7, ward), SIMD2(-1.55, ward), height: wallHeight)
        wall(SIMD2(1.55, ward), SIMD2(ward - 0.7, ward), height: wallHeight)

        // The gatehouse: two towers, the gate between them, and a drawbridge on chains.
        let gate = ward + 0.25
        for side: Float in [-1, 1] {
            tower(SIMD2(side * 1.0, gate), half: 0.6, height: 2.9)
            opening(SIMD3(side * 1.0, 1.4, gate + 0.6), right: x, out: z, width: 0.24, height: 0.6, color: glass)
            opening(SIMD3(side * 1.6, 1.4, gate), right: z, out: x * side, width: 0.24, height: 0.6, color: glass)
        }
        wall(SIMD2(-0.4, gate + 0.2), SIMD2(0.4, gate + 0.2), height: 2.5, thick: 0.6)
        opening(SIMD3(0, 0, gate + 0.5), right: x, out: z, width: 0.62, height: 1.35, color: dark)
        let bank = Float(moat) * cell, sill = SIMD3<Float>(0, 0.03, gate + 0.55), landing = SIMD3<Float>(0, 0.05, bank + 0.25)
        let planks = 9
        for plank in 0..<planks {
            let from = simd_mix(sill, landing, SIMD3(repeating: Float(plank) / Float(planks)))
            let to = simd_mix(sill, landing, SIMD3(repeating: Float(plank + 1) / Float(planks)))
            mesh.addFace([from - x * 0.42, from + x * 0.42, to + x * 0.42, to - x * 0.42], color: wood, awayFrom: below,
                         shade: plank % 2 == 0 ? 1 : 0.86)
        }
        mesh.addBox(center: (sill + landing) / 2 - y * 0.05, half: SIMD3(0.42, 0.04, simd_distance(sill, landing) / 2),
                    color: wood * 0.7, dice: &dice)
        for side: Float in [-1, 1] {
            let high = SIMD3<Float>(side * 0.36, 1.9, gate + 0.52), low = landing + SIMD3(side * 0.4, 0.02, -0.2)
            let run = simd_normalize(low - high), u = simd_normalize(simd_cross(run, x)) * 0.022, v = x * 0.022
            mesh.addLoft([ring(high, u, v, sides: 4), ring(low, u, v, sides: 4)], color: SIMD3(0.25, 0.25, 0.28), dice: &dice)
        }

        // The keep, at the back: a hall with a tiled roof between two round towers.
        let hall: Float = 1.7, front: Float = -0.9, back: Float = -2.9, eaves: Float = 3.6, ridge: Float = 4.75
        let middle = SIMD3<Float>(0, eaves / 2, (front + back) / 2)
        let keep = [SIMD3<Float>(-hall, 0, back), SIMD3(hall, 0, back), SIMD3(hall, 0, front), SIMD3(-hall, 0, front)]
        for side in 0..<4 {
            bricks(keep[side], keep[(side + 1) % 4] - keep[side], y * eaves, inside: middle, color: stone * 1.03)
        }
        for end: Float in [-1, 1] {
            mesh.addFace([SIMD3(end * hall, eaves, back), SIMD3(end * hall, eaves, front), SIMD3(end * hall, ridge, middle.z)],
                         color: stone * 0.95, awayFrom: middle)
        }
        for slope: Float in [-1, 1] {            // back, then front
            let eave = SIMD3<Float>(-hall - 0.15, eaves - 0.08, middle.z + slope * (hall * 0.59 + 0.18))
            bricks(eave, x * (2 * hall + 0.3), SIMD3(-hall - 0.15, ridge, middle.z) - eave, inside: middle, color: roof,
                   course: 0.2, length: 0.3, variation: 0.13)
        }
        opening(SIMD3(0, 0, front), right: x, out: z, width: 0.62, height: 1.25, color: wood)
        for (across, level) in [(Float(-0.85), Float(0.9)), (0.85, 0.9), (-0.85, 2.3), (0, 2.3), (0.85, 2.3)] {
            opening(SIMD3(across, level, front), right: x, out: z, width: 0.28, height: 0.62, color: glass)
        }
        roundTower(SIMD2(-hall - 0.25, front), radius: 0.62, height: 4.5)
        roundTower(SIMD2(hall + 0.25, front), radius: 0.62, height: 4.5)

        // MARK: Trees

        var planted = 0
        while planted < 20 {
            let at = SIMD2(dice.roll(), dice.roll()) * Float(edge) * cell * 0.97
            let far = simd_reduce_max(simd_abs(at))
            if far < bank + 0.6 || (abs(at.x) < 1.5 && at.y > 0) { continue }
            conifer(ground(at), size: 0.9 + 0.3 * dice.roll())
            planted += 1
        }

        let model = BoundModel(mesh: mesh, spacing: 0.04)
        return DemoModel(name: "castle", model: model, isAnimated: false) { _ in [matrix_identity_float4x4] }
    }
}
