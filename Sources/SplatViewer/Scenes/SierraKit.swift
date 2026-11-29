import Foundation
import simd

// SierraKit: helpers for scenes drawn in the style of Sierra's SCI0 adventure-game backgrounds (1988-1990):
// 320x190 art pixels, the sixteen EGA colours, 50% checkerboard dithers of exact colour pairs, a perspective
// stage seen from the front. The ega-* demos (SierraThrone, SierraCove, SierraCorridor, SierraGraveyard, SierraStudy,
// SierraGlade) are drawn with it. sierra_camera.mjs, sierra_render.mjs and sierra_check.mjs, named below, are the
// sierra-ega-art Claude Code skill's scripts: they work out a Sierra.Stage and its camera options from the horizon
// row and the hero's height and feet row, and compare a render with Sierra's own pictures.
//
// Render such scenes with --no-lit (Sierra's art has no lighting: every area is painted in its final colour),
// --palette ega --dither 1 --dither-pattern checker, and --dither-pairs for scenes whose colours use `.pairs`
// (or, for the older scenes, the --palette-match their colours were chosen for).

/// The sixteen EGA colours by name.
enum Ega: Int, CaseIterable {
    case black, blue, green, cyan, red, magenta, brown, lightGrey, darkGrey, lightBlue, lightGreen, lightCyan, lightRed, lightMagenta, yellow, white

    var color: SIMD3<Float> { Sierra.colors[rawValue] }
}

enum Sierra {
    /// The radius every Sierra-style scene gives `BoundModel.framing` (centred on the origin), so that
    /// sierra_camera.mjs can turn a wanted eye position into --target and --zoom.
    static let framingRadius: Float = 10

    /// The splat spacing to build a Sierra-style scene's `BoundModel` with (bitsplat's scenes use 0.02 or 0.04).
    /// The helpers below size their triangles from it.
    static let spacing: Float = 0.04

    /// How much nearer each `layer` step of `addPicture` brings a shape, as a share of its distance. Smaller
    /// steps let coplanar layers fight (speckle) where a surface is seen at a grazing angle; larger ones can push
    /// a layer in front of a solid prop standing on it. Five layers bring a shape 5% nearer.
    static var layerStep: Float = 0.01
    /// The same for shapes on a `.flat` plane, which faces the camera and needs far less: 0.3% of its distance.
    static var flatLayerStep: Float = 0.003

    /// How far apart `addPicture` lays splats, in art rows on the picture. With --filter 0.05 the splats must be
    /// closer than a pixel or gaps open; 0.75 leaves a margin.
    static var pictureSpacing: Float = 0.75

    static let colors: [SIMD3<Float>] = [0x000000, 0x0000AA, 0x00AA00, 0x00AAAA, 0xAA0000, 0xAA00AA, 0xAA5500, 0xAAAAAA,
                                         0x555555, 0x5555FF, 0x55FF55, 0x55FFFF, 0xFF5555, 0xFF55FF, 0xFFFF55, 0xFFFFFF].map {
        SIMD3(Float($0 >> 16 & 255), Float($0 >> 8 & 255), Float($0 & 255)) / 255
    }

    /// How much more coarsely to cover something at depth `z`, for a stage whose hero stands near z = 0 with the
    /// camera 10 to 18 units in front: an art pixel there is a few hundredths of a unit across, far off a tenth or
    /// more, and a stage covered finely everywhere passes bitsplat's limit of 8.4 million splats. The Sierra
    /// helpers below apply it themselves; multiply `mesh.grain` by it for anything else far off.
    static func depthGrain(_ z: Float) -> Float { z > -4 ? 1 : z > -14 ? 2 : z > -34 ? 4 : 8 }

    /// How the scene's checkerboards are chosen when it is rendered, which decides the colour that makes each one:
    /// - `pairs`: with --dither-pairs (and either --palette-match perceptual or hue). Every one of the 120 pairs,
    ///   black with a colour included, has its own colour, `PaletteBuilder.pairColor`. Use it for new scenes.
    /// - `perceptual`, `hue`: without --dither-pairs, with that --palette-match. A checkerboard is then always of a
    ///   pixel's two nearest palette entries, so only 45 pairs are reachable in each mode, each by a colour found
    ///   by search; `mix` substitutes a reachable pair for the rest.
    enum Match { case perceptual, hue, pairs }

    /// An authoring colour that bitsplat's EGA palette shows as a 50% checkerboard of `a` and `b` (with
    /// --palette ega --dither 1 --dither-pattern checker --no-lit, plus --dither-pairs for `.pairs`), or nil when
    /// no colour does. With `.pairs` every pair has one. Without --dither-pairs the colour is the one that stays in
    /// the pair under the largest drift, and nil means the pair's two entries are never a pixel's two nearest.
    static func pair(_ a: Ega, _ b: Ega, match: Match = .perceptual) -> SIMD3<Float>? {
        if a == b { return a.color }
        if match == .pairs { return PaletteBuilder.pairColor(a.color, b.color) }
        let key = min(a.rawValue, b.rawValue) * 16 + max(a.rawValue, b.rawValue)
        return (match == .perceptual ? perceptualPairs : huePairs)[key]
    }

