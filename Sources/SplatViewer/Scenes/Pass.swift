import Foundation
import simd

extension SceneDefaults {
    static let pass = "--lit --shadows --sky --clouds 0.35 --horizon-bands 3 --ambient 0.34 --ao 0.4 --fog 50 --fog-falloff 0.2 --fog-bands 5 --fog-color 0.80,0.86,0.93"
}

fileprivate extension SkinnedMesh {
    /// A crag: rock built up in strata over an outline on the ground (x and
    /// z, convex or nearly), each level the outline drawn `inset` towards its
    /// middle and knocked about by `rough`. The top is a flat cap of its own
    /// colour, good to stand things on.
    mutating func addCrag(outline: [SIMD2<Float>], levels: [(y: Float, inset: Float, color: SIMD3<Float>)], top: SIMD3<Float>,
                          rough: Float = 0.14, dice: inout Dice) {
        // Long edges are split, so that no face of the rock is very long.
        var points: [SIMD2<Float>] = []
        for (index, point) in outline.enumerated() {
            let next = outline[(index + 1) % outline.count]
            let pieces = max(Int((simd_distance(point, next) / 1.1).rounded()), 1)
            for piece in 0..<pieces { points.append(simd_mix(point, next, SIMD2(repeating: Float(piece) / Float(pieces)))) }
        }
        let middle = points.reduce(.zero, +) / Float(points.count)
        var rings: [[SIMD3<Float>]] = []
        for (index, level) in levels.enumerated() {
            let last = index == levels.count - 1, first = index == 0
            rings.append(points.map { point in
                let inward = simd_normalize(middle - point)
                let wobble = last ? rough * 0.35 : rough
                let at = point + inward * level.inset + SIMD2(dice.roll(), dice.roll()) * wobble
                return SIMD3(at.x, level.y + (first || last ? 0 : rough * 0.6 * dice.roll()), at.y)
            })
        }
        for (index, pair) in zip(rings, rings.dropFirst()).enumerated() {
            addLoft([pair.0, pair.1], color: levels[index + 1].color, caps: false, variation: 0.13, dice: &dice)
        }
        // The cap: a band round the edge, and a fan in the middle.
        guard let edge = rings.last, let height = levels.last?.y else { return }
        let centre = SIMD3(middle.x, height, middle.y), below = centre - SIMD3(0, 100, 0)
        let inner = edge.map { simd_mix($0, centre, SIMD3(repeating: 0.55)) }
        for index in edge.indices {
            let next = (index + 1) % edge.count
            addFace([edge[index], edge[next], inner[next], inner[index]], color: top, awayFrom: below, shade: 1 + 0.1 * dice.roll())
            addFace([inner[index], inner[next], centre], color: top, awayFrom: below, shade: 1 + 0.1 * dice.roll())
        }
    }

    /// A rope through `points`.
    mutating func addRope(_ points: [SIMD3<Float>], thick: Float = 0.018, color: SIMD3<Float>, dice: inout Dice, skin: Skin = rigid(0)) {
        for (from, to) in zip(points, points.dropFirst()) {
            let along = simd_normalize(to - from)
            let u = simd_normalize(simd_cross(along, abs(along.y) > 0.9 ? SIMD3(1, 0, 0) : SIMD3(0, 1, 0))), v = simd_cross(along, u)
            addLoft([ring(from, u * thick, v * thick, sides: 4), ring(to, u * thick, v * thick, sides: 4)], color: color, caps: false, dice: &dice, skin: skin)
        }
    }
}

