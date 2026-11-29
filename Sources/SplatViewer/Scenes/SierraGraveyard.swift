import Foundation
import simd

// An old graveyard by moonlight beside a ruined stone chapel, as a Sierra SCI0 background in the painterly manner
// of Hero's Quest (1989). An original scene. Composed on the picture, then laid onto the planes of the scene:
// dark in front (a dead tree up the right edge with its limbs across the top, a yew at the left, dark grass along
// the bottom), lit in the middle (mist lying in the hollow beyond an iron gate, the moonlit chapel front and the
// stones), dim far off (blue hills under a black and blue night sky with a full moon and stars). Crooked
// gravestones stand in clumps, each with a flat shadow; the mist creeps in under the railings and through the gate.
// A lantern on the gate pillar is the one warm accent.
//
// Camera: sierra_camera.mjs --horizon 42 --hero 42 --feet 165 --mode mixed --lens 328.74, which gives this Stage to
// within a third of a row (it was made with a taller render cropped on a whole row). Its defaults use --filter 0.1,
// so that one-pixel lines come out one pixel wide.

extension SceneDefaults {
    // The whole picture: the Sierra SCI0 look (16 EGA colours, 50% checkerboards of exact pairs, unlit, no
    // supersampling, crisp edges) and the camera the scene's Stage was drawn for, on a 320x190 art grid of pixels
    // 1.2 times as tall as wide. Camera: horizon on row 42, a 42-row hero with feet on row 165, tilted until verticals lean 2 degrees, the lens shifted for the rest.
    // Never add --supersample: it averages the pixels two shapes share into colours the picture was not drawn in.
    static let egaGraveyard = "--perspective --top-k 0 --no-lit --palette ega --palette-match perceptual --dither 1 --dither-pattern checker --filter 0.1 --no-lod --yaw 0 --pitch 0.0859 --zoom 0.79167 --target 0,2.3,-17.323 --fov 32.2366 --lens-shift 0,-0.13158 --pixels-high 190 --pixel-aspect 0.8333333 --size 1600x1140"
}

