import Foundation
import simd

/// Props and surfaces the scenes share, so that a barrel is the same barrel
/// in the tavern and on the quay. Each adds to the mesh, on the bones the
/// `skin` names, and those that carry a flame return where its light is.
extension SkinnedMesh {
    private static var x: SIMD3<Float> { SIMD3(1, 0, 0) }
    private static var y: SIMD3<Float> { SIMD3(0, 1, 0) }
    private static var z: SIMD3<Float> { SIMD3(0, 0, 1) }

    /// A floor of planks running along x, from `corner`, each its own length and shade.
    mutating func addPlanks(corner: SIMD3<Float>, across: Float, deep: Float, color: SIMD3<Float>, width: Float = 0.25,
                            dice: inout Dice, skin: Skin = rigid(0)) {
        // Under the cracks between the planks, the dark of what is below them.
        addBacking([corner + SIMD3(0, 0.002, 0), corner + SIMD3(across, 0.002, 0), corner + SIMD3(across, 0.002, deep), corner + SIMD3(0, 0.002, deep)],
                   color: color * 0.7, awayFrom: corner - SkinnedMesh.y * 100, skin: skin)
        var row: Float = 0
        while row < deep - 1e-3 {
            let wide = min(width, deep - row)
            var start: Float = -0.8 * abs(dice.roll())
            while start < across {
                let length = 1.2 + 0.8 * abs(dice.roll())
                let from = max(start, 0), to = min(start + length, across)
                if to - from > 0.02 {
                    let low = corner + SIMD3(from, 0.004, row)
                    addFace([low + SIMD3(0.008, 0, 0.008), low + SIMD3(to - from - 0.008, 0, 0.008),
                             low + SIMD3(to - from - 0.008, 0, wide - 0.008), low + SIMD3(0.008, 0, wide - 0.008)],
                            color: color, awayFrom: corner - SkinnedMesh.y * 100, shade: 1 + 0.14 * dice.roll(), skin: skin)
                }
                start += length
            }
            row += width
        }
    }

    /// A floor of square flagstones or tiles from `corner`, in two colours, some of them mossy.
    mutating func addFlagstones(corner: SIMD3<Float>, across: Int, deep: Int, size: Float, _ first: SIMD3<Float>, _ second: SIMD3<Float>,
                                mossy: Float = 0, moss: SIMD3<Float> = SIMD3(0.40, 0.55, 0.30), dice: inout Dice, skin: Skin = rigid(0)) {
        // Under the joints between the stones, the bed they are laid in.
        let far = SIMD3(Float(across) * size, 0.002, Float(deep) * size)
        addBacking([corner + SIMD3(0, 0.002, 0), corner + SIMD3(far.x, 0.002, 0), corner + far, corner + SIMD3(0, 0.002, far.z)],
                   color: (first + second) * 0.4, awayFrom: corner - SkinnedMesh.y * 100, skin: skin)
        for i in 0..<across {
            for j in 0..<deep {
                let low = corner + SIMD3(Float(i) * size, 0.004, Float(j) * size)
                var color = (i + j) % 2 == 0 ? first : second
                if dice.roll() > 1 - 2 * mossy { color = simd_mix(color, moss, SIMD3(repeating: 0.6)) }
                addFace([low + SIMD3(0.012, 0, 0.012), low + SIMD3(size - 0.012, 0, 0.012),
                         low + SIMD3(size - 0.012, 0, size - 0.012), low + SIMD3(0.012, 0, size - 0.012)],
                        color: color, awayFrom: corner - SkinnedMesh.y * 100, shade: 1 + 0.08 * dice.roll(), skin: skin)
            }
        }
    }