    /// `pair(a, b)`, or when bitsplat cannot dither those two (only without --dither-pairs), the solid colour or
    /// pair that looks nearest to them and keeps one of the two (black and green becomes dark grey and green).
    static func mix(_ a: Ega, _ b: Ega, match: Match = .perceptual) -> SIMD3<Float> {
        if let colour = pair(a, b, match: match) { return colour }
        let key = min(a.rawValue, b.rawValue) * 16 + max(a.rawValue, b.rawValue)
        let (x, y) = (match == .perceptual ? perceptualInstead : hueInstead)[key] ?? (a.rawValue, a.rawValue)
        return pair(Ega(rawValue: x)!, Ega(rawValue: y)!, match: match) ?? Ega(rawValue: x)!.color
    }

    // Keys are 16 * the lower colour's index + the higher's. Found by emulating bitsplat's matching
    // (ShaderCommon.h matchPoint, Shaders.metal styliseArt) and checked on the GPU.
    private static let perceptualPairs: [Int: SIMD3<Float>] = [
        1: SIMD3(0.000, 0.000, 0.250), 8: SIMD3(0.125, 0.111, 0.000), 21: SIMD3(0.375, 0.000, 0.597),
        24: SIMD3(0.250, 0.153, 0.403), 25: SIMD3(0.056, 0.083, 0.958), 35: SIMD3(0.153, 0.653, 0.417),
        38: SIMD3(0.500, 0.514, 0.000), 39: SIMD3(0.708, 0.694, 0.000), 40: SIMD3(0.000, 0.458, 0.083),
        42: SIMD3(0.125, 0.833, 0.056), 54: SIMD3(0.472, 0.528, 0.333), 55: SIMD3(0.431, 0.681, 0.778),
        56: SIMD3(0.000, 0.500, 0.486), 57: SIMD3(0.000, 0.528, 0.847), 58: SIMD3(0.111, 0.847, 0.583),
        59: SIMD3(0.000, 0.847, 0.750), 69: SIMD3(0.597, 0.000, 0.375), 70: SIMD3(0.792, 0.194, 0.153),
        72: SIMD3(0.417, 0.153, 0.042), 76: SIMD3(0.847, 0.014, 0.361), 86: SIMD3(0.667, 0.347, 0.528),
        87: SIMD3(0.653, 0.431, 0.681), 88: SIMD3(0.486, 0.278, 0.542), 89: SIMD3(0.556, 0.056, 0.931),
        92: SIMD3(0.833, 0.236, 0.542), 93: SIMD3(0.847, 0.111, 0.847), 103: SIMD3(0.667, 0.528, 0.333),
        104: SIMD3(0.444, 0.389, 0.111), 108: SIMD3(0.833, 0.458, 0.111), 120: SIMD3(0.556, 0.444, 0.639),
        121: SIMD3(0.597, 0.486, 0.833), 122: SIMD3(0.653, 0.806, 0.403), 123: SIMD3(0.625, 0.833, 0.861),
        124: SIMD3(0.903, 0.542, 0.597), 125: SIMD3(0.792, 0.583, 0.958), 126: SIMD3(0.958, 0.736, 0.278),
        127: SIMD3(1.000, 0.750, 0.833), 137: SIMD3(0.292, 0.375, 0.667), 157: SIMD3(0.667, 0.458, 1.000),
        171: SIMD3(0.222, 0.944, 0.681), 174: SIMD3(0.792, 0.819, 0.042), 190: SIMD3(0.722, 0.986, 0.694),
        191: SIMD3(0.778, 0.917, 0.875), 205: SIMD3(1.000, 0.292, 0.667), 239: SIMD3(0.944, 0.903, 0.653)
    ]
    private static let huePairs: [Int: SIMD3<Float>] = [
        1: SIMD3(0.000, 0.000, 0.250), 8: SIMD3(0.000, 0.139, 0.028), 19: SIMD3(0.000, 0.444, 0.722),
        21: SIMD3(0.222, 0.000, 0.389), 24: SIMD3(0.042, 0.208, 0.444), 25: SIMD3(0.111, 0.306, 0.889),
        35: SIMD3(0.111, 0.569, 0.333), 38: SIMD3(0.486, 0.500, 0.000), 39: SIMD3(0.500, 0.625, 0.319),
        40: SIMD3(0.292, 0.403, 0.014), 42: SIMD3(0.097, 0.861, 0.361), 43: SIMD3(0.111, 0.903, 0.639),
        46: SIMD3(0.542, 0.611, 0.000), 55: SIMD3(0.444, 0.653, 0.639), 56: SIMD3(0.000, 0.375, 0.264),
        57: SIMD3(0.347, 0.653, 0.986), 59: SIMD3(0.194, 0.819, 0.917), 62: SIMD3(0.611, 0.847, 0.569),
        69: SIMD3(0.444, 0.000, 0.292), 70: SIMD3(0.639, 0.264, 0.236), 72: SIMD3(0.361, 0.042, 0.222),
        76: SIMD3(0.875, 0.292, 0.028), 87: SIMD3(0.806, 0.500, 0.750), 88: SIMD3(0.361, 0.139, 0.403),
        89: SIMD3(0.458, 0.167, 0.750), 92: SIMD3(0.875, 0.319, 0.597), 93: SIMD3(1.000, 0.444, 0.792),
        103: SIMD3(0.806, 0.597, 0.458), 104: SIMD3(0.333, 0.153, 0.042), 108: SIMD3(1.000, 0.611, 0.542),
        110: SIMD3(0.861, 0.653, 0.069), 111: SIMD3(1.000, 0.792, 0.528), 120: SIMD3(0.556, 0.458, 0.556),
        121: SIMD3(0.597, 0.611, 0.958), 123: SIMD3(0.625, 0.875, 0.875), 124: SIMD3(0.903, 0.542, 0.694),
        125: SIMD3(0.972, 0.681, 1.000), 126: SIMD3(0.639, 0.681, 0.361), 127: SIMD3(0.903, 0.778, 0.958),
        137: SIMD3(0.431, 0.333, 0.667), 171: SIMD3(0.000, 1.000, 0.722), 174: SIMD3(0.764, 1.000, 0.000),
        190: SIMD3(0.694, 1.000, 0.708), 191: SIMD3(0.722, 1.000, 1.000), 239: SIMD3(1.000, 1.000, 0.708)
    ]
    private static let perceptualInstead: [Int: (Int, Int)] = [
        2: (2, 8), 3: (3, 8), 4: (4, 8), 5: (1, 5), 6: (6, 8), 7: (7, 8), 9: (1, 9), 10: (2, 10), 11: (3, 11), 12: (4, 12),
        13: (5, 13), 14: (7, 14), 15: (7, 15), 18: (2, 8), 19: (3, 8), 20: (1, 5), 22: (5, 6), 23: (5, 7), 26: (3, 10),
        27: (3, 11), 28: (5, 12), 29: (5, 13), 30: (7, 14), 31: (7, 15), 36: (2, 6), 37: (5, 7), 41: (3, 9), 43: (3, 11),
        44: (7, 12), 45: (7, 13), 46: (7, 14), 47: (7, 15), 52: (3, 6), 53: (5, 7), 60: (7, 12), 61: (7, 13), 62: (7, 14),
        63: (7, 15), 71: (6, 7), 73: (5, 9), 74: (7, 10), 75: (7, 11), 77: (5, 13), 78: (7, 14), 79: (7, 15), 90: (7, 10),
        91: (7, 11), 94: (7, 14), 95: (7, 15), 105: (5, 9), 106: (2, 10), 107: (7, 11), 109: (5, 13), 110: (7, 14), 111: (7, 15),
        138: (3, 10), 139: (3, 11), 140: (6, 12), 141: (5, 13), 142: (7, 14), 143: (7, 15), 154: (3, 10), 155: (3, 11),
        156: (9, 13), 158: (7, 14), 159: (7, 15), 172: (7, 10), 173: (7, 10), 175: (14, 15), 188: (7, 11), 189: (7, 11),
        206: (7, 14), 207: (7, 15), 222: (7, 14), 223: (7, 15)
    ]
    private static let hueInstead: [Int: (Int, Int)] = [
        2: (2, 8), 3: (3, 8), 4: (4, 8), 5: (1, 5), 6: (6, 8), 7: (7, 8), 9: (1, 9), 10: (2, 10), 11: (3, 11), 12: (4, 12),
        13: (5, 13), 14: (6, 14), 15: (6, 15), 18: (1, 3), 20: (1, 5), 22: (1, 5), 23: (5, 7), 26: (2, 10), 27: (3, 11),
        28: (5, 12), 29: (5, 13), 30: (3, 14), 31: (6, 15), 36: (2, 6), 37: (5, 7), 41: (3, 9), 44: (7, 12), 45: (7, 13),
        47: (7, 15), 52: (3, 8), 53: (5, 7), 54: (6, 7), 58: (2, 10), 60: (7, 12), 61: (7, 13), 63: (7, 15), 71: (6, 7),
        73: (5, 9), 74: (2, 10), 75: (7, 11), 77: (5, 13), 78: (6, 14), 79: (6, 15), 86: (4, 5), 90: (2, 10), 91: (7, 11),
        94: (7, 14), 95: (6, 15), 105: (5, 9), 106: (2, 10), 107: (7, 11), 109: (5, 13), 122: (7, 14), 138: (2, 10), 139: (3, 11),
        140: (6, 12), 141: (5, 13), 142: (6, 14), 143: (6, 15), 154: (10, 11), 155: (3, 11), 156: (5, 12), 157: (5, 13),
        158: (3, 14), 159: (7, 15), 172: (2, 10), 173: (7, 13), 175: (14, 15), 188: (7, 11), 189: (7, 11), 205: (13, 13),
        206: (6, 14), 207: (6, 15), 222: (7, 14), 223: (7, 15)
    ]
}

