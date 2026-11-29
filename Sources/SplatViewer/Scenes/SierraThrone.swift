import Foundation
import simd

extension SceneDefaults {
    // The whole picture: the Sierra SCI0 look (16 EGA colours, 50% checkerboards of exact pairs, unlit, no
    // supersampling, crisp edges) and the camera the scene's Stage was drawn for, on a 320x190 art grid of pixels
    // 1.2 times as tall as wide. Camera: horizon on row 76, a 44-row hero with feet on row 170, level with the lens shifted (exact verticals).
    // Never add --supersample: it averages the pixels two shapes share into colours the picture was not drawn in.
    static let egaThrone = "--perspective --top-k 0 --no-lit --palette ega --palette-match hue --dither 1 --dither-pattern checker --filter 0.05 --no-lod --yaw 0 --pitch 0 --zoom 0.83333 --target 0,3.632,-18.068 --fov 33.8385 --lens-shift 0,-0.1 --pixels-high 190 --pixel-aspect 0.8333333 --size 1600x1140"
}

/// A castle throne room as a Sierra SCI0 background, seen down its length in one-point perspective. Composed on the
/// picture, then built in the scene: an arch of dark stone frames the view; the hall's tan stone side walls, its
/// beamed ceiling and its flagstone floor run to the vanishing point at column 160, row 76; at the far end a gold
/// throne stands on a three-step dais under a canopy, against a blue cloth of estate (the picture's one cool accent),
/// lit by two torches, with a long red banner on the wall at either side, more banners down the side walls and an
/// arched door in the right wall. A red carpet runs from the throne down the steps and along the floor out of the
/// bottom of the picture.
extension LowPoly {
    static func sierraThrone() -> DemoModel {
        typealias E = Ega
        // Rendered with --palette-match hue (in its defaults). With perceptual matching every edge between
        // two colours in this enclosed room grew stray cyan, green and blue pixels (an edge pixel's samples are averaged,
        // and a blend with the grey pair's lilac authoring colour lands nearest cyan); hue matching keeps blends of
        // neutrals neutral. The pairs must then be the ones made for hue.
        let match: Sierra.Match = .hue
        let mix = { (a: Ega, b: Ega) in Sierra.mix(a, b, match: match) }
        let stage = Sierra.Stage(eye: SIMD3(0, 3.632, 12.066), pitch: 0, focalRows: 312.3, centreRow: 76)
        var mesh = SkinnedMesh()
        var dice = Dice(1989)
        func P(_ column: Float, _ row: Float) -> SIMD2<Float> { SIMD2(column, row) }
        func V(_ a: Float, _ b: Float) -> SIMD2<Float> { SIMD2(a, b) }
        /// Where a point of the scene shows in the picture, as (column, row).
        func pic(_ x: Float, _ y: Float, _ z: Float) -> SIMD2<Float> { stage.picture(SIMD3(x, y, z)) }
        /// The Stage lays picture outlines on flats facing the camera and on the floor; a room also has side walls
        /// (the planes x = constant). This lays a picture outline on a side wall, as (z, y).
        func onWall(_ x: Float, _ picture: [SIMD2<Float>]) -> [SIMD2<Float>] {
            picture.map { p in
                let d = stage.ray(row: p.y, column: p.x)
                let t = (x - stage.eye.x) / d.x
                return SIMD2(stage.eye.z + t * d.z, stage.eye.y + t * d.y)
            }
        }
        /// The middle of the art row a picture row falls in, so that a one-row line covers that row and no other.
        func snap(_ row: Float) -> Float { row.rounded(.down) + 0.5 }
        /// Thin lines come out two or three pixels wide when covered at the depth's usual grain, and covering a long
        /// line finely all along costs millions of splats (a one-row line on the floor near the horizon is half a unit
        /// deep). So a line is laid in pieces of a few pixels, each covered with splats about half an art pixel
        /// across at its own distance.
        enum Surface { case floor(Float), wall(Float), flat(Float) }
        func halfPixelGrain(_ distance: Float) -> Float { max(0.35, distance / 25) }
        func addLine(_ a: SIMD2<Float>, _ b: SIMD2<Float>, on surface: Surface, color: SIMD3<Float>, width: Float? = nil) {
            let pieces = max(1, Int((simd_length(b - a) / 8).rounded(.up)))
            // A line running across is drawn half a row thick, in the middle of its row: its splats spill a quarter of a
            // row either way, and any more reaches the samples of the rows beside it and flips their checkerboards.
            let across = abs(b.x - a.x) > abs(b.y - a.y)
            let w = width ?? (across ? 0.5 : 0.9)
            let n: SIMD2<Float> = across ? SIMD2(0, w / 2) : SIMD2(w / 2, 0)
            for k in 0..<pieces {
                let before = mesh.grain
                defer { mesh.grain = before }
                let p = a + (b - a) * (Float(k) / Float(pieces)), q = a + (b - a) * (Float(k + 1) / Float(pieces))
                let quad = [p - n, q - n, q + n, p + n]
                switch surface {
                case .floor(let y):
                    let outline = stage.ground(picture: quad, y: y)
                    guard outline.count == 4 else { continue }
                    let centre = outline.reduce(SIMD2<Float>.zero, +) / 4
                    mesh.grain = halfPixelGrain(simd_distance(SIMD3(centre.x, y, centre.y), stage.eye)) / Sierra.depthGrain(outline.map { $0.y }.max()!)
                    mesh.addPatch(outline, y: y, color: color)
                case .wall(let x):
                    let outline = onWall(x, quad)
                    let centre = outline.reduce(SIMD2<Float>.zero, +) / 4
                    mesh.grain = halfPixelGrain(simd_distance(SIMD3(x, centre.y, centre.x), stage.eye)) / Sierra.depthGrain(outline.map { $0.x }.max()!)
                    mesh.addSideFlat(outline, x: x, color: color)
                case .flat(let z):
                    mesh.grain = halfPixelGrain(stage.eye.z - z) / Sierra.depthGrain(z)
                    mesh.addFlat(stage.flat(z: z, picture: quad), z: z, color: color)
                }
            }
        }

        // 1. The plan, in rows. Eye level (the vanishing point) is row 76. The back wall's foot is on row 112 and the
        //    hall is 11.4 units wide, so the back wall fills columns 92-228; the ceiling is 9 units up, meeting the back
        //    wall on row 23. The dais is rows 99-120, the throne rows 64-101, the walkable floor rows 125-190.
        let backZ = stage.z(row: 112)
        let halfW: Float = 5.72, high: Float = 9
        let nearZ: Float = 3

        // 2. The shell: tan stone walls, a grey stone floor, a dark ceiling.
        mesh.addFlat([V(-halfW - 0.3, -0.3), V(halfW + 0.3, -0.3), V(halfW + 0.3, high + 0.3), V(-halfW - 0.3, high + 0.3)], z: backZ,
                     color: mix(.brown, .lightGrey))
        for s: Float in [-1, 1] {
            mesh.addSideFlat([V(backZ - 0.3, -0.3), V(4, -0.3), V(4, high + 0.3), V(backZ - 0.3, high + 0.3)], x: s * halfW, color: mix(.brown, .lightGrey))
            // the walls darken towards us, in a ragged edge: brown with dark grey from about z = -8 forward
            let edge = (0...10).map { k -> SIMD2<Float> in V(-8 + 0.5 * dice.roll(), high + 0.3 - Float(k) * (high + 0.6) / 10) }
            mesh.addSideFlat([V(4, high + 0.3)] + edge + [V(4, -0.3)], x: s * (halfW - 0.03), color: mix(.brown, .darkGrey))
        }
        mesh.addStageFloor(near: 4, far: backZ - 0.3, wide: 2 * halfW + 0.6, color: mix(.lightGrey, .darkGrey))
        mesh.addPatch([V(-halfW - 0.3, backZ - 0.3), V(halfW + 0.3, backZ - 0.3), V(halfW + 0.3, 4), V(-halfW - 0.3, 4)], y: high, color: mix(.black, .darkGrey))

        // The lit middle: warm light on the back wall round the throne, brightest by the two torches.
        let litZ = backZ + 0.15
        mesh.addFlat(stage.flat(z: litZ, picture: Sierra.blob(P(160, 70), radii: SIMD2(48, 40), wobble: 0.3, points: 30, dice: &dice)), z: litZ,
                     color: mix(.lightGrey, .yellow))

        // Stone blocks: courses of one-pixel lines with joints between them, on the walls but not everywhere.
        for s: Float in [-1, 1] {
            var course = 0
            var y: Float = 0.9
            while y < high {
                let a = pic(s * halfW, y, backZ), b = pic(s * halfW, y, 1)
                let x = s * (halfW - 0.05)
                addLine(a, b, on: .wall(x), color: E.darkGrey.color)
                var zk = backZ + (course % 2 == 0 ? 0.8 : 1.6)
                while zk < 0 {
                    let top = pic(s * halfW, y + 0.9, zk), bottom = pic(s * halfW, y, zk)
                    if abs(dice.roll()) < 0.55 { addLine(top, bottom, on: .wall(x), color: E.darkGrey.color) }
                    zk += 1.6
                }
                y += 0.9
                course += 1
            }
        }
        // The back wall's courses, at the same heights as the side walls' so that they meet at the corners, with joints
        // staggered course by course (much of it is hidden behind the banners, the cloth and the dais).
        let courseZ = backZ + 0.2
        var backCourse = 0
        var by: Float = 0.9
        while by < high {
            let row = snap(pic(0, by, courseZ).y), nextRow = snap(pic(0, by + 0.9, courseZ).y)
            addLine(P(pic(-halfW, 0, courseZ).x, row), P(pic(halfW, 0, courseZ).x, row), on: .flat(courseZ), color: E.darkGrey.color)
            var bx = -halfW + (backCourse % 2 == 0 ? 0.8 : 1.6)
            while bx < halfW - 0.3 {
                if abs(dice.roll()) < 0.6 {
                    let column = pic(bx, 0, courseZ).x
                    addLine(P(column, nextRow), P(column, row), on: .flat(courseZ), color: E.darkGrey.color, width: 1)
                }
                bx += 1.6
            }
            by += 0.9
            backCourse += 1
        }
        // An arched door in the right wall: a frame of light stone round a brown door with dark planks and iron straps.
        func arched(_ z0: Float, _ z1: Float, spring: Float, crown: Float) -> [SIMD2<Float>] {
            var points: [SIMD2<Float>] = [V(z0, -0.05), V(z1, -0.05), V(z1, spring)]
            for k in 1..<10 {
                let t = Float(k) / 10 * .pi
                points.append(V((z0 + z1) / 2 + (z1 - z0) / 2 * cos(t), spring + (crown - spring) * sin(t)))
            }
            return points + [V(z0, spring)]
        }
        let doorFrom: Float = -8.9, doorTo: Float = -6.5
        mesh.addSideFlat(arched(doorFrom - 0.36, doorTo + 0.36, spring: 2.6, crown: 3.78), x: halfW - 0.05, color: E.black.color)
        mesh.addSideFlat(arched(doorFrom - 0.3, doorTo + 0.3, spring: 2.6, crown: 3.7), x: halfW - 0.09, color: E.lightGrey.color)
        mesh.addSideFlat(arched(doorFrom, doorTo, spring: 2.6, crown: 3.4), x: halfW - 0.13, color: E.brown.color)
        for zp in [doorFrom + 0.8, doorFrom + 1.6] {
            addLine(pic(halfW, 0.05, zp), pic(halfW, 3.3, zp), on: .wall(halfW - 0.17), color: mix(.brown, .darkGrey))
        }
        for yp: Float in [0.7, 2.2] {
            addLine(pic(halfW, yp, doorFrom + 0.05), pic(halfW, yp, doorTo - 0.05), on: .wall(halfW - 0.2), color: E.black.color)
        }
        // the corners where the side walls meet the back wall: a dark line, and a pilaster of light stone
        for s: Float in [-1, 1] {
            let corner = pic(s * halfW, 0, backZ).x
            let inner = corner - s * 6
            mesh.addFlat(stage.flat(z: backZ + 0.25, picture: [P(min(corner, inner), 113), P(max(corner, inner), 113), P(max(corner, inner), 22), P(min(corner, inner), 22)]),
                         z: backZ + 0.25, color: E.lightGrey.color)
            addLine(P(inner, 22), P(inner, 113), on: .flat(backZ + 0.35), color: E.darkGrey.color, width: 1)
        }
        // shade on the floor along the foot of each wall, widest towards us, with a ragged edge
        for s: Float in [-1, 1] {
            var edge: [SIMD2<Float>] = []
            for k in 0...12 {
                let t = Float(k) / 12, z = backZ + (1.5 - backZ) * t
                let spread: Float = 0.25 + 1.1 * t + 0.15 * dice.roll()
                edge.append(SIMD2(s * (halfW - spread), z))
            }
            mesh.addPatch([SIMD2(s * (halfW + 0.2), backZ), SIMD2(s * (halfW + 0.2), 1.5)] + edge.reversed(), y: 0.03, color: mix(.black, .darkGrey))
        }
        // a dark line where each wall meets the floor
        for s: Float in [-1, 1] {
            addLine(pic(s * halfW, 0, backZ) + P(0, 0.5), pic(s * halfW, 0, 1) + P(0, 0.5), on: .floor(0.04), color: E.darkGrey.color, width: 1.5)
        }

        // 3. Beams across the ceiling: brown fronts, dark undersides.
        for zb in [backZ + 2.6, backZ + 6.2] {
            mesh.addPatch([V(-halfW, zb - 0.35), V(halfW, zb - 0.35), V(halfW, zb + 0.35), V(-halfW, zb + 0.35)], y: high - 0.6, color: E.darkGrey.color)
            mesh.addFlat([V(-halfW, high - 0.6), V(halfW, high - 0.6), V(halfW, high), V(-halfW, high)], z: zb + 0.35, color: E.brown.color)
        }

        // 4. The floor: big flags whose joints run to the vanishing point and across, closer together with distance.
        let stepDeep: Float = 1.2, stepHigh: Float = 0.4
        let daisFront = backZ + 2.2 + 3 * stepDeep
        for xj: Float in [-4.4, -2.6, 2.6, 4.4] {
            let far = abs(xj) > 3.2 ? backZ : daisFront
            addLine(pic(xj, 0, far), pic(xj, 0, 3), on: .floor(0.04), color: E.darkGrey.color)
        }
        var zj = daisFront + 1.7
        while zj < 3 {
            let r = snap(pic(0, 0, zj).y)
            addLine(P(-20, r), P(340, r), on: .floor(0.04), color: E.darkGrey.color)
            zj += 3.4
        }
        // flags beside the dais, between the back wall and the dais front
        for zk in [backZ + 2.0, backZ + 4.4] {
            let r = snap(pic(0, 0, zk).y)
            for s: Float in [-1, 1] {
                let a = pic(s * 3.3, 0, zk).x, b = pic(s * halfW, 0, zk).x
                addLine(P(min(a, b), r), P(max(a, b), r), on: .floor(0.04), color: E.darkGrey.color)
            }
        }

        // 5. The dais: three steps, light treads and shaded risers, each narrower than the one below.
        let daisTop = 3 * stepHigh
        for k in 0..<3 {
            let zf = daisFront - Float(k) * stepDeep, top = Float(k + 1) * stepHigh, hw = 3.2 - Float(k) * 0.35
            mesh.addPatch([V(-hw, backZ - 0.1), V(hw, backZ - 0.1), V(hw, zf), V(-hw, zf)], y: top, color: E.lightGrey.color)
            mesh.addFlat([V(-hw, top - stepHigh - 0.02), V(hw, top - stepHigh - 0.02), V(hw, top), V(-hw, top)], z: zf, color: mix(.lightGrey, .darkGrey))
            // the shadow where the riser meets the step below it
            let foot = snap(pic(0, top - stepHigh, zf).y - 1)
            let l = pic(-hw, 0, zf).x, r = pic(hw, 0, zf).x
            addLine(P(l, foot), P(r, foot), on: .flat(zf + 0.05), color: E.darkGrey.color)
        }
        // its shadow on the floor
        let daisLeft = pic(-3.2, 0, daisFront), daisRight = pic(3.2, 0, daisFront)
        mesh.addPatch(stage.ground(picture: [daisLeft, daisRight, daisRight + P(3, 2), daisLeft + P(-3, 2)]), y: 0.05, color: E.darkGrey.color)

        // 6. The carpet: red, from the throne down the steps and along the floor out of the picture, yellow borders.
        let carpetHalf: Float = 1.2
        mesh.addPatch([V(-carpetHalf, daisFront), V(carpetHalf, daisFront), V(carpetHalf, 4), V(-carpetHalf, 4)], y: 0.12, color: E.red.color)
        for k in 0..<3 {
            let zf = daisFront - Float(k) * stepDeep, top = Float(k + 1) * stepHigh
            mesh.addPatch([V(-carpetHalf, backZ + 0.5), V(carpetHalf, backZ + 0.5), V(carpetHalf, zf), V(-carpetHalf, zf)], y: top + 0.06, color: E.red.color)
            mesh.addFlat([V(-carpetHalf, top - stepHigh), V(carpetHalf, top - stepHigh), V(carpetHalf, top + 0.06), V(-carpetHalf, top + 0.06)], z: zf + 0.08,
                         color: mix(.red, .darkGrey))
        }
        for s: Float in [-1, 1] {
            // a shaded band along each edge inside the gold border
            mesh.addPatch([V(s * (carpetHalf - 0.12), daisFront), V(s * (carpetHalf - 0.34), daisFront), V(s * (carpetHalf - 0.34), 4), V(s * (carpetHalf - 0.12), 4)],
                          y: 0.14, color: mix(.red, .darkGrey))
            let far = pic(s * (carpetHalf - 0.08), 0, daisFront), near = pic(s * (carpetHalf - 0.08), 0, 2.6)
            addLine(far, near, on: .floor(0.16), color: E.yellow.color, width: 1)
        }
        // the dais's shadow across the carpet's far end
        mesh.addPatch([V(-carpetHalf, daisFront), V(carpetHalf, daisFront), V(carpetHalf, daisFront + 0.9), V(-carpetHalf, daisFront + 0.9)], y: 0.15,
                      color: mix(.red, .darkGrey))

        // 7. The cloth of estate behind the throne, blue with lighter folds, under a red canopy with a yellow fringe.
        let clothZ = backZ + 0.4
        let clothFoot = pic(0, daisTop, clothZ).y
        mesh.addFlat(stage.flat(z: clothZ - 0.1, picture: [P(137, clothFoot + 1), P(183, clothFoot + 1), P(183, 47), P(137, 47)]), z: clothZ - 0.1, color: E.black.color)
        mesh.addFlat(stage.flat(z: clothZ, picture: [P(138, clothFoot + 1), P(182, clothFoot + 1), P(182, 48), P(138, 48)]), z: clothZ, color: E.blue.color)
        var fold: Float = 141
        while fold < 179 {
            mesh.addFlat(stage.flat(z: clothZ + 0.15, picture: [P(fold, clothFoot + 1), P(fold + 3, clothFoot + 1), P(fold + 3, 50), P(fold, 50)]), z: clothZ + 0.15,
                         color: mix(.blue, .lightBlue))
            fold += 7 + 2 * abs(dice.roll())
        }
        let canopyZ = backZ + 1.3
        mesh.addFlat(stage.flat(z: canopyZ - 0.1, picture: [P(131, 37), P(189, 37), P(189, 49), P(131, 49)]), z: canopyZ - 0.1, color: E.black.color)
        mesh.addFlat(stage.flat(z: canopyZ, picture: [P(132, 40), P(188, 40), P(188, 46), P(132, 46)]), z: canopyZ, color: E.red.color)
        mesh.addFlat(stage.flat(z: canopyZ + 0.1, picture: Sierra.scallop(from: 132, to: 188, base: 48.5, rise: 2.5, bump: 3, floor: 45.5, dice: &dice)), z: canopyZ + 0.1,
                     color: E.yellow.color)
        mesh.addFlat(stage.flat(z: canopyZ + 0.1, picture: [P(130, 38), P(190, 38), P(190, 40), P(130, 40)]), z: canopyZ + 0.1, color: E.brown.color)

        // 8. The throne: a tall gold back with a red panel, gold arms, a red seat, all outlined in black.
        let throneZ = backZ + 0.9, seatZ = backZ + 1.6
        let foot = pic(0, daisTop, throneZ).y, seatFoot = pic(0, daisTop, seatZ).y
        let seatRow = pic(0, daisTop + 0.55, seatZ).y, top = pic(0, daisTop + 3.4, throneZ).y
        let back: [SIMD2<Float>] = [P(148, foot), P(172, foot), P(172, top + 9), P(168, top + 3), P(160, top - 3), P(152, top + 3), P(148, top + 9)]
        mesh.addFlat(stage.flat(z: throneZ - 0.1, picture: back.map { P($0.x + ($0.x < 160 ? -1 : $0.x > 160 ? 1 : 0), $0.y - 1) }), z: throneZ - 0.1, color: E.black.color)
        mesh.addFlat(stage.flat(z: throneZ, picture: back), z: throneZ, color: E.yellow.color)
        mesh.addFlat(stage.flat(z: throneZ + 0.1, picture: [P(151, seatRow), P(169, seatRow), P(169, top + 10), P(165, top + 5), P(160, top + 2), P(155, top + 5), P(151, top + 10)]),
                     z: throneZ + 0.1, color: E.brown.color)
        mesh.addFlat(stage.flat(z: throneZ + 0.2, picture: [P(152, seatRow), P(168, seatRow), P(168, top + 11), P(165, top + 6.5), P(160, top + 3.5), P(155, top + 6.5),
                                                              P(152, top + 11)]), z: throneZ + 0.2, color: E.red.color)
        // a gold crown on the panel
        mesh.addFlat(stage.flat(z: throneZ + 0.3, picture: [P(155, top + 18), P(165, top + 18), P(165, top + 13), P(163, top + 15), P(160, top + 12), P(157, top + 15),
                                                              P(155, top + 13)]), z: throneZ + 0.3, color: E.yellow.color)
        for (c0, c1) in [(Float(144), Float(149)), (171, 176)] {           // arms, outlined
            mesh.addFlat(stage.flat(z: seatZ - 0.05, picture: [P(c0 - 1, seatFoot), P(c1 + 1, seatFoot), P(c1 + 1, seatRow - 9), P(c0 - 1, seatRow - 9)]), z: seatZ - 0.05,
                         color: E.black.color)
            mesh.addFlat(stage.flat(z: seatZ, picture: [P(c0, seatFoot), P(c1, seatFoot), P(c1, seatRow - 8), P(c0, seatRow - 8)]), z: seatZ, color: E.yellow.color)
            mesh.addFlat(stage.flat(z: seatZ + 0.05, picture: [P(c0, seatRow - 4), P(c1, seatRow - 4), P(c1, seatFoot), P(c0, seatFoot)]), z: seatZ + 0.05,
                         color: E.brown.color)
        }
        mesh.addFlat(stage.flat(z: seatZ - 0.05, picture: [P(149, seatRow - 3), P(171, seatRow - 3), P(171, seatFoot), P(149, seatFoot)]), z: seatZ - 0.05, color: E.black.color)
        mesh.addFlat(stage.flat(z: seatZ, picture: [P(149, seatRow - 2), P(171, seatRow - 2), P(171, seatRow), P(149, seatRow)]), z: seatZ, color: E.red.color)
        mesh.addFlat(stage.flat(z: seatZ, picture: [P(150, seatRow + 1), P(170, seatRow + 1), P(170, seatFoot - 1), P(150, seatFoot - 1)]), z: seatZ, color: E.yellow.color)
        // the throne's shadow on the platform
        mesh.addPatch(stage.ground(picture: [P(145, seatFoot), P(175, seatFoot), P(178, seatFoot + 1.5), P(142, seatFoot + 1.5)], y: daisTop), y: daisTop + 0.08,
                      color: E.darkGrey.color)

        // 9. Two torches either side of the canopy, each with a pool of light on the wall.
        let torchZ = backZ + 0.5
        for (tc, tr) in [(Float(128), Float(64)), (192, 65)] {
            mesh.addFlat(stage.flat(z: torchZ - 0.25, picture: Sierra.blob(P(tc, tr - 3), radii: SIMD2(10, 14), wobble: 0.35, points: 20, dice: &dice)), z: torchZ - 0.25,
                         color: mix(.lightGrey, .yellow))
            mesh.addFlat(stage.flat(z: torchZ - 0.15, picture: Sierra.blob(P(tc, tr - 4), radii: SIMD2(4.5, 6.5), wobble: 0.3, points: 14, dice: &dice)), z: torchZ - 0.15,
                         color: mix(.yellow, .white))
            mesh.addFlat(stage.flat(z: torchZ, picture: [P(tc - 0.6, tr + 8), P(tc + 0.6, tr + 8), P(tc + 0.6, tr + 1), P(tc - 0.6, tr + 1)]), z: torchZ, color: E.black.color)
            mesh.addFlat(stage.flat(z: torchZ + 0.05, picture: [P(tc - 3, tr + 2), P(tc + 3, tr + 2), P(tc + 2, tr), P(tc - 2, tr)]), z: torchZ + 0.05, color: E.brown.color)
            mesh.addFlat(stage.flat(z: torchZ + 0.1, picture: [P(tc - 3, tr), P(tc + 3, tr), P(tc + 2, tr - 6), P(tc + 0.5, tr - 9), P(tc - 1, tr - 7), P(tc - 2.5, tr - 4)]),
                         z: torchZ + 0.1, color: E.yellow.color)
            mesh.addFlat(stage.flat(z: torchZ + 0.2, picture: [P(tc - 1, tr), P(tc + 1, tr), P(tc + 1, tr - 3), P(tc - 1, tr - 3)]), z: torchZ + 0.2, color: E.white.color)
            mesh.addFlat(stage.flat(z: torchZ + 0.2, picture: [P(tc - 0.5, tr - 6), P(tc + 1.5, tr - 6), P(tc + 0.5, tr - 9.5)]), z: torchZ + 0.2, color: E.red.color)
        }

        // 10. Two long banners on the back wall, either side: red with a yellow cross, on brown poles.
        let bannerZ = backZ + 0.3
        let banners: [(Float, Float, Float, Float)] = [(103, 121, 32, 92), (199, 217, 34, 87)]
        for (c0, c1, r0, r1) in banners {
            let mid = (c0 + c1) / 2
            mesh.addFlat(stage.flat(z: bannerZ - 0.08, picture: [P(c0 - 1, r0), P(c1 + 1, r0), P(c1 + 1, r1 + 1), P(mid, r1 - 6), P(c0 - 1, r1 + 1)]), z: bannerZ - 0.08,
                         color: E.black.color)
            mesh.addFlat(stage.flat(z: bannerZ, picture: [P(c0, r0), P(c1, r0), P(c1, r1), P(mid, r1 - 7), P(c0, r1)]), z: bannerZ, color: E.red.color)
            mesh.addFlat(stage.flat(z: bannerZ + 0.15, picture: [P(c1 - 4, r0), P(c1, r0), P(c1, r1), P(c1 - 4, r1 - 3)]), z: bannerZ + 0.15, color: mix(.red, .darkGrey))
            mesh.addFlat(stage.flat(z: bannerZ + 0.3, picture: [P(mid - 1.5, r0 + 8), P(mid + 1.5, r0 + 8), P(mid + 1.5, r0 + 30), P(mid - 1.5, r0 + 30)]), z: bannerZ + 0.3,
                         color: E.yellow.color)
            mesh.addFlat(stage.flat(z: bannerZ + 0.3, picture: [P(mid - 6, r0 + 14), P(mid + 6, r0 + 14), P(mid + 6, r0 + 17), P(mid - 6, r0 + 17)]), z: bannerZ + 0.3,
                         color: E.yellow.color)
            mesh.addFlat(stage.flat(z: bannerZ + 0.4, picture: [P(c0 - 3, r0 - 2), P(c1 + 3, r0 - 2), P(c1 + 3, r0), P(c0 - 3, r0)]), z: bannerZ + 0.4, color: E.brown.color)
        }

        // 11. Banners on the side walls, seen edge-on as the walls recede.
        let sideBanners: [(Float, Float, Float, Float, Float)] = [(-1, -9.6, -5.8, 7.6, 3.0), (-1, -16.8, -14.4, 7.4, 4.0), (1, -13.4, -10.6, 7.8, 3.9),
                                                                 (1, -17.6, -15.6, 7.2, 4.4)]
        for (s, z0, z1, yTop, yBot) in sideBanners {
            let x = s * (halfW - 0.08), zm = (z0 + z1) / 2
            mesh.addSideFlat([V(z0 - 0.06, yTop), V(z1 + 0.06, yTop), V(z1 + 0.06, yBot - 0.08), V(zm, yBot + 0.62), V(z0 - 0.06, yBot - 0.08)], x: s * (halfW - 0.06),
                             color: E.black.color)
            mesh.addSideFlat([V(z0, yTop), V(z1, yTop), V(z1, yBot), V(zm, yBot + 0.7), V(z0, yBot)], x: x, color: E.red.color)
            // the half nearer the wall's corner hangs in shade
            mesh.addSideFlat([V(z0, yTop), V(z0 + (z1 - z0) * 0.3, yTop), V(z0 + (z1 - z0) * 0.3, yBot + 0.2), V(z0, yBot)], x: s * (halfW - 0.1),
                             color: mix(.red, .darkGrey))
            mesh.addSideFlat([V(zm - 0.12, yTop - 0.6), V(zm + 0.12, yTop - 0.6), V(zm + 0.12, yBot + 1.4), V(zm - 0.12, yBot + 1.4)], x: s * (halfW - 0.12), color: E.yellow.color)
            mesh.addSideFlat([V(z0 - 0.25, yTop), V(z1 + 0.25, yTop), V(z1 + 0.25, yTop + 0.18), V(z0 - 0.25, yTop + 0.18)], x: s * (halfW - 0.12), color: E.brown.color)
        }

        // 12. In front: an arch and pillars of dark stone framing the view (black with dark grey, black where they turn
        //     towards the hall, a lit edge of light stone), with imposts where the arch springs and bases on the floor.
        func frame(grownBy d: Float) -> [SIMD2<Float>] {      // the frame, its opening grown by d columns and rows
            var points: [SIMD2<Float>] = [P(26 - d, 195)]
            for k in 0...28 {
                let t = Float.pi * Float(k) / 28
                points.append(P(160 - (134 + d) * cos(t), 74 - (70 + d) * sin(t)))
            }
            return points + [P(294 + d, 195), P(330, 195), P(330, -10), P(-10, -10), P(-10, 195)]
        }
        mesh.addFlat(stage.flat(z: nearZ - 0.05, picture: frame(grownBy: -1.5)), z: nearZ - 0.05, color: E.lightGrey.color)
        mesh.addFlat(stage.flat(z: nearZ, picture: frame(grownBy: 0)), z: nearZ, color: E.black.color)
        mesh.addFlat(stage.flat(z: nearZ + 0.05, picture: frame(grownBy: 3)), z: nearZ + 0.05, color: mix(.black, .darkGrey))
        // the arch's stones: joints running out from the opening, an outer ring, and a keystone at the crown
        for k in 1..<12 where k != 6 {
            let t = Float.pi * Float(k) / 12
            let from = P(160 - 137.5 * cos(t), 74 - 73.5 * sin(t)), to = P(160 - 152 * cos(t), 74 - 88 * sin(t))
            addLine(from, to, on: .flat(nearZ + 0.1), color: E.black.color, width: 1)
        }
        for k in 0..<24 {
            let t0 = Float.pi * Float(k) / 24, t1 = Float.pi * Float(k + 1) / 24
            addLine(P(160 - 152 * cos(t0), 74 - 88 * sin(t0)), P(160 - 152 * cos(t1), 74 - 88 * sin(t1)), on: .flat(nearZ + 0.1), color: E.black.color, width: 1)
        }
        for s: Float in [-1, 1] {
            let inner: Float = s < 0 ? 29 : 291, outer: Float = s < 0 ? -10 : 330
            // impost: a moulding where the arch springs, standing out from the pillar, lit along its top
            let impost: Float = s < 0 ? 32 : 288
            mesh.addFlat(stage.flat(z: nearZ + 0.1, picture: [P(outer, 66), P(impost, 66), P(impost, 74), P(outer, 74)]), z: nearZ + 0.1, color: E.black.color)
            mesh.addFlat(stage.flat(z: nearZ + 0.15, picture: [P(outer, 67), P(impost - s, 67), P(impost - s, 72), P(outer, 72)]), z: nearZ + 0.15, color: mix(.black, .darkGrey))
            addLine(P(outer, 66.5), P(impost, 66.5), on: .flat(nearZ + 0.2), color: E.lightGrey.color, width: 1)
            // base: a wider block on the floor
            let baseInner: Float = s < 0 ? 31 : 289
            mesh.addFlat(stage.flat(z: nearZ + 0.1, picture: [P(outer, 196), P(baseInner, 196), P(baseInner, 177), P(outer, 177)]), z: nearZ + 0.1, color: E.black.color)
            mesh.addFlat(stage.flat(z: nearZ + 0.15, picture: [P(outer, 196), P(baseInner - s * 3, 196), P(baseInner - s * 3, 180), P(outer, 180)]), z: nearZ + 0.15,
                         color: mix(.black, .darkGrey))
            addLine(P(outer, 177.5), P(baseInner, 177.5), on: .flat(nearZ + 0.2), color: E.lightGrey.color, width: 1)
            // joints between the pillar's blocks, staggered, each block's top edge catching a little light
            let courses: [Float] = [74, 98 + 3 * dice.roll(), 123 + 3 * dice.roll(), 150 + 3 * dice.roll(), 177]
            for (k, r) in courses.enumerated() {
                let rr = snap(r)
                if k > 0 && k < courses.count - 1 {
                    addLine(P(outer, rr), P(inner - s * 3, rr), on: .flat(nearZ + 0.1), color: E.black.color)
                }
                if k < courses.count - 1 {
                    let jc = (s < 0 ? 0 : 320) - s * (k % 2 == 0 ? 9 : 17) + 2 * dice.roll()
                    addLine(P(jc, rr), P(jc, snap(courses[k + 1])), on: .flat(nearZ + 0.1), color: E.black.color, width: 1)
                }
            }
        }

        var model = BoundModel(mesh: mesh, spacing: Sierra.spacing)
        model.doubleSided = true
        model.framing = (SIMD3(0, 0, 0), Sierra.framingRadius)
        var demo = DemoModel(name: "ega-throne", model: model, isAnimated: false) { _ in [matrix_identity_float4x4] }
        demo.sky = E.black.color
        return demo
    }
}

extension SkinnedMesh {
    /// An upright shape on a side wall of a one-point room, the plane x = `x`, facing the room's middle: a polygon of
    /// (z, y) points. The counterpart of SierraKit's `addFlat` for walls that run away from the camera.
    mutating func addSideFlat(_ outline: [SIMD2<Float>], x: Float, color: SIMD3<Float>) {
        let before = grain
        grain = before * Sierra.depthGrain(outline.map { $0.x }.max() ?? 0)
        defer { grain = before }
        let outside: Float = x < 0 ? x - 1 : x + 1
        for (a, b, c) in Sierra.refine(Sierra.triangulate(outline), longest: 12 * Sierra.spacing * grain) {
            addFace([SIMD3(x, a.y, a.x), SIMD3(x, b.y, b.x), SIMD3(x, c.y, c.x)], color: color, awayFrom: SIMD3(outside, a.y, a.x))
        }
    }
}
