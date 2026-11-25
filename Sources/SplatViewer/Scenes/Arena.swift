import Foundation
import simd

extension SceneDefaults {
    static let arena = "--lit --sun 0 --ambient 0.1 --rim 0.4,1,0.5,0.2 --ao 0.4 --bloom 0.45 --bloom-threshold 0.5 --fog 0.35 --fog-falloff 0.6 --fog-color 0.24,0.05,0.02"
}

/// A boss arena over lava: a round stone platform ringed by broken pillars,
/// with a sigil cut in its floor, reached by a narrow bridge from a gate in
/// the rock. Round it lies a lake of lava that glows, with plates of dark
/// crust that drift on bones. Braziers burn on the platform, chains hang
/// from the dark above and between the pillars, and sparks rise and fall.
/// Orange lamps low over the lava light the stone from below.
extension LowPoly {
    static func arena() -> DemoModel {
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        let below = SIMD3<Float>(0, -100, 0)
        let plateBones = 8, flames = 4, chains = 3, sparkBones = 3
        let firstPlate = 1, firstFlame = firstPlate + plateBones, firstChain = firstFlame + flames, firstSpark = firstChain + chains
        let boneCount = firstSpark + sparkBones
        var mesh = SkinnedMesh()
        mesh.boneCount = boneCount
        var dice = Dice(666)
        let stone = SIMD3<Float>(0.36, 0.33, 0.35), darkStone = SIMD3<Float>(0.22, 0.20, 0.22), rock = SIMD3<Float>(0.17, 0.14, 0.15)
        let iron = SIMD3<Float>(0.13, 0.12, 0.13), sigil = SIMD3<Float>(0.08, 0.85, 0.80)
        let top: Float = 0.7, reach: Float = 2.7
        func around(_ angle: Float, _ radius: Float, _ height: Float = 0) -> SIMD3<Float> { SIMD3(cos(angle) * radius, height, sin(angle) * radius) }

        // The lava: a wide glowing sheet in cells with ragged corners, brighter
        // and darker in patches, coarse because there is so much of it. (One
        // great face out to the horizon would be cheaper, but its splats are so
        // big that they streak across the pixel-art view.)
        func corner(_ i: Int, _ j: Int) -> SIMD3<Float> {
            let a = sin(Float(i) * 12.9898 + Float(j) * 78.233) * 43758.5453, b = sin(Float(i) * 39.346 + Float(j) * 11.135) * 24634.6345
            return SIMD3(Float(i) + 0.6 * (a - a.rounded(.down) - 0.5), 0, Float(j) + 0.6 * (b - b.rounded(.down) - 0.5))
        }
        func heat(_ p: SIMD3<Float>) -> Float { sin(p.x * 0.55 + 1.3) * sin(p.z * 0.47 + 0.7) + 0.5 * sin((p.x + p.z) * 0.9 + 2) }
        let ember = SIMD3<Float>(0.50, 0.08, 0.02), molten = SIMD3<Float>(0.95, 0.30, 0.04), white = SIMD3<Float>(1.0, 0.56, 0.10)
        mesh.glow = 1
        let far = 18
        for i in -far..<far {
            for j in -far..<far {
                let centre = SIMD3(Float(i) + 0.5, 0, Float(j) + 0.5), out = simd_length(centre)
                guard out > 1.6, out < Float(far) else { continue }
                mesh.grain = out < 9 ? 5 : 7
                // Hotter close under the platform, cooler far out.
                let warmth = heat(centre) + 0.3 * dice.roll() + max(0, 0.9 - (out - reach) * 0.6) - out * 0.04
                let color = warmth > 0 ? simd_mix(molten, white, SIMD3(repeating: min(warmth, 1))) : simd_mix(molten, ember, SIMD3(repeating: min(-warmth, 1)))
                // It dims towards its far edge, into the dark.
                let dim = min(max((Float(far) - out) / 7, 0.12), 1)
                mesh.addFace([corner(i, j), corner(i + 1, j), corner(i + 1, j + 1), corner(i, j + 1)], color: color * dim, awayFrom: below)
            }
        }
        mesh.glow = 0
        mesh.grain = 1

        // Plates of crust on the lava, each with a bright seam round it; they drift on a few bones.
        var plateTurns: [Float] = []
        for bone in 0..<plateBones { plateTurns.append(Float(bone) * 2.4 + dice.roll()) }
        var laid = 0
        while laid < 34 {
            let angle = Float.pi * dice.roll(), out = 3.7 + 7.5 * abs(dice.roll())
            // None where the bridge and its landing stand.
            let at = around(angle, out)
            guard !(at.x > 2 && abs(at.z) < 2.2) else { continue }
            let size = 0.45 + 0.5 * abs(dice.roll()), sides = 6 + laid % 3, turn = dice.roll()
            var rim: [SIMD3<Float>] = []
            for side in 0..<sides {
                let around = (Float(side) + turn) / Float(sides) * 2 * .pi
                rim.append(at + SIMD3(cos(around) * size * (1 + 0.25 * dice.roll()), 0, sin(around) * size * (0.8 + 0.25 * dice.roll())))
            }
            let skin = rigid(firstPlate + laid % plateBones)
            mesh.glow = 1
            mesh.grain = 4
            mesh.addFace(rim.map { at + ($0 - at) * 1.14 + y * 0.012 }, color: SIMD3(1.0, 0.86, 0.36), awayFrom: below, skin: skin)
            mesh.glow = 0
            mesh.grain = 2.5
            mesh.addLoft([rim.map { $0 + y * 0.012 }, rim.map { at + ($0 - at) * 0.92 + y * 0.07 }], color: rock * (1 + 0.2 * dice.roll()), variation: 0.15, dice: &dice, skin: skin)
            mesh.grain = 1
            laid += 1
        }

        // The platform: a drum of dark stone standing in the lava, paved in rings.
        mesh.addLoft([ring(-y * 0.3, x * (reach + 0.12), z * (reach + 0.12), sides: 24), ring(y * (top - 0.14), x * (reach + 0.02), z * (reach + 0.02), sides: 24),
                      ring(y * (top - 0.14), x * (reach + 0.1), z * (reach + 0.1), sides: 24), ring(y * top, x * (reach + 0.1), z * (reach + 0.1), sides: 24)],
                     color: darkStone, caps: false, variation: 0.1, dice: &dice)
        mesh.grain = 1.3
        mesh.addFace(ring(y * (top + 0.004), x * 0.48, z * 0.48, sides: 12), color: stone * 1.1, awayFrom: below)
        for (index, (inner, outer, stones)) in [(Float(0.5), Float(1.1), 8), (1.12, 1.75, 12), (1.77, 2.3, 16), (2.32, reach + 0.06, 22)].enumerated() {
            for stone in 0..<stones {
                let shade = 1 + 0.13 * dice.roll(), gap = 0.012 / inner
                let from = (Float(stone) + 0.5 * Float(index)) / Float(stones) * 2 * .pi + gap, to = (Float(stone + 1) + 0.5 * Float(index)) / Float(stones) * 2 * .pi - gap
                let middle = (from + to) / 2
                for (a, b) in [(from, middle), (middle, to)] {
                    mesh.addFace([around(a, inner, top + 0.004), around(b, inner, top + 0.004), around(b, outer, top + 0.004), around(a, outer, top + 0.004)],
                                 color: index % 2 == 0 ? LowPoly.arenaStone : LowPoly.arenaStone * 0.86, awayFrom: below, shade: shade)
                }
            }
        }

        mesh.grain = 1

        // The sigil cut in the floor, glowing a cold green: two circles, a star
        // of five points between them, and runes round the outside.
        func stroke(_ from: SIMD3<Float>, _ to: SIMD3<Float>, _ wide: Float) {
            let across = simd_normalize(simd_cross(y, to - from)) * wide / 2
            mesh.addFace([from - across, to - across, to + across, from + across], color: sigil, awayFrom: below)
        }
        mesh.glow = 1
        let cut = top + 0.012
        for segment in 0..<30 {
            let from = Float(segment) / 30 * 2 * .pi, to = Float(segment + 1) / 30 * 2 * .pi
            mesh.addFace([around(from, 1.36, cut), around(to, 1.36, cut), around(to, 1.44, cut), around(from, 1.44, cut)], color: sigil, awayFrom: below)
            if segment % 2 == 0 {
                mesh.addFace([around(from, 0.36, cut), around(to + 0.21, 0.36, cut), around(to + 0.21, 0.42, cut), around(from, 0.42, cut)], color: sigil, awayFrom: below)
            }
        }
        for point in 0..<5 {
            let from = Float(point) / 5 * 2 * .pi + 0.3, to = Float(point + 2) / 5 * 2 * .pi + 0.3
            stroke(around(from, 1.36, cut), around(to, 1.36, cut), 0.06)
        }
        for rune in 0..<10 {
            let angle = Float(rune) / 10 * 2 * .pi + 0.1, out = around(angle, 1), across = around(angle + .pi / 2, 1)
            let at = around(angle, 1.9, cut)
            stroke(at - out * 0.13, at + out * 0.13, 0.04)
            switch rune % 3 {
            case 0: stroke(at + out * 0.13 - across * 0.09, at + out * 0.13 + across * 0.09, 0.04)
            case 1: stroke(at - across * 0.1 - out * 0.1, at + across * 0.1 + out * 0.06, 0.04)
            default:
                stroke(at + out * 0.13, at + across * 0.1, 0.04)
                stroke(at - out * 0.13, at + across * 0.1, 0.04)
            }
        }
        mesh.glow = 0

        // The pillars round the edge: four still whole, the rest broken off at all heights, their tops ragged.
        let heights: [Float] = [1.0, 0.55, 1.7, 3.2, 3.2, 3.2, 2.3, 3.2]
        var tops: [SIMD3<Float>] = []
        for (index, tall) in heights.enumerated() {
            let at = around((Float(index) + 0.5) / 8 * 2 * .pi, 2.3, top)
            let whole = tall > 3
            mesh.grain = 1.3
            mesh.addColumn(at: at, tall: tall, radius: 0.2, color: stone * 1.1, capital: whole, dice: &dice)
            mesh.grain = 1
            tops.append(at + y * (tall + 0.16))
            if !whole {
                mesh.addBlob(center: at + y * tall, radii: SIMD3(0.16, 0.12, 0.16), color: stone, detail: 0, jitter: 0.35, variation: 0.12, dice: &dice)
            }
        }
        // What fell from them: drums lying on the floor, and rubble.
        for (at, along, length) in [(SIMD3<Float>(1.2, top + 0.17, 1.55), simd_normalize(SIMD3<Float>(1, 0, -0.5)), Float(0.55)),
                                    (SIMD3(-0.4, top + 0.17, 2.05), simd_normalize(SIMD3(1, 0, 0.25)), 0.4),
                                    (SIMD3(1.5, top + 0.17, -1.75), simd_normalize(SIMD3(0.3, 0, 1)), 0.5)] {
            let across = simd_cross(y, along)
            mesh.smoothing = 1.0
            mesh.addLoft([ring(at, y * 0.17, across * 0.17, sides: 10), ring(at + along * length, y * 0.17, across * 0.17, sides: 10)],
                         color: stone * 1.05, variation: 0.07, dice: &dice)
            mesh.smoothing = 0
        }
        for _ in 0..<12 {
            let angle = Float.pi * dice.roll()
            mesh.addRock(at: around(angle, 1.9 + 0.6 * abs(dice.roll()), top + 0.04), size: 0.06 + 0.05 * abs(dice.roll()), color: stone * 0.9, dice: &dice)
        }

        // Braziers between the centre and the pillars: an iron bowl of coals on a stem, its flame on a bone of its own.
        var fires: [SIMD3<Float>] = [], flameRoots: [SIMD3<Float>] = []
        for index in 0..<flames {
            let at = around(Float(index) / 4 * 2 * .pi + 0.02, 1.9, top)
            mesh.addLoft([ring(at, x * 0.16, z * 0.16, sides: 6), ring(at + y * 0.06, x * 0.05, z * 0.05, sides: 6),
                          ring(at + y * 0.55, x * 0.04, z * 0.04, sides: 6)], color: iron * 1.5, dice: &dice)
            mesh.addLoft([ring(at + y * 0.55, x * 0.07, z * 0.07, sides: 8), ring(at + y * 0.72, x * 0.2, z * 0.2, sides: 8),
                          ring(at + y * 0.76, x * 0.22, z * 0.22, sides: 8)], color: iron * 1.7, caps: false, dice: &dice)
            mesh.glow = 1
            mesh.addBlob(center: at + y * 0.74, radii: SIMD3(0.17, 0.05, 0.17), color: SIMD3(1.0, 0.45, 0.1), detail: 0, jitter: 0.2, variation: 0.25, dice: &dice)
            mesh.glow = 0
            flameRoots.append(at + y * 0.76)
            fires.append(mesh.addFlame(root: at + y * 0.76, tall: 0.5, wide: 0.13, dice: &dice, skin: rigid(firstFlame + index)))
        }

        // Chains: slack between the whole pillars at the back, a broken end from
        // another, and three from the dark overhead, each with a hook, that sway.
        mesh.addChain(from: tops[3], to: tops[4], sag: 0.7, iron: iron, dice: &dice)
        mesh.addChain(from: tops[4], to: tops[5], sag: 0.9, iron: iron, dice: &dice)
        mesh.addChain(from: tops[7], to: tops[7] + SIMD3(-0.25, -1.5, 0.2), sag: 0, iron: iron, dice: &dice)
        mesh.addChain(from: tops[6] - y * 0.2, to: tops[6] + SIMD3(-0.3, -1.1, 0.25), sag: 0, iron: iron, dice: &dice)
        let hung: [(top: SIMD3<Float>, drop: Float)] = [(SIMD3(-0.9, 8.5, -0.9), 5.2), (SIMD3(0.7, 8.5, -1.3), 4.3), (SIMD3(-1.5, 8.5, 0.6), 5.7)]
        for (index, chain) in hung.enumerated() {
            let skin = rigid(firstChain + index), end = chain.top - y * chain.drop
            mesh.addChain(from: chain.top, to: end, sag: 0, iron: iron, dice: &dice, skin: skin)
            // The hook: a shank and a curl.
            mesh.addLoft([ring(end, x * 0.025, z * 0.025, sides: 4), ring(end - y * 0.2, x * 0.03, z * 0.025, sides: 4), ring(end + SIMD3(0.1, -0.3, 0), x * 0.025, z * 0.025, sides: 4),
                          ring(end + SIMD3(0.19, -0.2, 0), x * 0.02, z * 0.02, sides: 4), ring(end + SIMD3(0.2, -0.1, 0), .zero, .zero, sides: 4)],
                         color: iron * 1.6, dice: &dice, skin: skin)
        }

        // The bridge: slabs on two piers, kerb stones along its edges with gaps where some have gone.
        let landing: Float = 5.9
        var along = reach + 0.1
        while along < landing - 0.01 {
            let length: Float = 0.8
            mesh.addBox(center: SIMD3(along + length / 2, top - 0.13 + 0.012 * dice.roll(), 0), half: SIMD3(length / 2 - 0.012, 0.13, 0.46),
                        color: LowPoly.arenaStone * (0.9 + 0.1 * dice.roll()), dice: &dice)
            for side: Float in [-1, 1] where dice.roll() > -0.55 {
                mesh.addBox(center: SIMD3(along + length / 2, top + 0.06, side * 0.42), half: SIMD3(length / 2 - 0.05, 0.06, 0.06), color: stone * 0.95, dice: &dice)
            }
            along += length
        }
        for pier: Float in [3.8, 5.0] {
            mesh.addLoft([[SIMD3(pier - 0.3, -0.3, -0.42), SIMD3(pier + 0.3, -0.3, -0.42), SIMD3(pier + 0.3, -0.3, 0.42), SIMD3(pier - 0.3, -0.3, 0.42)],
                          [SIMD3(pier - 0.2, top - 0.26, -0.36), SIMD3(pier + 0.2, top - 0.26, -0.36), SIMD3(pier + 0.2, top - 0.26, 0.36), SIMD3(pier - 0.2, top - 0.26, 0.36)]],
                         color: darkStone, variation: 0.1, dice: &dice)
        }
        // Where it lands: a ledge of rock with a gate into the cliff.
        mesh.addBox(center: SIMD3(landing + 0.9, top - 0.2, 0), half: SIMD3(0.95, 0.2, 0.95), color: LowPoly.arenaStone * 0.85, dice: &dice)
        mesh.grain = 3.5
        mesh.addBlob(center: SIMD3(landing + 1.1, 0.0, 0), radii: SIMD3(1.5, 0.6, 1.5), color: rock, detail: 1, jitter: 0.2, variation: 0.14, dice: &dice)
        mesh.addBlob(center: SIMD3(landing + 2.5, 0.9, 0.1), radii: SIMD3(1.0, 1.9, 1.7), color: rock, detail: 1, jitter: 0.22, variation: 0.14, dice: &dice)
        mesh.addBlob(center: SIMD3(landing + 2.0, 0.5, -1.9), radii: SIMD3(0.9, 1.2, 1.0), color: rock * 0.9, detail: 1, jitter: 0.25, variation: 0.14, dice: &dice)
        mesh.grain = 1
        for side: Float in [-1, 1] {
            mesh.addBox(center: SIMD3(landing + 1.45, top + 0.9, side * 0.6), half: SIMD3(0.17, 0.9, 0.17), color: stone, dice: &dice)
        }
        mesh.addBox(center: SIMD3(landing + 1.45, top + 1.95, 0), half: SIMD3(0.22, 0.16, 0.9), color: stone * 1.08, dice: &dice)
        mesh.addBox(center: SIMD3(landing + 1.6, top + 0.9, 0), half: SIMD3(0.04, 0.9, 0.45), color: SIMD3(0.03, 0.02, 0.03), dice: &dice)

        // Spires of rock standing in the lava far off, behind and to the sides.
        mesh.grain = 4
        for index in 0..<16 {
            let angle = 1.9 + Float(index) * 0.27 + 0.1 * dice.roll(), out = 9.5 + 3.5 * abs(dice.roll())
            guard !(cos(angle) > 0.75 && abs(sin(angle) * out) < 4) else { continue }
            let at = around(angle, out, -0.2), wide = 0.7 + 0.5 * abs(dice.roll()), tall = 2.5 + 4.5 * abs(dice.roll())
            let lean = SIMD3(dice.roll(), 0, dice.roll()) * 0.5
            mesh.addLoft([ring(at, x * wide, z * wide, sides: 6, phase: dice.roll()), ring(at + y * tall * 0.45 + lean * 0.4, x * wide * 0.6, z * wide * 0.55, sides: 6, phase: dice.roll()),
                          ring(at + y * tall + lean, .zero, .zero, sides: 6)], color: rock * (1 + 0.2 * dice.roll()), caps: false, variation: 0.16, dice: &dice)
        }
        mesh.grain = 1

        // Sparks over the lava, on bones that carry them up and down.
        mesh.glow = 1
        for index in 0..<70 {
            let at = around(.pi * dice.roll(), 3.0 + 3.0 * abs(dice.roll()), 0.5 + 2.8 * abs(dice.roll()))
            mesh.addBlob(center: at, radii: SIMD3(repeating: 0.022), color: SIMD3(1.0, 0.7, 0.25), detail: 0, jitter: 0.3, dice: &dice, skin: rigid(firstSpark + index % sparkBones))
        }
        mesh.glow = 0

        var model = BoundModel(mesh: mesh, spacing: LowPoly.spacing)
        model.doubleSided = true        // the braziers' bowls are open shells
        model.framing = (SIMD3(1.5, 1.3, 0), 5.3)
        var demo = DemoModel(name: "arena", model: model, isAnimated: true, pose: { time in
            var bones = [simd_float4x4](repeating: matrix_identity_float4x4, count: boneCount)
            guard let time else { return bones }
            // The crust drifts round the platform and back, each group at its own pace.
            for plate in 0..<plateBones {
                let turn = plateTurns[plate]
                bones[firstPlate + plate] = .turn(0.11 * sin(time * (0.22 + 0.03 * Float(plate)) + turn), about: y, through: .zero)
                    * .translation(SIMD3(0.3 * sin(time * 0.17 + turn * 2), 0, 0.3 * cos(time * 0.13 + turn)))
            }
            for flame in 0..<flames { bones[firstFlame + flame] = Flame.bone(root: flameRoots[flame], time: time, seed: Float(flame)) }
            for (index, chain) in hung.enumerated() {
                bones[firstChain + index] = .turn(0.035 * sin(time * 0.9 + Float(index) * 2), about: z, through: chain.top)
                    * .turn(0.025 * sin(time * 0.7 + Float(index)), about: x, through: chain.top)
            }
            for spark in 0..<sparkBones {
                let t = time * (0.5 + 0.13 * Float(spark)) + Float(spark) * 2.1
                bones[firstSpark + spark] = .translation(SIMD3(0.25 * sin(t * 1.3), 0.7 * sin(t), 0.25 * cos(t * 1.1)))
            }
            return bones
        })
        demo.lamps = { time in
            // The lava's light: lamps low over it all round the platform and
            // under the bridge, breathing slowly; then the braziers and the sigil.
            var lamps: [Lamp] = []
            for index in 0..<7 {
                let breath = time.map { 1 + 0.12 * sin($0 * 0.8 + Float(index) * 1.9) } ?? 1
                lamps.append(Lamp(kind: .point, position: around(Float(index) / 7 * 2 * .pi + 0.45, 4.1, 0.3), color: SIMD3(1.0, 0.42, 0.1) * 1.7 * breath,
                                  range: 6.5, absolute: true))
            }
            for at in [SIMD3<Float>(4.8, 0.2, 1.5), SIMD3(4.8, 0.2, -1.5), SIMD3(7.2, 0.3, 2.4), SIMD3(7.2, 0.3, -2.4), SIMD3(-9, 0.5, -5), SIMD3(-3, 0.5, -10), SIMD3(-10, 0.5, 3)] {
                lamps.append(Lamp(kind: .point, position: at, color: SIMD3(1.0, 0.40, 0.1) * 1.5, range: at.x < -1 || at.z < -8 ? 9 : 5, absolute: true))
            }
            for (index, fire) in fires.enumerated() {
                lamps.append(Flame.lamp(at: fire + y * 0.1, strength: 2.0, range: 3.6, time: time, seed: Float(index)))
            }
            let pulse = time.map { 1 + 0.25 * sin($0 * 2.2) } ?? 1
            lamps.append(Lamp(kind: .point, position: SIMD3(0, top + 0.5, 0), color: sigil * 0.7 * pulse, range: 2.4, absolute: true))
            return lamps
        }
        return demo
    }