    /// A flat rectangle from `origin`, `u` along and `v` up, laid as courses of bricks or stone blocks.
    mutating func addBricks(origin: SIMD3<Float>, u: SIMD3<Float>, v: SIMD3<Float>, inside: SIMD3<Float>, color: SIMD3<Float>,
                            course: Float = 0.17, length: Float = 0.36, variation: Float = 0.08, dice: inout Dice, skin: Skin = rigid(0)) {
        let width = simd_length(u), height = simd_length(v)
        guard width > 1e-4, height > 1e-4 else { return }
        let rows = max(Int((height / course).rounded()), 1), along = u / width
        for row in 0..<rows {
            let low = v * (Float(row) / Float(rows)), high = v * (Float(row + 1) / Float(rows))
            var start: Float = row % 2 == 0 ? 0 : -length / 2
            while start < width - 1e-4 {
                let from = max(start, 0), to = min(start + length, width)
                if to - from > 1e-4 {
                    addFace([origin + along * from + low, origin + along * to + low, origin + along * to + high, origin + along * from + high],
                            color: color, awayFrom: inside, shade: 1 + variation * dice.roll(), skin: skin)
                }
                start += length
            }
        }
    }

    /// A barrel with iron hoops, its axis along `along` from `at`.
    mutating func addBarrel(at: SIMD3<Float>, along: SIMD3<Float> = SIMD3(0, 1, 0), radius: Float = 0.26, tall: Float = 0.72,
                            color: SIMD3<Float> = SIMD3(0.52, 0.36, 0.22), dice: inout Dice, skin: Skin = rigid(0)) {
        let along = simd_normalize(along)
        let u = simd_normalize(simd_cross(along, abs(along.y) > 0.9 ? SkinnedMesh.x : SkinnedMesh.y)), v = simd_cross(along, u)
        let before = smoothing
        smoothing = 1.0
        addLoft([ring(at, u * radius * 0.84, v * radius * 0.84, sides: 10), ring(at + along * tall * 0.5, u * radius, v * radius, sides: 10),
                 ring(at + along * tall, u * radius * 0.84, v * radius * 0.84, sides: 10)], color: color, variation: 0.12, dice: &dice, skin: skin)
        smoothing = before
        for hoop: Float in [0.14, 0.86] {
            let wide = radius * (0.84 + 0.16 * (1 - abs(hoop * 2 - 1)) * 1.3) + 0.008
            addLoft([ring(at + along * tall * (hoop - 0.03), u * wide, v * wide, sides: 10),
                     ring(at + along * tall * (hoop + 0.03), u * wide, v * wide, sides: 10)],
                    color: SIMD3(0.14, 0.13, 0.14), caps: false, dice: &dice, skin: skin)
        }
    }

    /// A wooden crate: a box with darker battens round its edges.
    mutating func addCrate(center: SIMD3<Float>, half: SIMD3<Float>, color: SIMD3<Float> = SIMD3(0.58, 0.42, 0.26),
                           dice: inout Dice, skin: Skin = rigid(0)) {
        addBox(center: center, half: half, color: color, dice: &dice, skin: skin)
        let batten = min(half.x, min(half.y, half.z)) * 0.16
        for i: Float in [-1, 1] {
            for j: Float in [-1, 1] {
                addBox(center: center + SIMD3(i * half.x, 0, j * half.z), half: SIMD3(batten, half.y + batten * 0.5, batten), color: color * 0.7, dice: &dice, skin: skin)
                addBox(center: center + SIMD3(i * half.x, j * half.y, 0), half: SIMD3(batten, batten, half.z + batten * 0.5), color: color * 0.7, dice: &dice, skin: skin)
                addBox(center: center + SIMD3(0, i * half.y, j * half.z), half: SIMD3(half.x + batten * 0.5, batten, batten), color: color * 0.7, dice: &dice, skin: skin)
            }
        }
    }

    /// A round column on a square base, with a capital if it still stands whole.
    mutating func addColumn(at: SIMD3<Float>, tall: Float, radius: Float = 0.18, color: SIMD3<Float> = SIMD3(0.86, 0.84, 0.76),
                            capital: Bool = true, dice: inout Dice, skin: Skin = rigid(0)) {
        let x = SkinnedMesh.x, y = SkinnedMesh.y, z = SkinnedMesh.z
        addBox(center: at + y * radius * 0.33, half: SIMD3(radius * 1.33, radius * 0.33, radius * 1.33), color: color, dice: &dice, skin: skin)
        let before = smoothing
        smoothing = 1.0
        addLoft([ring(at + y * radius * 0.66, x * radius, z * radius, sides: 10), ring(at + y * tall * 0.5, x * radius * 0.92, z * radius * 0.92, sides: 10),
                 ring(at + y * tall, x * radius * 0.84, z * radius * 0.84, sides: 10)], color: color, variation: 0.05, dice: &dice, skin: skin)
        smoothing = before
        if capital { addBox(center: at + y * (tall + radius * 0.4), half: SIMD3(radius * 1.28, radius * 0.4, radius * 1.28), color: color, dice: &dice, skin: skin) }
    }