// MARK: Building a stage

/// Sierra's rooms are stage sets seen from the front: a floor in perspective, flats behind it, a few solid
/// props, and dark flats in front framing the view. The camera looks down -z, so flats face +z.
extension SkinnedMesh {
    /// Level ground (or floor) at height `y` from z `near` to z `far` (far is the more negative), x from
    /// -wide/2 to wide/2, in one colour. Pieces far from the camera are covered more coarsely.
    mutating func addStageFloor(near: Float, far: Float, wide: Float, color: SIMD3<Float>, y: Float = 0, tile: Float = 4) {
        let before = grain
        var z = far
        while z < near - 1e-4 {
            let to = min(z + tile, near)
            grain = before * Sierra.depthGrain(to)
            var x = -wide / 2
            while x < wide / 2 - 1e-4 {
                let x1 = min(x + tile, wide / 2)
                addFace([SIMD3(x, y, z), SIMD3(x1, y, z), SIMD3(x1, y, to), SIMD3(x, y, to)], color: color, awayFrom: SIMD3(x, y - 100, z))
                x = x1
            }
            z = to
        }
        grain = before
    }

    /// A flat shape standing upright at depth `z`, facing the camera: a polygon of (x, y) points, convex or
    /// not, in order round its edge. Hills, a tree line, a cliff face, a cloud, a silhouette: Sierra drew all
    /// of these as flat shapes, so draw them as flats where they are far off or seen straight on.
    mutating func addFlat(_ outline: [SIMD2<Float>], z: Float, color: SIMD3<Float>, skin: Skin = rigid(0)) {
        let before = grain
        grain = before * Sierra.depthGrain(z)
        defer { grain = before }
        for (a, b, c) in Sierra.refine(Sierra.triangulate(outline), longest: 12 * Sierra.spacing * grain) {
            addFace([SIMD3(a.x, a.y, z), SIMD3(b.x, b.y, z), SIMD3(c.x, c.y, z)], color: color, awayFrom: SIMD3(a.x, a.y, z - 1), skin: skin)
        }
    }

