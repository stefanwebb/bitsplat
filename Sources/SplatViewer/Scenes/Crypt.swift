import Foundation
import simd

extension SceneDefaults {
    static let crypt = "--lit --sun 0 --ambient 0.09 --ao 0.6 --fog 0.22 --fog-falloff 0.4 --fog-color 0.03,0.04,0.06 --bloom 0.6 --bloom-threshold 0.6"
}

/// A crypt corridor, cut away on two sides to see in: a flagstone floor, a
/// back wall of stone blocks with niches for skulls and urns, columns in two
/// rows that carry pointed arches across, three sarcophagi (the middle one
/// with its lid pushed off), and a rusted gate at the far end with a cold
/// light behind it. Torches on the walls and candles on the floor are the
/// only light; their flames each dance on a bone and their lamps flicker.
extension LowPoly {
    static func crypt() -> DemoModel {
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        var mesh = SkinnedMesh()
        var dice = Dice(131)
        let stone = SIMD3<Float>(0.50, 0.49, 0.47), pale = SIMD3<Float>(0.62, 0.60, 0.55), dark = SIMD3<Float>(0.20, 0.20, 0.21)
        let bone = SIMD3<Float>(0.86, 0.82, 0.70), rust = SIMD3<Float>(0.45, 0.25, 0.14)
        let far: Float = -3.5, near: Float = 3.7, back: Float = -1.3, front: Float = 1.5, high: Float = 3.4

        // The floor: flagstones on a slab that runs on a little way behind the gate.
        mesh.grain = 2
        mesh.addBox(center: SIMD3((far - 1.1 + near) / 2, -0.12, (back - 0.3 + front) / 2),
                    half: SIMD3((near - far + 1.1) / 2, 0.12, (front - back + 0.3) / 2), color: stone * 0.6, dice: &dice)
        mesh.grain = 1.6
        mesh.addFlagstones(corner: SIMD3(far, 0, back), across: 18, deep: 7, size: 0.4, stone * 0.92, stone * 0.8, mossy: 0.08,
                           moss: SIMD3(0.30, 0.40, 0.28), dice: &dice)
        mesh.grain = 1

        // The back wall, of stone blocks, with two niches in each bay.
        let columns: [Float] = [-3.2, -1.0, 1.2, 3.4]
        let bays: [Float] = [-2.1, 0.1, 2.3]
        var niches: [(x: ClosedRange<Float>, y: ClosedRange<Float>)] = []
        for bay in bays {
            for side: Float in [-1, 1] { niches.append((x: (bay + side * 0.55 - 0.24)...(bay + side * 0.55 + 0.24), y: 1.2...1.8)) }
        }
        mesh.addNichedWall(from: far, to: near, high: high, z: back, deep: 0.2, niches: niches, color: stone, dice: &dice)

        // What the niches hold: skulls, urns, a stub of candle.
        for (index, niche) in niches.enumerated() {
            let floor = SIMD3((niche.x.lowerBound + niche.x.upperBound) / 2, niche.y.lowerBound, back - 0.09)
            mesh.addBox(center: floor + SIMD3(0, 0.012, 0.09), half: SIMD3(0.27, 0.012, 0.03), color: pale, dice: &dice)   // a sill
            switch index % 3 {
            case 0:
                mesh.addSkull(at: floor, facing: simd_normalize(SIMD3(0.25 * dice.roll(), 0, 1)), size: 0.085, color: bone, dice: &dice)
            case 1:
                mesh.addUrn(at: floor, tall: 0.42, color: index == 1 ? SIMD3(0.50, 0.30, 0.20) : SIMD3(0.30, 0.42, 0.38), dice: &dice)
            default:
                mesh.addSkull(at: floor - x * 0.1, facing: simd_normalize(SIMD3(0.4, 0, 1)), size: 0.07, color: bone, dice: &dice)
                mesh.addSkull(at: floor + x * 0.1, facing: simd_normalize(SIMD3(-0.3, 0, 1)), size: 0.07, color: bone * 0.92, dice: &dice)
                mesh.addSkull(at: floor + SIMD3(0, 0.135, -0.01), facing: z, size: 0.07, color: bone * 0.96, dice: &dice)
            }
        }

        // The end wall, round its gateway: blocks either side and above, and
        // the stone between the square opening and the pointed arch.
        let gateHalf: Float = 0.6, gateSpring: Float = 1.4, gateTop: Float = 2.4
        func endWall(_ fromZ: Float, _ toZ: Float, _ fromY: Float, _ toY: Float) {
            mesh.grain = 3
            mesh.addBox(center: SIMD3(far - 0.15, (fromY + toY) / 2, (fromZ + toZ) / 2), half: SIMD3(0.15, (toY - fromY) / 2, (toZ - fromZ) / 2),
                        color: stone * 0.7, dice: &dice)
            mesh.grain = 1.6
            mesh.addBricks(origin: SIMD3(far + 0.006, fromY, fromZ), u: z * (toZ - fromZ), v: y * (toY - fromY), inside: SIMD3(far - 10, 1, 0),
                           color: stone, course: 0.2, length: 0.44, variation: 0.13, dice: &dice)
            mesh.grain = 1
        }
        endWall(back - 0.2, -gateHalf, 0, high)
        endWall(gateHalf, front, 0, high)
        endWall(-gateHalf, gateHalf, gateTop, high)
        let gateArc = pointedArc(from: SIMD3(far + 0.006, gateSpring, -gateHalf), to: SIMD3(far + 0.006, gateSpring, gateHalf), steps: 6)
        for side in 0..<2 {
            let corner = SIMD3(far + 0.006, gateTop, side == 0 ? -gateHalf : gateHalf)
            let half = side == 0 ? Array(gateArc[0...6]) : Array(gateArc[6...12].reversed())
            mesh.addFace([corner] + half + [SIMD3(far + 0.006, gateTop, 0)], color: stone * 0.95, awayFrom: SIMD3(far - 10, 1, 0))
            // The same again at the back of the wall, so the passage does not show round the arch.
            mesh.addFace(([corner] + half + [SIMD3(far + 0.006, gateTop, 0)]).map { $0 - x * 0.3 }, color: dark, awayFrom: SIMD3(far - 10, 1, 0))
        }
        // The gateway's moulding: an arch of paler stones on jambs.
        mesh.addArch(gateArc, wide: x * 0.05, thick: 0.13, color: pale, dice: &dice)
        for side: Float in [-1, 1] {
            mesh.addBox(center: SIMD3(far + 0.03, gateSpring / 2, side * (gateHalf + 0.065)), half: SIMD3(0.04, gateSpring / 2, 0.065), color: pale, dice: &dice)
        }
        // The passage beyond: dark walls, seen through the bars.
        let passage = SIMD3<Float>(0.13, 0.14, 0.17), deep: Float = far - 1.1
        mesh.grain = 2
        mesh.addFace([SIMD3(deep, 0, -gateHalf), SIMD3(deep, 0, gateHalf), SIMD3(deep, gateTop, gateHalf), SIMD3(deep, gateTop, -gateHalf)],
                     color: passage * 0.6, awayFrom: SIMD3(deep - 10, 1, 0))
        for side: Float in [-1, 1] {
            mesh.addFace([SIMD3(deep, 0, side * gateHalf), SIMD3(far - 0.3, 0, side * gateHalf), SIMD3(far - 0.3, gateTop, side * gateHalf), SIMD3(deep, gateTop, side * gateHalf)],
                         color: passage, awayFrom: SIMD3(far, 1, side * 10))
            // Its outside, seen over the wall.
            mesh.addBox(center: SIMD3((deep + far - 0.3) / 2, gateTop / 2, side * (gateHalf + 0.12)), half: SIMD3((far - 0.3 - deep) / 2, gateTop / 2, 0.11),
                        color: stone * 0.6, dice: &dice)
        }
        mesh.addBox(center: SIMD3((deep + far - 0.3) / 2, gateTop + 0.1, 0), half: SIMD3((far - 0.3 - deep) / 2, 0.1, gateHalf + 0.23), color: stone * 0.6, dice: &dice)
        mesh.addFace([SIMD3(deep, 0.006, -gateHalf), SIMD3(far, 0.006, -gateHalf), SIMD3(far, 0.006, gateHalf), SIMD3(deep, 0.006, gateHalf)],
                     color: stone * 0.55, awayFrom: SIMD3(0, -100, 0))
        mesh.grain = 1

        // The gate: rusted bars up to the arch, two rails, a lock.
        let gateX = far - 0.12
        func archHeight(_ at: Float) -> Float { pointedHeight(at + gateHalf, span: 2 * gateHalf) + gateSpring }
        for bar in 0..<7 {
            let at = -0.48 + Float(bar) * 0.16, top = archHeight(at) - 0.03
            mesh.addLoft([ring(SIMD3(gateX, 0, at), x * 0.022, z * 0.022, sides: 4), ring(SIMD3(gateX, top, at), x * 0.022, z * 0.022, sides: 4)],
                         color: rust, variation: 0.3, dice: &dice)
            // A spearhead on each bar that stops short of the arch.
            if bar % 2 == 1 {
                mesh.addLoft([ring(SIMD3(gateX, 1.3, at), x * 0.04, z * 0.04, sides: 4), ring(SIMD3(gateX, 1.38, at), x * 0.022, z * 0.022, sides: 4)],
                             color: rust * 0.8, dice: &dice)
            }
        }
        for rail: Float in [0.3, 1.25] {
            mesh.addBox(center: SIMD3(gateX, rail, 0), half: SIMD3(0.028, 0.035, gateHalf), color: rust * 0.85, dice: &dice)
        }
        mesh.addBox(center: SIMD3(gateX + 0.05, 1.1, 0.08), half: SIMD3(0.03, 0.07, 0.06), color: rust * 0.6, dice: &dice)

        // Columns in two rows, a pointed arch across the corridor on each
        // pair, and a blind arcade along the back wall from column to column.
        let columnTall: Float = 1.4, columnRadius: Float = 0.2, spring: Float = columnTall + columnRadius * 0.8
        let rowBack = back + 0.24, rowFront: Float = 1.1
        mesh.grain = 1.5
        for at in columns {
            mesh.addColumn(at: SIMD3(at, 0, rowBack), tall: columnTall, radius: columnRadius, color: pale, dice: &dice)
            mesh.addColumn(at: SIMD3(at, 0, rowFront), tall: columnTall, radius: columnRadius, color: pale, dice: &dice)
            mesh.addArch(pointedArc(from: SIMD3(at, spring, rowBack), to: SIMD3(at, spring, rowFront), steps: 7), wide: x * 0.13, thick: 0.17,
                         color: pale * 0.95, dice: &dice)
        }
        for (from, to) in zip(columns, columns.dropFirst()) {
            mesh.addArch(pointedArc(from: SIMD3(from, spring, back + 0.07), to: SIMD3(to, spring, back + 0.07), steps: 7), wide: z * 0.07, thick: 0.13,
                         color: pale * 0.9, dice: &dice)
        }
        mesh.grain = 1

        // Three sarcophagi along the back wall, one to a bay; the middle one
        // is open, its lid slid off and leaning against it.
        for (index, bay) in bays.enumerated() {
            mesh.addSarcophagus(at: SIMD3(bay, 0, back + 0.78), open: index == 1, color: index == 1 ? pale * 0.9 : stone * 1.1, bone: bone, dice: &dice)
        }

        // Torches: two on the back wall and one by the gate, each flame on a bone of its own.
        var flames: [SIMD3<Float>] = []         // where each flame's light is
        var roots: [SIMD3<Float>] = []          // where each flame is rooted
        let torches: [(SIMD3<Float>, SIMD3<Float>)] = [(SIMD3(bays[0], 1.95, back), z), (SIMD3(bays[2], 1.95, back), z), (SIMD3(far, 1.75, 1.05), x)]
        for (at, out) in torches {
            let light = mesh.addTorch(at: at, out: out, dice: &dice, flameSkin: rigid(1 + flames.count))
            flames.append(light)
            roots.append(light - y * 0.12)
        }
        // Candles burnt low on the floor by the open sarcophagus, in pools of wax.
        let torchCount = flames.count
        for (at, tall) in [(SIMD3<Float>(-0.75, 0, 0.75), Float(0.16)), (SIMD3(-0.55, 0, 0.9), 0.09), (SIMD3(1.0, 0, 0.8), 0.12)] {
            mesh.addLoft([ring(at + y * 0.006, x * 0.07, z * 0.07, sides: 7), ring(at + y * 0.02, x * 0.04, z * 0.04, sides: 7)], color: bone * 0.95, dice: &dice)
            mesh.addLoft([ring(at + y * 0.02, x * 0.025, z * 0.025, sides: 6), ring(at + y * tall, x * 0.022, z * 0.022, sides: 6)], color: bone, dice: &dice)
            let root = at + y * (tall + 0.005)
            flames.append(mesh.addFlame(root: root, tall: 0.07, wide: 0.016, color: SIMD3(1.0, 0.7, 0.25), dice: &dice, skin: rigid(1 + flames.count)))
            roots.append(root)
        }
        mesh.boneCount = 1 + flames.count

        // On the floor: bones, a fallen skull, broken stone, a toppled urn.
        mesh.addSkull(at: SIMD3(1.45, 0, 0.55), facing: simd_normalize(SIMD3(0.7, 0, 1)), size: 0.085, color: bone, dice: &dice)
        for (at, along) in [(SIMD3<Float>(1.75, 0.025, 0.85), SIMD3<Float>(0.9, 0, 0.4)), (SIMD3(1.3, 0.025, 1.0), SIMD3(-0.5, 0, 0.85)),
                            (SIMD3(-2.6, 0.025, 0.5), SIMD3(0.3, 0, 0.95)), (SIMD3(2.9, 0.025, 0.2), SIMD3(0.8, 0, -0.6))] {
            mesh.addLongBone(at: at, along: simd_normalize(along) * 0.17, color: bone, dice: &dice)
        }
        for (at, size) in [(SIMD3<Float>(-2.85, 0.07, 0.95), Float(0.1)), (SIMD3(-2.6, 0.05, 1.15), 0.07), (SIMD3(2.75, 0.06, -0.55), 0.09),
                           (SIMD3(0.5, 0.04, 1.2), 0.06)] {
            mesh.addRock(at: at, size: size, color: stone, dice: &dice)
        }
        mesh.addUrn(at: SIMD3(3.0, 0.11, 0.75), tall: 0.4, along: simd_normalize(SIMD3(0.8, 0.05, 0.6)), color: SIMD3(0.50, 0.30, 0.20), dice: &dice)

        // Cobwebs in the corners where arch meets column, and where the walls meet.
        for at in [columns[1], columns[3]] {
            let corner = SIMD3(at, spring + 0.02, rowBack + 0.12)
            mesh.addCobweb(corner: corner, from: corner + SIMD3(0, 0.75, 0.3), to: corner + SIMD3(-0.75, 0.25, -0.02))
        }
        let nook = SIMD3(far + 0.03, high - 0.05, back + 0.03)
        mesh.addCobweb(corner: nook, from: nook + SIMD3(0.9, 0, 0.02), to: nook + SIMD3(0.02, -0.9, 0.5))

        var model = BoundModel(mesh: mesh, spacing: LowPoly.spacing)
        model.doubleSided = true        // the cobwebs are seen from both sides
        model.framing = (SIMD3(0, 1.3, 0), 4.3)
        let count = flames.count
        var demo = DemoModel(name: "crypt", model: model, isAnimated: true, pose: { time in
            var bones = [simd_float4x4](repeating: matrix_identity_float4x4, count: 1 + count)
            guard let time else { return bones }
            for index in 0..<count { bones[1 + index] = Flame.bone(root: roots[index], time: time, seed: Float(index)) }
            return bones
        })
        demo.lamps = { time in
            var lamps: [Lamp] = []
            for (index, flame) in flames.enumerated() {
                let torch = index < torchCount
                lamps.append(Flame.lamp(at: flame + (torch ? SIMD3(0, 0.05, 0) : SIMD3(0, 0.06, 0)), color: torch ? SIMD3(1.0, 0.55, 0.2) : SIMD3(1.0, 0.7, 0.35),
                                        strength: torch ? 2.0 : 0.6, range: torch ? 4.6 : 1.5, time: time, seed: Float(index)))
            }
            // A cold light from the passage behind the gate.
            lamps.append(Lamp(kind: .point, position: SIMD3(far - 0.7, 1.1, 0), color: SIMD3(0.25, 0.45, 0.65) * 1.2, range: 2.6, absolute: true))
            return lamps
        }
        return demo
    }
}