    /// A flame: an orange cone with a yellow core, glowing. Put it on a bone of
    /// its own (`flameSkin`) and pose that with `Flame.bone` to make it dance.
    /// Returns where its light is.
    @discardableResult
    mutating func addFlame(root: SIMD3<Float>, tall: Float = 0.3, wide: Float = 0.08, color: SIMD3<Float> = SIMD3(1.0, 0.55, 0.12),
                           dice: inout Dice, skin: Skin = rigid(0)) -> SIMD3<Float> {
        let x = SkinnedMesh.x, y = SkinnedMesh.y, z = SkinnedMesh.z
        let before = glow
        glow = 1
        addLoft([ring(root, x * wide, z * wide, sides: 5), ring(root + y * tall * 0.4, x * wide * 0.75, z * wide * 0.8, sides: 5, phase: 0.4),
                 ring(root + y * tall, .zero, .zero, sides: 5)], color: color, caps: false, variation: 0.2, dice: &dice, skin: skin)
        addLoft([ring(root + y * tall * 0.05, x * wide * 0.5, z * wide * 0.5, sides: 4), ring(root + y * tall * 0.6, .zero, .zero, sides: 4)],
                color: simd_mix(color, SIMD3(1, 1, 0.7), SIMD3(repeating: 0.6)), caps: false, dice: &dice, skin: skin)
        glow = before
        return root + y * tall * 0.5
    }

    /// A torch in an iron bracket on a wall: `at` is the point on the wall, `out` the way the wall faces. Returns where its light is.
    @discardableResult
    mutating func addTorch(at: SIMD3<Float>, out: SIMD3<Float>, dice: inout Dice, skin: @escaping Skin = rigid(0), flameSkin: Skin? = nil) -> SIMD3<Float> {
        let out = simd_normalize(out), y = SkinnedMesh.y
        let side = simd_normalize(simd_cross(y, out))
        let iron = SIMD3<Float>(0.14, 0.13, 0.14)
        addLoft([ring(at, side * 0.02, y * 0.02, sides: 4), ring(at + out * 0.14, side * 0.02, y * 0.02, sides: 4)], color: iron, dice: &dice, skin: skin)
        let foot = at + out * 0.14 - y * 0.12, head = at + out * 0.2 + y * 0.2
        let across = simd_normalize(simd_cross(head - foot, side))
        addLoft([ring(foot, side * 0.022, across * 0.022, sides: 5), ring(head, side * 0.04, across * 0.04, sides: 5)],
                color: SIMD3(0.36, 0.25, 0.16), dice: &dice, skin: skin)
        return addFlame(root: head, tall: 0.24, wide: 0.06, dice: &dice, skin: flameSkin ?? skin)
    }

    /// A lantern: an iron frame round a glowing light, hanging by a short chain from `top`. Returns where its light is.
    @discardableResult
    mutating func addLantern(top: SIMD3<Float>, chain: Float = 0.3, color: SIMD3<Float> = SIMD3(1.0, 0.78, 0.4),
                             dice: inout Dice, skin: Skin = rigid(0)) -> SIMD3<Float> {
        let y = SkinnedMesh.y, iron = SIMD3<Float>(0.14, 0.13, 0.14)
        let centre = top - y * (chain + 0.12)
        addBox(center: top - y * chain * 0.5, half: SIMD3(0.008, chain * 0.5, 0.008), color: iron, dice: &dice, skin: skin)
        for end: Float in [-1, 1] { addBox(center: centre + y * 0.115 * end, half: SIMD3(0.08, 0.015, 0.08), color: iron, dice: &dice, skin: skin) }
        for (i, j) in [(Float(-1), Float(-1)), (1, -1), (-1, 1), (1, 1)] {
            addBox(center: centre + SIMD3(i * 0.068, 0, j * 0.068), half: SIMD3(0.008, 0.1, 0.008), color: iron, dice: &dice, skin: skin)
        }
        let before = glow
        glow = 1
        addBox(center: centre, half: SIMD3(0.058, 0.1, 0.058), color: color, dice: &dice, skin: skin)
        glow = before
        return centre
    }

