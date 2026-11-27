import Foundation
import simd

/// The sixteen colours of the EGA, for scenes made to be shown in them, as
/// the adventure games of the 1980s were drawn. Every surface of such a scene
/// is one of the sixteen, so the palette changes nothing but the shading: the
/// bright eight each have a dark sibling (light green and green, white and
/// light grey), and with `--palette-match hue` a surface in the light keeps
/// its colour and one in shade falls to the sibling, in two flat tones. The
/// dark eight stay themselves in any light.
enum Sixteen {
    static func color(_ hex: UInt32) -> SIMD3<Float> {
        SIMD3(Float(hex >> 16 & 255), Float(hex >> 8 & 255), Float(hex & 255)) / 255
    }
    static let black = color(0x000000), blue = color(0x0000AA), green = color(0x00AA00), cyan = color(0x00AAAA)
    static let red = color(0xAA0000), magenta = color(0xAA00AA), brown = color(0xAA5500), lightGrey = color(0xAAAAAA)
    static let darkGrey = color(0x555555), lightBlue = color(0x5555FF), lightGreen = color(0x55FF55), lightCyan = color(0x55FFFF)
    static let lightRed = color(0xFF5555), lightMagenta = color(0xFF55FF), yellow = color(0xFFFF55), white = color(0xFFFFFF)
}

/// What a scene seen from one side, like a stage, has behind it: ground that
/// runs out to the horizon, and hills, peaks and clouds standing far off.
/// All of it is covered coarsely, since it is only ever seen from a distance.
extension SkinnedMesh {
    private static var x: SIMD3<Float> { SIMD3(1, 0, 0) }
    private static var y: SIMD3<Float> { SIMD3(0, 1, 0) }
    private static var z: SIMD3<Float> { SIMD3(0, 0, 1) }

    /// Level ground round the origin out to `far`, in rings that are covered
    /// more coarsely the farther out they lie: up to eight times the grain it
    /// is added with.
    mutating func addPlain(color: SIMD3<Float>, far: Float = 70) {
        let before = grain
        var inner: Float = 0
        while inner < far {
            let outer = min(inner < 8 ? inner + 2 : inner * 1.4, far)
            grain = before * (inner < 8 ? 1 : inner < 16 ? 2 : inner < 32 ? 4 : 8)
            let count = max(Int(2 * Float.pi * outer / max(outer - inner, 2)), 16)
            // Each ring reaches a little way in under the one before, since the
            // two do not have the same corners and their edges would not meet.
            let lap = inner * 0.94
            for index in 0..<count {
                let from = Float(index) / Float(count) * 2 * .pi, to = Float(index + 1) / Float(count) * 2 * .pi
                addFace([SIMD3(cos(from) * lap, 0, sin(from) * lap), SIMD3(cos(from) * outer, 0, sin(from) * outer),
                         SIMD3(cos(to) * outer, 0, sin(to) * outer), SIMD3(cos(to) * lap, 0, sin(to) * lap)],
                        color: color, awayFrom: SIMD3(0, -100, 0))
            }
            inner = outer
        }
        grain = before
    }

    /// A rounded hill standing at `at`, `wide` across and `deep` through.
    mutating func addHill(at: SIMD3<Float>, wide: Float, deep: Float, tall: Float, color: SIMD3<Float>, sides: Int = 12, dice: inout Dice) {
        let profile: [(Float, Float)] = [(0, 1), (0.4, 0.88), (0.72, 0.62), (0.92, 0.32), (1, 0)]     // height, and how wide it is there
        let turn = dice.roll()
        addLoft(profile.map { ring(at + SkinnedMesh.y * tall * $0.0, SkinnedMesh.x * wide * 0.5 * $0.1, SkinnedMesh.z * deep * 0.5 * $0.1, sides: sides, phase: turn) },
                color: color, caps: false, variation: 0, dice: &dice)
    }