/// Points along a pointed arch from one springer to the other, by way of its
/// apex: two arcs, each struck from a centre `sharp` of the span along from
/// its own springer (0.5 would be a round arch). `2 * steps + 1` points.
fileprivate func pointedArc(from: SIMD3<Float>, to: SIMD3<Float>, sharp: Float = 0.75, steps: Int = 6) -> [SIMD3<Float>] {
    let span = simd_length(to - from), along = (to - from) / span
    return (0...(2 * steps)).map { index in
        let reach = span * Float(index) / Float(2 * steps)
        return from + along * reach + SIMD3(0, pointedHeight(reach, span: span, sharp: sharp), 0)
    }
}

/// How high such an arch stands above its springing line, `reach` along its span.
fileprivate func pointedHeight(_ reach: Float, span: Float, sharp: Float = 0.75) -> Float {
    let radius = sharp * span, offset = min(reach, span - reach)
    let across = radius - max(offset, 0)
    return sqrt(max(radius * radius - across * across, 0))
}

fileprivate extension SkinnedMesh {
    /// A box that need not lie along the axes: `u`, `v` and `w` are its half-edges.
    mutating func addSlab(center: SIMD3<Float>, u: SIMD3<Float>, v: SIMD3<Float>, w: SIMD3<Float>, color: SIMD3<Float>, dice: inout Dice, skin: Skin = rigid(0)) {
        let face = { (c: SIMD3<Float>) in [c - u - w, c + u - w, c + u + w, c - u + w] }
        addLoft([face(center - v), face(center + v)], color: color, dice: &dice, skin: skin)
    }

    /// The stones of an arch along `points`: `wide` is half its depth, `thick` how far the stones stand above the curve.
    mutating func addArch(_ points: [SIMD3<Float>], wide: SIMD3<Float>, thick: Float, color: SIMD3<Float>, dice: inout Dice) {
        let middle = points.count / 2
        let across = simd_normalize(simd_cross(points[points.count - 1] - points[0], wide))     // up, or down
        let up = across.y < 0 ? -across : across
        var rings: [[SIMD3<Float>]] = []
        for (index, point) in points.enumerated() {
            // Each stone stands square to the curve; at the apex, straight up.
            var out = up
            if index != middle {
                let tangent = simd_normalize(points[min(index + 1, points.count - 1)] - points[max(index - 1, 0)])
                out = simd_normalize(simd_cross(wide, tangent))
                if out.y < 0 { out = -out }
            }
            rings.append([point - wide, point + wide, point + wide + out * thick, point - wide + out * thick])
        }
        addLoft(rings, color: color, variation: 0.1, dice: &dice)
    }

    /// A wall of stone blocks in the plane of `z`, facing +z, with niches let into it.
    mutating func addNichedWall(from: Float, to: Float, high: Float, z: Float, deep: Float,
                                niches: [(x: ClosedRange<Float>, y: ClosedRange<Float>)], color: SIMD3<Float>, dice: inout Dice) {
        let behind = SIMD3<Float>((from + to) / 2, high / 2, z - 10)
        // The mass of the wall, whose face shows as the back of each niche.
        let before = grain
        grain = 3
        addBox(center: SIMD3((from + to) / 2, high / 2, z - deep - 0.1), half: SIMD3((to - from) / 2, high / 2, 0.1), color: color * 0.45, dice: &dice)
        addFace([SIMD3(from, high, z - deep), SIMD3(to, high, z - deep), SIMD3(to, high, z), SIMD3(from, high, z)], color: color * 0.8, awayFrom: SIMD3(0, -100, 0))
        addFace([SIMD3(to, 0, z - deep), SIMD3(to, 0, z), SIMD3(to, high, z), SIMD3(to, high, z - deep)], color: color * 0.7, awayFrom: SIMD3(to - 10, 0, 0))
        grain = before
        var edges: [Float] = [from, to]
        for niche in niches { edges += [niche.x.lowerBound, niche.x.upperBound] }
        edges.sort()
        func blocks(_ left: Float, _ right: Float, _ low: Float, _ top: Float) {
            grain = 1.6
            defer { grain = before }
            addBricks(origin: SIMD3(left, low, z), u: SIMD3(right - left, 0, 0), v: SIMD3(0, top - low, 0), inside: behind, color: color,
                      course: 0.2, length: 0.44, variation: 0.13, dice: &dice)
        }
        for (left, right) in zip(edges, edges.dropFirst()) where right - left > 1e-4 {
            let centre = (left + right) / 2
            guard let niche = niches.first(where: { $0.x.contains(centre) }) else {
                blocks(left, right, 0, high)
                continue
            }
            let low = niche.y.lowerBound, top = niche.y.upperBound
            blocks(left, right, 0, low)
            blocks(left, right, top, high)
            // The niche's own sides: sill, head and jambs.
            let shade = color * 0.7
            addFace([SIMD3(left, low, z - deep), SIMD3(right, low, z - deep), SIMD3(right, low, z), SIMD3(left, low, z)], color: shade * 1.2, awayFrom: SIMD3(centre, low - 10, z))
            addFace([SIMD3(left, top, z - deep), SIMD3(right, top, z - deep), SIMD3(right, top, z), SIMD3(left, top, z)], color: shade * 0.7, awayFrom: SIMD3(centre, top + 10, z))
            addFace([SIMD3(left, low, z - deep), SIMD3(left, top, z - deep), SIMD3(left, top, z), SIMD3(left, low, z)], color: shade, awayFrom: SIMD3(left - 10, low, z))
            addFace([SIMD3(right, low, z - deep), SIMD3(right, top, z - deep), SIMD3(right, top, z), SIMD3(right, low, z)], color: shade, awayFrom: SIMD3(right + 10, low, z))
        }
    }

    /// A cobweb spun in a corner: threads fanning out from it to the line between two points, and threads across them.
    mutating func addCobweb(corner: SIMD3<Float>, from: SIMD3<Float>, to: SIMD3<Float>) {
        let silk = SIMD3<Float>(0.70, 0.71, 0.75), spokes = 5
        let normal = simd_normalize(simd_cross(from - corner, to - corner))
        func thread(_ a: SIMD3<Float>, _ b: SIMD3<Float>) {
            let across = simd_normalize(simd_cross(b - a, normal)) * 0.006
            addFin([a - across, b - across, b + across, a + across], color: silk)
        }
        let ends = (0..<spokes).map { simd_mix(from, to, SIMD3(repeating: Float($0) / Float(spokes - 1))) }
        for end in ends { thread(corner, end) }
        for round: Float in [0.35, 0.6, 0.85] {
            for (a, b) in zip(ends, ends.dropFirst()) {
                // Each thread across sags towards the corner.
                let middle = simd_mix(corner, (a + b) / 2, SIMD3(repeating: round * 0.9))
                thread(simd_mix(corner, a, SIMD3(repeating: round)), middle)
                thread(middle, simd_mix(corner, b, SIMD3(repeating: round)))
            }
        }
    }

    /// A skull resting on `at`, looking along `facing`: a cranium, a jaw, dark sockets.
    mutating func addSkull(at: SIMD3<Float>, facing: SIMD3<Float>, size: Float, color: SIMD3<Float>, dice: inout Dice) {
        let up = SIMD3<Float>(0, 1, 0), side = simd_normalize(simd_cross(up, facing))
        let centre = at + up * size * 1.05
        let before = smoothing
        smoothing = 1.1
        addBlob(center: centre, radii: SIMD3(repeating: size), color: color, detail: 1, jitter: 0.04, dice: &dice)
        smoothing = before
        addSlab(center: centre + facing * size * 0.5 - up * size * 0.78, u: side * size * 0.5, v: up * size * 0.27, w: facing * size * 0.42, color: color * 0.92, dice: &dice)
        let hollow = SIMD3<Float>(0.05, 0.04, 0.04)
        for eye: Float in [-1, 1] {
            addSlab(center: centre + facing * size * 0.84 + side * eye * size * 0.4 + up * size * 0.02, u: side * size * 0.24, v: up * size * 0.22,
                    w: facing * size * 0.13, color: hollow, dice: &dice)
        }
        addSlab(center: centre + facing * size * 0.9 - up * size * 0.36, u: side * size * 0.1, v: up * size * 0.13, w: facing * size * 0.08, color: hollow, dice: &dice)
    }

    /// A funeral urn standing on `at` (or lying along `along`): a foot, a belly, a neck and a lid.
    mutating func addUrn(at: SIMD3<Float>, tall: Float, along: SIMD3<Float> = SIMD3(0, 1, 0), color: SIMD3<Float>, dice: inout Dice) {
        let u = simd_normalize(simd_cross(along, abs(along.y) > 0.9 ? SIMD3(1, 0, 0) : SIMD3(0, 1, 0))), v = simd_cross(along, u)
        let profile: [(Float, Float)] = [(0, 0.2), (0.06, 0.16), (0.3, 0.36), (0.55, 0.38), (0.78, 0.2), (0.86, 0.16), (0.9, 0.26), (1.0, 0.08)]
        let before = smoothing
        smoothing = 1.0
        addLoft(profile.map { ring(at + along * tall * $0.0, u * tall * $0.1, v * tall * $0.1, sides: 8) }, color: color, variation: 0.08, dice: &dice)
        smoothing = before
    }

    /// A long bone lying on the floor: a shaft with a knob at each end.
    mutating func addLongBone(at: SIMD3<Float>, along: SIMD3<Float>, color: SIMD3<Float>, dice: inout Dice) {
        let up = SIMD3<Float>(0, 1, 0), side = simd_normalize(simd_cross(up, along))
        addLoft([ring(at - along, up * 0.016, side * 0.016, sides: 5), ring(at + along, up * 0.016, side * 0.016, sides: 5)], color: color, dice: &dice)
        for end: Float in [-1, 1] {
            addBlob(center: at + along * end, radii: SIMD3(repeating: 0.028), color: color, detail: 0, jitter: 0.15, dice: &dice)
        }
    }

    /// A stone sarcophagus along x, its foot at `at`: a plinth, a chest with
    /// sunk panels and a hipped lid. Open, the lid leans against its front
    /// and what lies inside shows.
    mutating func addSarcophagus(at: SIMD3<Float>, open: Bool, color: SIMD3<Float>, bone: SIMD3<Float>, dice: inout Dice) {
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        let long: Float = 0.9, wide: Float = 0.38, top: Float = 0.64
        func face(_ height: Float, _ halfLong: Float, _ halfWide: Float) -> [SIMD3<Float>] {
            [SIMD3(-halfLong, height, -halfWide), SIMD3(halfLong, height, -halfWide), SIMD3(halfLong, height, halfWide), SIMD3(-halfLong, height, halfWide)].map { at + $0 }
        }
        addBox(center: at + y * 0.06, half: SIMD3(long + 0.1, 0.06, wide + 0.1), color: color * 0.85, dice: &dice)
        addLoft([face(0.12, long - 0.04, wide - 0.04), face(top, long, wide)], color: color, variation: 0.06, dice: &dice)
        // Sunk panels along the front and on the end that faces down the corridor.
        for panel in 0..<3 {
            let centre = at + SIMD3(Float(panel - 1) * 0.56, 0.38, wide - 0.012)
            addFace([centre + SIMD3(-0.2, -0.16, 0), centre + SIMD3(0.2, -0.16, 0), centre + SIMD3(0.2, 0.16, 0), centre + SIMD3(-0.2, 0.16, 0)],
                    color: color * 0.6, awayFrom: at + y * 0.3)
        }
        addFace([at + SIMD3(long - 0.014, 0.22, -0.2), at + SIMD3(long - 0.014, 0.22, 0.2), at + SIMD3(long - 0.014, 0.54, 0.2), at + SIMD3(long - 0.014, 0.54, -0.2)],
                color: color * 0.6, awayFrom: at + y * 0.3)
        guard open else {
            addBox(center: at + y * (top + 0.045), half: SIMD3(long + 0.06, 0.045, wide + 0.06), color: color * 1.05, dice: &dice)
            addLoft([face(top + 0.09, long, wide), face(top + 0.2, long - 0.22, 0.1)], color: color * 1.05, variation: 0.08, dice: &dice)
            return
        }
        // The dark inside, within its rim, and who lies there.
        addFace(face(top + 0.004, long - 0.08, wide - 0.08), color: SIMD3(0.04, 0.04, 0.05), awayFrom: at)
        addSkull(at: at + SIMD3(-0.55, top - 0.07, 0), facing: simd_normalize(SIMD3(0.3, 0.9, 0.2)), size: 0.08, color: bone, dice: &dice)
        for rib in 0..<4 {
            addBox(center: at + SIMD3(-0.3 + Float(rib) * 0.09, top + 0.012, 0), half: SIMD3(0.014, 0.012, 0.13 - Float(rib) * 0.012), color: bone * 0.9, dice: &dice)
        }
        addBox(center: at + SIMD3(-0.15, top + 0.016, 0), half: SIMD3(0.2, 0.012, 0.014), color: bone * 0.95, dice: &dice)
        // A hand of bones over the rim.
        for finger in 0..<3 {
            addBox(center: at + SIMD3(0.2 + Float(finger) * 0.035, top + 0.012, wide - 0.05), half: SIMD3(0.01, 0.01, 0.06), color: bone, dice: &dice)
        }
        // The lid: its lower edge on the floor, its upper against the chest, turned a little.
        let foot = at + SIMD3(0.12, 0, wide + 0.52), head = at + SIMD3(0.12, top - 0.02, wide + 0.06)
        let run = simd_normalize(x + z * 0.1), rise = (head - foot) / 2
        let out = simd_normalize(simd_cross(run, rise))
        let lid = (foot + head) / 2 + out * 0.045
        addSlab(center: lid, u: run * (long + 0.06), v: out * 0.045, w: rise, color: color * 1.05, dice: &dice)
        let hip = { (lift: Float, a: Float, b: Float) in
            [lid + out * lift - run * a - rise * b, lid + out * lift + run * a - rise * b, lid + out * lift + run * a + rise * b, lid + out * lift - run * a + rise * b]
        }
        addLoft([hip(0.045, long, 0.86), hip(0.15, long - 0.22, 0.24)], color: color * 1.05, variation: 0.08, dice: &dice)
    }
}
