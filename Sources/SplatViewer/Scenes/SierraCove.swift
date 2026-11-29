import Foundation
import simd

extension SceneDefaults {
    // The whole picture: the Sierra SCI0 look (16 EGA colours, 50% checkerboards of exact pairs, unlit, no
    // supersampling, crisp edges) and the camera the scene's Stage was drawn for, on a 320x190 art grid of pixels
    // 1.2 times as tall as wide. Camera: horizon on row 52, a 33-row hero with feet on row 152, tilted until verticals lean half a degree, the lens shifted for the rest.
    // Never add --supersample: it averages the pixels two shapes share into colours the picture was not drawn in.
    static let egaCove = "--perspective --top-k 0 --no-lit --palette ega --palette-match perceptual --dither 1 --dither-pattern checker --filter 0.05 --no-lod --yaw 0 --pitch 0.0233 --zoom 0.73077 --target 0,4.442,-11.971 --fov 29.8719 --lens-shift 0,-0.18421 --pixels-high 190 --pixel-aspect 0.8333333 --size 1600x1140"
}

/// A fishing hamlet on a cove at sunset, as a flat Sierra SCI0 background in the manner of King's Quest IV.
/// Composed on the picture, then built in the scene: a black pine frames the left edge and closes the top,
/// rocks close the lower right; a wooden jetty runs from the beach straight out towards the sunset; a fishing
/// boat is moored by its end; two whitewashed cottages stand on the grassy arm of the cove to the right; the sun
/// sits on the sea line in bands of blue, magenta and light red, its glitter path coming down the water.
extension LowPoly {
    static func sierraCove() -> DemoModel {
        typealias E = Ega
        let mix = { (a: Ega, b: Ega) in Sierra.mix(a, b) }
        let stage = Sierra.Stage(eye: SIMD3(0, 5.144, 18.156), pitch: 0.02331, focalRows: 356.14, centreRow: 60)
        var mesh = SkinnedMesh()
        var dice = Dice(1990)
        func P(_ column: Float, _ row: Float) -> SIMD2<Float> { SIMD2(column, row) }
        func rect(_ c0: Float, _ r0: Float, _ c1: Float, _ r1: Float) -> [SIMD2<Float>] { [P(c0, r0), P(c1, r0), P(c1, r1), P(c0, r1)] }
        // Sierra.depthGrain spaces splats one to two art pixels apart far off, which smears anything a pixel or two
        // thick into the rows beside it (and --supersample then averages it with what it lies on into a third
        // colour). `rows` is the splat spacing wanted, in art rows: about 0.3 for one-pixel lines and dashes,
        // 0.7 for large far shapes whose edges should stay clean. It returns the mesh.grain to set before a
        // helper that multiplies by depthGrain itself.
        func grain(at z: Float, rows: Float) -> Float { min(1, rows * stage.unitsPerRow(z: z) / Sierra.spacing / Sierra.depthGrain(z)) }
        /// An outline in picture coordinates on an upright flat at depth z.
        func flat(_ z: Float, _ outline: [SIMD2<Float>], _ color: SIMD3<Float>, rows: Float? = nil) {
            if let rows { mesh.grain = grain(at: z, rows: rows) }
            mesh.addFlat(stage.flat(z: z, picture: outline), z: z, color: color)
            mesh.grain = 1
        }
        /// The part of a picture outline between two rows (Sutherland-Hodgman against each row in turn).
        func clip(_ outline: [SIMD2<Float>], rows r0: Float, _ r1: Float) -> [SIMD2<Float>] {
            func cut(_ points: [SIMD2<Float>], _ keep: (SIMD2<Float>) -> Bool, _ edge: Float) -> [SIMD2<Float>] {
                var out: [SIMD2<Float>] = []
                for (i, b) in points.enumerated() {
                    let a = points[(i + points.count - 1) % points.count]
                    if keep(b) != keep(a) { out.append(a + (b - a) * ((edge - a.y) / (b.y - a.y))) }
                    if keep(b) { out.append(b) }
                }
                return out
            }
            let top = cut(outline, { $0.y >= r0 }, r0)
            return top.isEmpty ? [] : cut(top, { $0.y <= r1 }, r1)
        }
        /// An outline in picture coordinates laid on level ground at height y. addPatch covers a whole patch as
        /// finely as its nearest point needs, so a patch reaching from the front to the far shore costs millions of
        /// splats: cut it into bands of rows, each covered for its own depth.
        func ground(_ outline: [SIMD2<Float>], _ y: Float, _ color: SIMD3<Float>, rows: Float? = nil) {
            let bands: [Float] = [40, 88, 94, 100, 108, 118, 130, 146, 166, 210]
            for (r0, r1) in zip(bands, bands.dropFirst()) {
                let piece = clip(outline, rows: r0, r1)
                guard piece.count >= 3 else { continue }
                let points = stage.ground(picture: piece, y: y)
                guard points.count >= 3 else { continue }
                if let rows, let near = points.map({ $0.y }).max() { mesh.grain = grain(at: near, rows: rows) }
                mesh.addPatch(points, y: y, color: color)
                mesh.grain = 1
            }
        }
        /// A rectangle lying level from x0 to x1 and z near to far, in pieces 3 units deep so each is covered for its depth.
        func strip(x x0: Float, _ x1: Float, z near: Float, _ far: Float, y: Float, _ color: SIMD3<Float>) {
            var z = near
            while z > far + 1e-4 {
                let z1 = max(far, z - 3)
                mesh.addPatch([SIMD2(x0, z), SIMD2(x1, z), SIMD2(x1, z1), SIMD2(x0, z1)], y: y, color: color)
                z = z1
            }
        }
        /// A planar four-cornered face in scene coordinates, cut into small pieces so it is covered evenly and in
        /// one exact colour (addBox and the Kit props vary their faces' shades).
        func quad(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>, _ color: SIMD3<Float>, rows: Float? = nil) {
            let before = mesh.grain
            let near = max(a.z, b.z, c.z, d.z)
            mesh.grain = before * Sierra.depthGrain(near) * (rows.map { grain(at: near, rows: $0) } ?? 1)
            let longest = 12 * Sierra.spacing * mesh.grain
            let nu = max(1, Int((max(simd_distance(a, b), simd_distance(d, c)) / longest).rounded(.up)))
            let nv = max(1, Int((max(simd_distance(a, d), simd_distance(b, c)) / longest).rounded(.up)))
            func at(_ u: Float, _ v: Float) -> SIMD3<Float> { let p = a + (b - a) * u, q = d + (c - d) * u; return p + (q - p) * v }
            for i in 0..<nu {
                for j in 0..<nv {
                    let u0 = Float(i) / Float(nu), u1 = Float(i + 1) / Float(nu), v0 = Float(j) / Float(nv), v1 = Float(j + 1) / Float(nv)
                    mesh.addFace([at(u0, v0), at(u1, v0), at(u1, v1), at(u0, v1)], color: color)
                }
            }
            mesh.grain = before
        }
        /// An axis-aligned block showing only the faces the camera sees: front (+z), the side towards the middle, top.
        func block(_ lo: SIMD3<Float>, _ hi: SIMD3<Float>, front: SIMD3<Float>, side: SIMD3<Float>, top: SIMD3<Float>, rows: Float? = nil) {
            quad(SIMD3(lo.x, lo.y, hi.z), SIMD3(hi.x, lo.y, hi.z), SIMD3(hi.x, hi.y, hi.z), SIMD3(lo.x, hi.y, hi.z), front, rows: rows)
            let sx = (lo.x + hi.x) / 2 > 0 ? lo.x : hi.x
            quad(SIMD3(sx, lo.y, hi.z), SIMD3(sx, lo.y, lo.z), SIMD3(sx, hi.y, lo.z), SIMD3(sx, hi.y, hi.z), side, rows: rows)
            quad(SIMD3(lo.x, hi.y, hi.z), SIMD3(hi.x, hi.y, hi.z), SIMD3(hi.x, hi.y, lo.z), SIMD3(lo.x, hi.y, lo.z), top, rows: rows)
        }
        /// Needle tufts along an edge from x0 to x1: spikes of uneven length reaching `depth` rows from `base`
        /// (positive hangs down the picture), closed to `top`. Pine pads, marram grass.
        func tufts(from x0: Float, to x1: Float, base: Float, depth: Float, top: Float) -> [SIMD2<Float>] {
            var points = [P(x0, top), P(x0, base)]
            var x = x0
            while x < x1 - 1 {
                let w = 2 + 5 * abs(dice.roll())
                points.append(P(min(x + w * 0.5, x1), base + depth * (0.2 + 0.8 * abs(dice.roll()))))
                points.append(P(min(x + w, x1), base + depth * 0.15 * dice.roll()))
                x += w
            }
            points.append(P(x1, top))
            return points
        }

        // ---- Plan in rows. Eye level (the sea line) is row 52. The far sea is an upright flat standing where row
        // 86.5 meets the water; everything beyond it (sky, sun, headlands) is drawn on flats behind it.
        let farSeaZ = stage.z(row: 86.5)
        let skyZ = farSeaZ - 8
        let sunColumn: Float = 204, sunRow: Float = 49

        // ---- Sky: bands of light red, magenta and blue, each step a three-row checkerboard of its neighbours.
        let lowWave = Sierra.ragged(from: P(-30, 0), to: P(350, 0), wander: 0.0035, steps: 22, dice: &dice)
        let highWave = Sierra.ragged(from: P(-30, 0), to: P(350, 0), wander: 0.003, steps: 22, dice: &dice)
        func band(_ wave: [SIMD2<Float>], _ bottom: Float) -> [SIMD2<Float>] { [P(-30, -30)] + wave.map { P($0.x, $0.y + bottom) } + [P(350, -30)] }
        flat(skyZ, rect(-30, -30, 350, 53), E.lightRed.color, rows: 1.0)
        flat(skyZ + 0.5, band(lowWave, 33), mix(.magenta, .lightRed), rows: 1.0)
        flat(skyZ + 1.0, band(lowWave, 30), E.magenta.color, rows: 1.0)
        flat(skyZ + 1.5, band(highWave, 17), mix(.blue, .magenta), rows: 1.0)
        flat(skyZ + 2.0, band(highWave, 14), E.blue.color, rows: 1.0)
        // the glow round the sun and the sun itself, sitting on the sea line
        flat(skyZ + 2.5, Sierra.blob(P(sunColumn, 52), radii: SIMD2(66, 13), wobble: 0.1, points: 30, dice: &dice), E.yellow.color, rows: 0.5)
        flat(skyZ + 3.0, Sierra.blob(P(sunColumn, sunRow), radii: SIMD2(10.2, 8.5), wobble: 0.02, points: 28, dice: &dice), E.white.color, rows: 0.4)
        // long thin clouds lit from below: magenta against the light red, light red against the magenta
        let clouds: [(Float, Float, Float, Float, SIMD3<Float>)] = [
            (96, 38, 56, 2.2, E.magenta.color), (262, 43, 44, 1.8, E.magenta.color), (206, 47, 26, 1.1, E.magenta.color),
            (176, 25, 40, 1.6, E.lightRed.color), (276, 21, 48, 2.0, E.lightRed.color), (246, 6, 30, 1.0, E.lightRed.color), (296, 10, 22, 1.0, E.lightRed.color),
        ]
        for (column, row, wide, high, colour) in clouds {
            flat(skyZ + 3.5, Sierra.blob(P(column, row), radii: SIMD2(wide, high), wobble: 0.35, points: 26, dice: &dice), colour, rows: 0.35)
        }
        for (column, row) in [(Float(232), Float(17)), (246, 23)] {           // two gulls
            flat(skyZ + 4.0, [P(column - 4, row - 1.5), P(column, row), P(column + 4, row - 1.5), P(column + 4, row - 0.4), P(column, row + 1.1),
                              P(column - 4, row - 0.4)], E.black.color, rows: 0.3)
        }

        // ---- Far: dusky headlands on the sea line at both sides, and a sail far out against the glow.
        let leftHead = Sierra.scallop(from: -30, to: 118, base: 46, rise: -6, bump: 14, floor: 54, dice: &dice).map { P($0.x, $0.y + max(0, ($0.x - 62) * 0.16)) }
        flat(farSeaZ - 1.5, leftHead, mix(.blue, .magenta), rows: 1.0)
        let rightHead = Sierra.scallop(from: 248, to: 350, base: 48, rise: -5, bump: 12, floor: 54, dice: &dice).map { P($0.x, $0.y + max(0, (284 - $0.x) * 0.14)) }
        flat(farSeaZ - 1.5, rightHead, mix(.blue, .magenta), rows: 1.0)
        flat(farSeaZ - 1.0, [P(131, 53), P(134, 46), P(136, 53)], E.black.color, rows: 0.3)

        // ---- The sea: the far flat, then the water as ground, with the sun's glitter path and a few ripples.
        // Dashes sit on whole rows and columns so that no art pixel is half covered.
        flat(farSeaZ, rect(-30, 52, 350, 87.2), E.blue.color, rows: 1.0)
        mesh.addStageFloor(near: 10, far: farSeaZ + 0.2, wide: 60, color: E.blue.color)
        func dash(_ column: Float, _ row: Float, _ length: Float, _ colour: SIMD3<Float>, y: Float = 0.02) {
            let c0 = column.rounded(), c1 = max(c0 + 1, (column + length).rounded()), r = row.rounded()
            if r < 86 { flat(farSeaZ + 0.4, rect(c0, r, c1, r + 1), colour, rows: 0.3) } else { ground(rect(c0, r, c1, r + 1), y, colour, rows: 0.3) }
        }
        var row: Float = 53
        while row < 140 {
            let spread = 5 + (row - 52) * 0.36
            for _ in 0..<(row < 58 ? 2 : row < 100 ? 2 : 1) {
                let length = (3 + 4 * abs(dice.roll())) * (0.7 + (row - 52) / 28)
                let column = sunColumn + spread * dice.roll() - length / 2
                // below the sand's height, so that dashes reaching the shore are hidden by the beach
                dash(column, row, length, row < 58 && abs(dice.roll()) > 0.4 ? E.white.color : E.yellow.color, y: 0.006)
            }
            row += row < 60 ? 2 : row < 90 ? 3 : 5
        }
        for _ in 0..<42 {                                       // ripples, in drifts either side of the glitter, more on the open left
            let r = (56 + 82 * pow(abs(dice.roll()), 0.8)).rounded()
            let column = dice.roll() < 0.35 ? 40 + 96 * abs(dice.roll()) : 236 + 64 * abs(dice.roll())
            dash(column, r, 3 + 9 * abs(dice.roll()) * (r - 40) / 60, E.lightBlue.color, y: 0.006)
        }
        // two mooring poles standing in the water left of the jetty, each with its broken reflection
        for (column, r, high): (Float, Float, Float) in [(84, 129, 11), (100, 101, 7)] {
            let z = stage.z(row: r)
            flat(z, rect(column, r - high, column + 2, r + 0.5), E.black.color, rows: 0.3)
            flat(z + 0.02, rect(column, r - high - 1, column + 2, r - high), E.darkGrey.color, rows: 0.3)
            ground(rect(column, r + 1, column + 2, r + 2), 0.01, E.black.color, rows: 0.3)
            ground(rect(column - 1, r + 3, column + 3, r + 4), 0.01, E.black.color, rows: 0.3)
        }
        // a second boat far out on the left, its sail catching the last light
        flat(farSeaZ + 0.5, [P(66, 63), P(78, 63), P(76, 65), P(68, 65)], E.black.color, rows: 0.3)
        flat(farSeaZ + 0.6, [P(71, 63), P(71, 56), P(76, 63)], E.lightGrey.color, rows: 0.3)
        flat(farSeaZ + 0.6, rect(70, 56, 71, 63), E.black.color, rows: 0.3)

        // ---- The land: the beach across the front and the grassy arm of the cove on the right, its shore
        // curving back to the far sea. Shallow water and a foam line along the shore, wet sand inside it.
        let shore: [SIMD2<Float>] = [P(-30, 144), P(0, 145), P(50, 146.5), P(100, 147.5), P(150, 148), P(172, 146), P(188, 141), P(199, 134), P(210, 126),
                                     P(219, 119), P(223, 113), P(219, 107), P(209, 102), P(201, 98), P(198, 94), P(203, 90.5), P(215, 88.6), P(240, 87.8),
                                     P(280, 87.5), P(350, 87.4)]
        func shoreBand(_ from: Float, _ to: Float) -> [SIMD2<Float>] { shore.map { P($0.x, $0.y + from) } + shore.reversed().map { P($0.x, $0.y + to) } }
        ground(shoreBand(-4, -1), 0.008, E.lightBlue.color, rows: 0.5)              // shallows
        ground(shoreBand(-1, 0.2), 0.012, E.white.color, rows: 0.3)                // foam
        ground(shoreBand(0, 3.2), 0.016, E.brown.color, rows: 0.4)                 // wet sand
        ground(shore.map { P($0.x + ($0.x > 190 ? 2 : 0), $0.y + 3) } + [P(350, 200), P(-30, 200)], 0.02, E.lightGrey.color)
        // grass on the arm, above the beach on the right
        let grass: [SIMD2<Float>] = [P(350, 88.8), P(242, 89.6), P(215, 91.4), P(208, 94), P(210, 98.5), P(220, 103), P(229, 109), P(232, 115), P(229, 121),
                                     P(236, 128), P(262, 132), P(300, 134), P(350, 135)]
        ground(grass, 0.025, E.green.color)
        ground([P(350, 89.4), P(250, 90.2), P(236, 93), P(260, 95.5), P(350, 95)], 0.03, mix(.green, .darkGrey))
        ground(Sierra.blob(P(262, 125), radii: SIMD2(18, 2), wobble: 0.3, dice: &dice), 0.03, mix(.green, .darkGrey))
        // the path from the beach up to the near cottage's door
        // (it bends left as it comes down, widening a little towards the beach)
        var pathLeft: [SIMD2<Float>] = [], pathRight: [SIMD2<Float>] = []
        for k in 0...10 {
            let t = Float(k) / 10, r = 118 + t * 19
            let centre = 288.5 - 18 * t * t + 3 * sin(t * 5)
            let half = 3.6 + 5 * t
            pathLeft.append(P(centre - half, r)); pathRight.append(P(centre + half * (1 + 0.2 * sin(t * 9)), r))
        }
        ground(pathLeft + pathRight.reversed(), 0.035, E.brown.color, rows: 0.5)
        ground(pathLeft.map { P($0.x + 1.5, $0.y) } + pathLeft.reversed().map { P($0.x + 3, $0.y) }, 0.04, mix(.brown, .darkGrey), rows: 0.4)
        // a few streaks on the sand, thinner and closer towards the water
        for (column, r, wide, high) in [(Float(130), Float(152), Float(26), Float(1.4)), (222, 150, 30, 1.5), (176, 158, 34, 2), (96, 164, 30, 2.2), (240, 172, 40, 2.5)] {
            ground(Sierra.blob(P(column, r), radii: SIMD2(wide, high), wobble: 0.3, points: 14, dice: &dice), 0.03, mix(.brown, .lightGrey), rows: 0.5)
        }
        // broken surf just off the beach, and a clump of rocks where the shore turns
        for (column, r, length): (Float, Float, Float) in [(52, 142, 9), (88, 143, 12), (124, 144, 7), (150, 144, 10), (166, 142, 6), (196, 129, 5), (212, 117, 4)] {
            dash(column, r, length, E.white.color, y: 0.01)
        }
        // the beach is shingle: clumps of pebbles, each a dark grey stone with a black shadow under it
        for (cx, cy, count): (Float, Float, Int) in [(62, 160, 5), (138, 172, 4), (204, 158, 5), (96, 181, 3), (226, 176, 3)] {
            for _ in 0..<count {
                let c = (cx + 9 * dice.roll()).rounded(), r = (cy + 2.5 * dice.roll()).rounded(), w: Float = abs(dice.roll()) > 0.5 ? 3 : 2
                ground(rect(c, r, c + w, r + 1), 0.045, E.darkGrey.color, rows: 0.3)
                ground(rect(c, r + 1, c + w, r + 2), 0.045, E.black.color, rows: 0.3)
            }
        }
        for (column, r, w, h) in [(Float(178), Float(147), Float(5), Float(3)), (186, 143.5, 4, 2.5), (171, 149.5, 3, 2)] {
            let z = stage.z(row: r)
            flat(z, Sierra.blob(P(column, r - h * 0.5), radii: SIMD2(w, h), wobble: 0.25, points: 12, dice: &dice), E.black.color, rows: 0.4)
            flat(z + 0.03, Sierra.blob(P(column - w * 0.2, r - h * 0.9), radii: SIMD2(w * 0.6, h * 0.35), wobble: 0.2, points: 10, dice: &dice), E.darkGrey.color, rows: 0.4)
        }

        // ---- The jetty: a deck on posts from beyond the bottom edge out to row 90, its right side towards us.
        let jx0: Float = -3.7, jx1: Float = -1.3, jTop: Float = 0.55, jFar: Float = -30.5, jNear: Float = 9
        strip(x: jx0, jx1 + 0.05, z: jNear, jFar - 0.2, y: 0.04, E.black.color)
        var pz = jNear
        while pz > jFar {                                        // posts down to the water under the right edge
            block(SIMD3(jx1 - 0.2, 0, pz - 0.2), SIMD3(jx1 - 0.02, jTop - 0.1, pz), front: E.brown.color, side: E.black.color, top: E.black.color, rows: 0.4)
            pz -= 2.4
        }
        strip(x: jx0, jx1, z: jNear, jFar, y: jTop, E.brown.color)
        quad(SIMD3(jx1, jTop - 0.13, jNear), SIMD3(jx1, jTop - 0.13, jFar), SIMD3(jx1, jTop, jFar), SIMD3(jx1, jTop, jNear), E.darkGrey.color, rows: 0.4)
        quad(SIMD3(jx0, jTop - 0.13, jFar), SIMD3(jx1, jTop - 0.13, jFar), SIMD3(jx1, jTop, jFar), SIMD3(jx0, jTop, jFar), E.darkGrey.color, rows: 0.4)
        // plank joints across the deck, laid by picture row so each stays one pixel thick and they close up with distance
        let deckFarRow = stage.picture(SIMD3(0, jTop, jFar)).y
        var plankRow = (deckFarRow + 3).rounded()
        while plankRow < 191 {
            if let a = stage.ground(row: plankRow, column: 160, y: jTop), let b = stage.ground(row: plankRow + 1, column: 160, y: jTop) {
                mesh.grain = grain(at: b.y, rows: 0.3)
                mesh.addPatch([SIMD2(jx0, a.y), SIMD2(jx1, a.y), SIMD2(jx1, b.y), SIMD2(jx0, b.y)], y: jTop + 0.005, color: E.black.color)
                mesh.grain = 1
            }
            plankRow += (2.2 + (plankRow - deckFarRow) * 0.03).rounded()
        }
        // mooring posts at the end, bollards along the edge, and a lantern on a pole: the jetty's light
        for x in [jx0 + 0.05, jx1 - 0.25] {
            block(SIMD3(x, 0, jFar), SIMD3(x + 0.2, jTop + 0.5, jFar + 0.2), front: E.brown.color, side: E.black.color, top: E.darkGrey.color, rows: 0.4)
        }
        for z in [Float(-4), -14, -22] {
            block(SIMD3(jx1 - 0.3, jTop, z - 0.18), SIMD3(jx1 - 0.08, jTop + 0.22, z), front: E.darkGrey.color, side: E.black.color, top: E.lightGrey.color, rows: 0.4)
        }
        block(SIMD3(jx1 - 0.22, jTop, jFar + 0.6), SIMD3(jx1 - 0.1, jTop + 2.1, jFar + 0.72), front: E.black.color, side: E.black.color, top: E.black.color, rows: 0.3)
        block(SIMD3(jx1 - 0.34, jTop + 1.72, jFar + 0.55), SIMD3(jx1 + 0.02, jTop + 2.05, jFar + 0.77), front: E.yellow.color, side: E.yellow.color, top: E.black.color, rows: 0.3)
        block(SIMD3(jx0 + 0.2, jTop, -1.2), SIMD3(jx0 + 0.9, jTop + 0.6, -0.5), front: E.brown.color, side: E.darkGrey.color, top: mix(.brown, .lightGrey))

        // ---- The fishing boat moored by the jetty's end, side on, its mast against the glow.
        let boatZ: Float = -27
        let hull: [SIMD2<Float>] = [SIMD2(-0.9, 1.0), SIMD2(-0.78, 0.4), SIMD2(-0.45, 0.08), SIMD2(0.4, 0.02), SIMD2(3.6, 0.02), SIMD2(4.2, 0.35), SIMD2(4.6, 1.3),
                                    SIMD2(4.3, 1.24), SIMD2(3.2, 1.02), SIMD2(1.4, 0.92), SIMD2(-0.2, 0.94)]
        flat(boatZ, hull.map { stage.picture(SIMD3($0.x, $0.y, boatZ)) }, E.black.color, rows: 0.4)
        let sheer: [SIMD2<Float>] = [SIMD2(-0.9, 1.0), SIMD2(-0.2, 0.94), SIMD2(1.4, 0.92), SIMD2(3.2, 1.02), SIMD2(4.3, 1.24), SIMD2(4.6, 1.3)]
        let gunwale = sheer + sheer.reversed().map { SIMD2($0.x, $0.y - 0.14) }
        flat(boatZ + 0.05, gunwale.map { stage.picture(SIMD3($0.x, $0.y, boatZ)) }, E.brown.color, rows: 0.3)
        func boatPart(_ points: [SIMD2<Float>], _ dz: Float, _ colour: SIMD3<Float>) { flat(boatZ + dz, points.map { stage.picture(SIMD3($0.x, $0.y, boatZ)) }, colour, rows: 0.3) }
        boatPart([SIMD2(1.14, 0.9), SIMD2(1.28, 0.9), SIMD2(1.28, 5.6), SIMD2(1.14, 5.6)], 0.04, E.black.color)                        // mast
        boatPart([SIMD2(-0.6, 1.5), SIMD2(1.2, 1.56), SIMD2(1.2, 1.7), SIMD2(-0.6, 1.64)], 0.06, E.black.color)                         // boom
        boatPart([SIMD2(-0.5, 1.64), SIMD2(1.15, 1.7), SIMD2(1.15, 2.2), SIMD2(0.4, 1.98), SIMD2(-0.45, 1.84)], 0.08, E.lightGrey.color)  // furled sail
        boatPart([SIMD2(1.2, 5.55), SIMD2(1.34, 5.55), SIMD2(4.62, 1.28), SIMD2(4.48, 1.28)], 0.03, E.black.color)                      // forestay
        boatPart([SIMD2(1.08, 5.55), SIMD2(1.22, 5.55), SIMD2(-0.76, 1.0), SIMD2(-0.9, 1.0)], 0.03, E.black.color)                      // backstay
        let boatLeft = stage.picture(SIMD3(-0.9, 0, boatZ)), boatRight = stage.picture(SIMD3(4.6, 0, boatZ))
        ground([P(boatLeft.x + 2, boatLeft.y), P(boatRight.x - 4, boatRight.y), P(boatRight.x - 10, boatRight.y + 3), P(boatLeft.x + 8, boatLeft.y + 4)], 0.045,
               mix(.black, .blue), rows: 0.5)

        // ---- A dinghy riding at the left of the jetty, side on: a brown hull, its dark inside showing.
        let dinghyZ = stage.z(row: 113)
        ground(Sierra.blob(P(66, 115), radii: SIMD2(20, 2), wobble: 0.3, dice: &dice), 0.03, mix(.black, .blue), rows: 0.5)
        flat(dinghyZ, [P(47, 107.5), P(66, 106), P(84, 105.5), P(88, 104), P(84, 107.5), P(66, 108.5), P(48, 109)], E.black.color, rows: 0.4)
        flat(dinghyZ + 0.03, [P(48, 109), P(66, 108.5), P(84, 107.5), P(88, 104), P(87, 108), P(82, 112), P(56, 113), P(48, 112)], E.brown.color, rows: 0.4)

        // ---- The near cottage: long side to us, thatched, its gable end towards the middle, cut by the right edge.
        let az: Float = -10.5, ax0: Float = 6.2, ax1: Float = 11.2, aBack: Float = -14.5, aWall: Float = 2.3, aRidge: Float = 4.1
        let aMid = (az + aBack) / 2
        let aFoot = stage.picture(SIMD3(ax0, 0, az))
        ground(rect(aFoot.x - 14, aFoot.y - 1, 330, aFoot.y + 2.5), 0.04, mix(.green, .darkGrey))
        quad(SIMD3(ax0, 0, az), SIMD3(ax1, 0, az), SIMD3(ax1, aWall, az), SIMD3(ax0, aWall, az), E.lightGrey.color)
        quad(SIMD3(ax0, 0, az), SIMD3(ax0, 0, aBack), SIMD3(ax0, aWall, aBack), SIMD3(ax0, aWall, az), E.darkGrey.color)
        mesh.addFace([SIMD3(ax0, aWall, az), SIMD3(ax0, aWall, aBack), SIMD3(ax0, aRidge - 0.1, aMid)], color: E.darkGrey.color)
        quad(SIMD3(ax0 - 0.25, aWall - 0.15, az + 0.35), SIMD3(ax1 + 0.2, aWall - 0.15, az + 0.35), SIMD3(ax1 + 0.2, aRidge, aMid), SIMD3(ax0 - 0.25, aRidge, aMid), E.brown.color)
        // the thatch's cut end along the gable, seen nearly edge on: solid black (a dither this thin is only noise)
        quad(SIMD3(ax0 - 0.25, aWall - 0.15, az + 0.35), SIMD3(ax0 - 0.25, aRidge, aMid), SIMD3(ax0 - 0.25, aRidge - 0.35, aMid), SIMD3(ax0 - 0.25, aWall - 0.5, az + 0.35),
             E.black.color, rows: 0.3)
        quad(SIMD3(ax0 - 0.25, aRidge, aMid), SIMD3(ax0 - 0.25, aWall - 0.15, aBack - 0.35), SIMD3(ax0 - 0.25, aWall - 0.5, aBack - 0.35), SIMD3(ax0 - 0.25, aRidge - 0.35, aMid),
             E.black.color, rows: 0.3)
        // the thatch: a black line along the eaves and courses of straw in dark grey, a hair above the roof
        func onRoof(_ t0: Float, _ t1: Float, _ colour: SIMD3<Float>) {
            let e = SIMD3<Float>(0, aWall - 0.15, az + 0.35), r = SIMD3<Float>(0, aRidge, aMid), lift = SIMD3<Float>(0, 0.016, 0.013)
            let p0 = e + (r - e) * t0 + lift, p1 = e + (r - e) * t1 + lift
            quad(SIMD3(ax0 - 0.25, p0.y, p0.z), SIMD3(ax1 + 0.2, p0.y, p0.z), SIMD3(ax1 + 0.2, p1.y, p1.z), SIMD3(ax0 - 0.25, p1.y, p1.z), colour, rows: 0.3)
        }
        onRoof(0, 0.07, E.black.color)
        for t in [Float(0.3), 0.57, 0.82] { onRoof(t, t + 0.045, E.darkGrey.color) }
        // lobster pots stacked by the door
        block(SIMD3(9.35, 0, -10.3), SIMD3(9.95, 0.42, -9.9), front: E.brown.color, side: E.black.color, top: E.darkGrey.color, rows: 0.4)
        block(SIMD3(9.45, 0.42, -10.25), SIMD3(9.85, 0.75, -9.95), front: E.brown.color, side: E.black.color, top: E.darkGrey.color, rows: 0.4)
        // door and two lit windows, framed in black
        quad(SIMD3(8.33, 0, az + 0.02), SIMD3(9.17, 0, az + 0.02), SIMD3(9.17, 1.83, az + 0.02), SIMD3(8.33, 1.83, az + 0.02), E.black.color, rows: 0.3)
        quad(SIMD3(8.4, 0, az + 0.04), SIMD3(9.1, 0, az + 0.04), SIMD3(9.1, 1.75, az + 0.04), SIMD3(8.4, 1.75, az + 0.04), E.brown.color, rows: 0.3)
        for x in [Float(6.9), 10.0] {
            quad(SIMD3(x - 0.07, 0.87, az + 0.02), SIMD3(x + 0.77, 0.87, az + 0.02), SIMD3(x + 0.77, 1.68, az + 0.02), SIMD3(x - 0.07, 1.68, az + 0.02), E.black.color, rows: 0.3)
            quad(SIMD3(x, 0.95, az + 0.04), SIMD3(x + 0.7, 0.95, az + 0.04), SIMD3(x + 0.7, 1.6, az + 0.04), SIMD3(x, 1.6, az + 0.04), E.yellow.color, rows: 0.3)
            quad(SIMD3(x + 0.32, 0.95, az + 0.06), SIMD3(x + 0.39, 0.95, az + 0.06), SIMD3(x + 0.39, 1.6, az + 0.06), SIMD3(x + 0.32, 1.6, az + 0.06), E.black.color, rows: 0.3)
            quad(SIMD3(x, 1.24, az + 0.06), SIMD3(x + 0.7, 1.24, az + 0.06), SIMD3(x + 0.7, 1.31, az + 0.06), SIMD3(x, 1.31, az + 0.06), E.black.color, rows: 0.3)
        }
        block(SIMD3(6.35, 3.2, -12.75), SIMD3(6.85, 4.75, -12.25), front: E.lightGrey.color, side: E.darkGrey.color, top: E.black.color, rows: 0.4)
        // smoke from its chimney, drifting out over the cove
        for (k, (column, r)) in [(Float(249), Float(52)), (245, 46), (239, 40), (231, 34), (222, 28)].enumerated() {
            let size = Float(k)
            flat(-13.2, Sierra.blob(P(column, r), radii: SIMD2(2.6 + 0.9 * size, 1.6 + 0.4 * size), wobble: 0.3, points: 14, dice: &dice), E.lightGrey.color, rows: 0.4)
        }

        // ---- The far cottage: gable end to us, slate roof, on the point of the arm.
        let bz: Float = -23, bx0: Float = 4.7, bx1: Float = 7.7, bBack: Float = -27, bWall: Float = 2.0, bPeak: Float = 3.5
        let bMid = (bx0 + bx1) / 2
        let bFoot = stage.picture(SIMD3(bx0, 0, bz))
        ground(rect(bFoot.x - 6, bFoot.y - 0.5, bFoot.x + 34, bFoot.y + 1.5), 0.04, mix(.green, .darkGrey))
        quad(SIMD3(bx0, 0, bz), SIMD3(bx1, 0, bz), SIMD3(bx1, bWall, bz), SIMD3(bx0, bWall, bz), E.lightGrey.color, rows: 0.5)
        mesh.addFace([SIMD3(bx0, bWall, bz), SIMD3(bx1, bWall, bz), SIMD3(bMid, bPeak, bz)], color: E.lightGrey.color)
        quad(SIMD3(bx0, 0, bz), SIMD3(bx0, 0, bBack), SIMD3(bx0, bWall, bBack), SIMD3(bx0, bWall, bz), mix(.lightGrey, .darkGrey), rows: 0.5)
        quad(SIMD3(bx0 - 0.25, bWall - 0.15, bz + 0.25), SIMD3(bMid, bPeak + 0.12, bz + 0.25), SIMD3(bMid, bPeak + 0.12, bBack - 0.25), SIMD3(bx0 - 0.25, bWall - 0.15, bBack - 0.25),
             E.darkGrey.color, rows: 0.5)
        quad(SIMD3(bx0 - 0.25, bWall - 0.15, bz + 0.26), SIMD3(bMid, bPeak + 0.12, bz + 0.26), SIMD3(bMid, bPeak - 0.12, bz + 0.26), SIMD3(bx0 - 0.25, bWall - 0.38, bz + 0.26),
             E.black.color, rows: 0.3)
        quad(SIMD3(bMid, bPeak + 0.12, bz + 0.26), SIMD3(bx1 + 0.25, bWall - 0.15, bz + 0.26), SIMD3(bx1 + 0.25, bWall - 0.38, bz + 0.26), SIMD3(bMid, bPeak - 0.12, bz + 0.26),
             E.black.color, rows: 0.3)
        quad(SIMD3(5.82, 0, bz + 0.02), SIMD3(6.58, 0, bz + 0.02), SIMD3(6.58, 1.68, bz + 0.02), SIMD3(5.82, 1.68, bz + 0.02), E.black.color, rows: 0.3)
        quad(SIMD3(5.9, 0, bz + 0.04), SIMD3(6.5, 0, bz + 0.04), SIMD3(6.5, 1.6, bz + 0.04), SIMD3(5.9, 1.6, bz + 0.04), E.brown.color, rows: 0.3)
        quad(SIMD3(5.9, 2.17, bz + 0.02), SIMD3(6.5, 2.17, bz + 0.02), SIMD3(6.5, 2.83, bz + 0.02), SIMD3(5.9, 2.83, bz + 0.02), E.black.color, rows: 0.3)
        quad(SIMD3(6.0, 2.27, bz + 0.04), SIMD3(6.4, 2.27, bz + 0.04), SIMD3(6.4, 2.73, bz + 0.04), SIMD3(6.0, 2.73, bz + 0.04), E.yellow.color, rows: 0.3)

        // ---- Gorse on the bank at the right edge, dark against the lit cottage: it closes that side of the frame.
        let gorseZ = stage.z(row: 141)
        ground(Sierra.blob(P(316, 142), radii: SIMD2(26, 3), wobble: 0.25, dice: &dice), 0.05, E.darkGrey.color, rows: 0.5)
        // lumps of different sizes, their feet cut level by the ground at row 141; a few lit tops in solid green
        for (column, r, w, h): (Float, Float, Float, Float) in [(299, 136, 11, 8), (313, 131, 14, 12), (328, 137, 10, 7)] {
            flat(gorseZ, Sierra.blob(P(column, r), radii: SIMD2(w, h), wobble: 0.3, points: 16, dice: &dice), E.black.color, rows: 0.4)
        }
        for (column, r, w, h): (Float, Float, Float, Float) in [(296, 131, 5, 2.5), (309, 123.5, 6, 3), (322, 129, 4, 2)] {
            flat(gorseZ + 0.03, Sierra.blob(P(column, r), radii: SIMD2(w, h), wobble: 0.3, points: 12, dice: &dice), E.green.color, rows: 0.4)
        }

        // ---- The rowing boat drawn up on the beach at the lower right, and its shadow.
        let rowZ = stage.z(row: 161)
        ground(Sierra.blob(P(276, 162), radii: SIMD2(44, 4), wobble: 0.2, dice: &dice), 0.04, E.darkGrey.color)
        flat(rowZ, [P(238, 150), P(262, 147.5), P(290, 146.5), P(306, 145.5), P(315, 143), P(306, 150.5), P(290, 151.5), P(262, 152), P(240, 153)], E.black.color, rows: 0.4)
        flat(rowZ + 0.03, [P(240, 152.5), P(262, 152), P(290, 151.5), P(306, 150.5), P(315, 143), P(313, 150), P(305, 157), P(288, 160.5), P(252, 160.5), P(239, 158)],
             E.brown.color, rows: 0.4)
        flat(rowZ + 0.05, [P(241, 152), P(306, 150), P(314, 144), P(313.5, 146), P(306, 151.4), P(241, 153.4)], mix(.brown, .lightGrey), rows: 0.3)
        flat(rowZ + 0.05, [P(242, 156), P(290, 155.5), P(309, 152.5), P(308.5, 153.6), P(290, 156.6), P(242, 157.1)], E.black.color, rows: 0.3)
        for column in [Float(262), 288] { flat(rowZ - 0.02, rect(column, 148, column + 3, 152), E.brown.color, rows: 0.3) }
        // a net heaped in the boat and hanging over its side to dry
        flat(rowZ + 0.06, [P(254, 151.6), P(258, 148), P(266, 146.8), P(276, 147.2), P(283, 148.6), P(285, 151.2)], mix(.darkGrey, .lightGrey), rows: 0.3)
        flat(rowZ + 0.07, [P(253, 151.6), P(285, 151.2), P(284, 155), P(279, 157.6), P(273, 155.4), P(266, 158.2), P(259, 155.6), P(254, 157.2)], mix(.darkGrey, .lightGrey),
             rows: 0.3)

        // ---- In front: the pine up the left edge with pads of needles across the top, rocks and marram at the
        // lower right, all near the camera and black against the sunset.
        // These flats stand in front of where the bottom row meets the ground: the template's nearZ of 3 is for its
        // own camera, and with this one (the eye 18 units back) the ground at z = 3 shows on row 172, so anything
        // drawn below that row at z = 3 is sunk under the sand.
        let nearZ = stage.z(row: 199) + 0.3
        flat(nearZ, [P(-10, 196), P(36, 196), P(29, 182), P(26, 146), P(29, 108), P(35, 74), P(44, 48), P(55, 26), P(60, 8), P(64, -10), P(-10, -10)], E.black.color)
        flat(nearZ + 0.05, [P(42, 42), P(84, 30), P(124, 22), P(126, 25), P(86, 34), P(44, 48)], E.black.color, rows: 0.4)       // the long bough
        flat(nearZ + 0.05, [P(54, 20), P(110, 12), P(170, 16), P(170, 19), P(110, 15), P(56, 25)], E.black.color, rows: 0.4)
        flat(nearZ + 0.05, [P(30, 70), P(46, 66), P(58, 67), P(58, 69), P(46, 69), P(31, 74)], E.black.color, rows: 0.4)          // a broken stub
        // pads: a lumpy body with a level underside, needles hanging under it and standing on top (kept off the
        // sea line, where a dark mass reads as an island instead of a branch)
        let pads: [(Float, Float, Float, Float)] = [(-20, 132, -20, 9), (98, 182, 12, 19), (84, 132, 24, 29)]
        for (from, to, top, bottom) in pads {
            flat(nearZ + 0.1, Sierra.scallop(from: from, to: to, base: top + 4, rise: -5, bump: 8, floor: bottom, dice: &dice), E.black.color, rows: 0.4)
            flat(nearZ + 0.12, tufts(from: from + 2, to: to - 2, base: bottom - 1, depth: 7, top: bottom - 4), E.black.color, rows: 0.4)
            if top > 0 { flat(nearZ + 0.12, tufts(from: from + 6, to: to - 6, base: top + 1, depth: -5, top: top + 4), E.black.color, rows: 0.4) }
        }
        for k in 0..<3 {                                          // bark: dark grey lines on the trunk's lit edge
            let kf = Float(k), top = (96 + 26 * abs(dice.roll()) + kf * 6).rounded(), bottom = top + (22 + 14 * abs(dice.roll())).rounded()
            flat(nearZ + 0.2, [P(22 - kf * 6, bottom), P(23 - kf * 6, bottom), P(25 - kf * 5, top), P(24 - kf * 5, top)], E.darkGrey.color, rows: 0.3)
        }
        flat(nearZ, Sierra.blob(P(322, 184), radii: SIMD2(38, 17), wobble: 0.25, dice: &dice), E.black.color, rows: 0.5)
        flat(nearZ, Sierra.blob(P(284, 194), radii: SIMD2(24, 9), wobble: 0.3, dice: &dice), E.black.color, rows: 0.5)
        flat(nearZ + 0.05, Sierra.blob(P(314, 172), radii: SIMD2(20, 4), wobble: 0.3, dice: &dice), E.darkGrey.color, rows: 0.5)
        flat(nearZ + 0.05, Sierra.blob(P(282, 187), radii: SIMD2(11, 2.5), wobble: 0.3, dice: &dice), E.darkGrey.color, rows: 0.5)
        // a clump of marram in front of the rocks: a dark tussock with blades standing out of it
        flat(nearZ + 0.08, Sierra.scallop(from: 232, to: 286, base: 186, rise: -4, bump: 6, floor: 200, dice: &dice), E.black.color, rows: 0.4)
        flat(nearZ + 0.1, tufts(from: 236, to: 282, base: 186, depth: -12, top: 192), E.black.color, rows: 0.3)

        var model = BoundModel(mesh: mesh, spacing: Sierra.spacing)
        model.doubleSided = true
        model.framing = (SIMD3(0, 0, 0), Sierra.framingRadius)
        var demo = DemoModel(name: "ega-cove", model: model, isAnimated: false) { _ in [matrix_identity_float4x4] }
        demo.sky = E.black.color
        return demo
    }
}