    /// A flat shape lying on the ground at height `y`: a polygon of (x, z) points. Paths, shadows, banks,
    /// puddles, rugs and pools: a patch a little above what it lies on (y of 0.01 to 0.05) draws over it.
    mutating func addPatch(_ outline: [SIMD2<Float>], y: Float, color: SIMD3<Float>, skin: Skin = rigid(0)) {
        let before = grain
        defer { grain = before }
        // Each piece is covered for its own depth, so a strip running into the distance is not covered all along
        // at the density its nearest point needs.
        for (a, b, c) in Sierra.refine(Sierra.triangulate(outline), longest: 12 * Sierra.spacing * before) {
            grain = before * Sierra.depthGrain(max(a.y, b.y, c.y))
            addFace([SIMD3(a.x, y, a.y), SIMD3(b.x, y, b.y), SIMD3(c.x, y, c.y)], color: color, awayFrom: SIMD3(a.x, y - 1, a.y), skin: skin)
        }
    }

    /// A room open towards the camera, for a one-point interior: a floor, a back wall at z = -depth, side walls
    /// and, if a colour is given, a ceiling. The room runs from z = 0 (its open front) back to -depth.
    mutating func addRoomShell(width: Float, depth: Float, height: Float, floor: SIMD3<Float>, back: SIMD3<Float>,
                               left: SIMD3<Float>, right: SIMD3<Float>, ceiling: SIMD3<Float>? = nil) {
        let w = width / 2
        addFace([SIMD3(-w, 0, 0), SIMD3(w, 0, 0), SIMD3(w, 0, -depth), SIMD3(-w, 0, -depth)], color: floor, awayFrom: SIMD3(0, 100, -depth / 2))
        addFace([SIMD3(-w, 0, -depth), SIMD3(w, 0, -depth), SIMD3(w, height, -depth), SIMD3(-w, height, -depth)], color: back, awayFrom: SIMD3(0, height / 2, 100))
        addFace([SIMD3(-w, 0, 0), SIMD3(-w, 0, -depth), SIMD3(-w, height, -depth), SIMD3(-w, height, 0)], color: left, awayFrom: SIMD3(100, height / 2, -depth / 2))
        addFace([SIMD3(w, 0, 0), SIMD3(w, 0, -depth), SIMD3(w, height, -depth), SIMD3(w, height, 0)], color: right, awayFrom: SIMD3(-100, height / 2, -depth / 2))
        if let ceiling {
            addFace([SIMD3(-w, height, 0), SIMD3(w, height, 0), SIMD3(w, height, -depth), SIMD3(-w, height, -depth)], color: ceiling, awayFrom: SIMD3(0, -100, -depth / 2))
        }
    }

    /// Square tiles on a floor in two colours (a chequer), each laid a hair above the floor so it draws over it.
    mutating func addTiles(from corner: SIMD2<Float>, across: Int, deep: Int, size: Float, _ first: SIMD3<Float>, _ second: SIMD3<Float>,
                           y: Float = 0.005, gap: Float = 0) {
        for i in 0..<across {
            for j in 0..<deep {
                let x0 = corner.x + Float(i) * size + gap / 2, z0 = corner.y - Float(j) * size - gap / 2
                let x1 = x0 + size - gap, z1 = z0 - size + gap
                addFace([SIMD3(x0, y, z0), SIMD3(x1, y, z0), SIMD3(x1, y, z1), SIMD3(x0, y, z1)], color: (i + j) % 2 == 0 ? first : second,
                        awayFrom: SIMD3(x0, y - 1, z0))
            }
        }
    }

    /// A stand-in for a person, to check the scale: a body and a head `tall` high in light magenta, standing at
    /// (x, z). Measure it with `sierra_check.mjs --measure lightMagenta`, then take it out of the scene.
    mutating func addScaleFigure(at foot: SIMD2<Float>, tall: Float = 1.7, color: SIMD3<Float> = Ega.lightMagenta.color) {
        let x = foot.x, z = foot.y
        let body = tall * 0.84, head = tall - body
        addFace([SIMD3(x - tall * 0.13, 0, z), SIMD3(x + tall * 0.13, 0, z), SIMD3(x + tall * 0.13, body, z), SIMD3(x - tall * 0.13, body, z)],
                color: color, awayFrom: SIMD3(x, body / 2, z - 1))
        addFace([SIMD3(x - head * 0.4, body, z), SIMD3(x + head * 0.4, body, z), SIMD3(x + head * 0.4, tall, z), SIMD3(x - head * 0.4, tall, z)],
                color: color, awayFrom: SIMD3(x, body, z - 1))
    }
}

