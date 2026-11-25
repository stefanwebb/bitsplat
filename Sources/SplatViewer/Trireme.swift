import Foundation
import simd

extension LowPoly {
    /// A trireme under oars on a rolling sea. The ship is a model file
    /// ("Trireme Warship" by Polyfork, CC BY 4.0; see Assets/CREDITS.md) read
    /// as a mesh, each of its named parts a bone: the hull rides the swell,
    /// the three banks of oars row, and the sail stirs. The sea is generated:
    /// a grid of flat faces whose rows each rise and fall on a bone, so a
    /// swell runs along it near the ship; beyond, still water runs out to a
    /// hazy horizon, and far-off clouds drift in a blue sky.
    static func trireme() -> DemoModel? {
        let size: Float = 0.16                              // the file's ship is 37 units long
        guard let url = Bundle.module.url(forResource: "trireme-warship", withExtension: "glb", subdirectory: "Assets"),
              let ship = try? GLBScene(contentsOf: url, scale: size) else { return nil }
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        let waterline: Float = 0.95                         // in the file's units: where the oar blades reach down to
        let level = waterline * size

        // The sea around it. Bones: the ship's parts, then one that stays
        // put, then one for each row of the near sea's corners. The swell
        // dies away towards the edge of the near sea, where the far sea,
        // which does not move, takes over.
        var mesh = ship.mesh
        var dice = Dice(61)
        let half: Float = 4.5, cell: Float = 0.5, rows = Int((2 * half / cell).rounded())
        let still = ship.nodes.count, firstRow = still + 1, firstCloud = firstRow + rows + 1
        let afloat: Skin = { point in
            let row = min(max(Int(((point.z + half) / cell).rounded()), 0), rows)
            let lively = simd_smoothstep(half, half - 1.5, max(abs(point.x), abs(point.z)))
            return (SIMD4(UInt32(firstRow + row), UInt32(still), 0, 0), SIMD4(lively, 1 - lively, 0, 0))
        }
        let sky = SIMD3<Float>(0.47, 0.70, 0.92)
        let deep = SIMD3<Float>(0.12, 0.36, 0.56), shallow = SIMD3<Float>(0.20, 0.50, 0.66), below = SIMD3<Float>(0, -100, 0)
        // Far water pales towards the sky, so the sea has no hard edge.
        func water(at point: SIMD3<Float>) -> SIMD3<Float> {
            let color = simd_mix(deep, shallow, SIMD3(repeating: 0.5 + 0.5 * dice.roll()))
            let haze = 0.9 * simd_smoothstep(Float(7), Float(33), simd_length(point))
            return simd_mix(color, simd_mix(sky, shallow, SIMD3(repeating: 0.2)), SIMD3(repeating: haze))
        }
        func lay(_ quad: [SIMD3<Float>], flip: Bool, skin: @escaping Skin) {
            for triangle in flip ? [[0, 1, 3], [1, 2, 3]] : [[0, 1, 2], [0, 2, 3]] {
                let points = triangle.map { quad[$0] }
                mesh.addFace(points, color: water(at: (points[0] + points[1] + points[2]) / 3), awayFrom: below, skin: skin)
            }
        }
        var corners: [[SIMD3<Float>]] = []
        for j in 0...rows {
            corners.append((0...rows).map { i in
                let inside = i > 0 && i < rows ? 0.3 * cell * dice.roll() : 0
                return SIMD3(-half + Float(i) * cell + inside, level, -half + Float(j) * cell)
            })
        }
        for j in 0..<rows {
            for i in 0..<rows {
                lay([corners[j][i], corners[j][i + 1], corners[j + 1][i + 1], corners[j + 1][i]], flip: (i + j) % 2 == 1, skin: afloat)
            }
        }
        // The far sea: square rings, each twice the size of the one inside
        // it, with faces and splats that grow to match.
        var inner = half
        for ring in 0..<3 {
            let per = ring == 0 ? 6 : 3                     // faces along half the ring's inner side; finer next to the near sea
            let wide = inner / Float(per)
            mesh.grain = wide / 12 / 0.04
            for j in (-2 * per)..<(2 * per) {
                for i in (-2 * per)..<(2 * per) where max(i < 0 ? -i : i + 1, j < 0 ? -j : j + 1) > per {
                    let corner = SIMD3(Float(i) * wide, level, Float(j) * wide)
                    lay([corner, corner + x * wide, corner + x * wide + z * wide, corner + z * wide], flip: (i + j) % 2 != 0, skin: rigid(still))
                }
            }
            inner *= 2
        }

        // Clouds, far off and high: each a huddle of rounded puffs on a bone of its own.
        var clouds: [(SIMD3<Float>, Float)] = []
        for cloud in 0..<16 {
            let bearing = (Float(cloud) + 0.35 * dice.roll()) / 16 * 2 * .pi, far = 44 + 6 * dice.roll()
            clouds.append((SIMD3(sin(bearing) * far, 7 + 3.5 * dice.roll(), cos(bearing) * far), 6 + 2 * dice.roll()))
        }
        mesh.boneCount = firstCloud + clouds.count
        mesh.smoothing = 1.3
        mesh.grain = 8
        mesh.glow = 0.75                // hardly any dark side: clouds are lit through
        for (index, (at, big)) in clouds.enumerated() {
            let puffs = 4 + index % 2
            let across = simd_normalize(simd_cross(y, at))          // clouds lie side-on to the ship
            for puff in 0..<puffs {
                let along = (Float(puff) - Float(puffs - 1) / 2) * 0.42 * big
                let round = big * (0.42 - 0.07 * abs(Float(puff) - Float(puffs - 1) / 2) + 0.05 * dice.roll())
                let centre = at + across * along + y * round * 0.45 + simd_normalize(SIMD3(at.x, 0, at.z)) * 0.2 * big * dice.roll()
                mesh.addBlob(center: centre, radii: SIMD3(round, round * 0.6, round), color: simd_mix(SIMD3(0.97, 0.98, 1.0), sky, SIMD3(repeating: 0.3)),
                             jitter: 0.06, variation: 0.015, dice: &dice, skin: rigid(firstCloud + index))
            }
        }
        mesh.smoothing = 0
        mesh.grain = 1
        mesh.glow = 0

        // The oars: which side each is on, and where it comes in the stroke.
        var oars: [(node: Int, side: Float, lag: Float)] = []
        for (index, node) in ship.nodes.enumerated() {
            let words = node.name.split(separator: "-")
            guard words.count == 4, words[0] == "oars", let place = Float(words[3]) else { continue }
            let bank: Float = words[2] == "thranite" ? 0 : words[2] == "zygite" ? 0.45 : 0.9
            oars.append((index, words[1] == "port" ? 1 : -1, bank + 0.07 * place))
        }
        let sail = ship.index(named: "sail"), root = ship.nodes.firstIndex { $0.parent == nil } ?? 0
        let wave: Float = 1.1, pace: Float = 1.5            // the swell: radians per unit along the sea, and per second

        var model = BoundModel(mesh: mesh, spacing: 0.04, reach: 1.02)
        model.framing = (SIMD3(0, 1.1, 0), 4.4)             // the ship, not the whole sea
        var demo = DemoModel(name: "trireme", model: model, isAnimated: true) { time in
            var bones = [simd_float4x4](repeating: matrix_identity_float4x4, count: firstCloud + clouds.count)
            guard let time else { return bones }
            func swell(_ along: Float) -> Float {
                0.07 * sin(wave * along - pace * time) + 0.025 * sin(2.3 * wave * along - 1.7 * pace * time + 1)
            }
            for row in 0...rows { bones[firstRow + row] = .translation(y * swell(-half + Float(row) * cell)) }
            for cloud in clouds.indices {           // a slow drift to and fro, each at its own pace
                let drift = 2.5 * sin(time * (0.07 + 0.01 * Float(cloud)) + Float(cloud) * 1.7)
                bones[firstCloud + cloud] = .translation(x * drift)
            }

            // The ship rises with the water under it and tips along its slope, less than a cork would.
            var moved: [Int: simd_float4x4] = [:]
            let slope = (swell(1.2) - swell(-1.2)) / 2.4, pivot = SIMD3<Float>(0, waterline, 0)
            moved[root] = .translation(y * (0.6 * swell(0) / size)) * .turn(-0.6 * slope, about: x, through: pivot)
                * .turn(0.035 * sin(time * 0.9), about: z, through: pivot) * ship.nodes[root].local
            for oar in oars {
                let stroke = time * 2.6 - oar.lag
                // Pulled back through the water, lifted clear on the way forward.
                let sweep = simd_quatf(angle: oar.side * 0.3 * sin(stroke), axis: y)
                let lift = simd_quatf(angle: oar.side * (0.05 - 0.1 * cos(stroke)), axis: z)
                moved[oar.node] = ship.nodes[oar.node].local * simd_float4x4(sweep * lift)
            }
            if let sail {
                moved[sail] = ship.nodes[sail].local * simd_float4x4(simd_quatf(angle: 0.04 * sin(time * 0.9), axis: x))
            }
            bones.replaceSubrange(0..<still, with: ship.bones(moved))
            return bones
        }
        demo.sky = sky
        return demo
    }
}
