import Foundation
import simd

extension SceneDefaults {
    static let airship = "--lit --shadows --sky --clouds 0.6 --cloud-shadows 0.3 --ambient 0.5 --bounce 0.5"
}

fileprivate extension SkinnedMesh {
    /// Moves everything added since `start` (a count of `positions` taken before it was added).
    mutating func place(from start: Int, _ matrix: simd_float4x4) {
        for index in start..<positions.count {
            let moved = matrix * SIMD4(positions[index], 1)
            positions[index] = SIMD3(moved.x, moved.y, moved.z)
        }
    }

    /// A rod, a rope or a spar through `points`. Its faces are long and
    /// thin, which would be covered with far more splats than they need,
    /// so they are covered coarsely.
    mutating func addRod(_ points: [SIMD3<Float>], thick: Float, color: SIMD3<Float>, sides: Int = 4, caps: Bool = false,
                         dice: inout Dice, skin: Skin = rigid(0)) {
        let before = grain
        grain = before * 3
        defer { grain = before }
        for (from, to) in zip(points, points.dropFirst()) {
            let along = simd_normalize(to - from)
            let u = simd_normalize(simd_cross(along, abs(along.y) > 0.9 ? SIMD3(1, 0, 0) : SIMD3(0, 1, 0))), v = simd_cross(along, u)
            addLoft([ring(from, u * thick, v * thick, sides: sides), ring(to, u * thick, v * thick, sides: sides)], color: color, caps: caps,
                    dice: &dice, skin: skin)
        }
    }
}

