import Foundation
import simd

extension SceneDefaults {
    static let dragon = "--lit --shadows --sky --sky-colors 0.17,0.15,0.38,0.98,0.55,0.30 --sun-position 105,17 --clouds 0.35 --horizon-bands 3 --ambient 0.36 --contact-shadows 0.4 --bloom 0.55 --bloom-threshold 0.6"
}

/// A line through space that a neck or a tail is built along and bends along.
fileprivate struct Spine {
    var points: [SIMD3<Float>] = []         // closely spaced
    var along: [Float] = []                 // how far along each point is, 0...1

    /// A smooth curve through `knots` (Catmull-Rom), as closely spaced points.
    init(through knots: [SIMD3<Float>], steps: Int = 12) {
        let padded = [knots[0] * 2 - knots[1]] + knots + [knots[knots.count - 1] * 2 - knots[knots.count - 2]]
        for index in 1..<(padded.count - 2) {
            let a = padded[index - 1], b = padded[index], c = padded[index + 1], d = padded[index + 2]
            for step in 0..<steps {
                let t = Float(step) / Float(steps)
                let first = b * 2 + (c - a) * t, second = (a * 2 - b * 5 + c * 4 - d) * (t * t), third = (b * 3 - a - c * 3 + d) * (t * t * t)
                points.append((first + second + third) * 0.5)
            }
        }
        points.append(knots[knots.count - 1])
        var lengths: [Float] = [0]
        for (from, to) in zip(points, points.dropFirst()) { lengths.append(lengths[lengths.count - 1] + simd_distance(from, to)) }
        along = lengths.map { $0 / lengths[lengths.count - 1] }
    }

    /// The point a share of the way along, and the way the line runs there.
    func at(_ share: Float) -> (point: SIMD3<Float>, forward: SIMD3<Float>) {
        let share = min(max(share, 0), 1)
        let next = min(max(along.firstIndex { $0 >= share } ?? points.count - 1, 1), points.count - 1)
        let part = (share - along[next - 1]) / max(along[next] - along[next - 1], 1e-6)
        return (simd_mix(points[next - 1], points[next], SIMD3(repeating: part)), simd_normalize(points[next] - points[next - 1]))
    }

    /// How far along the line the nearest of its points to `point` is.
    func share(nearest point: SIMD3<Float>) -> Float {
        var best = 0, least = Float.infinity
        for (index, candidate) in points.enumerated() where simd_distance_squared(candidate, point) < least {
            least = simd_distance_squared(candidate, point)
            best = index
        }
        return along[best]
    }

    /// Skin for what is built along the line, on a chain of `count` bones
    /// from `first`: each bone has an equal stretch of the line, and a point
    /// between the middles of two stretches blends between their bones.
    func skin(first: Int, count: Int) -> Skin {
        { point in
            let place = share(nearest: point) * Float(count) - 0.5
            let lower = min(max(Int(floor(place)), 0), count - 1), upper = min(lower + 1, count - 1)
            var blend = min(max(place - Float(lower), 0), 1)
            blend = blend * blend * (3 - 2 * blend)
            return (SIMD4(UInt32(first + lower), UInt32(first + upper), 0, 0), SIMD4(1 - blend, blend, 0, 0))
        }
    }
}