    /// The paving of the arena and its bridge.
    fileprivate static let arenaStone = SIMD3<Float>(0.40, 0.37, 0.38)
}

fileprivate extension SkinnedMesh {
    /// A chain from one point to another, hanging `sag` lower in the middle: links turned alternately.
    mutating func addChain(from: SIMD3<Float>, to: SIMD3<Float>, sag: Float, iron: SIMD3<Float>, dice: inout Dice, skin: Skin = rigid(0)) {
        let y = SIMD3<Float>(0, 1, 0)
        let count = max(Int((simd_distance(from, to) + sag) / 0.09), 2)
        func point(_ t: Float) -> SIMD3<Float> { simd_mix(from, to, SIMD3(repeating: t)) - y * sag * 4 * t * (1 - t) }
        for link in 0..<count {
            let a = point(Float(link) / Float(count)), b = point(Float(link + 1) / Float(count))
            let along = simd_normalize(b - a)
            let side = simd_normalize(simd_cross(along, abs(along.y) > 0.9 ? SIMD3(1, 0, 0) : y)), other = simd_cross(along, side)
            let flat = link % 2 == 0
            let centre = (a + b) / 2, reach = along * simd_distance(a, b) * 0.62
            addLoft([[centre - reach - side * (flat ? 0.03 : 0.01) - other * (flat ? 0.01 : 0.03), centre - reach + side * (flat ? 0.03 : 0.01) - other * (flat ? 0.01 : 0.03),
                      centre - reach + side * (flat ? 0.03 : 0.01) + other * (flat ? 0.01 : 0.03), centre - reach - side * (flat ? 0.03 : 0.01) + other * (flat ? 0.01 : 0.03)],
                     [centre + reach - side * (flat ? 0.03 : 0.01) - other * (flat ? 0.01 : 0.03), centre + reach + side * (flat ? 0.03 : 0.01) - other * (flat ? 0.01 : 0.03),
                      centre + reach + side * (flat ? 0.03 : 0.01) + other * (flat ? 0.01 : 0.03), centre + reach - side * (flat ? 0.03 : 0.01) + other * (flat ? 0.01 : 0.03)]],
                    color: iron * 1.6, variation: 0.15, dice: &dice, skin: skin)
        }
    }
}