/// The deck of an airship above a sea of cloud. A planked wooden hull with
/// railings hangs by struts and ropes under a striped envelope with tail
/// fins; a cabin at the stern carries the quarterdeck and the wheel, a
/// rudder swings behind it, and a propeller turns on an outrigger either
/// side. Pennants stream from the stern and the envelope; on deck are crates,
/// barrels, a hatch, lanterns and a brass telescope at the bow. Banks of cloud
/// drift past, and the ship pitches and rolls a very little.
extension LowPoly {
    static func airship() -> DemoModel {
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        // Bones: 0 is the ship; 1 and 2 its propellers, 3 the rudder, 4 the
        // wheel; then three to each pennant; then the cloud that stays
        // where it is, and the banks that drift.
        let propeller = 1, rudderBone = 3, wheelBone = 4, firstPennant = 5, pennants = 3, still = firstPennant + 3 * pennants
        let firstBank = still + 1, banks = 6
        let boneCount = firstBank + banks
        var mesh = SkinnedMesh()
        mesh.boneCount = boneCount
        var dice = Dice(419)
        let wood = SIMD3<Float>(0.55, 0.38, 0.23), darkWood = SIMD3<Float>(0.33, 0.22, 0.14), paleWood = SIMD3<Float>(0.70, 0.54, 0.34)
        let paint = SIMD3<Float>(0.15, 0.40, 0.44), cream = SIMD3<Float>(0.94, 0.89, 0.74), red = SIMD3<Float>(0.76, 0.22, 0.17)
        let brass = SIMD3<Float>(0.82, 0.62, 0.24), rope = SIMD3<Float>(0.68, 0.58, 0.40), iron = SIMD3<Float>(0.16, 0.15, 0.16)
        let below = SIMD3<Float>(0, -100, 0)

        // The hull, bow towards +x, its deck at height 0. Stations along it,
        // each with half its beam and its depth; between them it runs straight.
        let stations: [(at: Float, beam: Float, depth: Float)] = [(-3.0, 0.60, 0.62), (-2.3, 0.80, 0.90), (-1.0, 0.93, 1.05), (0.4, 0.93, 1.05),
                                                                  (1.6, 0.80, 0.95), (2.5, 0.52, 0.75), (3.1, 0.24, 0.50), (3.5, 0.03, 0.22)]
        func hull(_ at: Float) -> (beam: Float, depth: Float) {
            for (from, to) in zip(stations, stations.dropFirst()) where at <= to.at {
                let share = min(max((at - from.at) / (to.at - from.at), 0), 1)
                return (from.beam + (to.beam - from.beam) * share, from.depth + (to.depth - from.depth) * share)
            }
            return (stations[stations.count - 1].beam, stations[stations.count - 1].depth)
        }
        // A rib of the hull: from the starboard gunwale down round the keel and up to port.
        let strakes = 8
        func rib(_ at: Float) -> [SIMD3<Float>] {
            let (beam, depth) = hull(at)
            return (0...strakes).map { step in
                let angle = Float(step) / Float(strakes) * .pi
                return SIMD3(at, -depth * pow(sin(angle), 0.75), beam * cos(angle))
            }
        }
        // The planking, strake by strake: the top one painted, a pale one under it, the rest bare wood.
        mesh.grain = 1.3
        var cuts: [Float] = []
        for (from, to) in zip(stations, stations.dropFirst()) {
            let pieces = max(Int(((to.at - from.at) / 0.4).rounded()), 1)
            for piece in 0..<pieces { cuts.append(from.at + (to.at - from.at) * Float(piece) / Float(pieces)) }
        }
        cuts.append(stations[stations.count - 1].at)
        for (from, to) in zip(cuts, cuts.dropFirst()) {
            let near = rib(from), far = rib(to), inside = SIMD3((from + to) / 2, -0.2, 0)
            for strake in 0..<strakes {
                let fromTop = min(strake, strakes - 1 - strake)
                let color = fromTop == 0 ? paint : fromTop == 1 ? cream * 0.9 : (fromTop == 2 ? wood : wood * 0.82)
                mesh.addFace([near[strake], far[strake], far[strake + 1], near[strake + 1]], color: color, awayFrom: inside, shade: 1 + 0.1 * dice.roll())
            }
        }
        mesh.addFace(rib(stations[0].at), color: wood * 0.9, awayFrom: SIMD3(0, -0.3, 0))         // the transom
        mesh.grain = 1
        // The keel under it.
        mesh.grain = 3
        mesh.addBox(center: SIMD3(-0.2, -1.12, 0), half: SIMD3(2.3, 0.07, 0.035), color: darkWood, dice: &dice)

        // The deck: something dark under the planks, then the planks,
        // running fore and aft, each row as long as the hull is wide enough for it.
        mesh.grain = 3
        mesh.addFace(stations.map { SIMD3($0.at, -0.004, $0.beam) } + stations.reversed().map { SIMD3($0.at, -0.004, -$0.beam) }, color: darkWood * 0.7, awayFrom: below)
        mesh.grain = 1.3
        let plank: Float = 0.155
        for row in -6..<6 {
            let near = Float(row) * plank, outer = max(abs(near), abs(near + plank))
            // Where this row begins and ends.
            var from: Float = 10, to: Float = -10
            for step in 0...260 {
                let at = -3.0 + Float(step) * 0.025
                if hull(at).beam >= outer { (from, to) = (min(from, at), max(to, at)) }
            }
            var start = from
            while start < to - 0.02 {
                let end = min(start + 0.9 + 0.7 * abs(dice.roll()), to), shade = 1 + 0.13 * dice.roll()
                // A plank is laid as a row of short faces: one long thin one would be covered wastefully.
                let pieces = max(Int(((end - start) / 0.3).rounded()), 1)
                for piece in 0..<pieces {
                    let low = start + 0.007 + (end - start - 0.014) * Float(piece) / Float(pieces)
                    let high = start + 0.007 + (end - start - 0.014) * Float(piece + 1) / Float(pieces)
                    mesh.addFace([SIMD3(low, 0.004, near + 0.007), SIMD3(high, 0.004, near + 0.007),
                                  SIMD3(high, 0.004, near + plank - 0.007), SIMD3(low, 0.004, near + plank - 0.007)],
                                 color: paleWood, awayFrom: below, shade: shade)
                }
                start = end
            }
        }

        mesh.grain = 1
        // Round the deck: a low board, posts, and a rail along their tops; a rail across the stern too.
        let railHigh: Float = 0.5
        var posts: [Float] = []
        var at: Float = -3.0
        while at < 3.3 { posts.append(at); at += 0.42 }
        for side: Float in [-1, 1] {
            func edge(_ at: Float, _ high: Float) -> SIMD3<Float> { SIMD3(at, high, side * (hull(at).beam - 0.02)) }
            for (from, to) in zip(cuts, cuts.dropFirst()) {
                mesh.addFin([edge(from, 0), edge(to, 0), edge(to, 0.13), edge(from, 0.13)], color: paint * 1.1)
            }
            for post in posts {
                mesh.addBox(center: edge(post, railHigh / 2), half: SIMD3(0.022, railHigh / 2, 0.022), color: wood * 0.9, dice: &dice)
            }
            mesh.addRod(posts.map { edge($0, railHigh) } + [SIMD3(3.5, railHigh, 0)], thick: 0.028, color: darkWood * 1.2, dice: &dice)
        }
        mesh.addRod([SIMD3(-3.0, railHigh, -0.58), SIMD3(-3.0, railHigh, 0.58)], thick: 0.028, color: darkWood * 1.2, dice: &dice)
        // The stem post at the bow, and a bowsprit.
        mesh.addBox(center: SIMD3(3.5, 0.15, 0), half: SIMD3(0.04, 0.42, 0.04), color: darkWood, dice: &dice)
        mesh.addRod([SIMD3(3.3, 0.1, 0), SIMD3(4.5, 0.5, 0)], thick: 0.035, color: wood, sides: 6, caps: true, dice: &dice)

        // The cabin at the stern: plank walls, a door and a ladder forward,
        // lit windows either side, and its roof the quarterdeck.
        let cabinFront: Float = -1.5, cabinHigh: Float = 0.95, cabinWide: Float = 0.56
        mesh.grain = 1.4
        mesh.addBox(center: SIMD3((-2.96 + cabinFront) / 2, cabinHigh / 2, 0), half: SIMD3((cabinFront + 2.96) / 2, cabinHigh / 2, cabinWide), color: wood * 1.12, dice: &dice)
        for board in 0..<7 {            // boards up the front wall, so it is not one flat face
            mesh.addBox(center: SIMD3(cabinFront + 0.008, cabinHigh / 2, -cabinWide + (Float(board) + 0.5) * cabinWide * 2 / 7),
                        half: SIMD3(0.008, cabinHigh / 2, cabinWide / 7 - 0.008), color: wood * (1.12 + 0.1 * dice.roll()), dice: &dice)
        }
        mesh.addBox(center: SIMD3(cabinFront + 0.02, 0.36, -0.1), half: SIMD3(0.015, 0.36, 0.17), color: darkWood, dice: &dice)
        mesh.addBox(center: SIMD3(cabinFront + 0.045, 0.36, 0.02), half: SIMD3(0.015, 0.02, 0.02), color: brass, dice: &dice)
        mesh.glow = 0.8
        mesh.addBox(center: SIMD3(cabinFront + 0.03, 0.55, -0.1), half: SIMD3(0.012, 0.08, 0.08), color: SIMD3(1.0, 0.85, 0.5), dice: &dice)
        for side: Float in [-1, 1] {
            for pane: Float in [-2.55, -2.0] {
                mesh.addBox(center: SIMD3(pane, 0.56, side * (cabinWide + 0.006)), half: SIMD3(0.15, 0.13, 0.008), color: SIMD3(1.0, 0.85, 0.5), dice: &dice)
            }
        }
        mesh.glow = 0
        for side: Float in [-1, 1] {
            for pane: Float in [-2.55, -2.0] {
                mesh.addBox(center: SIMD3(pane, 0.56, side * (cabinWide + 0.012)), half: SIMD3(0.012, 0.14, 0.012), color: darkWood, dice: &dice)
                mesh.addBox(center: SIMD3(pane, 0.71, side * (cabinWide + 0.012)), half: SIMD3(0.18, 0.02, 0.016), color: darkWood, dice: &dice)
                mesh.addBox(center: SIMD3(pane, 0.41, side * (cabinWide + 0.012)), half: SIMD3(0.18, 0.02, 0.016), color: darkWood, dice: &dice)
            }
        }
        for rail: Float in [0.28, 0.5] {
            mesh.addBox(center: SIMD3(cabinFront + 0.035, cabinHigh / 2 + 0.06, rail), half: SIMD3(0.015, cabinHigh / 2 + 0.06, 0.015), color: darkWood, dice: &dice)
        }
        for rung in 0..<5 {
            mesh.addBox(center: SIMD3(cabinFront + 0.035, 0.14 + 0.19 * Float(rung), 0.39), half: SIMD3(0.012, 0.012, 0.11), color: wood, dice: &dice)
        }
        // The quarterdeck: it overhangs the cabin a little, is planked, and has a rail on three sides.
        let quarter = cabinHigh + 0.07
        mesh.addBox(center: SIMD3(-2.24, cabinHigh + 0.035, 0), half: SIMD3(0.84, 0.035, 0.68), color: darkWood, dice: &dice)
        mesh.grain = 2.2
        mesh.addPlanks(corner: SIMD3(-3.08, quarter, -0.68), across: 1.68, deep: 1.36, color: paleWood, width: 0.17, dice: &dice)
        mesh.grain = 1
        for side: Float in [-1, 1] {
            for post: Float in [-3.04, -2.5, -1.96, -1.44] {
                mesh.addBox(center: SIMD3(post, quarter + 0.19, side * 0.65), half: SIMD3(0.02, 0.19, 0.02), color: wood * 0.9, dice: &dice)
            }
            mesh.addRod([SIMD3(-3.04, quarter + 0.38, side * 0.65), SIMD3(-1.44, quarter + 0.38, side * 0.65)], thick: 0.025, color: darkWood * 1.2, dice: &dice)
        }
        mesh.addRod([SIMD3(-3.04, quarter + 0.38, -0.65), SIMD3(-3.04, quarter + 0.38, 0.65)], thick: 0.025, color: darkWood * 1.2, dice: &dice)
        mesh.addBox(center: SIMD3(-3.04, quarter + 0.19, 0), half: SIMD3(0.02, 0.19, 0.02), color: wood * 0.9, dice: &dice)

        // The wheel on the quarterdeck: a pedestal, and on a bone of its own
        // a rim, eight spokes with their handles, and a brass hub.
        let hub = SIMD3<Float>(-1.95, quarter + 0.58, 0)
        mesh.addBox(center: SIMD3(hub.x - 0.09, quarter + 0.28, 0), half: SIMD3(0.05, 0.28, 0.07), color: darkWood, dice: &dice)
        mesh.addRod([hub - x * 0.1, hub + x * 0.03], thick: 0.035, color: brass, sides: 6, caps: true, dice: &dice, skin: rigid(wheelBone))
        let rim = ring(hub, y * 0.27, z * 0.27, sides: 12)
        mesh.addRod(rim + [rim[0]], thick: 0.022, color: wood, dice: &dice, skin: rigid(wheelBone))
        for spoke in 0..<8 {
            let angle = Float(spoke) / 8 * 2 * .pi, out = y * cos(angle) + z * sin(angle)
            mesh.addRod([hub, hub + out * 0.36], thick: 0.014, color: wood * 1.15, caps: true, dice: &dice, skin: rigid(wheelBone))
        }

        // The rudder behind the transom, on its post.
        let rudderPost = SIMD3<Float>(-3.02, -0.3, 0)
        mesh.addBox(center: SIMD3(-3.04, -0.3, 0), half: SIMD3(0.035, 0.5, 0.035), color: darkWood, dice: &dice, skin: rigid(rudderBone))
        for face: Float in [-0.02, 0.02] {
            mesh.addFace([SIMD3(-3.05, 0.1, face), SIMD3(-3.75, 0.02, face), SIMD3(-3.9, -0.5, face), SIMD3(-3.75, -0.95, face), SIMD3(-3.05, -0.78, face)],
                         color: face > 0 ? paint : paint * 0.9, awayFrom: SIMD3(-3.4, -0.4, 0), skin: rigid(rudderBone))
        }

        // A propeller either side of the stern: an outrigger and its brace, a
        // brass engine, and three blades on a bone that spins.
        var hubs: [SIMD3<Float>] = []
        for (index, side) in [Float(-1), 1].enumerated() {
            let engine = SIMD3<Float>(-2.0, -0.3, side * 1.6)
            mesh.addRod([SIMD3(-1.9, -0.3, side * 0.75), engine + x * 0.1], thick: 0.045, color: darkWood, dice: &dice)
            mesh.addRod([SIMD3(-1.3, -0.1, side * 0.85), engine + x * 0.3], thick: 0.03, color: darkWood, dice: &dice)
            mesh.addRod([SIMD3(-2.2, 0.1, side * 0.8), engine - x * 0.15 + y * 0.1], thick: 0.02, color: iron, dice: &dice)
            mesh.smoothing = 1.0
            mesh.addLoft([ring(engine + x * 0.5, y * 0.07, z * 0.07, sides: 8), ring(engine + x * 0.3, y * 0.17, z * 0.17, sides: 8),
                          ring(engine - x * 0.25, y * 0.19, z * 0.19, sides: 8), ring(engine - x * 0.5, y * 0.11, z * 0.11, sides: 8)],
                         color: brass, variation: 0.06, dice: &dice)
            mesh.smoothing = 0
            for band: Float in [0.3, -0.25] {
                mesh.addLoft([ring(engine + x * (band + 0.025), y * 0.2, z * 0.2, sides: 8), ring(engine + x * (band - 0.025), y * 0.2, z * 0.2, sides: 8)],
                             color: iron * 2, caps: false, dice: &dice)
            }
            let centre = engine - x * 0.58
            hubs.append(centre)
            let spins = rigid(propeller + index)
            mesh.addLoft([ring(centre + x * 0.08, y * 0.07, z * 0.07, sides: 6), ring(centre - x * 0.04, y * 0.06, z * 0.06, sides: 6),
                          ring(centre - x * 0.16, .zero, .zero, sides: 6)], color: brass * 0.9, dice: &dice, skin: spins)
            for blade in 0..<3 {
                let angle = Float(blade) / 3 * 2 * .pi, out = y * cos(angle) + z * sin(angle), across = simd_cross(x, out)
                // Each blade is a paddle, wider towards its tip and set at a pitch.
                mesh.addFin([centre + out * 0.05 + across * 0.03 + x * 0.01, centre + out * 0.5 + across * 0.12 + x * 0.04, centre + out * 0.62 + x * 0.0,
                             centre + out * 0.5 - across * 0.12 - x * 0.04, centre + out * 0.05 - across * 0.03 - x * 0.01],
                            color: paleWood * 1.05, skin: spins)
            }
        }

        // The envelope overhead: a long balloon in gores of cream and red,
        // with straps round it and four fins at its tail.
        let balloon = SIMD3<Float>(0.1, 3.75, 0), radii = SIMD3<Float>(3.5, 1.35, 1.45)
        let gores = 12, slices = 12
        func skin(_ slice: Int) -> [SIMD3<Float>] {
            let along = (Float(slice) / Float(slices) - 0.5) * .pi
            // Fuller at the bow than a plain ellipsoid, finer at the tail.
            let girth = cos(along) * (1 + 0.12 * sin(along))
            return ring(balloon + x * radii.x * sin(along), y * radii.y * girth, z * radii.z * girth, sides: gores)
        }
        mesh.smoothing = 1.0
        mesh.grain = 2.6
        for slice in 0..<slices {
            let near = skin(slice), far = skin(slice + 1)
            for gore in 0..<gores {
                let next = (gore + 1) % gores
                mesh.addFace([near[gore], far[gore], far[next], near[next]], color: gore % 2 == 0 ? cream : red, awayFrom: balloon, shade: 1 + 0.04 * dice.roll())
            }
        }
        mesh.smoothing = 0
        mesh.grain = 1
        func girth(_ at: Float) -> Float {          // how full the envelope is at a place along the ship
            let along = asin(min(max((at - balloon.x) / radii.x, -1), 1))
            return cos(along) * (1 + 0.12 * sin(along))
        }
        for strap: Float in [-2.1, -0.75, 0.75, 2.1] {
            let wide = girth(strap) * 1.012
            mesh.addLoft([ring(SIMD3(strap - 0.04, balloon.y, 0), y * radii.y * wide, z * radii.z * wide, sides: gores),
                          ring(SIMD3(strap + 0.04, balloon.y, 0), y * radii.y * wide, z * radii.z * wide, sides: gores)], color: rope * 0.8, caps: false, dice: &dice)
        }
        for (up, out) in [(Float(1), Float(0)), (-1, 0), (0, 1), (0, -1)] {
            let way = y * up + z * out
            mesh.addFin([balloon + x * -2.1 + way * 0.95, balloon + x * -3.5 + way * 1.75, balloon + x * -4.0 + way * 1.65, balloon + x * -3.7 + way * 0.12,
                         balloon + x * -3.2 + way * 0.3], color: up == 0 ? red : paint * 1.15)
        }
        // A brass cap on its nose.
        mesh.addLoft([skin(slices - 1).map { $0 + x * 0.01 }, ring(balloon + x * (radii.x + 0.12), .zero, .zero, sides: gores)], color: brass, caps: false, dice: &dice)

        // What holds it up: a spar under the envelope, four struts from the
        // deck to the spar with a tie between each pair, ropes from the
        // envelope down to the rail, and stays to the bowsprit and the stern.
        let spar: Float = balloon.y - radii.y + 0.02
        mesh.grain = 3
        mesh.addBox(center: SIMD3(0.35, spar - 0.05, 0), half: SIMD3(2.0, 0.05, 0.06), color: darkWood, dice: &dice)
        mesh.grain = 1
        var ties: [SIMD3<Float>] = []
        for frame: Float in [-0.85, 1.55] {
            for side: Float in [-1, 1] {
                mesh.addRod([SIMD3(frame, 0, side * 0.62), SIMD3(frame, spar - 0.05, side * 0.05)], thick: 0.045, color: wood * 0.8, sides: 6, dice: &dice)
            }
            mesh.addBox(center: SIMD3(frame, 1.5, 0), half: SIMD3(0.03, 0.03, 0.26), color: wood * 0.8, dice: &dice)
            ties.append(SIMD3(frame, 1.47, 0))
        }
        for line: Float in [-2.5, -1.5, -0.3, 0.9, 1.9, 2.8] {
            let wide = girth(line)
            for side: Float in [-1, 1] {
                mesh.addRod([SIMD3(line, balloon.y - radii.y * wide * 0.5, side * radii.z * wide * 0.87),
                             SIMD3(line * 0.96, railHigh, side * (hull(line * 0.96).beam - 0.02))], thick: 0.012, color: rope, dice: &dice)
            }
        }
        mesh.addRod([SIMD3(4.5, 0.5, 0), balloon + x * (radii.x - 0.25) - y * 0.35], thick: 0.012, color: rope, dice: &dice)
        mesh.addRod([SIMD3(-3.04, quarter + 0.38, 0), balloon - x * (radii.x - 0.6) - y * 0.55], thick: 0.012, color: rope, dice: &dice)
        // A lantern hangs from each tie.
        for tie in ties { mesh.addLantern(top: tie, chain: 0.22, dice: &dice) }

        // Pennants, each a long tapering strip in six pieces that follows
        // three bones: the farther from its staff, the later and the wider it waves.
        var hoists: [SIMD3<Float>] = []
        func pennant(_ number: Int, staff: SIMD3<Float>, tall: Float, long: Float, wide: Float, color: SIMD3<Float>) {
            mesh.addRod([staff, staff + y * tall], thick: 0.018, color: darkWood, caps: true, dice: &dice)
            mesh.addBlob(center: staff + y * (tall + 0.03), radii: SIMD3(repeating: 0.035), color: brass, detail: 0, jitter: 0, dice: &dice)
            let hoist = staff + y * (tall - wide / 2 - 0.02)
            hoists.append(hoist)
            let first = firstPennant + 3 * number
            let flies: Skin = { point in
                let place = min(max((hoist.x - point.x) / long, 0), 1) * 3          // 0 at the staff ... 3 at the tip
                let index = min(Int(place), 2), share = place - Float(index)
                let near = index == 0 ? 0 : first + index - 1
                return (SIMD4(UInt32(near), UInt32(first + index), 0, 0), SIMD4(1 - share, share, 0, 0))
            }
            for piece in 0..<6 {
                let from = Float(piece) / 6, to = Float(piece + 1) / 6
                mesh.addFin([hoist - x * long * from + y * wide / 2 * (1 - from), hoist - x * long * to + y * wide / 2 * (1 - to),
                             hoist - x * long * to - y * wide / 2 * (1 - to), hoist - x * long * from - y * wide / 2 * (1 - from)],
                            color: piece % 2 == 0 ? color : cream, skin: flies)
            }
        }
        pennant(0, staff: SIMD3(-3.04, quarter, 0.5), tall: 1.25, long: 1.2, wide: 0.3, color: red)
        pennant(1, staff: balloon + SIMD3(-0.6, radii.y * 0.98, 0), tall: 0.75, long: 1.5, wide: 0.34, color: paint * 1.2)
        pennant(2, staff: SIMD3(3.5, 0.5, 0), tall: 0.75, long: 0.7, wide: 0.22, color: red)

        // On deck: crates lashed forward of the cabin, barrels, a hatch with
        // a grating, a coil of rope, and at the bow a brass telescope on a stand.
        mesh.grain = 1.6
        mesh.addCrate(center: SIMD3(1.05, 0.21, -0.42), half: SIMD3(repeating: 0.21), dice: &dice)
        mesh.addCrate(center: SIMD3(1.52, 0.17, -0.36), half: SIMD3(0.2, 0.17, 0.17), color: SIMD3(0.62, 0.47, 0.30), dice: &dice)
        var start = mesh.positions.count
        mesh.addCrate(center: .zero, half: SIMD3(repeating: 0.14), color: SIMD3(0.50, 0.40, 0.26), dice: &dice)
        mesh.place(from: start, .translation(SIMD3(1.1, 0.56, -0.42)) * .turn(0.5, about: y, through: .zero))
        mesh.grain = 1
        mesh.addBarrel(at: SIMD3(-0.35, 0.005, -0.6), radius: 0.19, tall: 0.5, dice: &dice)
        mesh.addBarrel(at: SIMD3(-0.75, 0.005, 0.62), radius: 0.19, tall: 0.5, color: SIMD3(0.48, 0.34, 0.22), dice: &dice)
        mesh.addBarrel(at: SIMD3(-0.25, 0.19, 0.45), along: SIMD3(1, 0, 0.25), radius: 0.18, tall: 0.48, dice: &dice)
        let hatch = SIMD3<Float>(0.45, 0, 0.0)
        mesh.addBox(center: hatch + y * 0.03, half: SIMD3(0.34, 0.03, 0.3), color: darkWood, dice: &dice)
        mesh.addFace([hatch + SIMD3(-0.29, 0.064, -0.25), hatch + SIMD3(0.29, 0.064, -0.25), hatch + SIMD3(0.29, 0.064, 0.25), hatch + SIMD3(-0.29, 0.064, 0.25)],
                     color: SIMD3(0.07, 0.06, 0.06), awayFrom: below)
        mesh.grain = 2
        for bar in 0..<5 {
            mesh.addBox(center: hatch + SIMD3(-0.24 + 0.12 * Float(bar), 0.075, 0), half: SIMD3(0.02, 0.012, 0.26), color: wood, dice: &dice)
            mesh.addBox(center: hatch + SIMD3(0, 0.07, -0.2 + 0.1 * Float(bar)), half: SIMD3(0.3, 0.01, 0.015), color: wood * 0.9, dice: &dice)
        }
        mesh.grain = 1
        for turn in 0..<3 {
            let coil = ring(SIMD3(2.05, 0.03 + 0.035 * Float(turn), 0.3), x * (0.17 - 0.015 * Float(turn)), z * (0.17 - 0.015 * Float(turn)), sides: 10)
            mesh.addRod(coil + [coil[0]], thick: 0.02, color: rope, dice: &dice)
        }
        let stand = SIMD3<Float>(2.55, 0, -0.02), head = stand + y * 0.72
        for leg in 0..<3 {
            let angle = Float(leg) * 2.094 + 0.5
            mesh.addRod([stand + SIMD3(cos(angle) * 0.24, 0, sin(angle) * 0.24), head], thick: 0.014, color: darkWood, dice: &dice)
        }
        let sight = simd_normalize(SIMD3<Float>(1, 0.32, 0.25)), u = simd_normalize(simd_cross(sight, y)), v = simd_cross(sight, u)
        mesh.smoothing = 1.0
        for (from, to, wide) in [(Float(-0.34), Float(-0.05), Float(0.034)), (-0.05, 0.2, 0.045), (0.2, 0.42, 0.056)] {
            mesh.addLoft([ring(head + y * 0.05 + sight * from, u * wide, v * wide, sides: 8), ring(head + y * 0.05 + sight * to, u * wide, v * wide, sides: 8)],
                         color: brass * (1 + 0.06 * dice.roll()), dice: &dice)
        }
        mesh.smoothing = 0

        // Cloud. Under the ship a floor of it, out to the horizon (the sky's
        // own ground is dark earth, which would show otherwise), heaped up
        // far off; none of that moves. All of it glows, so it has no dark side.
        let floor: Float = -4.6
        let white = SIMD3<Float>(0.97, 0.98, 1.0), shade = SIMD3<Float>(0.80, 0.86, 0.95), far = SIMD3<Float>(0.72, 0.84, 0.95)
        mesh.glow = 0.4
        mesh.smoothing = 1.2
        // Far off the floor curves up into the haze, in the colour the sky has at the horizon.
        let reaches: [(far: Float, height: Float, grain: Float)] = [(0, 0, 8), (5, 0, 8), (10, -0.2, 11), (18, -0.3, 16), (30, 0, 24), (48, 1, 32), (75, 5, 40), (115, 15, 60)]
        for (index, pair) in zip(reaches, reaches.dropFirst()).enumerated() {
            mesh.grain = pair.1.grain
            mesh.addLoft([ring(y * (floor + pair.1.height), x * pair.1.far, z * pair.1.far, sides: 16, phase: Float(index) * 0.5),
                          ring(y * (floor + pair.0.height), x * pair.0.far, z * pair.0.far, sides: 16, phase: Float(index + 1) * 0.5)],
                         color: simd_mix(shade, far, SIMD3(repeating: min(pair.1.far / 48, 1))), caps: false, variation: 0.015, dice: &dice, skin: rigid(still))
        }
        // Billows on the floor, nearer in, and towers of it far off that stand above the horizon.
        mesh.glow = 0.55
        for billow in 0..<16 {
            let angle = Float(billow) / 16 * 2 * .pi + 0.2 * dice.roll(), away = 7 + 9 * abs(dice.roll()), size = away * (0.22 + 0.06 * dice.roll())
            mesh.grain = 12
            mesh.addBlob(center: SIMD3(cos(angle) * away, floor - size * 0.1, sin(angle) * away), radii: SIMD3(size * 1.3, size * 0.42, size), color: white, detail: 1,
                         jitter: 0.14, variation: 0.02, dice: &dice, skin: rigid(still))
        }
        for tower in 0..<22 {
            let angle = Float(tower) / 22 * 2 * .pi + 0.1 * dice.roll(), away = tower % 2 == 0 ? 26 + 5 * abs(dice.roll()) : 42 + 8 * abs(dice.roll())
            let size = away * (0.2 + 0.05 * dice.roll())
            mesh.grain = away > 36 ? 30 : 20
            let colour = simd_mix(white, far, SIMD3(repeating: away > 36 ? 0.6 : 0.3))
            mesh.addBlob(center: SIMD3(cos(angle) * away, floor + size * 0.25, sin(angle) * away), radii: SIMD3(size * 1.5, size * 0.7, size * 1.2), color: colour,
                         detail: 1, jitter: 0.16, variation: 0.02, dice: &dice, skin: rigid(still))
            mesh.addBlob(center: SIMD3(cos(angle + 0.06) * away, floor + size * 0.95, sin(angle + 0.06) * away), radii: SIMD3(size * 0.8, size * 0.5, size * 0.7),
                         color: colour, detail: 1, jitter: 0.16, variation: 0.02, dice: &dice, skin: rigid(still))
        }
        // Banks of cloud below and beside the ship, each on a bone that drifts.
        mesh.grain = 4
        mesh.glow = 0.7
        let places: [(SIMD3<Float>, Float)] = [(SIMD3(1.5, -2.6, 3.4), 1.0), (SIMD3(-3.2, -2.2, -3.6), 1.2), (SIMD3(5.2, -1.2, -2.6), 0.9),
                                               (SIMD3(-5.6, 0.3, 2.6), 0.8), (SIMD3(-1.5, -3.3, 0.2), 1.3), (SIMD3(3.0, 1.6, -5.2), 1.0)]
        for (bank, place) in places.enumerated() {
            for puff in 0..<5 {
                let size = place.1 * (puff == 0 ? 1 : 0.5 + 0.25 * abs(dice.roll()))
                let offset = puff == 0 ? SIMD3<Float>.zero : SIMD3(1.25 * dice.roll(), 0.25 * dice.roll() - 0.1, 0.7 * dice.roll()) * place.1
                mesh.addBlob(center: place.0 + offset, radii: SIMD3(size * 1.2, size * 0.62, size * 0.9), color: white, detail: 1, jitter: 0.12, variation: 0.02,
                             dice: &dice, skin: rigid(firstBank + bank))
            }
        }
        mesh.glow = 0
        mesh.smoothing = 0
        mesh.grain = 1

        var model = BoundModel(mesh: mesh, spacing: LowPoly.spacing)
        model.doubleSided = true        // fins, blades, pennants and the rudder are sheets
        model.framing = (SIMD3(0, 1.9, 0), 5.0)
        var demo = DemoModel(name: "airship", model: model, isAnimated: true, pose: { time in
            var bones = [simd_float4x4](repeating: matrix_identity_float4x4, count: boneCount)
            guard let time else { return bones }
            // The ship rides the air: it rises and sinks, and pitches and rolls, all very little.
            let pivot = SIMD3<Float>(0, 1.2, 0)
            let ship = simd_float4x4.translation(y * (0.07 * sin(time * 0.8))) * .turn(0.022 * sin(time * 0.6 + 0.5), about: z, through: pivot)
                * .turn(0.03 * sin(time * 0.45), about: x, through: pivot)
            bones[0] = ship
            // The propellers turn opposite ways.
            for (index, centre) in hubs.enumerated() {
                bones[propeller + index] = ship * .turn((index == 0 ? 1 : -1) * time * 9, about: x, through: centre)
            }
            // The helm is put over a little and back, and the rudder answers it.
            let helm = 0.5 * sin(time * 0.5)
            bones[wheelBone] = ship * .turn(helm, about: x, through: hub)
            bones[rudderBone] = ship * .turn(0.45 * helm, about: y, through: rudderPost)
            // Each pennant waves about its staff, the wave running out along it.
            for (number, hoist) in hoists.enumerated() {
                for part in 0..<3 {
                    let t = time * (5.5 + 0.6 * Float(number)) - Float(part) * 1.4 + Float(number) * 2
                    let swing = (0.16 + 0.14 * Float(part)) * sin(t) + 0.08 * sin(time * 1.3 + Float(number))
                    bones[firstPennant + 3 * number + part] = ship * .turn(swing, about: y, through: hoist)
                        * .turn(0.05 * Float(part + 1) * sin(t * 0.7 + 1) - 0.06 * Float(part + 1), about: z, through: hoist)
                }
            }
            // The banks drift astern and back, each at its own slow pace.
            for bank in 0..<banks {
                let drift = 2.2 * sin(time * (0.11 + 0.017 * Float(bank)) + Float(bank) * 1.9)
                bones[firstBank + bank] = .translation(x * drift + y * (0.15 * sin(time * 0.2 + Float(bank))))
            }
            return bones
        })
        demo.horizon = 20
        return demo
    }
}