/// A dragon on a crag at dusk, idling. Its neck and its tail are chains of
/// bones that it bends along; its chest swells as it breathes; its folded
/// wings lift and settle. Now and then it raises its head and opens its jaws,
/// and the fire in its throat lights its face.
extension LowPoly {
    static func dragon() -> DemoModel {
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        let ground = 0, chest = 1, neck = 2, neckCount = 4, head = 6, jaw = 7, tail = 8, tailCount = 6, wings = 14       // wings: upper then outer, +z side then -z side
        let boneCount = 18
        var mesh = SkinnedMesh()
        mesh.boneCount = boneCount
        var dice = Dice(7777)
        let scale = SIMD3<Float>(0.20, 0.50, 0.38), belly = SIMD3<Float>(0.88, 0.76, 0.46), horn = SIMD3<Float>(0.90, 0.86, 0.72)
        let membrane = SIMD3<Float>(0.72, 0.30, 0.24), dark = SIMD3<Float>(0.08, 0.07, 0.09), rock = SIMD3<Float>(0.46, 0.44, 0.48)
        let mix = { (a: SIMD3<Float>, b: SIMD3<Float>, t: Float) in simd_mix(a, b, SIMD3(repeating: t)) }

        // The crag it sits on, the ground round it, loose rocks, a dead tree, and the edge of its hoard.
        mesh.grain = 2
        mesh.addLoft([ring(y * -0.3, x * 3.3, z * 3.3, sides: 12), ring(y * -0.05, x * 3.1, z * 3.1, sides: 12, phase: 0.4), ring(.zero, x * 2.2, z * 2.2, sides: 12),
                      ring(y * 0.02, .zero, .zero, sides: 12)], color: SIMD3(0.36, 0.38, 0.30), variation: 0.1, dice: &dice)
        mesh.addLoft([ring(y * -0.1, x * 1.75, z * 1.65, sides: 9), ring(SIMD3(0.05, 0.4, 0), x * 1.5, z * 1.4, sides: 9, phase: 0.35),
                      ring(SIMD3(0, 0.85, 0.05), x * 1.2, z * 1.15, sides: 9, phase: 0.1), ring(SIMD3(0.05, 1.2, 0), x * 1.0, z * 0.92, sides: 9, phase: 0.5),
                      ring(SIMD3(0.05, 1.27, 0), x * 0.6, z * 0.55, sides: 9, phase: 0.3)], color: rock, variation: 0.14, dice: &dice)
        mesh.grain = 1
        for (at, size) in [(SIMD3<Float>(1.9, 0.1, -1.2), Float(0.36)), (SIMD3(-1.3, 0.1, -1.9), 0.45), (SIMD3(2.3, 0.05, 0.7), 0.2), (SIMD3(-2.5, 0.05, 0.4), 0.26),
                           (SIMD3(0.6, 0.05, -2.3), 0.2)] {
            mesh.addRock(at: at, size: size, color: rock * (1 + 0.1 * dice.roll()), dice: &dice)
        }
        let tree = SIMD3<Float>(-2.1, 0, -1.3)
        mesh.addLoft([ring(tree, x * 0.13, z * 0.13, sides: 6), ring(tree + SIMD3(0.05, 0.8, 0), x * 0.09, z * 0.09, sides: 6), ring(tree + SIMD3(-0.05, 1.5, 0.05), x * 0.05, z * 0.05, sides: 6),
                      ring(tree + SIMD3(-0.12, 2.0, 0.02), .zero, .zero, sides: 6)], color: SIMD3(0.25, 0.20, 0.18), caps: false, variation: 0.12, dice: &dice)
        for (from, reach) in [(Float(0.9), SIMD3<Float>(0.5, 0.45, 0.1)), (1.2, SIMD3(-0.4, 0.4, 0.3)), (1.45, SIMD3(0.2, 0.35, -0.4))] {
            let root = tree + y * from
            mesh.addLoft([ring(root, x * 0.035, z * 0.035, sides: 4), ring(root + reach, .zero, .zero, sides: 4)], color: SIMD3(0.25, 0.20, 0.18), caps: false, dice: &dice)
        }
        // Gold, spilling out from under the crag.
        let hoard = SIMD3<Float>(1.55, 0, 1.35)
        mesh.glow = 0.25
        mesh.addBlob(center: hoard + y * 0.05, radii: SIMD3(0.55, 0.2, 0.45), color: SIMD3(0.95, 0.72, 0.20), detail: 2, jitter: 0.14, variation: 0.22, dice: &dice)
        for _ in 0..<26 {
            let at = hoard + SIMD3(0.75 * dice.roll(), 0.03, 0.65 * dice.roll())
            mesh.addLoft([ring(at, x * 0.045, z * 0.045, sides: 6), ring(at + y * 0.012, x * 0.045, z * 0.045, sides: 6)], color: SIMD3(1.0, 0.80, 0.25), variation: 0.15, dice: &dice)
        }
        mesh.glow = 0.5
        mesh.addBlob(center: hoard + SIMD3(0.1, 0.24, 0.05), radii: SIMD3(0.06, 0.07, 0.06), color: SIMD3(0.85, 0.15, 0.25), detail: 0, jitter: 0.1, dice: &dice)
        mesh.addBlob(center: hoard + SIMD3(-0.25, 0.2, 0.2), radii: SIMD3(0.05, 0.06, 0.05), color: SIMD3(0.2, 0.6, 0.95), detail: 0, jitter: 0.1, dice: &dice)
        mesh.glow = 0
        mesh.addBox(center: hoard + SIMD3(0.3, 0.3, -0.1), half: SIMD3(0.012, 0.3, 0.035), color: SIMD3(0.70, 0.72, 0.76), dice: &dice)
        mesh.addBox(center: hoard + SIMD3(0.3, 0.52, -0.1), half: SIMD3(0.02, 0.018, 0.1), color: SIMD3(0.80, 0.62, 0.22), dice: &dice)

        // The dragon's hide is rounded: its faces keep their own shades, which
        // read as scales, but they are lit as one curved surface (smoothing).
        // Horns, spikes, teeth and claws keep their edges.
        /// A scaly length of dragon along a spine: rings from `from` to `to`
        /// of the way along, as thick as `girth` says there (up and down, and
        /// across), each ring's faces a shade of their own. A paler strip
        /// runs along underneath, and a row of spikes along the top.
        func length(_ spine: Spine, from: Float = 0, to: Float = 1, rings: Int, girth: (Float) -> SIMD2<Float>, across: SIMD3<Float>? = nil, spikes: Float = 0,
                    tip: Bool = true, skin: Skin) {
            var hide: [[SIMD3<Float>]] = [], under: [[SIMD3<Float>]] = []
            for step in 0...rings {
                let share = from + (to - from) * Float(step) / Float(rings)
                let (point, forward) = spine.at(share)
                let side = across ?? simd_normalize(simd_cross(y, forward)), up = simd_normalize(simd_cross(forward, side))
                var size = girth(share)
                if step == rings && tip { size = .zero }
                hide.append(ring(point, up * size.x, side * size.y, sides: 8, phase: step % 2 == 0 ? 0 : 0.5))
                under.append(ring(point - up * size.x * 0.42, up * size.x * 0.68, side * size.y * 0.66, sides: 6, phase: step % 2 == 0 ? 0 : 0.5))
                if spikes > 0 && step % 2 == 1 && step < rings {
                    let root = point + up * size.x * 0.9, tall = spikes * (0.6 + size.x)
                    mesh.addLoft([ring(root, forward * tall * 0.5, side * 0.022, sides: 4), ring(root + up * tall - forward * tall * 0.4, .zero, .zero, sides: 4)],
                                 color: horn * 0.9, caps: false, variation: 0.1, dice: &dice, skin: skin)
                }
            }
            mesh.smoothing = 1.1
            mesh.addLoft(hide, color: scale, caps: !tip, variation: 0.2, dice: &dice, skin: skin)
            mesh.addLoft(under, color: belly, caps: false, variation: 0.1, dice: &dice, skin: skin)
            mesh.smoothing = 0
        }
        /// Girths given at even steps along a length, read off anywhere between.
        func girths(_ keys: [SIMD2<Float>]) -> (Float) -> SIMD2<Float> {
            { share in
                let place = min(max(share, 0), 1) * Float(keys.count - 1), lower = min(Int(place), keys.count - 2)
                return simd_mix(keys[lower], keys[lower + 1], SIMD2(repeating: place - Float(lower)))
            }
        }

        // The body, crouched along x on top of the crag, its chest forward
        // and higher. The front of it follows the chest bone, which breathes.
        let heart = SIMD3<Float>(0.35, 1.8, 0)
        let trunk = Spine(through: [SIMD3(-0.95, 1.55, 0), SIMD3(-0.4, 1.63, 0), SIMD3(0.3, 1.78, 0), SIMD3(0.9, 2.0, 0)])
        let breathing: Skin = { point in
            var front = min(max((point.x + 0.35) / 0.8, 0), 1)
            front = front * front * (3 - 2 * front)
            return (SIMD4(UInt32(ground), UInt32(chest), 0, 0), SIMD4(1 - front, front, 0, 0))
        }
        length(trunk, rings: 10, girth: girths([SIMD2(0.2, 0.2), SIMD2(0.36, 0.38), SIMD2(0.42, 0.42), SIMD2(0.42, 0.38), SIMD2(0.25, 0.23)]), across: -z, spikes: 0.14,
               tip: false, skin: breathing)

        // The neck: up from the chest in an S, on a chain of bones.
        let neckSpine = Spine(through: [SIMD3(0.8, 1.98, 0), SIMD3(1.1, 2.3, 0), SIMD3(1.17, 2.72, 0), SIMD3(1.05, 3.1, 0), SIMD3(1.12, 3.42, 0), SIMD3(1.36, 3.6, 0)])
        let neckSkin = neckSpine.skin(first: neck, count: neckCount)
        length(neckSpine, rings: 14, girth: girths([SIMD2(0.27, 0.25), SIMD2(0.21, 0.19), SIMD2(0.17, 0.155), SIMD2(0.15, 0.14), SIMD2(0.15, 0.14)]), across: -z, spikes: 0.17,
               tip: false, skin: neckSkin)

        // The tail: back off the crag, down its side and round its foot towards the front, ending in a blade.
        let tailSpine = Spine(through: [SIMD3(-0.8, 1.57, 0), SIMD3(-1.3, 1.42, 0.05), SIMD3(-1.72, 1.05, 0.25), SIMD3(-2.0, 0.6, 0.65), SIMD3(-1.95, 0.24, 1.2),
                                        SIMD3(-1.5, 0.12, 1.75), SIMD3(-0.8, 0.1, 2.1), SIMD3(-0.1, 0.09, 2.2), SIMD3(0.45, 0.09, 2.05)])
        let tailSkin = tailSpine.skin(first: tail, count: tailCount)
        length(tailSpine, rings: 26, girth: girths([SIMD2(0.23, 0.23), SIMD2(0.19, 0.19), SIMD2(0.15, 0.15), SIMD2(0.115, 0.115), SIMD2(0.085, 0.085), SIMD2(0.06, 0.06), SIMD2(0.035, 0.035)]),
               spikes: 0.13, skin: tailSkin)
        let (tailEnd, tailWay) = tailSpine.at(1)
        let tailSide = simd_normalize(simd_cross(y, tailWay))
        mesh.addLoft([ring(tailEnd - tailWay * 0.1, tailSide * 0.03, y * 0.02, sides: 4), ring(tailEnd + tailWay * 0.08, tailSide * 0.15, y * 0.03, sides: 4),
                      ring(tailEnd + tailWay * 0.36, .zero, .zero, sides: 4)], color: horn * 0.85, caps: false, variation: 0.1, dice: &dice, skin: rigid(tail + tailCount - 1))

        // The head, on the end of the neck, looking along +x and a little down: skull and snout, a brow over each eye, horns swept back, nostrils, teeth.
        let (crown, _) = neckSpine.at(1)
        let fore = simd_normalize(SIMD3<Float>(1, -0.16, 0)), up = simd_normalize(SIMD3<Float>(0.16, 1, 0))
        let skull = { (far: Float, high: Float, tall: Float, wide: Float) in ring(crown + fore * far + up * high, up * tall, z * wide, sides: 8, phase: 0.5) }
        mesh.smoothing = 1.1
        mesh.addLoft([skull(-0.14, 0.03, 0.12, 0.13), skull(0.02, 0.06, 0.17, 0.2), skull(0.22, 0.07, 0.165, 0.21), skull(0.4, 0.05, 0.12, 0.16), skull(0.7, 0.03, 0.085, 0.125),
                      skull(0.86, 0.03, 0.075, 0.115), skull(0.93, 0.02, 0.04, 0.07)], color: scale * 1.05, variation: 0.16, dice: &dice, skin: rigid(head))
        mesh.smoothing = 0
        for side: Float in [-1, 1] {
            mesh.addBox(center: crown + fore * 0.27 + up * 0.215 + z * 0.15 * side, half: SIMD3(0.1, 0.028, 0.045), color: scale * 0.8, dice: &dice, skin: rigid(head))
            mesh.glow = 1
            mesh.addBlob(center: crown + fore * 0.29 + up * 0.14 + z * 0.185 * side, radii: SIMD3(0.045, 0.036, 0.022), color: SIMD3(1.0, 0.82, 0.2), detail: 0, jitter: 0,
                         dice: &dice, skin: rigid(head))
            mesh.glow = 0
            mesh.addBox(center: crown + fore * 0.3 + up * 0.14 + z * 0.205 * side, half: SIMD3(0.01, 0.032, 0.006), color: dark, dice: &dice, skin: rigid(head))
            mesh.addBox(center: crown + fore * 0.86 + up * 0.095 + z * 0.06 * side, half: SIMD3(0.025, 0.012, 0.018), color: dark, dice: &dice, skin: rigid(head))
            // A long horn and a short one below it, each curving up at the tip.
            for (root, reach, thick) in [(crown + up * 0.17 + z * 0.12 * side, SIMD3<Float>(-0.62, 0.3, 0.14 * side), Float(0.055)),
                                         (crown + up * 0.02 + z * 0.18 * side - fore * 0.02, SIMD3(-0.3, 0.02, 0.14 * side), 0.035)] {
                mesh.addLoft([ring(root, up * thick, z * thick, sides: 5), ring(root + reach * 0.5 - y * 0.04, up * thick * 0.7, z * thick * 0.7, sides: 5),
                              ring(root + reach + y * 0.07, .zero, .zero, sides: 5)], color: horn, caps: false, variation: 0.08, dice: &dice, skin: rigid(head))
            }
            for tooth in 0..<5 {
                let root = crown + fore * (0.42 + 0.1 * Float(tooth)) - up * 0.04 + z * (0.125 - 0.012 * Float(tooth)) * side
                mesh.addLoft([ring(root, fore * 0.02, z * 0.014, sides: 3), ring(root - up * (tooth == 3 ? 0.1 : 0.06), .zero, .zero, sides: 3)], color: SIMD3(0.97, 0.95, 0.88),
                             caps: false, dice: &dice, skin: rigid(head))
            }
        }
        // The fire in its throat: seen between the jaws when they part.
        let throat = crown + fore * 0.38 - up * 0.07
        mesh.glow = 1
        mesh.addBlob(center: throat, radii: SIMD3(0.33, 0.035, 0.1), color: SIMD3(1.0, 0.55, 0.12), detail: 1, jitter: 0.08, variation: 0.2, dice: &dice, skin: rigid(head))
        mesh.glow = 0
        // The lower jaw, hinged at the back of the head.
        let hinge = crown + fore * 0.02 - up * 0.06
        let lower = { (far: Float, drop: Float, tall: Float, wide: Float) in ring(crown + fore * far - up * drop, up * tall, z * wide, sides: 6, phase: 0.5) }
        mesh.smoothing = 1.1
        mesh.addLoft([lower(-0.05, 0.13, 0.07, 0.15), lower(0.25, 0.15, 0.065, 0.16), lower(0.6, 0.12, 0.045, 0.115), lower(0.84, 0.1, 0.03, 0.08)], color: scale * 0.9,
                     variation: 0.16, dice: &dice, skin: rigid(jaw))
        mesh.smoothing = 0
        mesh.smoothing = 1.1
        mesh.addLoft([lower(0.05, 0.2, 0.03, 0.09), lower(0.6, 0.15, 0.02, 0.07)], color: belly, variation: 0.1, dice: &dice, skin: rigid(jaw))
        mesh.smoothing = 0
        for side: Float in [-1, 1] {
            for tooth in 0..<4 {
                let root = crown + fore * (0.47 + 0.1 * Float(tooth)) - up * 0.085 + z * (0.1 - 0.012 * Float(tooth)) * side
                mesh.addLoft([ring(root, fore * 0.018, z * 0.012, sides: 3), ring(root + up * 0.055, .zero, .zero, sides: 3)], color: SIMD3(0.97, 0.95, 0.88), caps: false,
                             dice: &dice, skin: rigid(jaw))
            }
        }

        // Legs, planted on the crag (they do not move): a haunch, a shin and a clawed foot behind; an upper leg, a forearm and a foot gripping the edge in front.
        func foot(at: SIMD3<Float>, side: Float) {
            mesh.smoothing = 1.1
            mesh.addBlob(center: at + y * 0.06, radii: SIMD3(0.16, 0.08, 0.13), color: scale * 0.9, detail: 1, jitter: 0.08, variation: 0.15, dice: &dice)
            mesh.smoothing = 0
            for toe in -1...1 {
                let root = at + SIMD3(0.13, 0.06, 0.075 * Float(toe))
                mesh.addLoft([ring(root, y * 0.035, z * 0.03, sides: 4), ring(root + SIMD3(0.12, 0.0, 0.02 * Float(toe)), y * 0.028, z * 0.024, sides: 4),
                              ring(root + SIMD3(0.24, -0.09, 0.03 * Float(toe)), .zero, .zero, sides: 4)], color: horn, caps: false, variation: 0.08, dice: &dice)
            }
        }
        let limb = { (at: SIMD3<Float>, thick: Float) in ring(at, x * thick, z * thick, sides: 6) }
        for side: Float in [-1, 1] {
            mesh.smoothing = 1.1
            mesh.addBlob(center: SIMD3(-0.42, 1.58, 0.4 * side), radii: SIMD3(0.36, 0.34, 0.17), color: scale * 0.95, detail: 1, jitter: 0.07, variation: 0.18, dice: &dice)
            mesh.smoothing = 0
            mesh.smoothing = 1.1
            mesh.addLoft([limb(SIMD3(-0.2, 1.5, 0.5 * side), 0.11), limb(SIMD3(-0.42, 1.34, 0.55 * side), 0.085), limb(SIMD3(-0.3, 1.25, 0.56 * side), 0.08)], color: scale * 0.9,
                         variation: 0.16, dice: &dice)
            mesh.smoothing = 0
            foot(at: SIMD3(-0.22, 1.2, 0.57 * side), side: side)
            mesh.smoothing = 1.1
            mesh.addLoft([limb(SIMD3(0.55, 1.85, 0.3 * side), 0.15), limb(SIMD3(0.45, 1.58, 0.42 * side), 0.11), limb(SIMD3(0.62, 1.3, 0.44 * side), 0.08)], color: scale * 0.95,
                         variation: 0.16, dice: &dice, skin: breathing)
            mesh.smoothing = 0
            foot(at: SIMD3(0.66, 1.22, 0.44 * side), side: side)
        }

        // The wings, folded: an arm up and back from each shoulder to the
        // wrist, and from the wrist three long fingers fanned back along the
        // body with the membrane between them. The arm is one bone; the
        // fingers are another, which opens and closes the fan.
        var shoulders: [SIMD3<Float>] = [], wrists: [SIMD3<Float>] = []
        for (index, side) in [Float(1), -1].enumerated() {
            let upper = wings + 2 * index, outer = upper + 1
            let shoulder = SIMD3<Float>(0.42, 2.12, 0.27 * side), wrist = shoulder + SIMD3(-0.42, 0.95, 0.3 * side)
            shoulders.append(shoulder)
            wrists.append(wrist)
            let tips = [wrist + SIMD3(-1.75, 0.2, 0.22 * side), wrist + SIMD3(-1.7, -0.62, 0.3 * side), wrist + SIMD3(-1.2, -1.2, 0.22 * side), wrist + SIMD3(-0.55, -1.25, 0.08 * side)]
            let bar = { (at: SIMD3<Float>, thick: Float) in ring(at, x * thick, z * thick, sides: 5) }
            mesh.smoothing = 1.1
            mesh.addLoft([bar(shoulder - y * 0.1, 0.085), bar(simd_mix(shoulder, wrist, SIMD3(repeating: 0.5)), 0.06), bar(wrist, 0.05)], color: scale, variation: 0.16, dice: &dice,
                         skin: rigid(upper))
            mesh.smoothing = 0
            mesh.addLoft([ring(wrist, x * 0.035, z * 0.035, sides: 4), ring(wrist + SIMD3(0.12, 0.2, 0), .zero, .zero, sides: 4)], color: horn, caps: false, dice: &dice, skin: rigid(upper))
            for (number, tip) in tips.enumerated() {
                mesh.addLoft([ring(wrist, y * 0.04, z * 0.04, sides: 4), ring(simd_mix(wrist, tip, SIMD3(repeating: 0.6)), y * 0.026, z * 0.026, sides: 4),
                              ring(tip, .zero, .zero, sides: 4)], color: number == 0 ? scale : scale * 0.85, caps: false, variation: 0.12, dice: &dice, skin: rigid(outer))
            }
            // The membrane, in strips from the wrist out, its edge drawn in between the finger tips.
            for (from, to) in zip(tips, tips.dropFirst()) {
                let strips = 5
                for strip in 0..<strips {
                    let near = Float(strip) / Float(strips), far = Float(strip + 1) / Float(strips)
                    let edge = { (finger: SIMD3<Float>, other: SIMD3<Float>, share: Float) in simd_mix(wrist, finger, SIMD3(repeating: share)) }
                    var corners = [edge(from, to, near), edge(from, to, far), edge(to, from, far), edge(to, from, near)]
                    if strip == strips - 1 {
                        // The last strip ends in a scallop: its outer edge sags towards the wrist in the middle.
                        let sag = simd_mix((from + to) * 0.5, wrist, SIMD3(repeating: 0.14))
                        corners = [corners[0], corners[1], sag, corners[2], corners[3]]
                    }
                    mesh.addFin(corners, color: membrane * (1 + 0.1 * dice.roll()) * (1 - 0.22 * near), skin: rigid(outer))
                }
            }
            // A last fold of membrane from the hindmost finger back to the body.
            let flank = SIMD3<Float>(-0.1, 1.95, 0.33 * side)
            let folding: Skin = { point in simd_distance(point, flank) < 0.01 ? (SIMD4(UInt32(ground), 0, 0, 0), SIMD4(1, 0, 0, 0)) : (SIMD4(UInt32(outer), 0, 0, 0), SIMD4(1, 0, 0, 0)) }
            mesh.addFin([wrist, tips[3], flank], color: membrane * 0.8, skin: folding)
        }

        /// How wide the jaws are, 0...1: shut most of the time, opening in a slow roar every nine seconds or so.
        func gape(_ time: Float) -> Float {
            let turn = (time / 9).truncatingRemainder(dividingBy: 1) * 9
            let rise = min(max((turn - 0.6) / 1.1, 0), 1), fall = min(max((turn - 3.3) / 1.2, 0), 1)
            let open = rise * rise * (3 - 2 * rise) - fall * fall * (3 - 2 * fall)
            return open * (0.9 + 0.1 * sin(time * 9))
        }

        /// The bones at a moment.
        func bones(at time: Float?) -> [simd_float4x4] {
            var bones = [simd_float4x4](repeating: matrix_identity_float4x4, count: boneCount)
            guard let time else { return bones }
            let open = gape(time)
            // Breathing: the chest swells and lifts, and everything that grows out of it rides up with it.
            let breath = 0.5 + 0.5 * sin(time * 1.5)
            bones[chest] = .translation(heart + y * 0.025 * breath) * .scale(SIMD3(1 + 0.02 * breath, 1 + 0.06 * breath, 1 + 0.09 * breath)) * .translation(-heart)
            let rise = simd_float4x4.translation(SIMD3(0, 0.045 * breath, 0))
            // The neck: each bone turns a little on the one before, so the
            // sway runs up it as a wave; in a roar it straightens up and reaches forward.
            var parent = rise
            for link in 0..<neckCount {
                let pivot = neckSpine.at(Float(link) / Float(neckCount)).point
                let nod = 0.05 * sin(time * 0.9 - Float(link) * 0.8) + (link < 2 ? -0.1 : 0.16) * open
                let sway = 0.085 * sin(time * 0.55 - Float(link) * 0.6) + 0.03 * sin(time * 1.3 + Float(link))
                parent = parent * .turn(nod, about: z, through: pivot) * .turn(sway, about: y, through: pivot)
                bones[neck + link] = parent
            }
            // The head looks about, tips back as the jaws open, and the lower jaw drops.
            bones[head] = parent * .turn(0.1 * sin(time * 0.7 + 1) + 0.22 * open, about: z, through: crown) * .turn(0.16 * sin(time * 0.43 + 2), about: y, through: crown)
            bones[jaw] = bones[head] * .turn(-0.02 - 0.62 * open, about: z, through: hinge)
            // The tail: a slow wave along it, stronger towards the tip, which flicks.
            parent = matrix_identity_float4x4
            for link in 0..<tailCount {
                let pivot = tailSpine.at(Float(link) / Float(tailCount)).point
                let far = Float(link) / Float(tailCount - 1)
                let curl = (0.03 + 0.1 * far) * sin(time * 1.1 - Float(link) * 0.9) + 0.1 * far * far * sin(time * 2.7 - Float(link))
                let lift = link >= 4 ? 0.05 * far * (1 + sin(time * 1.1 - Float(link) * 0.9 + 1)) : 0
                parent = parent * .turn(curl, about: y, through: pivot) * .turn(lift, about: tailSide, through: pivot)
                bones[tail + link] = parent
            }
            // The wings lift away from the body and settle back, slowly, the
            // fan of fingers opening as they lift; they flare in a roar.
            for (index, side) in [Float(1), -1].enumerated() {
                let upper = wings + 2 * index
                let slow = 0.5 + 0.5 * sin(time * 0.75 + Float(index) * 0.4)
                let lift = 0.05 + 0.2 * slow + 0.3 * open
                bones[upper] = rise * .turn(lift * side, about: x, through: shoulders[index]) * .turn(0.06 * slow + 0.1 * open, about: z, through: shoulders[index])
                bones[upper + 1] = bones[upper] * .turn(-(0.04 + 0.13 * slow + 0.2 * open), about: z, through: wrists[index])
                    * .turn((0.05 + 0.1 * slow + 0.15 * open) * side, about: y, through: wrists[index])
            }
            return bones
        }

        var model = BoundModel(mesh: mesh, spacing: LowPoly.spacing * 0.9, reach: 1.15)
        model.doubleSided = true
        model.framing = (SIMD3(-0.1, 1.75, 0.2), 2.9)
        var demo = DemoModel(name: "dragon", model: model, isAnimated: true, pose: bones(at:))
        demo.lamps = { time in
            // The fire in its throat is a lamp that rides the head, as bright as the jaws are wide.
            let at = bones(at: time)[head] * SIMD4(throat + fore * 0.35, 1)
            let open = time.map { gape($0) } ?? 0
            let flicker = time.map { 0.9 + 0.1 * sin($0 * 17) } ?? 1
            return [Lamp(kind: .point, position: SIMD3(at.x, at.y, at.z), color: SIMD3(1.0, 0.5, 0.15) * (0.12 + 3.4 * open) * flicker, range: 3.2, absolute: true),
                    Lamp(kind: .point, position: hoard + y * 0.5, color: SIMD3(1.0, 0.75, 0.3) * 0.7, range: 1.8, absolute: true)]
        }
        return demo
    }
}
