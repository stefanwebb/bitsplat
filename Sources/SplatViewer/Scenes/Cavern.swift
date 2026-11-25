import Foundation
import simd

extension SceneDefaults {
    static let cavern = "--lit --sun 0 --ambient 0.1 --glass-below 0.6 --ao 0.5 --bloom 0.7 --bloom-threshold 0.55 --fog 0.12 --fog-falloff 0.6 --fog-color 0.02,0.03,0.07"
}

/// A crystal cavern, cut away to see in: a floor of rough rock that dips to a
/// pool, a wall that curves over into a roof hung with stalactites, and
/// clusters of tall crystals of glass in cyan, violet and pink. The crystals
/// light the cave, each cluster a lamp that swells and fades slowly; glowing
/// mushrooms grow by the water, and their spores drift on bones.
extension LowPoly {
    static func cavern() -> DemoModel {
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        let drifts = 3
        var mesh = SkinnedMesh()
        mesh.boneCount = 1 + drifts
        var dice = Dice(151)
        let rock = SIMD3<Float>(0.40, 0.37, 0.44), wet = SIMD3<Float>(0.22, 0.24, 0.30)
        let pool = SIMD3<Float>(1.0, 0, 1.1), level: Float = -0.12
        // Where the camera looks from: the cave is open on that side.
        let open = simd_normalize(SIMD3<Float>(0.565, 0, 0.825))

        // How the ground lies: bumps, a rise towards the back wall, a basin for the pool.
        func bumps(_ a: Float, _ b: Float) -> Float {
            0.5 * sin(1.7 * a + 0.3) * cos(1.3 * b - 0.8) + 0.3 * sin(3.1 * a - 1.1 + b) + 0.2 * cos(4.3 * b + 0.5 - 0.7 * a)
        }
        func smooth(_ from: Float, _ to: Float, _ value: Float) -> Float {
            let t = min(max((value - from) / (to - from), 0), 1)
            return t * t * (3 - 2 * t)
        }
        func ground(_ px: Float, _ pz: Float) -> Float {
            let reach = sqrt(px * px + pz * pz)
            let behind = reach > 1e-3 ? smooth(-0.2, 0.6, -(px * open.x + pz * open.z) / reach) : 0
            let basin = simd_length_squared(SIMD2(px - pool.x, pz - pool.z))
            return 0.06 + 0.08 * bumps(px, pz) + 0.7 * smooth(1.8, 3.5, reach) * behind - 0.62 * exp(-basin / 0.95)
        }
        func onGround(_ px: Float, _ pz: Float) -> SIMD3<Float> { SIMD3(px, ground(px, pz), pz) }

        // The floor: rings of facets round the middle, wet and dark towards the pool, and the cut edge below.
        let rings = 13, spokes = 34, edge: Float = 3.6
        func floor(_ ringIndex: Int, _ spoke: Int) -> SIMD3<Float> {
            let reach = edge * Float(ringIndex) / Float(rings - 1)
            let angle = (Float(spoke % spokes) + (ringIndex % 2 == 0 ? 0 : 0.5)) / Float(spokes) * 2 * .pi
            return onGround(reach * cos(angle), reach * sin(angle))
        }
        mesh.grain = 1.6
        for ringIndex in 0..<(rings - 1) {
            for spoke in 0..<spokes {
                let a = floor(ringIndex, spoke), b = floor(ringIndex, spoke + 1), c = floor(ringIndex + 1, spoke), d = floor(ringIndex + 1, spoke + 1)
                for corners in ringIndex % 2 == 0 ? [[a, b, c], [b, d, c]] : [[a, b, d], [a, d, c]] {
                    let centre = (corners[0] + corners[1] + corners[2]) / 3
                    let damp = smooth(0.25, -0.1, centre.y)
                    mesh.addFace(corners, color: simd_mix(rock, wet, SIMD3(repeating: damp)), awayFrom: SIMD3(0, -100, 0), shade: 1 + 0.1 * dice.roll())
                }
            }
        }
        mesh.grain = 2.5
        for spoke in 0..<spokes {
            let a = floor(rings - 1, spoke), b = floor(rings - 1, spoke + 1)
            mesh.addFace([a, b, SIMD3(b.x, -0.9, b.z), SIMD3(a.x, -0.9, a.z)], color: rock * 0.55, awayFrom: SIMD3(0, -0.5, 0), shade: 1 + 0.1 * dice.roll())
        }

        // The wall: a shell round the back that leans in to make a roof,
        // highest opposite the camera, with an outer skin and a rim between.
        let around = 26, upward = 9
        let facing = atan2(open.z, open.x)
        func shell(_ i: Int, _ j: Int, outer: Bool = false) -> SIMD3<Float> {
            let u = Float(i) / Float(around), v = Float(j) / Float(upward)
            let angle = facing + 1.3 + u * (2 * .pi - 2.6)
            let top = 0.5 + 0.72 * pow(sin(.pi * u), 0.8)
            let lift = -0.22 + (top + 0.22) * v
            let reach = 3.45 + 0.3 * bumps(angle * 3, lift * 4) + 0.12 * bumps(angle * 7 + 2, lift * 9) + (outer ? 0.5 : 0)
            return SIMD3(reach * cos(lift) * cos(angle), (reach - 0.25) * sin(lift) * 0.95, reach * cos(lift) * sin(angle))
        }
        for i in 0..<around {
            for j in 0..<upward {
                let a = shell(i, j), b = shell(i + 1, j), c = shell(i, j + 1), d = shell(i + 1, j + 1)
                mesh.grain = 1.6
                for corners in (i + j) % 2 == 0 ? [[a, b, c], [b, d, c]] : [[a, b, d], [a, d, c]] {
                    let centre = (corners[0] + corners[1] + corners[2]) / 3
                    mesh.addFace(corners, color: rock * 0.92, awayFrom: centre * 2, shade: 1 + 0.12 * dice.roll())
                }
                mesh.grain = 4
                mesh.addFace([shell(i, j, outer: true), shell(i + 1, j, outer: true), shell(i + 1, j + 1, outer: true), shell(i, j + 1, outer: true)],
                             color: rock * 0.5, awayFrom: SIMD3(0, 1, 0), shade: 1 + 0.1 * dice.roll())
            }
        }
        mesh.grain = 2.5
        for i in 0..<around {       // the rim along the top
            let inside = (shell(i, upward - 1) + shell(i + 1, upward - 1, outer: true)) / 2
            mesh.addFace([shell(i, upward), shell(i + 1, upward), shell(i + 1, upward, outer: true), shell(i, upward, outer: true)],
                         color: rock * 0.6, awayFrom: inside, shade: 1 + 0.1 * dice.roll())
        }
        for j in 0..<upward {       // and down each cut end
            for (i, next) in [(0, 1), (around, around - 1)] {
                let inside = (shell(next, j) + shell(next, j + 1, outer: true)) / 2
                mesh.addFace([shell(i, j), shell(i, j + 1), shell(i, j + 1, outer: true), shell(i, j, outer: true)],
                             color: rock * 0.6, awayFrom: inside, shade: 1 + 0.1 * dice.roll())
            }
        }
        mesh.grain = 1

        // The pool: still, dark water in the basin.
        mesh.sheen = 0.8
        mesh.glow = 0.25
        mesh.addFace(ring(pool + y * level, x * 1.75, z * 1.75, sides: 18), color: SIMD3(0.06, 0.22, 0.30), awayFrom: SIMD3(0, -100, 0))
        mesh.sheen = 0
        mesh.glow = 0

        // Stalagmites on the floor, stalactites from the roof, two grown into columns, and boulders.
        func spike(_ root: SIMD3<Float>, _ tip: SIMD3<Float>, wide: Float) {
            let lean = SIMD3(0.04 * dice.roll(), 0, 0.04 * dice.roll())
            mesh.addLoft([ring(root, x * wide, z * wide, sides: 6, phase: dice.roll()), ring(simd_mix(root, tip, SIMD3(repeating: 0.4)) + lean, x * wide * 0.55, z * wide * 0.55, sides: 6),
                          ring(simd_mix(root, tip, SIMD3(repeating: 0.78)) - lean, x * wide * 0.22, z * wide * 0.22, sides: 6), ring(tip, .zero, .zero, sides: 6)],
                         color: rock * 1.1, caps: false, variation: 0.12, dice: &dice)
        }
        mesh.grain = 1.3
        for (px, pz, tall) in [(Float(-2.3), Float(-0.6), Float(0.9)), (-2.0, -1.0, 0.5), (-0.4, -2.4, 1.1), (0.1, -2.7, 0.6), (1.3, -2.6, 0.8),
                               (-2.7, 0.9, 0.7), (-1.1, 0.3, 0.35), (-0.3, 1.9, 0.3), (2.6, -1.0, 0.75), (2.9, -0.4, 0.4), (-1.7, 2.3, 0.5), (0.3, -1.2, 0.3)] {
            let root = onGround(px, pz)
            spike(root - y * 0.1, root + y * tall, wide: 0.12 + tall * 0.14)
        }
        for (u, v, long) in [(Float(0.5), Float(0.95), Float(0.9)), (0.42, 0.85, 0.6), (0.58, 0.88, 0.7), (0.35, 0.95, 0.5), (0.65, 0.97, 0.8),
                             (0.5, 0.72, 0.5), (0.28, 0.82, 0.45), (0.72, 0.8, 0.55), (0.45, 1.0, 0.4), (0.57, 0.99, 0.35), (0.2, 0.92, 0.4), (0.8, 0.93, 0.5)] {
            let root = shell(Int(u * Float(around)), Int(v * Float(upward)))
            spike(root + y * 0.15, root - y * long, wide: 0.1 + long * 0.13)
        }
        for (u, v) in [(Float(0.3), Float(0.8)), (0.73, 0.82)] {      // floor to roof
            let top = shell(Int(u * Float(around)), Int(v * Float(upward))) + y * 0.15
            let root = onGround(top.x, top.z) - y * 0.1
            let part = { (share: Float) in simd_mix(root, top, SIMD3(repeating: share)) }
            mesh.addLoft([ring(root, x * 0.34, z * 0.34, sides: 7), ring(part(0.3), x * 0.15, z * 0.15, sides: 7, phase: 0.3),
                          ring(part(0.62), x * 0.12, z * 0.12, sides: 7), ring(top, x * 0.36, z * 0.36, sides: 7, phase: 0.3)],
                         color: rock * 1.1, caps: false, variation: 0.12, dice: &dice)
        }
        for (px, pz, size) in [(Float(-0.9), Float(-1.9), Float(0.3)), (2.4, 0.1, 0.22), (-2.4, 1.6, 0.26), (-0.2, 2.9, 0.2), (2.9, 1.3, 0.18), (0.6, -0.4, 0.14)] {
            mesh.addRock(at: onGround(px, pz) + y * size * 0.3, size: size, color: rock * 1.05, dice: &dice)
        }
        mesh.grain = 1

        // The crystals: clusters of six-sided shards of glass, each cluster a lamp.
        let cyan = SIMD3<Float>(0.30, 0.90, 1.0), violet = SIMD3<Float>(0.62, 0.38, 1.0), pink = SIMD3<Float>(1.0, 0.40, 0.75)
        var lights: [(at: SIMD3<Float>, color: SIMD3<Float>, range: Float)] = []
        func crystals(_ px: Float, _ pz: Float, tall: Float, count: Int, color: SIMD3<Float>, lit: Bool = true) {
            let foot = onGround(px, pz)
            mesh.addRock(at: foot + y * 0.03, size: tall * 0.22, color: rock * 0.8, dice: &dice)
            mesh.opacity = 0.5
            mesh.glow = 0.65
            for shard in 0..<count {
                // The first stands tall in the middle; the rest lean out round it, shorter.
                let turn = Float(shard) * 2.4 + dice.roll(), out = shard == 0 ? Float(0.08) : 0.3 + 0.25 * abs(dice.roll())
                let along = simd_normalize(SIMD3(cos(turn) * out, 1, sin(turn) * out))
                let long = tall * (shard == 0 ? 1 : 0.4 + 0.35 * abs(dice.roll())), wide = long * 0.09 + 0.025
                let u = simd_normalize(simd_cross(along, x)), v = simd_cross(along, u)
                let root = foot + SIMD3(cos(turn), 0, sin(turn)) * (shard == 0 ? 0 : tall * 0.12) - y * 0.05
                mesh.addLoft([ring(root, u * wide * 0.8, v * wide * 0.8, sides: 6), ring(root + along * long * 0.8, u * wide, v * wide, sides: 6),
                              ring(root + along * long, .zero, .zero, sides: 6)],
                             color: color * (0.9 + 0.12 * dice.roll()), caps: false, variation: 0.14, dice: &dice)
            }
            mesh.opacity = 1
            mesh.glow = 0
            if lit { lights.append((foot + y * tall * 0.45, color, 2.2 + tall * 1.6)) }
        }
        crystals(-1.5, -1.3, tall: 2.1, count: 9, color: cyan)
        crystals(1.9, -1.5, tall: 1.6, count: 7, color: violet)
        crystals(-2.3, 1.2, tall: 1.4, count: 6, color: pink)
        crystals(2.7, 0.9, tall: 1.0, count: 5, color: cyan)
        crystals(0.2, -2.2, tall: 0.9, count: 5, color: pink)
        crystals(-0.6, 2.4, tall: 0.55, count: 4, color: violet)
        crystals(-0.7, -0.6, tall: 0.4, count: 4, color: violet, lit: false)
        crystals(1.2, -0.5, tall: 0.35, count: 3, color: cyan, lit: false)

        // Mushrooms that glow, in clumps by the water and under the wall.
        let caps: [SIMD3<Float>] = [SIMD3(0.40, 1.0, 0.72), SIMD3(0.50, 0.80, 1.0)]
        var clumps: [SIMD3<Float>] = []
        for (index, (px, pz)) in [(Float(-0.15), Float(0.75)), (0.5, 2.25), (2.2, 1.9), (-1.9, 0.2), (1.0, -1.5), (-1.3, 1.6)].enumerated() {
            clumps.append(onGround(px, pz) + y * 0.2)
            for _ in 0..<5 {
                let at = onGround(px + 0.22 * dice.roll(), pz + 0.22 * dice.roll()) - y * 0.02
                let tall = 0.1 + 0.08 * abs(dice.roll()), wide = 0.05 + 0.035 * abs(dice.roll())
                mesh.addLoft([ring(at, x * 0.016, z * 0.016, sides: 5), ring(at + y * tall, x * 0.012, z * 0.012, sides: 5)],
                             color: SIMD3(0.75, 0.80, 0.72), caps: false, dice: &dice)
                mesh.glow = 0.9
                mesh.smoothing = 1.0
                mesh.addLoft([ring(at + y * tall, x * wide, z * wide, sides: 7), ring(at + y * (tall + wide * 0.45), x * wide * 0.75, z * wide * 0.75, sides: 7),
                              ring(at + y * (tall + wide * 0.75), x * wide * 0.2, z * wide * 0.2, sides: 7)], color: caps[index % 2], variation: 0.1, dice: &dice)
                mesh.smoothing = 0
                mesh.glow = 0
            }
        }
        // Their spores: motes of light in the air over each clump, drifting.
        mesh.glow = 1
        for (index, clump) in clumps.enumerated() {
            for _ in 0..<7 {
                let at = clump + SIMD3(0.4 * dice.roll(), 0.15 + 0.5 * abs(dice.roll()), 0.4 * dice.roll())
                mesh.addBlob(center: at, radii: SIMD3(repeating: 0.012), color: simd_mix(caps[index % 2], SIMD3(1, 1, 1), SIMD3(repeating: 0.4)),
                             detail: 0, dice: &dice, skin: rigid(1 + index % drifts))
            }
        }
        mesh.glow = 0

        var model = BoundModel(mesh: mesh, spacing: LowPoly.spacing)
        model.framing = (SIMD3(0, 1.2, 0), 4.3)
        var demo = DemoModel(name: "cavern", model: model, isAnimated: true, pose: { time in
            var bones = [simd_float4x4](repeating: matrix_identity_float4x4, count: 1 + drifts)
            guard let time else { return bones }
            for index in 0..<drifts {
                // Each lot of spores rises and sinks and wanders at its own pace.
                let t = time * (0.5 + 0.13 * Float(index)) + Float(index) * 2.1
                bones[1 + index] = .translation(SIMD3(0.07 * sin(t * 0.7 + 1), 0.12 * sin(t), 0.07 * cos(t * 0.9)))
            }
            return bones
        })
        demo.lamps = { time in
            var lamps: [Lamp] = []
            for (index, light) in lights.enumerated() {
                // Each cluster swells and fades slowly, out of step with the others.
                let pulse = time.map { 1 + 0.32 * sin($0 * 0.9 + Float(index) * 1.7) } ?? 1
                lamps.append(Lamp(kind: .point, position: light.at, color: light.color * 1.5 * pulse, range: light.range, absolute: true))
            }
            for (index, clump) in clumps.enumerated() {
                lamps.append(Lamp(kind: .point, position: clump + SIMD3(0, 0.1, 0), color: caps[index % 2] * 0.5, range: 1.1, absolute: true))
            }
            return lamps
        }
        return demo
    }
}