/// A mountain pass: two cliffs either side of a gorge, and a rope bridge of
/// planks across it that sways in the wind, most in the middle. A stream
/// crosses the left cliff's top and falls down its face to a pool in the
/// gorge, where it foams; pines stand on the tops and the ledges, a cairn
/// and a signpost mark the bridgeheads, and the peak behind carries snow.
/// Fog lies in the bottom of the gorge (the scene's options ask for it).
extension LowPoly {
    static func pass() -> DemoModel {
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        // Bones: 0 stands still; 1 is the bridge's middle, 2 and 3 its quarters; 4 and 5 the foam.
        let boneCount = 6
        var mesh = SkinnedMesh()
        mesh.boneCount = boneCount
        var dice = Dice(211)
        let rock = SIMD3<Float>(0.52, 0.50, 0.50), warmRock = SIMD3<Float>(0.58, 0.52, 0.46), darkRock = SIMD3<Float>(0.36, 0.36, 0.40)
        let turf = SIMD3<Float>(0.45, 0.52, 0.30), snow = SIMD3<Float>(0.95, 0.97, 1.0), scree = SIMD3<Float>(0.60, 0.59, 0.58)
        let wood = SIMD3<Float>(0.50, 0.36, 0.23), rope = SIMD3<Float>(0.66, 0.56, 0.38), dirt = SIMD3<Float>(0.62, 0.52, 0.38)
        let below = SIMD3<Float>(0, -100, 0)
        let top: Float = 3.6            // the height of the cliffs where the bridge crosses
        let gap: Float = 1.5            // half the width of the gorge
        let bridgeZ: Float = 0.5

        // The two cliffs, in strata: darker at the foot, warmer bands higher up.
        func strata(from low: Float, to high: Float, lean: Float = 0.3) -> [(y: Float, inset: Float, color: SIMD3<Float>)] {
            let tall = high - low
            return [(low, -lean, darkRock), (low + tall * 0.22, -lean * 0.45, darkRock), (low + tall * 0.45, -lean * 0.2, rock),
                    (low + tall * 0.62, -lean * 0.25, warmRock), (low + tall * 0.82, -0.04, rock * 1.06), (high, 0, warmRock * 1.08)]
        }
        mesh.grain = 3
        mesh.addCrag(outline: [SIMD2(-1.6, -4.3), SIMD2(-1.42, -2.0), SIMD2(-gap, bridgeZ), SIMD2(-1.75, 2.6), SIMD2(-2.3, 4.2),
                               SIMD2(-5.2, 4.4), SIMD2(-5.7, 0), SIMD2(-5.3, -4.5)],
                     levels: strata(from: 0, to: top), top: turf, dice: &dice)
        mesh.addCrag(outline: [SIMD2(1.55, -4.3), SIMD2(1.42, -1.2), SIMD2(gap, bridgeZ), SIMD2(1.75, 1.8),
                               SIMD2(5.1, 2.7), SIMD2(5.6, 0), SIMD2(5.2, -4.5)],
                     levels: strata(from: 0, to: top), top: turf, dice: &dice)
        // Higher ground behind on both sides, and the peak on the left with snow on it.
        mesh.addCrag(outline: [SIMD2(-2.7, -4.4), SIMD2(-2.5, -2.9), SIMD2(-3.1, 0.6), SIMD2(-5.3, 1.3), SIMD2(-5.8, -4.5)],
                     levels: strata(from: top - 0.2, to: 5.1, lean: 0.15), top: snow, dice: &dice)
        mesh.addCrag(outline: [SIMD2(2.9, -4.4), SIMD2(2.6, -2.6), SIMD2(3.4, -1.5), SIMD2(5.3, -1.2), SIMD2(5.7, -4.5)],
                     levels: strata(from: top - 0.2, to: 4.6, lean: 0.15), top: turf * 0.95, dice: &dice)
        let peak = [SIMD2<Float>(-3.1, -4.3), SIMD2(-2.9, -2.6), SIMD2(-3.6, -1.3), SIMD2(-5.2, -1.2), SIMD2(-5.7, -2.8), SIMD2(-5.2, -4.4)]
        mesh.addCrag(outline: peak,
                     levels: [(4.9, -0.1, rock), (5.6, 0.25, rock), (6.3, 0.6, warmRock), (6.9, 0.95, snow), (7.5, 1.25, snow)],
                     top: snow, rough: 0.12, dice: &dice)
        mesh.grain = 1
        // Ledges on the gorge's walls, and boulders at the cliffs' edges.
        mesh.addCrag(outline: [SIMD2(-2.0, 1.9), SIMD2(-0.75, 2.2), SIMD2(-0.7, 3.2), SIMD2(-2.2, 3.8)],
                     levels: [(0, -0.2, darkRock), (1.0, -0.1, darkRock), (2.0, 0, rock)], top: turf * 0.9, rough: 0.08, dice: &dice)
        mesh.addCrag(outline: [SIMD2(1.9, -3.3), SIMD2(0.8, -3.1), SIMD2(0.75, -2.3), SIMD2(1.9, -2.0)],
                     levels: [(0, -0.2, darkRock), (1.3, -0.1, darkRock), (2.6, 0, rock)], top: turf * 0.9, rough: 0.08, dice: &dice)
        mesh.addCrag(outline: [SIMD2(1.5, 1.5), SIMD2(0.95, 2.3), SIMD2(1.5, 3.3), SIMD2(3.3, 3.7), SIMD2(3.7, 2.2)],
                     levels: [(0, -0.2, darkRock), (0.9, -0.1, darkRock), (1.8, 0, rock)], top: turf * 0.9, rough: 0.08, dice: &dice)
        for (at, size) in [(SIMD3<Float>(-2.0, top + 0.1, 2.3), Float(0.3)), (SIMD3(-3.4, top + 0.12, 1.3), 0.35), (SIMD3(2.2, top + 0.1, -0.9), 0.3),
                           (SIMD3(4.0, top + 0.1, 1.9), 0.36), (SIMD3(4.6, top + 0.08, -0.6), 0.25), (SIMD3(-4.6, top + 0.08, 3.4), 0.25),
                           (SIMD3(-2.9, 5.2, -1.0), 0.3), (SIMD3(3.6, 4.7, -3.4), 0.3)] {
            mesh.addRock(at: at, size: size, color: rock * 1.05, dice: &dice)
        }

        // The floor of the gorge, a stream along it, and rocks in the stream.
        mesh.grain = 3
        mesh.addFace([SIMD3(-2.4, 0.01, -4.6), SIMD3(5.8, 0.01, -4.6), SIMD3(5.8, 0.01, 4.8), SIMD3(-2.4, 0.01, 4.8)], color: darkRock * 0.9, awayFrom: below)
        mesh.grain = 1
        mesh.sheen = 0.8
        let water = SIMD3<Float>(0.30, 0.52, 0.66)
        var bank: [(SIMD3<Float>, SIMD3<Float>)] = []
        for step in 0...10 {
            let along = -4.6 + Float(step) * 0.94
            let wander = 0.3 * sin(along * 1.1) - 0.1
            bank.append((SIMD3(wander - 0.5, 0.03, along), SIMD3(wander + 0.5, 0.03, along)))
        }
        for (near, far) in zip(bank, bank.dropFirst()) {
            mesh.addFace([near.0, near.1, far.1, far.0], color: water, awayFrom: below, shade: 1 + 0.06 * dice.roll())
        }
        mesh.sheen = 0
        for _ in 0..<12 {
            mesh.addRock(at: SIMD3(1.0 * dice.roll(), 0.05, 4.2 * dice.roll()), size: 0.14 + 0.08 * abs(dice.roll()), color: darkRock * 1.2, dice: &dice)
        }

        // The stream on the left cliff's top, from the high ground to the lip.
        let fallZ: Float = -1.9, fallWide: Float = 0.42
        mesh.sheen = 0.8
        let course: [SIMD3<Float>] = [SIMD3(-3.0, top + 0.02, -0.4), SIMD3(-2.6, top + 0.02, -1.1), SIMD3(-2.1, top + 0.02, -1.7), SIMD3(-1.3, top + 0.02, fallZ)]
        for (from, to) in zip(course, course.dropFirst()) {
            let across = simd_normalize(simd_cross(y, to - from)) * fallWide
            mesh.addFace([from - across, from + across, to + across, to - across], color: water * 1.15, awayFrom: below, shade: 1 + 0.06 * dice.roll())
        }
        // The waterfall: pale ribbons that leave the lip, curve over and drop
        // to the pool; they shine like water and glow a little, as spray does.
        mesh.glow = 0.45
        let pool = SIMD3<Float>(-0.72, 0.04, fallZ)
        var profile: [SIMD3<Float>] = [SIMD3(-1.3, top + 0.02, fallZ), SIMD3(-1.08, top - 0.08, fallZ), SIMD3(-0.95, top - 0.4, fallZ)]
        for step in 1...8 { profile.append(SIMD3(-0.95 + 0.1 * Float(step) / 8, (top - 0.4) * (1 - Float(step) / 8) + 0.04, fallZ)) }
        let ribbons = 4
        for ribbon in 0..<ribbons {
            let near = z * (fallWide * (2 * Float(ribbon) / Float(ribbons) - 1)), far = z * (fallWide * (2 * Float(ribbon + 1) / Float(ribbons) - 1))
            // The middle ribbons stand a little proud of the outer ones.
            let proud = x * (ribbon == 0 || ribbon == ribbons - 1 ? 0 : 0.05)
            for (index, pair) in zip(profile, profile.dropFirst()).enumerated() {
                let out = index < 2 ? .zero : proud
                let pale = dice.roll() > 0.1
                mesh.addFace([pair.0 + near + out, pair.0 + far + out, pair.1 + far + out, pair.1 + near + out],
                             color: pale ? SIMD3(0.86, 0.93, 1.0) : SIMD3(0.66, 0.82, 0.96), awayFrom: SIMD3(-4, 2, fallZ), shade: 1 + 0.05 * dice.roll())
            }
        }
        mesh.glow = 0
        // The pool at its foot.
        mesh.addFace(ring(pool, x * 0.85, z * 1.0, sides: 10), color: water * 1.1, awayFrom: below)
        mesh.sheen = 0
        // Foam where it lands: two lots of white, which swell and sink in turn.
        mesh.glow = 0.6
        for index in 0..<9 {
            let angle = Float(index) * 0.7, far = 0.12 + 0.22 * abs(dice.roll())
            let at = pool + SIMD3(-0.08 + cos(angle) * far, 0.05, sin(angle) * far * 1.5)
            mesh.addBlob(center: at, radii: SIMD3(0.16, 0.11, 0.16) * (0.8 + 0.3 * abs(dice.roll())), color: SIMD3(0.97, 0.99, 1.0), detail: 0, jitter: 0.2,
                         variation: 0.03, dice: &dice, skin: rigid(4 + index % 2))
        }
        mesh.glow = 0

        // The bridge. Its planks hang in a shallow curve between posts on
        // either cliff; each point of it follows the bones of the two
        // stations it lies between (cliff, quarter, middle, quarter, cliff),
        // so the sway is greatest in the middle and nothing at the ends.
        let span = gap + 0.12, sag: Float = 0.34, deckWide: Float = 0.3
        func hang(_ along: Float) -> Float { top + 0.04 - sag * max(1 - (along / span) * (along / span), 0) }
        let stations: [UInt32] = [0, 2, 1, 3, 0]
        let hung: Skin = { point in
            let place = min(max((point.x + span) / (2 * span), 0), 1) * 4
            let index = min(Int(place), 3), share = place - Float(index)
            return (SIMD4(stations[index], stations[index + 1], 0, 0), SIMD4(1 - share, share, 0, 0))
        }
        let planks = 21
        for plank in 0..<planks where plank != 13 {             // one has gone
            let along = -span - 0.1 + (2 * span + 0.2) * Float(plank) / Float(planks - 1)
            let askew = plank == 6 ? 0.05 : 0.012 * dice.roll()
            mesh.addBox(center: SIMD3(along, hang(along) + askew, bridgeZ + 0.02 * dice.roll()), half: SIMD3(0.066, 0.02, deckWide),
                        color: wood * (1 + 0.16 * dice.roll()), dice: &dice, skin: hung)
        }
        let curve = (0...16).map { -span - 0.25 + (2 * span + 0.5) * Float($0) / 16 }
        for side: Float in [-1, 1] {
            let edge = bridgeZ + side * (deckWide - 0.03)
            // The rope the planks are tied to, the handrope above it, and the cords between.
            mesh.addRope(curve.map { SIMD3($0, hang($0) - 0.025, edge) }, color: rope * 0.85, dice: &dice, skin: hung)
            mesh.addRope(curve.map { SIMD3($0, hang($0) * 0.9 + top * 0.1 + 0.62, edge + side * 0.06) }, thick: 0.022, color: rope, dice: &dice, skin: hung)
            for cord in 1..<12 {
                let along = -span + 2 * span * Float(cord) / 12
                mesh.addRope([SIMD3(along, hang(along), edge), SIMD3(along, hang(along) * 0.9 + top * 0.1 + 0.62, edge + side * 0.06)], thick: 0.01,
                             color: rope * 0.9, dice: &dice, skin: hung)
            }
            // The posts on the cliffs that carry it all, each with a stay to the ground.
            for end: Float in [-1, 1] {
                let foot = SIMD3(end * (span + 0.25), top - 0.1, edge + side * 0.06)
                mesh.addLoft([ring(foot, x * 0.06, z * 0.06, sides: 6), ring(foot + y * 0.9, x * 0.05, z * 0.05, sides: 6)], color: wood * 0.8, dice: &dice)
                mesh.addRope([foot + y * 0.8, foot + SIMD3(end * 0.55, 0.1, side * 0.12)], thick: 0.012, color: rope * 0.9, dice: &dice)
            }
        }

        // A path worn from each bridgehead across the turf.
        func path(_ points: [SIMD3<Float>]) {
            for (from, to) in zip(points, points.dropFirst()) {
                let across = simd_normalize(simd_cross(y, to - from)) * 0.27
                mesh.addFace([from - across, from + across, to + across, to - across], color: dirt, awayFrom: below, shade: 1 + 0.08 * dice.roll())
            }
        }
        path([SIMD3(span, top + 0.012, bridgeZ), SIMD3(2.6, top + 0.012, bridgeZ + 0.1), SIMD3(3.6, top + 0.012, 1.1), SIMD3(4.6, top + 0.012, 1.3), SIMD3(5.4, top + 0.012, 1.0)])
        path([SIMD3(-span, top + 0.012, bridgeZ), SIMD3(-2.6, top + 0.012, bridgeZ + 0.2), SIMD3(-3.5, top + 0.012, 1.9), SIMD3(-4.5, top + 0.012, 2.5), SIMD3(-5.4, top + 0.012, 2.4)])

        // A cairn at the near bridgehead: flat stones piled up, smaller towards the top.
        let cairn = SIMD3<Float>(2.25, top, 1.35)
        var height: Float = 0
        for (index, size) in [Float(0.3), 0.25, 0.21, 0.16, 0.12, 0.08].enumerated() {
            let thick = size * 0.42
            mesh.addBlob(center: cairn + SIMD3(0.03 * dice.roll(), height + thick * 0.8, 0.03 * dice.roll()), radii: SIMD3(size, thick, size * 0.9),
                         color: (index % 2 == 0 ? scree : rock) * (1 + 0.08 * dice.roll()), detail: 0, jitter: 0.16, variation: 0.1, dice: &dice)
            height += thick * 1.55
        }
        // A signpost at the far one: two boards, pointing each way along the path.
        let sign = SIMD3<Float>(-2.3, top, -0.25)
        mesh.addLoft([ring(sign, x * 0.045, z * 0.045, sides: 6), ring(sign + y * 1.25, x * 0.04, z * 0.04, sides: 6)], color: wood * 0.75, dice: &dice)
        for (high, way) in [(Float(1.05), Float(1)), (0.78, -1)] {
            let from = sign + SIMD3(-way * 0.12, high, 0.05), tip = from + x * way * 0.62
            for face: Float in [0, 0.03] {
                mesh.addFace([from - y * 0.09 + z * face, tip - x * way * 0.14 - y * 0.09 + z * face, tip + z * face, tip - x * way * 0.14 + y * 0.09 + z * face,
                              from + y * 0.09 + z * face], color: wood * 1.2, awayFrom: from - z * (face == 0 ? -1 : 1))
            }
        }

        // Pines on the tops and the ledges.
        for (at, tall) in [(SIMD3<Float>(-3.3, top, 3.1), Float(1.9)), (SIMD3(-4.5, top, 3.6), 1.5), (SIMD3(-2.4, top, -0.9), 1.3), (SIMD3(-4.7, top, 1.9), 1.7),
                           (SIMD3(3.4, top, 1.6), 2.0), (SIMD3(4.7, top, 1.9), 1.5), (SIMD3(4.6, top, 0.2), 1.7), (SIMD3(2.5, top, -1.7), 1.4),
                           (SIMD3(4.3, 4.6, -2.3), 1.8), (SIMD3(3.5, 4.6, -3.5), 1.4), (SIMD3(5.0, 4.6, -3.6), 1.5),
                           (SIMD3(-4.3, 5.1, 0.6), 1.3), (SIMD3(-3.4, 5.1, -0.9), 1.1),
                           (SIMD3(-1.5, 2.0, 2.9), 1.3), (SIMD3(1.35, 2.6, -2.7), 1.2), (SIMD3(2.3, 1.8, 2.9), 1.3)] {
            mesh.addConifer(at: at - y * 0.05, tall: tall * (1 + 0.08 * dice.roll()), color: SIMD3(0.15, 0.36, 0.24) * (1 + 0.12 * dice.roll()), dice: &dice)
        }

        var model = BoundModel(mesh: mesh, spacing: LowPoly.spacing)
        model.doubleSided = true        // the waterfall's ribbons and the signboards are sheets
        model.framing = (SIMD3(0, 3.7, 0.2), 4.7)     // its foot, where the fog is thickest, a little under the gorge
        let deck = SIMD3<Float>(0, top + 0.04 - sag, bridgeZ)
        return DemoModel(name: "pass", model: model, isAnimated: true, pose: { time in
            var bones = [simd_float4x4](repeating: matrix_identity_float4x4, count: boneCount)
            guard let time else { return bones }
            // The wind pushes the bridge downstream and lets it back; the
            // quarters follow the middle a moment late, and the deck rolls
            // as it goes, as a thing hung from its ends does.
            func sway(_ t: Float) -> Float { 0.15 * sin(t * 1.5) + 0.05 * sin(t * 3.4 + 1) }
            func station(_ along: Float, _ amount: Float, lag: Float, twist: Float) -> simd_float4x4 {
                let push = amount * sway(time - lag) + twist * 0.035 * sin(time * 2.6)
                let at = SIMD3(along, deck.y + 0.3, bridgeZ)
                return .translation(z * push + y * (0.25 * abs(push))) * .turn(-push * 2.2, about: x, through: at)
            }
            bones[1] = station(0, 1, lag: 0, twist: 0)
            bones[2] = station(-span / 2, 0.72, lag: 0.25, twist: 1)
            bones[3] = station(span / 2, 0.72, lag: 0.25, twist: -1)
            // The foam swells and sinks, the two lots in turn.
            for lot in 0..<2 {
                let swell = 1 + 0.28 * sin(time * 5.5 + Float(lot) * .pi)
                bones[4 + lot] = .translation(pool) * .scale(SIMD3(1 + 0.5 * (swell - 1), swell, 1 + 0.5 * (swell - 1))) * .translation(-pool)
            }
            return bones
        })
    }
}