    /// A fir tree: a trunk and tiers of dark needles.
    mutating func addConifer(at: SIMD3<Float>, tall: Float = 2.2, color: SIMD3<Float> = SIMD3(0.16, 0.38, 0.24), dice: inout Dice, skin: Skin = rigid(0)) {
        let x = SkinnedMesh.x, y = SkinnedMesh.y, z = SkinnedMesh.z
        addLoft([ring(at, x * tall * 0.05, z * tall * 0.05, sides: 6), ring(at + y * tall * 0.4, x * tall * 0.03, z * tall * 0.03, sides: 6)],
                color: SIMD3(0.36, 0.25, 0.17), dice: &dice, skin: skin)
        for tier in 0..<4 {
            let low = tall * (0.2 + 0.19 * Float(tier)), wide = tall * (0.3 - 0.06 * Float(tier))
            addLoft([ring(at + y * low, x * wide, z * wide, sides: 7, phase: Float(tier) * 0.4), ring(at + y * (low + tall * 0.3), .zero, .zero, sides: 7)],
                    color: color * (1 + 0.08 * Float(tier)), variation: 0.1, dice: &dice, skin: skin)
        }
    }

    /// A broad-leaved tree: a trunk and a few rounded clumps of leaves.
    mutating func addBroadleaf(at: SIMD3<Float>, tall: Float = 2.4, color: SIMD3<Float> = SIMD3(0.25, 0.58, 0.28), dice: inout Dice, skin: Skin = rigid(0)) {
        let x = SkinnedMesh.x, y = SkinnedMesh.y, z = SkinnedMesh.z
        let before = smoothing
        smoothing = 1.2
        addLoft([ring(at, x * tall * 0.07, z * tall * 0.07, sides: 6), ring(at + y * tall * 0.55, x * tall * 0.04, z * tall * 0.04, sides: 6, phase: 0.4)],
                color: SIMD3(0.45, 0.30, 0.20), variation: 0.1, dice: &dice, skin: skin)
        for clump in 0..<4 {
            let angle = Float(clump) * 1.9 + dice.roll()
            let offset = clump == 0 ? SIMD3<Float>(0, tall * 0.78, 0) : SIMD3(cos(angle) * tall * 0.2, tall * (0.62 + 0.06 * dice.roll()), sin(angle) * tall * 0.2)
            let size = tall * (clump == 0 ? 0.3 : 0.2)
            addBlob(center: at + offset, radii: SIMD3(size, size * 0.85, size), color: color * (1 + 0.1 * dice.roll()), dice: &dice, skin: skin)
        }
        smoothing = before
    }

    /// A rough rock.
    mutating func addRock(at: SIMD3<Float>, size: Float, color: SIMD3<Float> = SIMD3(0.56, 0.56, 0.60), dice: inout Dice, skin: Skin = rigid(0)) {
        addBlob(center: at, radii: SIMD3(size * (1.2 + 0.2 * dice.roll()), size * 0.75, size * (1 + 0.2 * dice.roll())), color: color, detail: 0,
                jitter: 0.22, variation: 0.1, dice: &dice, skin: skin)
    }

    /// A banner hanging from `top` (the middle of its upper edge), across `side`, seen from both sides, with a darker band and a swallow tail.
    mutating func addBanner(top: SIMD3<Float>, side: SIMD3<Float>, wide: Float, drop: Float, color: SIMD3<Float>, skin: Skin = rigid(0)) {
        let side = simd_normalize(side) * wide * 0.5, y = SkinnedMesh.y
        addFin([top - side, top + side, top + side - y * drop * 0.25, top - side - y * drop * 0.25], color: color, skin: skin)
        addFin([top - side - y * drop * 0.25, top + side - y * drop * 0.25, top + side - y * drop * 0.35, top - side - y * drop * 0.35], color: color * 0.6, skin: skin)
        addFin([top - side - y * drop * 0.35, top + side - y * drop * 0.35, top + side - y * drop, top - y * drop * 0.82, top - side - y * drop], color: color, skin: skin)
    }
}