    /// A jagged peak, with snow from `snowline` of its height up if a colour for it is given.
    mutating func addPeak(at: SIMD3<Float>, wide: Float, tall: Float, color: SIMD3<Float>, snow: SIMD3<Float>? = nil, snowline: Float = 0.62,
                          sides: Int = 6, dice: inout Dice) {
        // Each corner of a ring is pushed in or out a little, so no two faces match.
        func rough(_ height: Float, _ share: Float, _ turn: Float) -> [SIMD3<Float>] {
            let centre = at + SkinnedMesh.y * tall * height
            return ring(centre, SkinnedMesh.x * wide * 0.5 * share, SkinnedMesh.z * wide * 0.5 * share, sides: sides, phase: turn).map {
                centre + ($0 - centre) * (1 + 0.22 * dice.roll())
            }
        }
        let turn = dice.roll()
        let foot = rough(0, 1, turn), shoulder = rough(snowline, 1 - snowline * 0.92, turn + 0.2)
        let top = [SIMD3<Float>](repeating: at + SkinnedMesh.y * tall + SkinnedMesh.x * wide * 0.04 * dice.roll(), count: sides)
        addLoft([foot, shoulder], color: color, caps: false, variation: 0, dice: &dice)
        addLoft([shoulder, top], color: snow ?? color, caps: false, variation: 0, dice: &dice)
    }

    /// A cloud: a row of flattened puffs, shining by itself so that it has no dark side.
    mutating func addCloud(at: SIMD3<Float>, wide: Float, color: SIMD3<Float>, dice: inout Dice, skin: Skin = rigid(0)) {
        let beforeGlow = glow, beforeSmoothing = smoothing
        (glow, smoothing) = (1, 1.2)
        let puffs = 4
        for puff in 0..<puffs {
            let along = (Float(puff) / Float(puffs - 1) - 0.5) * wide * 0.7
            let size = wide * (puff == 0 || puff == puffs - 1 ? 0.2 : 0.27 + 0.05 * dice.roll())
            addBlob(center: at + SIMD3(along, size * 0.25, 0.5 * dice.roll()), radii: SIMD3(size, size * 0.5, size * 0.6), color: color,
                    detail: 1, jitter: 0.06, variation: 0, dice: &dice, skin: skin)
        }
        // A level underside.
        addBox(center: at - SkinnedMesh.y * wide * 0.02, half: SIMD3(wide * 0.42, wide * 0.035, wide * 0.12), color: color, dice: &dice, skin: skin)
        (glow, smoothing) = (beforeGlow, beforeSmoothing)
    }

    /// A broad-leaved tree in two tones: a trunk, and a crown of rounded clumps that the light divides into its colour and the darker sibling.
    mutating func addRoundTree(at: SIMD3<Float>, tall: Float, trunk: SIMD3<Float> = Sixteen.brown, leaves: SIMD3<Float> = Sixteen.lightGreen,
                               dice: inout Dice, skin: Skin = rigid(0)) {
        let x = SkinnedMesh.x, y = SkinnedMesh.y, z = SkinnedMesh.z
        let before = smoothing
        addLoft([ring(at, x * tall * 0.07, z * tall * 0.07, sides: 6), ring(at + y * tall * 0.5, x * tall * 0.045, z * tall * 0.045, sides: 6, phase: 0.4)],
                color: trunk, variation: 0, dice: &dice, skin: skin)
        smoothing = 1.2
        let clumps: [(SIMD3<Float>, Float)] = [(SIMD3(0, 0.74, 0), 0.3), (SIMD3(-0.2, 0.6, 0.08), 0.22), (SIMD3(0.2, 0.62, -0.05), 0.22),
                                               (SIMD3(0.02, 0.58, 0.2), 0.2), (SIMD3(-0.05, 0.9, 0), 0.17)]
        for (offset, size) in clumps {
            addBlob(center: at + offset * tall + SIMD3(dice.roll(), dice.roll(), dice.roll()) * tall * 0.02,
                    radii: SIMD3(size, size * 0.82, size) * tall, color: leaves, detail: 1, jitter: 0.1, variation: 0, dice: &dice, skin: skin)
        }
        smoothing = before
    }

    /// A fir in one flat colour: a trunk and tiers of needles.
    mutating func addDarkFir(at: SIMD3<Float>, tall: Float, color: SIMD3<Float> = Sixteen.green, dice: inout Dice) {
        let x = SkinnedMesh.x, y = SkinnedMesh.y, z = SkinnedMesh.z
        addLoft([ring(at, x * tall * 0.045, z * tall * 0.045, sides: 5), ring(at + y * tall * 0.3, x * tall * 0.03, z * tall * 0.03, sides: 5)],
                color: Sixteen.brown, variation: 0, dice: &dice)
        for tier in 0..<4 {
            let low = tall * (0.16 + 0.2 * Float(tier)), wide = tall * (0.26 - 0.05 * Float(tier))
            addLoft([ring(at + y * low, x * wide, z * wide, sides: 7, phase: Float(tier) * 0.4), ring(at + y * (low + tall * 0.3), .zero, .zero, sides: 7)],
                    color: color, variation: 0, dice: &dice)
        }
    }
}