// MARK: Composing in picture space

/// Sierra's artists composed on the screen: the horizon on row 50, the path entering at the bottom left, the
/// tree line's foot on row 80. A `Stage` turns such picture positions into places in the scene, for the camera
/// sierra_camera.mjs printed (paste its `Sierra.Stage(...)` line). Rows run 0 (top) to 190 (bottom) and
/// columns 0 (left) to 320 (right) of the finished picture.
extension Sierra {
    struct Stage {
        var eye: SIMD3<Float>
        var pitch: Float                 // radians, looking down
        var focalRows: Float             // the lens, in art rows
        var centreRow: Float             // the rendered picture's middle row, in the finished picture's rows
        var aspect: Float = 1 / 1.2      // an art pixel's width over its height

        /// The direction from the eye through a point of the picture.
        func ray(row: Float, column: Float) -> SIMD3<Float> {
            let u = (column - 160) * aspect, v = row - centreRow
            return SIMD3(u, -v * cos(pitch) - focalRows * sin(pitch), v * sin(pitch) - focalRows * cos(pitch))
        }
        /// Where on a level plane at height `y` a point of the picture lands, as (x, z): the ground below the eye
        /// (rows below the horizon) or a ceiling above it (rows above the horizon); nil if the plane is not seen there.
        func ground(row: Float, column: Float = 160, y: Float = 0) -> SIMD2<Float>? {
            let d = ray(row: row, column: column)
            guard abs(d.y) > 1e-6 else { return nil }
            let t = (y - eye.y) / d.y
            guard t > 0 else { return nil }
            return SIMD2(eye.x + t * d.x, eye.z + t * d.z)
        }
        /// Where on an upright flat at depth `z` a point of the picture lands, as (x, y).
        func flat(z: Float, row: Float, column: Float) -> SIMD2<Float> {
            let d = ray(row: row, column: column), t = (z - eye.z) / d.z
            return SIMD2(eye.x + t * d.x, eye.y + t * d.y)
        }
        /// The depth whose ground shows on a given row.
        func z(row: Float) -> Float { ground(row: row)?.y ?? -1000 }
        /// The row on which a point of the scene appears (and its column), for checking sizes.
        func picture(_ p: SIMD3<Float>) -> SIMD2<Float> {
            let q = p - eye
            let forward = SIMD3<Float>(0, -sin(pitch), -cos(pitch)), up = SIMD3<Float>(0, cos(pitch), -sin(pitch))
            let depth = simd_dot(q, forward)
            return SIMD2(160 + q.x / depth * focalRows / aspect, centreRow - simd_dot(q, up) / depth * focalRows)
        }
        /// An outline drawn in picture coordinates, (column, row) points, laid on an upright flat at depth z, ready
        /// for `addFlat`: what is drawn there covers exactly that part of the picture (unless something nearer
        /// is in front of it).
        func flat(z: Float, picture points: [SIMD2<Float>]) -> [SIMD2<Float>] { points.map { flat(z: z, row: $0.y, column: $0.x) } }
        /// An outline drawn in picture coordinates laid on the ground at height y, ready for `addPatch`. Points
        /// above the horizon are dropped.
        func ground(picture points: [SIMD2<Float>], y: Float = 0) -> [SIMD2<Float>] { points.compactMap { ground(row: $0.y, column: $0.x, y: y) } }
        /// Scene units per art pixel across, and per row up and down, for something upright at depth z.
        func unitsPerColumn(z: Float) -> Float { (eye.z - z) * aspect / focalRows }
        func unitsPerRow(z: Float) -> Float { (eye.z - z) / focalRows }

        /// Where a point of the picture lands on a plane, in the scene; nil where the plane is not seen.
        func point(_ picture: SIMD2<Float>, on plane: Plane) -> SIMD3<Float>? {
            let d = ray(row: picture.y, column: picture.x)
            let t: Float
            switch plane {
            case .flat(let z): t = abs(d.z) > 1e-9 ? (z - eye.z) / d.z : -1
            case .level(let y): t = abs(d.y) > 1e-9 ? (y - eye.y) / d.y : -1
            case .wall(let x): t = abs(d.x) > 1e-9 ? (x - eye.x) / d.x : -1
            }
            return t > 0 ? eye + d * t : nil
        }
        /// The same point brought towards the eye along its own ray by `layer` steps of `Sierra.layerStep` (1%)
        /// of its distance: it stays exactly where it was in the picture but draws over what is on the plane itself,
        /// even where the plane is seen at a grazing angle (a floor or ceiling far off).
        func point(_ picture: SIMD2<Float>, on plane: Plane, layer: Int) -> SIMD3<Float>? {
            guard let p = point(picture, on: plane) else { return nil }
            if layer == 0 { return p }
            // A flat faces the camera, so a small step separates its layers; level planes and side walls are seen
            // at grazing angles, where layers closer than about 1% fight.
            let step: Float
            switch plane { case .flat: step = Sierra.flatLayerStep; case .level, .wall: step = Sierra.layerStep }
            return eye + (p - eye) * (1 - step * Float(layer))
        }
        /// Scene units per art row at a point, for something facing the camera there.
        func unitsPerRow(at p: SIMD3<Float>) -> Float {
            let forward = SIMD3<Float>(0, -sin(pitch), -cos(pitch))
            return max(simd_dot(p - eye, forward), 1e-3) / focalRows
        }
    }