/// Fire that moves: the pose of a flame's bone, and the lamp it makes.
enum Flame {
    /// The bone matrix of a flame rooted at `root`: it stretches, shrinks and leans at a pace of its own.
    static func bone(root: SIMD3<Float>, time: Float, seed: Float = 0) -> simd_float4x4 {
        let t = time * (7 + seed * 1.7) + seed * 2.1
        let tall = 1 + 0.25 * sin(t) + 0.12 * sin(t * 2.3 + 1)
        let lean = simd_float4x4.turn(0.12 * sin(t * 0.7), about: SIMD3(1, 0, 0), through: .zero)
        let stretch = simd_float4x4.scale(SIMD3(1 - 0.1 * sin(t), tall, 1))
        return .translation(root) * lean * stretch * .translation(-root)
    }

    /// A point lamp for a fire at `position` (in the model's space), wavering with time; nil is the rest pose, steady.
    static func lamp(at position: SIMD3<Float>, color: SIMD3<Float> = SIMD3(1.0, 0.55, 0.2), strength: Float = 1, range: Float = 3,
                     time: Float?, seed: Float = 0) -> Lamp {
        var waver: Float = 1
        if let time {
            let slow = sin(time * 11 + seed * 3), quick = sin(time * 23 + 1 + seed)
            waver = 0.87 + 0.08 * slow + 0.05 * quick
        }
        return Lamp(kind: .point, position: position, color: color * strength * waver, range: range, absolute: true)
    }
}

/// The options each scene asks for when it is chosen; see `DemoModel.defaults`.
/// Each scene's file adds its own.
enum SceneDefaults {}

extension LowPoly {
    /// Stands in for a scene that is not built yet.
    static func placeholder(_ name: String) -> DemoModel {
        var mesh = SkinnedMesh()
        var dice = Dice(1)
        mesh.addBox(center: SIMD3(0, 0.5, 0), half: SIMD3(0.5, 0.5, 0.5), color: SIMD3(0.6, 0.6, 0.6), dice: &dice)
        return DemoModel(name: name, model: BoundModel(mesh: mesh, spacing: LowPoly.spacing), isAnimated: false) { _ in [matrix_identity_float4x4] }
    }
}

/// Smooth noise over the ground, for colour that drifts in soft patches
/// rather than changing from face to face.
enum Patches {
    private static func corner(_ x: Int, _ y: Int, _ seed: Int) -> Float {
        var h = UInt32(truncatingIfNeeded: x &* 73856093 ^ y &* 19349663 ^ seed &* 83492791)
        h ^= h >> 16; h = h &* 0x7feb352d; h ^= h >> 15; h = h &* 0x846ca68b; h ^= h >> 16
        return Float(h & 0xffffff) / 16777216
    }

    /// Value noise at a point, 0 to 1, smooth, with features about one unit across.
    static func noise(_ p: SIMD2<Float>, seed: Int = 0) -> Float {
        let cell = SIMD2(p.x.rounded(.down), p.y.rounded(.down)), f = p - cell
        let w = f * f * (SIMD2(repeating: 3) - 2 * f)
        let x = Int(cell.x), y = Int(cell.y)
        let low = corner(x, y, seed) * (1 - w.x) + corner(x + 1, y, seed) * w.x
        let high = corner(x, y + 1, seed) * (1 - w.x) + corner(x + 1, y + 1, seed) * w.x
        return low * (1 - w.y) + high * w.y
    }

    /// Two octaves of it at a given patch size: broad patches with a little finer variation in them.
    static func soft(_ p: SIMD2<Float>, size: Float, seed: Int = 0) -> Float {
        (2 * noise(p / size, seed: seed) + noise(p / size * 2.3 + 11, seed: seed + 1)) / 3
    }
}

extension SkinnedMesh {
    /// Recolours the vertices added since `first` (take `positions.count`
    /// before adding them) by where each is. Vertices of different faces
    /// at one point get one colour, and colour is blended across each face,
    /// so the result ignores where the faces' edges are.
    mutating func recolor(from first: Int, _ color: (SIMD3<Float>) -> SIMD3<Float>) {
        for index in first..<positions.count { colors[index] = color(positions[index]) }
    }
}