extension LowPoly {
    static func sierraGraveyard() -> DemoModel {
        typealias E = Ega
        let match: Sierra.Match = .perceptual          // keep in step with sierra_render.mjs --match
        let mix = { (a: Ega, b: Ega) in Sierra.mix(a, b, match: match) }
        let stage = Sierra.Stage(eye: SIMD3(0, 4.885, 12.701), pitch: 0.08589, focalRows: 328.74, centreRow: 70)
        var mesh = SkinnedMesh()
        var dice = Dice(1989)
        func P(_ column: Float, _ row: Float) -> SIMD2<Float> { SIMD2(column, row) }
        let ground = Sierra.Plane.level(y: 0)
        /// An upright flat facing the camera, standing on the ground where the given row shows it.
        func standing(_ row: Float) -> Sierra.Plane { .flat(z: stage.z(row: row)) }

        // The palette: neutrals and blues carry it, a little green in the grass, one yellow.
        let black = E.black.color, blue = E.blue.color, darkGrey = E.darkGrey.color, lightGrey = E.lightGrey.color
        let white = E.white.color, green = E.green.color
        let nightSky = mix(.black, .blue), shade = mix(.black, .darkGrey), stone = mix(.lightGrey, .darkGrey)
        let grass = mix(.green, .darkGrey), mistFar = mix(.darkGrey, .lightBlue), mistNear = mix(.lightGrey, .white)

        // MARK: picture-space helpers

        /// Turns an outline about a pivot by `degrees` as it looks on the 4:3 screen (positive leans the top right).
        func lean(_ points: [SIMD2<Float>], about pivot: SIMD2<Float>, degrees: Float) -> [SIMD2<Float>] {
            let a = degrees * Float.pi / 180, c = cos(a), s = sin(a)
            return points.map { p in
                let u = (p.x - pivot.x) / 1.2, v = p.y - pivot.y
                return SIMD2(pivot.x + (u * c - v * s) * 1.2, pivot.y + u * s + v * c)
            }
        }
        /// Fills the region under a wavering top edge (points left to right) down to a flat bottom row, as narrow
        /// upright quads. Triangulated whole, a long band with many points turns into long slivers, and each sliver
        /// is cut into hundreds of short ones that cost about 180 splats apiece: the bands of this scene went over
        /// bitsplat's splat limit that way.
        func fillDown(_ top: [SIMD2<Float>], to bottom: Float, on plane: Sierra.Plane, color: SIMD3<Float>, layer: Int = 0) {
            for i in 0..<(top.count - 1) {
                let a = top[i], b = top[i + 1]
                guard b.x - a.x > 1e-3 else { continue }
                mesh.addPicture([P(a.x, bottom), a, b, P(b.x, bottom)], on: plane, stage: stage, color: color, layer: layer)
            }
        }
        /// A wavering edge across columns x0...x1 about row `row`, as points left to right.
        func ragged(_ row: Float, from x0: Float = -20, to x1: Float = 340, wander: Float = 0.008, steps: Int = 24) -> [SIMD2<Float>] {
            Sierra.ragged(from: P(x0, row), to: P(x1, row), wander: wander, steps: steps, dice: &dice)
        }
        /// A single art pixel at column c, row r: a small square at its centre (the splats round it fill the pixel).
        func pixel(_ c: Float, _ r: Float) -> [SIMD2<Float>] { [P(c + 0.35, r + 0.35), P(c + 0.65, r + 0.35), P(c + 0.65, r + 0.65), P(c + 0.35, r + 0.65)] }
        /// A pointed (equilateral) arch in picture space, round on the screen: sides from `bottom` up to `springs`.
        func lancet(_ centre: Float, bottom: Float, springs: Float, width w: Float) -> [SIMD2<Float>] {
            var pts: [SIMD2<Float>] = [P(centre - w / 2, bottom)]
            for k in 0...6 {
                let t = Float.pi - Float(k) / 6 * Float.pi / 3
                pts.append(P(centre + w / 2 + w * cos(t), springs - w * sin(t) / 1.2))
            }
            for k in 1...6 {
                let t = Float.pi / 3 - Float(k) / 6 * Float.pi / 3
                pts.append(P(centre - w / 2 + w * cos(t), springs - w * sin(t) / 1.2))
            }
            pts.append(P(centre + w / 2, bottom))
            return pts
        }
        /// A strip of varying width along a polyline (widths in columns, as on the screen): limbs, roots.
        func strip(_ pts: [SIMD2<Float>], widths: [Float]) -> [SIMD2<Float>] {
            var leftSide: [SIMD2<Float>] = [], rightSide: [SIMD2<Float>] = []
            for i in 0..<pts.count {
                var d = pts[min(i + 1, pts.count - 1)] - pts[max(i - 1, 0)]
                d.y *= 1.2
                d = simd_normalize(d)
                let n = SIMD2<Float>(-d.y, d.x / 1.2) * (widths[i] / 2)
                leftSide.append(pts[i] + n)
                rightSide.append(pts[i] - n)
            }
            return leftSide + rightSide.reversed()
        }
        /// Mist lying on the ground: a long low bank standing at `foot`, up to about `top`, its top drifting `swing` rows
        /// up and down in long humps, thinning to nothing at both ends.
        func mistBank(from x0: Float, to x1: Float, foot: Float, top: Float, swing: Float, taper: Float = 0.2, color: SIMD3<Float>, layer: Int = 0) {
            let p1 = Float.pi * dice.roll(), p2 = Float.pi * dice.roll()
            var pts: [SIMD2<Float>] = []
            let steps = max(6, Int((x1 - x0) / 5))
            for k in 0...steps {
                let t = Float(k) / Float(steps), x = x0 + (x1 - x0) * t
                let k1 = max(0, min(1, t / taper, (1 - t) / taper))
                let edge = min(foot, top + swing * (0.65 * sin(x * 0.045 + p1) + 0.35 * sin(x * 0.12 + p2)))
                pts.append(P(x, foot + 1.5 - (foot + 1.5 - edge) * k1))
            }
            fillDown(pts, to: foot + 1.5, on: standing(foot), color: color, layer: layer)
        }

        // MARK: 1. Sky, the farthest layer: black at the top, black/blue below; stars and the full moon

        let sky = standing(50)
        mesh.addPicture([P(-20, -20), P(340, -20), P(340, 64), P(-20, 64)], on: sky, stage: stage, color: black)
        fillDown(ragged(11, wander: 0.014), to: 64, on: sky, color: nightSky, layer: 1)
        let moon = P(234, 19), moonRadii = SIMD2<Float>(12, 10)            // round on the 4:3 screen
        var stars = 0
        while stars < 44 {
            let c = Float(Int(3 + 314 * abs(dice.roll()))), r = Float(Int(1 + 34 * pow(abs(dice.roll()), 1.3)))
            if simd_length((P(c, r) - moon) / (moonRadii + 5)) < 1 { continue }
            stars += 1
            let bright = abs(dice.roll()) > 0.35
            mesh.addPicture(pixel(c, r), on: sky, stage: stage, color: bright ? white : lightGrey, layer: 3)
        }
        mesh.addPicture(Sierra.blob(moon, radii: moonRadii, wobble: 0, points: 36, dice: &dice), on: sky, stage: stage, color: white, layer: 3)
        let maria: [(SIMD2<Float>, SIMD2<Float>)] = [(P(-4, -3), SIMD2(4.5, 3)), (P(3.5, 2), SIMD2(3.5, 3)), (P(-3, 5), SIMD2(2.5, 1.8))]
        for (offset, radii) in maria {
            mesh.addPicture(Sierra.blob(moon + offset, radii: radii, wobble: 0.3, points: 12, dice: &dice), on: sky, stage: stage,
                            color: mix(.lightGrey, .white), layer: 4)
        }

        // MARK: 2. Far: rolling hills in blue, the distance, with a black tree line along the crest

        func crest(_ x: Float) -> Float { 41 + 2.6 * sin(x * 0.029 + 1.3) + 1.4 * sin(x * 0.081 + 0.4) }
        fillDown((0...72).map { k in let x = -20 + Float(k) * 5; return P(x, crest(x)) }, to: 62, on: standing(56), color: blue)
        for (x0, x1) in [(Float(110), Float(196)), (250, 340)] {        // behind the hill, so only the crowns show
            let trees = Sierra.scallop(from: x0, to: x1, base: 0, rise: -4, bump: 3, floor: 6, dice: &dice).map { P($0.x, $0.y + crest($0.x) + 1.5) }
            fillDown(Array(trees.dropFirst().dropLast()), to: trees[0].y, on: standing(54.5), color: black)
        }

        // MARK: 3. The hollow beyond the gate, full of mist: dim far off, bright by the gate; two trees standing in it

        // Three banks standing one in front of another. A flat only shows above the row where it stands, so each
        // bank's foot is below the lowest dip of the top of the bank in front of it: no ground shows between them.
        // The far two banks are behind the chapel's side wall, so they run on behind the ruin and show over its broken
        // top; the near one is in front of it and starts behind the end pier of the fence.
        let mistLeft: Float = 112
        mistBank(from: 60, to: 340, foot: 66, top: 50, swing: 2, taper: 0.02, color: mistFar)
        // a poplar and a round tree, dark against the hills, their feet lost in the mist
        mesh.addPicture(Sierra.blob(P(134, 53), radii: SIMD2(3.5, 13), wobble: 0.2, points: 16, dice: &dice), on: standing(70), stage: stage, color: nightSky)
        mesh.addPicture(Sierra.scallop(from: 160, to: 186, base: 52, rise: -7, bump: 5, floor: 72, dice: &dice), on: standing(70), stage: stage, color: nightSky)
        mistBank(from: 60, to: 340, foot: 76, top: 61, swing: 2, taper: 0.02, color: stone)
        mistBank(from: mistLeft + 2, to: 340, foot: 101, top: 71, swing: 3, taper: 0.05, color: mistNear)
        // long streaks inside the banks, as Sierra painted them: bright drifts over the grey, grey drifts over the bright
        for (cx, cy, half) in [(Float(150), Float(66), Float(22)), (268, 64, 30), (214, 69.5, 16)] {
            mesh.addPicture(Sierra.blob(P(cx, cy), radii: SIMD2(half, 1.6), wobble: 0.3, points: 14, dice: &dice), on: standing(100), stage: stage, color: mistNear)
        }
        for (cx, cy, half) in [(Float(176), Float(80), Float(26)), (292, 77, 22), (232, 86, 12)] {
            mesh.addPicture(Sierra.blob(P(cx, cy), radii: SIMD2(half, 1.7), wobble: 0.3, points: 14, dice: &dice), on: standing(101), stage: stage, color: stone, layer: 1)
        }

        // MARK: 4. The ruined chapel: west front square to the camera, foot on row 92; the right side wall runs back

        let chapelFoot: Float = 92
        let chapelZ = stage.z(row: chapelFoot)
        let front = Sierra.Plane.flat(z: chapelZ)
        let left: Float = 16, right: Float = 96, eave: Float = 52
        // the gable: its left slope whole up to the bell-cote at the apex, its right slope broken away in steps
        let gable: [SIMD2<Float>] = [P(left, chapelFoot + 2), P(left, eave), P(50, 26.5), P(50, 24), P(62, 24), P(62, 27), P(65, 30), P(64, 34),
                                     P(69, 36), P(72, 41), P(78, 42), P(81, 47), P(87, 47), P(89, 51), P(right, eave), P(right, chapelFoot + 2)]
        mesh.addPicture(gable, on: front, stage: stage, color: stone)
        let bellCote: [SIMD2<Float>] = [P(50, 25), P(50, 13), P(56, 7), P(59, 10), P(60, 9), P(62, 14), P(62, 25)]
        mesh.addPicture(bellCote, on: front, stage: stage, color: stone)
        mesh.addPicture(lancet(56, bottom: 21, springs: 16, width: 6), on: front, stage: stage, color: nightSky, layer: 1)   // the empty bell opening
        // the great west window, empty but for a broken mullion, and the door
        mesh.addPicture(lancet(56, bottom: 72, springs: 50, width: 16), on: front, stage: stage, color: black, layer: 1)
        mesh.addPicture(lancet(56, bottom: chapelFoot + 2, springs: 84, width: 12), on: front, stage: stage, color: black, layer: 1)
        // what is left of the door: one rotten leaf hanging open from its lower hinge, planks in black
        mesh.addPicture([P(50.5, chapelFoot + 1), P(56, chapelFoot + 2), P(57, 83), P(51, 80)], on: front, stage: stage, color: mix(.brown, .darkGrey), layer: 2)
        mesh.addPictureLine(from: P(53.5, chapelFoot + 1), to: P(53.5, 82), on: front, stage: stage, color: black, layer: 3)
        mesh.addPictureLine(from: P(56.5, 72), to: P(56.5, 50.5), on: front, stage: stage, color: lightGrey, layer: 2)
        mesh.addPictureLine(from: P(56.5, 50.5), to: P(52.5, 43.5), on: front, stage: stage, color: lightGrey, layer: 2)
        mesh.addPictureLine(from: P(47.5, 72.5), to: P(65.5, 72.5), on: front, stage: stage, color: lightGrey, layer: 2)
        // coursed stone: short broken joints through pixel centres, a few cracks, the coping of the gable in light grey
        for course in stride(from: Float(58.5), to: chapelFoot - 2, by: 7) {
            var x = left + 2 + Float(Int(8 * abs(dice.roll())))
            while x < right - 4 {
                let run = Float(Int(4 + 7 * abs(dice.roll())))
                mesh.addPictureLine(from: P(x + 0.5, course), to: P(x + 0.5 + run, course), on: front, stage: stage, color: black)
                if abs(dice.roll()) > 0.55 {                                   // the joint between two stones, down to the next course
                    mesh.addPictureLine(from: P(x + 0.5 + run, course), to: P(x + 0.5 + run, course + 6), on: front, stage: stage, color: black)
                }
                x += run + Float(Int(10 + 14 * abs(dice.roll())))
            }
        }
        mesh.addPictureLines([P(left + 0.5, eave - 0.5), P(50.5, 26.5)], on: front, stage: stage, color: lightGrey, layer: 2)
        mesh.addPictureLines([P(33.5, 57.5), P(35.5, 63.5), P(34.5, 68.5), P(37.5, 75.5)], on: front, stage: stage, color: black)
        mesh.addPictureLines([P(80.5, 49.5), P(78.5, 56.5), P(81.5, 61.5), P(80.5, 66.5)], on: front, stage: stage, color: black)
        // buttresses at the corners, a little nearer, each with a dark side towards the middle
        let buttress = standing(chapelFoot + 0.6)
        for (x0, x1) in [(Float(11), Float(20)), (93, 102)] {
            mesh.addPicture([P(x0, chapelFoot + 2), P(x0, 64), P(x1, 58), P(x1, chapelFoot + 2)], on: buttress, stage: stage, color: stone)
            mesh.addPicture([P(x1 - 2, chapelFoot + 2), P(x1 - 2, 59), P(x1, 58), P(x1, chapelFoot + 2)], on: buttress, stage: stage, color: darkGrey, layer: 1)
            mesh.addPictureLine(from: P(x0, 64.5), to: P(x1, 58.5), on: buttress, stage: stage, color: lightGrey, layer: 2)
            mesh.addPictureLine(from: P(x0, 76.5), to: P(x1 - 2, 76.5), on: buttress, stage: stage, color: black, layer: 2)
        }
        // the right side wall, on its own plane, running back 11 units with its top broken down in two places
        let rightX = stage.point(P(right, chapelFoot), on: ground)!.x
        let eaveY = stage.point(P(right, eave), on: front)!.y
        func side(_ back: Float, _ y: Float) -> SIMD2<Float> { stage.picture(SIMD3(rightX, y, chapelZ - back)) }
        let ruin: [(Float, Float)] = [(0, 0), (1.3, 0), (1.6, 0.5), (2.7, 0.6), (3.1, 1.5), (4.6, 1.8), (5.1, 1.0), (6.7, 0.8), (7.0, 0.2),
                                      (8.5, 0.3), (8.9, 1.7), (11, 2.1)]
        var sideWall: [SIMD2<Float>] = [P(right, chapelFoot + 2)]
        for (back, drop) in ruin { sideWall.append(side(back, eaveY - drop)) }
        sideWall.append(side(11, -0.1))
        let sidePlane = Sierra.Plane.wall(x: rightX)
        mesh.addPicture(sideWall, on: sidePlane, stage: stage, color: darkGrey)
        mesh.addPictureLines(ruin.map { side($0.0, eaveY - $0.1) }, on: sidePlane, stage: stage, color: lightGrey, layer: 2)
        func sideLancet(_ centre: Float, sill: Float, springs: Float, width w: Float) -> [SIMD2<Float>] {
            var pts: [SIMD2<Float>] = [side(centre - w / 2, sill)]
            for k in 0...6 { let t = Float.pi - Float(k) / 6 * Float.pi / 3; pts.append(side(centre + w / 2 + w * cos(t), springs + w * sin(t))) }
            for k in 1...6 { let t = Float.pi / 3 - Float(k) / 6 * Float.pi / 3; pts.append(side(centre - w / 2 + w * cos(t), springs + w * sin(t))) }
            pts.append(side(centre + w / 2, sill))
            return pts
        }
        mesh.addPicture(sideLancet(2.1, sill: 1.0, springs: 2.2, width: 1.0), on: sidePlane, stage: stage, color: black, layer: 1)
        mesh.addPicture(sideLancet(7.8, sill: 1.0, springs: 2.2, width: 1.0), on: sidePlane, stage: stage, color: black, layer: 1)
        // shade along the chapel's foot
        fillDown(ragged(chapelFoot - 0.5, from: 4, to: right + 10, steps: 12), to: chapelFoot + 3.5, on: ground, color: shade, layer: 4)

        // MARK: 5. The iron fence and gate, foot on row 104, black against the mist; stone pillars; the lantern

        let fenceRow: Float = 104
        let fence = standing(fenceRow)
        for (x0, x1) in [(Float(110), Float(197)), (243, 340)] {        // the kerb, broken by the gateway
            mesh.addPicture([P(x0, 99), P(x1, 99), P(x1, fenceRow + 2), P(x0, fenceRow + 2)], on: fence, stage: stage, color: stone)
            mesh.addPictureLine(from: P(x0, 99.5), to: P(x1, 99.5), on: fence, stage: stage, color: lightGrey, layer: 2)
        }
        func railings(from x0: Float, to x1: Float) {
            var x = x0, k = 0
            while x <= x1 {
                let bent: Float = k % 7 == 3 ? 2 : 0
                if k % 11 != 6 {                                          // the odd bar missing
                    mesh.addPictureLine(from: P(x + 0.5, 99), to: P(x + 0.5 + bent, 85.5), on: fence, stage: stage, color: black)
                    mesh.addPicture([P(x - 0.6 + bent, 86.2), P(x + 1.6 + bent, 86.2), P(x + 0.5 + bent, 83.6)], on: fence, stage: stage, color: black, layer: 1)
                }
                x += 4
                k += 1
            }
            mesh.addPictureLine(from: P(x0, 88.5), to: P(x1 + 1, 88.5), on: fence, stage: stage, color: black)
            mesh.addPictureLine(from: P(x0, 96.5), to: P(x1 + 1, 96.5), on: fence, stage: stage, color: black)
        }
        railings(from: 118, to: 194)
        railings(from: 246, to: 336)
        // the gate: the left leaf shut, the right leaf hanging open away from us, foreshortened
        let leafTop: (Float) -> Float = { x in 79.5 - 3.5 * pow(max(0, min(1, (x - 205) / 15)), 1.4) }
        for x in stride(from: Float(205.5), through: 220.5, by: 3) {
            mesh.addPictureLine(from: P(x, 101), to: P(x, leafTop(x) - 1), on: fence, stage: stage, color: black)
            mesh.addPicture([P(x - 0.6, leafTop(x) - 0.8), P(x + 0.6, leafTop(x) - 0.8), P(x, leafTop(x) - 3.2)], on: fence, stage: stage, color: black, layer: 1)
        }
        mesh.addPictureLines(stride(from: Float(205), through: 221, by: 2).map { P($0, leafTop($0) + 0.5) }, on: fence, stage: stage, color: black)
        mesh.addPictureLine(from: P(205, 89.5), to: P(221, 89.5), on: fence, stage: stage, color: black)
        mesh.addPictureLine(from: P(205, 99.5), to: P(221, 99.5), on: fence, stage: stage, color: black)
        for k in 0...3 {                                                   // the open leaf
            let t = Float(k) / 3, x = 226.5 + 8 * t
            mesh.addPictureLine(from: P(x, 99 + 2 * t), to: P(x, 80.5 - 1.5 * t), on: fence, stage: stage, color: black)
        }
        mesh.addPictureLine(from: P(226.5, 81.5), to: P(234.5, 79.5), on: fence, stage: stage, color: black)
        mesh.addPictureLine(from: P(226.5, 90.5), to: P(234.5, 90.5), on: fence, stage: stage, color: black)
        mesh.addPictureLine(from: P(226.5, 98.5), to: P(234.5, 100.5), on: fence, stage: stage, color: black)
        // the pillars, a little nearer than the railings, and the end pier by the chapel
        let piers = standing(fenceRow + 0.8)
        for (x0, x1, top) in [(Float(196), Float(205), Float(71)), (235, 244, 71), (109, 117, 79)] {
            mesh.addPicture([P(x0, fenceRow + 2), P(x0, top), P(x1, top), P(x1, fenceRow + 2)], on: piers, stage: stage, color: stone)
            mesh.addPicture([P(x1 - 2, fenceRow + 2), P(x1 - 2, top), P(x1, top), P(x1, fenceRow + 2)], on: piers, stage: stage, color: darkGrey, layer: 1)
            mesh.addPicture([P(x0 - 1.5, top + 0.5), P(x0 - 1.5, top - 3), P(x1 + 1.5, top - 3), P(x1 + 1.5, top + 0.5)], on: piers, stage: stage, color: lightGrey, layer: 2)
            let ball = P((x0 + x1) / 2, top - 6.5)
            mesh.addPicture(Sierra.blob(ball, radii: SIMD2(3.4, 2.8), wobble: 0, points: 16, dice: &dice), on: piers, stage: stage, color: darkGrey, layer: 2)
            mesh.addPicture(Sierra.blob(ball + P(-0.8, -0.8), radii: SIMD2(2, 1.6), wobble: 0, points: 12, dice: &dice), on: piers, stage: stage, color: lightGrey, layer: 3)
            for joint in stride(from: top + 6.5, to: fenceRow, by: 7) {
                mesh.addPictureLine(from: P(x0, joint), to: P(x1 - 2, joint), on: piers, stage: stage, color: black, layer: 2)
            }
        }
        // the lantern hung on the left gate pillar: the one warm accent
        mesh.addPictureLine(from: P(205, 75.5), to: P(209.5, 75.5), on: piers, stage: stage, color: black, layer: 3)
        mesh.addPicture([P(207.5, 76.5), P(210.5, 76.5), P(210.5, 81.5), P(207.5, 81.5)], on: piers, stage: stage, color: black, layer: 3)
        mesh.addPicture([P(208.3, 77.4), P(209.7, 77.4), P(209.7, 80.6), P(208.3, 80.6)], on: piers, stage: stage, color: E.yellow.color, layer: 4)

        // MARK: 6. The ground: night grass to the hills, streaked; the moonlit path winding from the bottom to the gate

        // Only where it can be seen: the chapel, the yew and the mist cover the far ground, and far ground is dear
        // (seen at a slant, each pixel of it is covered by as many splats as several upright pixels).
        mesh.addPicture([P(-20, 88), P(96, 88), P(112, 76), P(132, 76), P(132, 97), P(340, 97), P(340, 200), P(-20, 200)], on: ground, stage: stage,
                        color: grass)
        // dark ground in front and under the tree, so the picture closes in on its lit middle
        mesh.addPicture(Sierra.blob(P(300, 162), radii: SIMD2(70, 18), wobble: 0.25, points: 24, dice: &dice), on: ground, stage: stage, color: shade, layer: 1)
        mesh.addPicture(Sierra.blob(P(30, 170), radii: SIMD2(80, 12), wobble: 0.25, points: 24, dice: &dice), on: ground, stage: stage, color: shade, layer: 1)
        // streaks, few and lumpy, thinner and closer together towards the fence
        var row: Float = 107
        var flip = 0
        while row < 166 {
            let thick = 1.5 + 0.035 * (row - 100)
            var x = -10 + 80 * abs(dice.roll())
            while x < 300 {
                let wide = 7 + 0.25 * (row - 90) * (0.6 + abs(dice.roll()))
                let r = abs(dice.roll())
                // a little green where the moonlight lies in the middle, shade elsewhere
                let colour = (r > 0.5 && row < 140) ? green : shade
                mesh.addPicture(Sierra.blob(P(x + wide, row + 1.5 * dice.roll()), radii: SIMD2(wide, thick), wobble: 0.45, points: 16, dice: &dice),
                                on: ground, stage: stage, color: colour, layer: 2 + flip)
                flip = 1 - flip
                x += 2 * wide + 90 + 110 * abs(dice.roll())
            }
            row += thick * 3.2 + 3
        }
        // the path: (row, centre column, half width), from the bottom edge to the gateway
        let course: [(Float, Float, Float)] = [(197, 146, 30), (182, 164, 25), (168, 188, 19), (153, 202, 14), (139, 197, 11), (126, 201, 9),
                                               (115, 211, 8), (103, 220, 7)]
        var pathLeft: [SIMD2<Float>] = [], pathRight: [SIMD2<Float>] = []
        for i in 0..<(course.count - 1) {
            let (r0, c0, h0) = course[i], (r1, c1, h1) = course[i + 1]
            for s in 0..<4 {
                let t = Float(s) / 4, r = r0 + (r1 - r0) * t, c = c0 + (c1 - c0) * t, h = h0 + (h1 - h0) * t
                pathLeft.append(P(c - h + 1.2 * dice.roll(), r))
                pathRight.append(P(c + h + 1.2 * dice.roll(), r))
            }
        }
        pathLeft.append(P(213, 103)); pathRight.append(P(227, 103))
        // a verge of trodden earth down its shadow side, wide enough to carry its dither; the moonlit gravel beside it
        let edgeWidth: (SIMD2<Float>) -> Float = { p in 3 + 6 * max(0, p.y - 103) / 90 }
        for i in 0..<(pathLeft.count - 1) {                                   // in short pieces, row by row (see fillDown)
            let a = pathLeft[i], b = pathLeft[i + 1], c = pathRight[i + 1], d = pathRight[i]
            mesh.addPicture([P(a.x - edgeWidth(a), a.y), P(b.x - edgeWidth(b), b.y), P(b.x + 1, b.y), P(a.x + 1, a.y)], on: ground,
                            stage: stage, color: mix(.brown, .darkGrey), layer: 4)
            mesh.addPicture([a, b, c, d], on: ground, stage: stage, color: stone, layer: 5)
        }
        for _ in 0..<10 {                                                     // pebbles and ruts on the path
            let i = Int(abs(dice.roll()) * Float(pathLeft.count - 2))
            let a = pathLeft[i], b = pathRight[i]
            let at = a + (b - a) * (0.2 + 0.6 * abs(dice.roll()))
            let size = (b.x - a.x) / 16
            mesh.addPicture(Sierra.blob(at, radii: SIMD2(1 + size, 0.7 + size * 0.3), wobble: 0.3, points: 10, dice: &dice), on: ground, stage: stage,
                            color: darkGrey, layer: 6)
        }

        // MARK: 7. Gravestones, crooked, in clumps, each with a flat shadow falling away from the moon

        enum Kind { case round, gabled, cross, celtic, broken }
        func stoneAt(_ kind: Kind, _ foot: SIMD2<Float>, width w: Float, height h: Float, lean degrees: Float,
                     face: SIMD3<Float> = E.lightGrey.color, edge: SIMD3<Float> = E.darkGrey.color) {
            let plane = standing(foot.y)
            let base = foot.y + 1.5, x0 = foot.x - w / 2, x1 = foot.x + w / 2, top = foot.y - h
            var outline: [SIMD2<Float>]
            var extras: [[SIMD2<Float>]] = []
            switch kind {
            case .round:
                let r = w / 2 / 1.2
                outline = [P(x0, base)]
                for k in 0...10 { let a = Float.pi - Float(k) / 10 * Float.pi; outline.append(P(foot.x + w / 2 * cos(a), top + r - r * sin(a))) }
                outline.append(P(x1, base))
            case .gabled:
                outline = [P(x0, base), P(x0, top + w * 0.3), P(foot.x, top), P(x1, top + w * 0.3), P(x1, base)]
            case .cross, .celtic:
                let arm = w / 2, shaft = max(w * 0.16, 1.5), armRow = top + h * 0.3, armH = max(w * 0.14, 1.5)
                outline = [P(foot.x - shaft, base), P(foot.x - shaft, armRow + armH), P(foot.x - arm, armRow + armH), P(foot.x - arm, armRow - armH),
                           P(foot.x - shaft, armRow - armH), P(foot.x - shaft, top), P(foot.x + shaft, top), P(foot.x + shaft, armRow - armH),
                           P(foot.x + arm, armRow - armH), P(foot.x + arm, armRow + armH), P(foot.x + shaft, armRow + armH), P(foot.x + shaft, base)]
                extras.append([P(x0 + w * 0.12, base), P(x0 + w * 0.12, foot.y - 3), P(x1 - w * 0.12, foot.y - 3), P(x1 - w * 0.12, base)])
                if kind == .celtic {
                    let rr = w * 0.36
                    extras.append((0...16).map { k in let a = Float(k) / 16 * 2 * Float.pi; return P(foot.x + rr * cos(a), armRow + rr * sin(a) / 1.2) })
                }
            case .broken:
                outline = [P(x0, base), P(x0, top + h * 0.2), P(x0 + w * 0.3, top), P(x0 + w * 0.45, top + h * 0.25), P(x0 + w * 0.7, top + h * 0.15),
                           P(x1, top + h * 0.45), P(x1, base)]
            }
            let pivot = P(foot.x, foot.y)
            // the stone's thickness: its top and the side turned towards the middle of the picture show behind the face
            let offset = P(foot.x < 160 ? 1.5 : -1.5, -1.2)
            mesh.addPicture(lean(outline.map { $0 + offset }, about: pivot, degrees: degrees), on: plane, stage: stage, color: edge)
            mesh.addPicture(lean(outline, about: pivot, degrees: degrees), on: plane, stage: stage, color: face, layer: 1)
            // a black line down the side away from the thickness, as the artists outlined a form's dark side
            let half = outline.count / 2
            let darkSide = foot.x < 160 ? Array(outline[0...half]) : Array(outline[half...])
            mesh.addPictureLines(lean(darkSide.map { $0 + P(foot.x < 160 ? 0.3 : -0.3, 0) }, about: pivot, degrees: degrees), on: plane, stage: stage,
                                 color: black, layer: 2)
            for (i, extra) in extras.enumerated() {
                if kind == .celtic && i == 1 {
                    mesh.addPictureLines(lean(extra, about: pivot, degrees: degrees), on: plane, stage: stage, color: edge, width: 1.4, layer: 0)
                    mesh.addPictureLines(lean(extra.map { $0 - P(0.5, 0.4) }, about: pivot, degrees: degrees), on: plane, stage: stage, color: face, width: 0.9, layer: 2)
                } else {
                    mesh.addPicture(lean(extra, about: pivot, degrees: degrees), on: plane, stage: stage, color: face, layer: 2)
                }
            }
            if kind == .round || kind == .gabled, w >= 14 {                   // an inscription, worn
                for k in 0..<2 {
                    let r = Float(Int(top + h * (0.4 + 0.18 * Float(k)))) + 0.5
                    let line = lean([P(x0 + w * 0.25, r), P(x1 - w * 0.25 - 2 * abs(dice.roll()), r)], about: pivot, degrees: degrees)
                    mesh.addPictureLine(from: line[0], to: line[1], on: plane, stage: stage, color: edge, layer: 2)
                }
            }
            // a dark band where it meets the ground, and its shadow lying away to the lower left
            mesh.addPicture(Sierra.blob(P(foot.x - w * 0.15, foot.y + 0.8), radii: SIMD2(w * 0.6, 1.1), wobble: 0.2, points: 12, dice: &dice),
                            on: ground, stage: stage, color: shade, layer: 6)
            mesh.addPicture(Sierra.blob(P(foot.x - w * 0.75, foot.y + 1.6), radii: SIMD2(w * 0.55, 1.2 + h * 0.03), wobble: 0.25, points: 12, dice: &dice),
                            on: ground, stage: stage, color: shade, layer: 6)
            // tufts of grass at its foot: a few one-pixel blades, in clumps at the corners
            for corner in [x0 + 0.5, x1 - 1.5] {
                let x = Float(Int(corner)) + 0.5
                for (dx, tall) in [(Float(-1), Float(2.5)), (0, 4), (1, 3), (2, 2)] {
                    let blade = abs(dice.roll()) > 0.4 ? green : black
                    mesh.addPictureLine(from: P(x + dx, foot.y + 1.5), to: P(x + dx + 0.5 * dice.roll(), foot.y + 1.5 - tall - abs(dice.roll())),
                                        on: plane, stage: stage, color: blade, layer: 3)
                }
            }
        }
        // in front of the chapel
        stoneAt(.round, P(38, 111), width: 10, height: 14, lean: -8)
        stoneAt(.gabled, P(62, 115), width: 11, height: 16, lean: 6, face: stone)
        stoneAt(.cross, P(84, 109.5), width: 10, height: 15, lean: -4)
        // the big one: a Celtic cross by the path
        stoneAt(.celtic, P(140, 122), width: 18, height: 40, lean: 3)
        // right of the path, below the tree
        stoneAt(.round, P(244, 116), width: 12, height: 16, lean: 11)
        stoneAt(.gabled, P(264, 121), width: 11, height: 15, lean: -7, face: stone)
        stoneAt(.round, P(236, 134), width: 14, height: 20, lean: -13)
        stoneAt(.broken, P(258, 143), width: 13, height: 15, lean: 6)
        // the left foreground
        stoneAt(.round, P(42, 150), width: 18, height: 25, lean: 9)
        stoneAt(.cross, P(74, 157), width: 15, height: 22, lean: -12, face: stone)
        stoneAt(.broken, P(100, 141), width: 12, height: 12, lean: -5, face: darkGrey, edge: black)     // an older, darker one

        // MARK: 8. Mist creeping in along the foot of the fence and through the gate

        // the hollow's mist creeping in under the railings and through the gate, in low tongues along the ground
        mistBank(from: 104, to: 330, foot: 106, top: 102, swing: 1.5, color: mistNear)
        mistBank(from: 150, to: 300, foot: 113, top: 107, swing: 1.5, taper: 0.3, color: stone)
        mistBank(from: 178, to: 262, foot: 113, top: 109, swing: 1, taper: 0.35, color: mistNear, layer: 1)
        mistBank(from: 92, to: 172, foot: 111, top: 106, swing: 1.5, taper: 0.3, color: stone)

        // MARK: 9. In front: the dead tree up the right edge, the yew at the left, dark grass along the bottom

        let near = standing(205)
        func dir(_ angle: Float) -> SIMD2<Float> { SIMD2(sin(angle), -cos(angle) / 1.2) }
        /// Twigs: crooked, each bending back towards the sky, splitting a few times, thinning to one-pixel lines.
        func twig(_ a: SIMD2<Float>, angle: Float, length: Float, width: Float, depth: Int) {
            let up = max(-1.35, min(1.35, angle))
            let m = a + dir(up + 0.3 * dice.roll()) * (length * 0.5)
            let b = m + dir(up * 0.8 + 0.25 * dice.roll()) * (length * 0.5)
            if width < 1.4 {
                mesh.addPictureLines([a, m, b], on: near, stage: stage, color: black, layer: 1)
            } else {
                mesh.addPicture(strip([a, m, b], widths: [width, width * 0.8, width * 0.6]), on: near, stage: stage, color: black, layer: 1)
            }
            guard depth > 0 else { return }
            twig(b, angle: up - 0.35 + 0.15 * dice.roll(), length: length * 0.7, width: width * 0.6, depth: depth - 1)
            twig(m, angle: up + 0.45 + 0.15 * dice.roll(), length: length * 0.55, width: width * 0.5, depth: depth - 1)
        }
        // the trunk, gnarled: a burl, a waist, roots flaring over the ground at its foot
        let trunk: [SIMD2<Float>] = [P(228, 197), P(244, 192), P(256, 188), P(264, 182), P(268, 172), P(270, 160), P(274, 150), P(272, 138), P(277, 126),
                                     P(274, 114), P(272, 104), P(276, 96), P(275, 86), P(279, 76), P(282, 62), P(296, 54), P(308, 64), P(311, 78),
                                     P(309, 92), P(313, 104), P(315, 120), P(319, 132), P(323, 148), P(329, 160), P(340, 170), P(340, 197)]
        mesh.addPicture(trunk, on: near, stage: stage, color: black)
        // the main limbs, drawn by hand: one reaching left under the moon, one up out of the picture, one to the right
        let limbs: [([SIMD2<Float>], [Float])] = [
            ([P(287, 62), P(266, 46), P(244, 39), P(222, 37), P(203, 30), P(186, 28), P(172, 22)], [11, 8, 6, 4.5, 3.2, 2.2, 1.2]),
            ([P(296, 58), P(301, 38), P(294, 20), P(299, 2), P(296, -8)], [10, 7, 5, 3.5, 3]),
            ([P(305, 66), P(318, 52), P(332, 46)], [8, 6, 5]),
            ([P(276, 104), P(266, 96), P(262, 97)], [5, 3.5, 3]),          // a broken stub low on the trunk
        ]
        for (points, widths) in limbs {
            mesh.addPicture(strip(points, widths: widths), on: near, stage: stage, color: black, layer: 1)
        }
        // twigs off the limbs; one thin twig crosses the face of the moon
        twig(P(266, 46), angle: -0.2, length: 26, width: 4, depth: 3)
        twig(P(244, 39), angle: 0.25, length: 18, width: 2.5, depth: 2)
        twig(P(222, 37), angle: -0.35, length: 22, width: 2, depth: 2)
        twig(P(203, 30), angle: -0.9, length: 18, width: 1.8, depth: 2)
        twig(P(186, 28), angle: -0.2, length: 14, width: 1.2, depth: 1)
        twig(P(301, 38), angle: -0.75, length: 20, width: 3, depth: 2)
        twig(P(294, 20), angle: 0.5, length: 16, width: 2.2, depth: 2)
        twig(P(318, 52), angle: -0.3, length: 22, width: 3, depth: 2)
        mesh.addPictureLines([P(236.5, 38.5), P(233.5, 30.5), P(230.5, 24.5), P(228.5, 16.5)], on: near, stage: stage, color: black, layer: 1)
        mesh.addPictureLines([P(230.5, 24.5), P(225.5, 21.5)], on: near, stage: stage, color: black, layer: 1)
        // bark, and a dark grey rim where the moon catches the trunk
        mesh.addPictureLines([P(265.5, 181.5), P(269.5, 171.5), P(271.5, 160.5), P(275.5, 150.5), P(273.5, 138.5), P(278.5, 126.5), P(275.5, 114.5),
                              P(273.5, 104.5), P(277.5, 96.5), P(276.5, 86.5), P(280.5, 76.5), P(283.5, 63.5)], on: near, stage: stage, color: darkGrey, layer: 2)
        // a knot hole, rimmed where the moon catches it
        mesh.addPicture(Sierra.blob(P(293, 116), radii: SIMD2(3.4, 4.2), wobble: 0.15, points: 14, dice: &dice), on: near, stage: stage, color: darkGrey, layer: 2)
        mesh.addPicture(Sierra.blob(P(293.6, 116.6), radii: SIMD2(2.2, 3), wobble: 0.15, points: 12, dice: &dice), on: near, stage: stage, color: black, layer: 3)
        for (x, top, bottom) in [(Float(288.5), Float(92), Float(170)), (296.5, 70, 150), (304.5, 110, 178)] {
            mesh.addPictureLines([P(x, bottom), P(x - 1, (top + bottom) / 2), P(x + 1, top)], on: near, stage: stage, color: darkGrey, layer: 2)
        }
        // the yew, black and dark, a little green where the moon finds it
        let yew = standing(100)
        mesh.addPicture(Sierra.blob(P(0, 66), radii: SIMD2(21, 38), wobble: 0.16, points: 30, dice: &dice), on: yew, stage: stage, color: black)
        for (cx, cy) in [(Float(13), Float(46)), (17, 64), (12, 82)] {
            mesh.addPicture(Sierra.blob(P(cx, cy), radii: SIMD2(4, 4), wobble: 0.35, points: 12, dice: &dice), on: yew, stage: stage, color: grass, layer: 1)
        }
        // the dark grass along the bottom edge and a weedy mound at the lower left
        fillDown(ragged(174, wander: 0.014), to: 200, on: ground, color: shade, layer: 7)
        mesh.addPicture(Sierra.scallop(from: -20, to: 60, base: 184, rise: -9, bump: 6, floor: 200, dice: &dice), on: near, stage: stage, color: black)

        // (The scale figure stood at (0, 0) while the camera was checked: 43 rows tall, its lowest row 164.)

        var model = BoundModel(mesh: mesh, spacing: Sierra.spacing)
        model.doubleSided = true
        model.framing = (SIMD3(0, 0, 0), Sierra.framingRadius)
        var demo = DemoModel(name: "ega-graveyard", model: model, isAnimated: false) { _ in [matrix_identity_float4x4] }
        demo.sky = E.black.color
        return demo
    }
}