    /// A plane to draw on in picture coordinates.
    enum Plane {
        case flat(z: Float)      // upright and facing the camera: backdrops, silhouettes, a back wall
        case level(y: Float)     // level: the ground or a floor (below the eye), water, a ceiling (above it)
        case wall(x: Float)      // upright and running away from the camera: the side walls of a room or street
    }
}

// MARK: Drawing in picture space

/// The main way to draw: an outline in picture coordinates (column 0-320, row 0-190; pixel centres are at .5),
/// laid onto a plane of the scene. Rendered with --filter 0.05 a shape covers exactly the pixels whose centres
/// lie inside its outline: a rectangle from column 20 to 30 covers pixels 20 to 29, and a 1x1 square on pixel
/// boundaries is one pixel. Make neighbouring shapes overlap by a pixel, or a far layer shows through the seam.
/// What is drawn covers exactly that part of the picture whatever the depth,
/// splats are sized from each piece's size on screen (about 0.6 art pixel), so the cost follows the area of the
/// picture covered and not the area of the scene, and `layer` steps draw over lower ones without moving.
extension SkinnedMesh {
    mutating func addPicture(_ outline: [SIMD2<Float>], on plane: Sierra.Plane, stage: Sierra.Stage, color: SIMD3<Float>,
                             layer: Int = 0, skin: Skin = rigid(0)) {
        let before = grain
        defer { grain = before }
        // Only what can be seen is covered: the outline is clipped to the picture, with a margin.
        for (a, b, c) in Sierra.refine(Sierra.triangulate(Sierra.clip(outline, left: -3, top: -3, right: 323, bottom: 193)), longest: 8) {
            guard let pa = stage.point(a, on: plane, layer: layer), let pb = stage.point(b, on: plane, layer: layer),
                  let pc = stage.point(c, on: plane, layer: layer) else { continue }
            let centre = (pa + pb + pc) / 3
            // bitsplat lays about (longest edge / (spacing x grain)) squared splats on a triangle. Measuring the
            // longest edge on the picture as well as in the scene makes that about (picture edge / pictureSpacing)
            // squared, however steeply the triangle is seen: a floor near the horizon costs no more than a wall.
            func onScreen(_ p: SIMD2<Float>, _ q: SIMD2<Float>) -> Float { simd_length(SIMD2((p.x - q.x) * stage.aspect, p.y - q.y)) }
            let pictureEdge = max(onScreen(a, b), onScreen(b, c), onScreen(c, a), 1e-3)
            let sceneEdge = max(simd_distance(pa, pb), simd_distance(pb, pc), simd_distance(pc, pa))
            grain = min(max(sceneEdge / pictureEdge * Sierra.pictureSpacing / Sierra.spacing, 0.05), 256)
            addFace([pa, pb, pc], color: color, awayFrom: centre + simd_normalize(centre - stage.eye) * 0.01, skin: skin)
        }
    }

    /// A line in picture coordinates from one point to another, `width` art pixels wide (0.35 makes a line one
    /// pixel wide with --filter 0.05, diagonals included; give pixel centres, .5, for lines along a row or
    /// column). Drawn one layer up.
    mutating func addPictureLine(from a: SIMD2<Float>, to b: SIMD2<Float>, on plane: Sierra.Plane, stage: Sierra.Stage, color: SIMD3<Float>,
                                 width: Float = 0.35, layer: Int = 1, skin: Skin = rigid(0)) {
        let d = b - a, length = simd_length(d)
        guard length > 1e-4 else { return }
        let along = d / length * (width / 2), across = SIMD2(-d.y, d.x) / length * (width / 2)
        addPicture([a - along - across, b + along - across, b + along + across, a - along + across], on: plane, stage: stage, color: color,
                   layer: layer, skin: skin)
    }

    /// A run of picture-space lines through `points` (closed back to the first if `closed`).
    mutating func addPictureLines(_ points: [SIMD2<Float>], closed: Bool = false, on plane: Sierra.Plane, stage: Sierra.Stage, color: SIMD3<Float>,
                                  width: Float = 0.35, layer: Int = 1) {
        guard points.count >= 2 else { return }
        for i in 0..<(closed ? points.count : points.count - 1) {
            addPictureLine(from: points[i], to: points[(i + 1) % points.count], on: plane, stage: stage, color: color, width: width, layer: layer)
        }
    }

    /// Single pixels (stars, rivets, flowers, eyes): each (column, row) is a pixel, filled exactly.
    mutating func addPixels(_ pixels: [SIMD2<Int>], on plane: Sierra.Plane, stage: Sierra.Stage, color: SIMD3<Float>, layer: Int = 1) {
        for p in pixels {
            let x = Float(p.x), y = Float(p.y)
            addPicture([SIMD2(x, y), SIMD2(x + 1, y), SIMD2(x + 1, y + 1), SIMD2(x, y + 1)], on: plane, stage: stage, color: color, layer: layer)
        }
    }

    /// A block of whole pixels, columns c0 through c1 and rows r0 through r1 inclusive.
    mutating func addPixelRect(columns c0: Int, _ c1: Int, rows r0: Int, _ r1: Int, on plane: Sierra.Plane, stage: Sierra.Stage, color: SIMD3<Float>,
                               layer: Int = 0) {
        let x0 = Float(c0), x1 = Float(c1 + 1), y0 = Float(r0), y1 = Float(r1 + 1)
        addPicture([SIMD2(x0, y0), SIMD2(x1, y0), SIMD2(x1, y1), SIMD2(x0, y1)], on: plane, stage: stage, color: color, layer: layer)
    }

    /// A box with its sides along the axes and an exact colour on each face, for painted light and shade: the
    /// front faces the camera (+z), the top up, the sides left (-x) and right (+x). Unlike bitsplat's `addBox`,
    /// no face's shade is varied, so no face drifts off its colour into a dither.
    mutating func addSolidBox(center: SIMD3<Float>, half: SIMD3<Float>, front: SIMD3<Float>, top: SIMD3<Float>? = nil, left: SIMD3<Float>? = nil,
                              right: SIMD3<Float>? = nil, back: SIMD3<Float>? = nil, bottom: SIMD3<Float>? = nil, skin: Skin = rigid(0)) {
        let c = center, h = half
        func q(_ p: [SIMD3<Float>], _ colour: SIMD3<Float>) { addFace(p.map { c + $0 * h }, color: colour, awayFrom: c, skin: skin) }
        q([SIMD3(-1, -1, 1), SIMD3(1, -1, 1), SIMD3(1, 1, 1), SIMD3(-1, 1, 1)], front)
        q([SIMD3(-1, 1, -1), SIMD3(1, 1, -1), SIMD3(1, 1, 1), SIMD3(-1, 1, 1)], top ?? front)
        q([SIMD3(-1, -1, -1), SIMD3(-1, -1, 1), SIMD3(-1, 1, 1), SIMD3(-1, 1, -1)], left ?? front)
        q([SIMD3(1, -1, -1), SIMD3(1, -1, 1), SIMD3(1, 1, 1), SIMD3(1, 1, -1)], right ?? front)
        q([SIMD3(-1, -1, -1), SIMD3(1, -1, -1), SIMD3(1, 1, -1), SIMD3(-1, 1, -1)], back ?? front)
        q([SIMD3(-1, -1, -1), SIMD3(1, -1, -1), SIMD3(1, -1, 1), SIMD3(-1, -1, 1)], bottom ?? front)
    }
}

// MARK: Hand-drawn outlines

/// Sierra's artists traced every shape by hand: crowns of trees are rows of bumps of different sizes, rocks and
/// bushes are lumpy, nothing is a clean ellipse or a straight run. These make outlines like that for `addFlat`
/// and `addPatch`; each takes the scene's `Dice` so the picture is the same every time.
extension Sierra {
    /// The top edge of a mass of foliage from x0 to x1: bumps between `bump` and twice that across, rising
    /// `rise` above `base` at their highest, each a slightly different height. Closed down to `floor`,
    /// so it can be drawn as a flat directly.
    static func scallop(from x0: Float, to x1: Float, base: Float, rise: Float, bump: Float, floor: Float, dice: inout Dice) -> [SIMD2<Float>] {
        var points: [SIMD2<Float>] = [SIMD2(x0, floor)]
        var x = x0
        while x < x1 {
            let w = min(bump * (1 + abs(dice.roll())), x1 - x)
            let h = rise * (0.55 + 0.45 * abs(dice.roll())), lift = base + rise * 0.25 * dice.roll()
            let steps = max(4, Int(w / bump * 5))
            for k in 0...steps {
                let t = Float(k) / Float(steps)
                points.append(SIMD2(x + w * t, lift + h * sqrt(max(0, 1 - pow(2 * t - 1, 2)))))
            }
            x += w
        }
        points.append(SIMD2(x1, floor))
        return points
    }

    /// A lumpy round outline: `radii` across and up (or across and deep, for a patch), its edge pushed in and
    /// out by `wobble` of the radius in a few lobes. Bushes, rocks, clouds, puddles, shadows.
    static func blob(_ centre: SIMD2<Float>, radii: SIMD2<Float>, wobble: Float = 0.18, points count: Int = 18, dice: inout Dice) -> [SIMD2<Float>] {
        let p1 = Float.pi * dice.roll(), p2 = Float.pi * dice.roll(), p3 = Float.pi * dice.roll()
        return (0..<count).map { i in
            let a = Float(i) / Float(count) * 2 * .pi
            let r = 1 + wobble * (0.55 * sin(3 * a + p1) + 0.3 * sin(5 * a + p2) + 0.15 * sin(7 * a + p3))
            return centre + SIMD2(cos(a) * radii.x, sin(a) * radii.y) * r
        }
    }

    /// A ragged line from one point to another, wandering off the straight line by `wander` of its length:
    /// for the edges of paths, shores and fields. Returns the points along it, ends included.
    static func ragged(from a: SIMD2<Float>, to b: SIMD2<Float>, wander: Float = 0.04, steps: Int = 16, dice: inout Dice) -> [SIMD2<Float>] {
        let d = b - a, n = SIMD2(-d.y, d.x) / max(simd_length(d), 1e-6), len = simd_length(d)
        let p1 = Float.pi * dice.roll(), p2 = Float.pi * dice.roll()
        return (0...steps).map { i in
            let t = Float(i) / Float(steps)
            let off = (i == 0 || i == steps) ? 0 : wander * len * (0.6 * sin(t * 2 * .pi * 1.5 + p1) + 0.4 * sin(t * 2 * .pi * 3.7 + p2))
            return a + d * t + n * off
        }
    }
}

extension Sierra {
    /// An outline clipped to a rectangle (Sutherland-Hodgman). A concave outline that leaves and re-enters the
    /// rectangle comes back as one outline with seams along the rectangle's edge, which triangulates correctly.
    static func clip(_ points: [SIMD2<Float>], left: Float, top: Float, right: Float, bottom: Float) -> [SIMD2<Float>] {
        var out = points
        let edges: [(SIMD2<Float>) -> Float] = [{ $0.x - left }, { right - $0.x }, { $0.y - top }, { bottom - $0.y }]
        for inside in edges {
            guard !out.isEmpty else { break }
            let input = out
            out = []
            for i in 0..<input.count {
                let a = input[i], b = input[(i + 1) % input.count], da = inside(a), db = inside(b)
                if da >= 0 { out.append(a) }
                if (da >= 0) != (db >= 0) { out.append(a + (b - a) * (da / (da - db))) }
            }
        }
        return out
    }

    /// Splits triangles along their longest edge until no edge is longer than `longest`. bitsplat covers a
    /// triangle with about (longest edge / spacing) squared splats, whatever its area, so the long slivers that
    /// triangulating a thin shape makes would each cost thousands; split, they cost about their area. Triangles
    /// far larger than that are left whole, since bitsplat caps the splats per triangle anyway.
    static func refine(_ triangles: [(SIMD2<Float>, SIMD2<Float>, SIMD2<Float>)], longest: Float) -> [(SIMD2<Float>, SIMD2<Float>, SIMD2<Float>)] {
        var out: [(SIMD2<Float>, SIMD2<Float>, SIMD2<Float>)] = []
        var stack = triangles
        while let (a, b, c) = stack.popLast() {
            let ab = simd_distance(a, b), bc = simd_distance(b, c), ca = simd_distance(c, a)
            let edge = max(ab, bc, ca)
            let area = abs((b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)) / 2
            // Leave alone what is small enough, or so big and round that splitting would not save anything.
            if edge <= longest || area > 0.25 * edge * edge || out.count + stack.count > 200_000 { out.append((a, b, c)); continue }
            if ab == edge { let m = (a + b) / 2; stack.append((a, m, c)); stack.append((m, b, c)) }
            else if bc == edge { let m = (b + c) / 2; stack.append((a, b, m)); stack.append((a, m, c)) }
            else { let m = (c + a) / 2; stack.append((a, b, m)); stack.append((m, b, c)) }
        }
        return out
    }

    /// Triangles covering a simple polygon given in order round its edge (either way round, convex or not).
    /// Repeated and collinear points are dropped; a shape that is star-shaped about its centre is fanned from
    /// there, anything else is ear-clipped.
    static func triangulate(_ points: [SIMD2<Float>]) -> [(SIMD2<Float>, SIMD2<Float>, SIMD2<Float>)] {
        func cross(_ o: SIMD2<Float>, _ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x) }
        var pts: [SIMD2<Float>] = []
        for p in points where pts.last.map({ simd_distance($0, p) > 1e-6 }) ?? true { pts.append(p) }
        if pts.count > 1, simd_distance(pts[0], pts[pts.count - 1]) < 1e-6 { pts.removeLast() }
        guard pts.count >= 3 else { return [] }
        var area: Float = 0
        for i in 0..<pts.count { let a = pts[i], b = pts[(i + 1) % pts.count]; area += a.x * b.y - b.x * a.y }
        if area < 0 { pts.reverse() }
        var changed = true
        while changed && pts.count > 3 {
            changed = false
            for i in 0..<pts.count {
                let a = pts[(i + pts.count - 1) % pts.count], b = pts[i], c = pts[(i + 1) % pts.count]
                if abs(cross(a, b, c)) < 1e-9 * (1 + simd_distance(a, c)) { pts.remove(at: i); changed = true; break }
            }
        }
        guard pts.count >= 3 else { return [] }
        let centre = pts.reduce(SIMD2<Float>.zero, +) / Float(pts.count)
        if (0..<pts.count).allSatisfy({ cross(centre, pts[$0], pts[($0 + 1) % pts.count]) > 0 }) {
            return (0..<pts.count).map { (centre, pts[$0], pts[($0 + 1) % pts.count]) }
        }
        func strictlyInside(_ p: SIMD2<Float>, _ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>) -> Bool {
            cross(a, b, p) > 1e-9 && cross(b, c, p) > 1e-9 && cross(c, a, p) > 1e-9
        }
        var out: [(SIMD2<Float>, SIMD2<Float>, SIMD2<Float>)] = []
        var rounds = 0
        while pts.count > 3 && rounds < 100_000 {
            rounds += 1
            var clipped = false
            for i in 0..<pts.count {
                let a = pts[(i + pts.count - 1) % pts.count], b = pts[i], c = pts[(i + 1) % pts.count]
                if cross(a, b, c) <= 0 { continue }
                if pts.contains(where: { $0 != a && $0 != b && $0 != c && strictlyInside($0, a, b, c) }) { continue }
                out.append((a, b, c)); pts.remove(at: i); clipped = true; break
            }
            if !clipped { break }            // not a simple polygon: what is left is dropped rather than looping
        }
        if pts.count == 3 { out.append((pts[0], pts[1], pts[2])) }
        return out
    }
}
