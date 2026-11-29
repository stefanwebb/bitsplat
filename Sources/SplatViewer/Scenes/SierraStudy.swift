import Foundation
import simd

// A wizard's study at the top of a tower, at night, in the style of a King's Quest IV (Sierra SCI0) interior: a
// one-point stone room seen square on and floating on black, a round window with the night sky in the back wall,
// bookcases either side of it, a desk with a candle and an open book, a high-backed chair, a star chart and a shelf
// of jars, a doorway to the stairs on the left wall and a cauldron of green brew at the front right. Original.
//
// Camera: sierra_camera.mjs --horizon 77 --hero 33 --feet 158 --lens 309.56 (level, exact verticals; made before
// bitsplat had --fov and --lens-shift, with a taller render cropped, hence the long lens).

extension SceneDefaults {
    // The whole picture: the Sierra SCI0 look (16 EGA colours, 50% checkerboards of exact pairs, unlit, no
    // supersampling, crisp edges) and the camera the scene's Stage was drawn for, on a 320x190 art grid of pixels
    // 1.2 times as tall as wide. Camera: horizon on row 77, a 33-row hero with feet on row 158, level with the lens shifted (exact verticals).
    // Never add --supersample: it averages the pixels two shapes share into colours the picture was not drawn in.
    static let egaStudy = "--perspective --top-k 0 --no-lit --palette ega --palette-match perceptual --dither 1 --dither-pattern checker --filter 0.05 --no-lod --yaw 0 --pitch 0 --zoom 0.84071 --target 0,4.173,-14.187 --fov 34.1207 --lens-shift 0,-0.09474 --pixels-high 190 --pixel-aspect 0.8333333 --size 1600x1140"
}

extension LowPoly {
    static func sierraStudy() -> DemoModel {
        typealias E = Ega
        let match: Sierra.Match = .perceptual          // keep in step with --match (sierra_render.mjs passes perceptual by default)
        let mix = { (a: Ega, b: Ega) in Sierra.mix(a, b, match: match) }
        let stage = Sierra.Stage(eye: SIMD3(0, 4.173, 15.947), pitch: 0, focalRows: 309.56, centreRow: 77)
        var mesh = SkinnedMesh()
        var dice = Dice(1988)
        func P(_ column: Float, _ row: Float) -> SIMD2<Float> { SIMD2(column, row) }
        func rect(_ c0: Float, _ r0: Float, _ c1: Float, _ r1: Float) -> [SIMD2<Float>] { [P(c0, r0), P(c1, r0), P(c1, r1), P(c0, r1)] }
        func oval(_ centre: SIMD2<Float>, _ rx: Float, _ ry: Float, _ count: Int = 40) -> [SIMD2<Float>] {
            (0..<count).map { i -> SIMD2<Float> in
                let a = Float(i) / Float(count) * 2 * Float.pi
                return centre + SIMD2(cos(a) * rx, sin(a) * ry)
            }
        }
        func pic(_ x: Float, _ y: Float, _ z: Float) -> SIMD2<Float> { stage.picture(SIMD3(x, y, z)) }
        // With --filter 0.05 a shape covers exactly the pixels whose centres are inside it: `block` covers the pixels
        // from (c0, r0) up to but not including (c1, r1), and `dot` exactly one pixel.
        func block(_ c0: Float, _ r0: Float, _ c1: Float, _ r1: Float) -> [SIMD2<Float>] { rect(c0, r0, c1, r1) }
        func dot(_ c: Float, _ r: Float) -> [SIMD2<Float>] { rect(c.rounded(.down), r.rounded(.down), c.rounded(.down) + 1, r.rounded(.down) + 1) }

        // The room, planned on the picture: the back wall's foot on row 134 between columns 72 and 248, its top on
        // row 20 (the ceiling is then twice the eye's height, so it shows).
        let backRow: Float = 134, topRow: Float = 20, leftCol: Float = 72, rightCol: Float = 248
        let backZ = stage.z(row: backRow)
        let leftX = stage.point(P(leftCol, backRow), on: .level(y: 0))!.x, rightX = stage.point(P(rightCol, backRow), on: .level(y: 0))!.x
        let height = stage.point(P(160, topRow), on: .flat(z: backZ))!.y
        let back = Sierra.Plane.flat(z: backZ), floor = Sierra.Plane.level(y: 0), ceiling = Sierra.Plane.level(y: height)
        let left = Sierra.Plane.wall(x: leftX), right = Sierra.Plane.wall(x: rightX)
        func floorColumn(x: Float, row: Float) -> Float { stage.picture(SIMD3(x, 0, stage.z(row: row))).x }

        // Surfaces, each drawn well past its edges: lit stone at the back, stone in shade at the sides, plank floor,
        // and a ceiling lost in the dark.
        mesh.addPicture([P(-40, -40), P(360, -40), P(360, backRow + 2), P(-40, backRow + 2)], on: back, stage: stage, color: E.lightGrey.color)
        mesh.addPicture([P(-80, -200), P(leftCol + 3, topRow - 2), P(leftCol + 3, backRow + 2), P(-80, 400)], on: left, stage: stage, color: mix(.lightGrey, .darkGrey))
        mesh.addPicture([P(400, -200), P(rightCol - 3, topRow - 2), P(rightCol - 3, backRow + 2), P(400, 400)], on: right, stage: stage, color: mix(.lightGrey, .darkGrey))
        mesh.addPicture([P(-200, backRow - 2), P(520, backRow - 2), P(520, 400), P(-200, 400)], on: floor, stage: stage, color: E.brown.color)
        mesh.addPicture([P(-200, -300), P(520, -300), P(520, topRow + 2), P(-200, topRow + 2)], on: ceiling, stage: stage, color: E.black.color)

        // Stone courses on the back wall: level joints every 8 rows, upright joints at hand-varied spacing (big
        // tower stones, not bricks).
        let courseRows: Float = 8
        var course: Float = topRow + 6.5
        var k = 0
        while course < backRow - 2 {
            mesh.addPictureLine(from: P(leftCol - 4, course), to: P(rightCol + 4, course), on: back, stage: stage, color: E.darkGrey.color)
            let next = min(course + courseRows, backRow)
            var c = leftCol + Float(k % 2) * 10 + 6 * abs(dice.roll())
            while c < rightCol - 6 {
                let at = c.rounded() + 0.5
                mesh.addPictureLine(from: P(at, course), to: P(at, next), on: back, stage: stage, color: E.darkGrey.color)
                c += 15 + 12 * abs(dice.roll())
            }
            course += courseRows
            k += 1
        }
        // The same courses carried along the side walls, receding to the vanishing point, in black on the shaded
        // stone, with only a few upright joints.
        let courseHeight = stage.unitsPerRow(z: backZ) * courseRows
        for wallX in [leftX, rightX] {
            let plane = Sierra.Plane.wall(x: wallX)
            var y = height - 6.5 * stage.unitsPerRow(z: backZ)
            var n = 0
            while y > 0.2 {
                let a = pic(wallX, y, backZ), b = pic(wallX, y, 9)
                mesh.addPictureLine(from: a, to: b, on: plane, stage: stage, color: E.black.color)
                var z = backZ + 0.8 + Float(n % 2) * 1.3 + 0.8 * abs(dice.roll())
                while z < 6 {
                    let top = pic(wallX, y, z), bottom = pic(wallX, max(0, y - courseHeight), z)
                    mesh.addPictureLine(from: P(top.x.rounded() + 0.5, top.y), to: P(top.x.rounded() + 0.5, bottom.y), on: plane, stage: stage, color: E.black.color)
                    z += 2.4 + 1.6 * abs(dice.roll())
                }
                y -= courseHeight
                n += 1
            }
        }
        // The room's corners.
        mesh.addPictureLine(from: P(leftCol + 0.5, topRow), to: P(leftCol + 0.5, backRow), on: back, stage: stage, color: E.black.color, layer: 2)
        mesh.addPictureLine(from: P(rightCol - 0.5, topRow), to: P(rightCol - 0.5, backRow), on: back, stage: stage, color: E.black.color, layer: 2)
        mesh.addPictureLine(from: P(leftCol, topRow + 0.5), to: P(rightCol, topRow + 0.5), on: back, stage: stage, color: E.black.color, layer: 2)

        // Ceiling: one great beam across the top of the back wall, the roof above it lost in the dark.
        let beamZ = backZ + 0.6
        let beamPlane = Sierra.Plane.flat(z: beamZ)
        // (Its top edge touches the ceiling, which hides whatever of it is drawn above that row.)
        let beamLow = pic(0, height - 0.5, beamZ).y.rounded(), beamHigh = pic(0, height, beamZ).y.rounded()
        mesh.addPicture(block(-40, beamHigh - 1, 360, beamLow), on: beamPlane, stage: stage, color: E.brown.color)
        mesh.addPictureLine(from: P(-40, beamLow - 0.5), to: P(360, beamLow - 0.5), on: beamPlane, stage: stage, color: E.black.color)
        // Floor: plank joints running to the vanishing point, a few plank ends, a dark band along the walls' feet.
        let plankWidth: Float = 0.62
        let planks = Int(((rightX - leftX) / plankWidth).rounded(.up))
        for p in 0...planks {
            let px = leftX + Float(p) * plankWidth
            mesh.addPictureLine(from: P(floorColumn(x: px, row: backRow + 0.5), backRow + 0.5), to: P(floorColumn(x: px, row: 200), 200), on: floor, stage: stage,
                                color: E.black.color)
        }
        for _ in 0..<8 {
            let p = Float(Int(abs(dice.roll()) * Float(planks)))
            let z = backZ + 1.5 + 8.5 * abs(dice.roll())
            let a = pic(leftX + p * plankWidth, 0, z), b = pic(leftX + (p + 1) * plankWidth, 0, z)
            mesh.addPictureLine(from: P(a.x, a.y.rounded() + 0.5), to: P(b.x, a.y.rounded() + 0.5), on: floor, stage: stage, color: E.black.color)
        }
        mesh.addPicture(block(-40, backRow - 1, 360, backRow + 1), on: floor, stage: stage, color: E.black.color, layer: 2)
        for wallX in [leftX, rightX] {      // the side walls' feet
            mesh.addPictureLine(from: pic(wallX, 0, backZ), to: pic(wallX, 0, 9), on: floor, stage: stage, color: E.black.color, layer: 2)
        }

        // The round window: a ring of white stones, a deep reveal (thickest at the top, as the eye is below it), the
        // night sky with a crescent moon and stars, and iron bars in a cross.
        let win = P(160, 54)
        let rOuter: Float = 25, rOpen: Float = 20, rSky: Float = 18
        mesh.addPicture(oval(win, rOuter * 1.2, rOuter, 48), on: back, stage: stage, color: E.white.color, layer: 2)
        mesh.addPictureLines(oval(win, rOuter * 1.2, rOuter, 48), closed: true, on: back, stage: stage, color: E.darkGrey.color, layer: 3)
        for i in 0..<16 {
            let a = (Float(i) + 0.5) / 16 * 2 * Float.pi
            mesh.addPictureLine(from: win + SIMD2(cos(a) * rOpen * 1.2, sin(a) * rOpen), to: win + SIMD2(cos(a) * rOuter * 1.2, sin(a) * rOuter), on: back, stage: stage,
                                color: E.darkGrey.color, layer: 3)
        }
        mesh.addPicture(oval(win, rOpen * 1.2, rOpen, 48), on: back, stage: stage, color: E.darkGrey.color, layer: 3)
        let sky = win + P(0, 1)
        mesh.addPicture(oval(sky, rSky * 1.2, rSky, 48), on: back, stage: stage, color: mix(.black, .blue), layer: 4)
        // the moon: a white disc with a bite out of it, drawn as two discs
        mesh.addPicture(oval(sky + P(9, -8), 5.4, 4.5, 24), on: back, stage: stage, color: E.white.color, layer: 5)
        mesh.addPicture(oval(sky + P(11.5, -9.5), 4.8, 4.0, 24), on: back, stage: stage, color: mix(.black, .blue), layer: 6)
        for (sc, sr) in [(Float(-12), Float(-9)), (-6, -14), (-15, 3), (-4, 9), (7, 6), (14, 2), (3, -3), (-9, -2), (-17, -4), (12, 11), (-11, 13)] {
            mesh.addPicture(dot(sky.x + sc, sky.y + sr), on: back, stage: stage, color: E.white.color, layer: 5)
        }
        mesh.addPicture(block(159, (sky.y - rSky - 1).rounded(), 161, (sky.y + rSky + 1).rounded()), on: back, stage: stage, color: E.black.color, layer: 7)
        mesh.addPicture(block((sky.x - rSky * 1.2 - 1).rounded(), sky.y.rounded(.down), (sky.x + rSky * 1.2 + 1).rounded(), sky.y.rounded(.down) + 2), on: back,
                        stage: stage, color: E.black.color, layer: 7)
        // the sill
        mesh.addPicture(rect(win.x - 22, win.y + rOuter - 1, win.x + 22, win.y + rOuter + 2), on: back, stage: stage, color: E.white.color, layer: 3)
        mesh.addPictureLine(from: P(win.x - 22, win.y + rOuter + 2.5), to: P(win.x + 22, win.y + rOuter + 2.5), on: back, stage: stage, color: E.darkGrey.color, layer: 4)

        // Bookcases either side of the window, standing just in front of the back wall: brown frames, black
        // insides, books in a few colours, each a little different.
        let caseZ = backZ + 0.5
        let caseFoot = pic(0, 0, caseZ).y
        let bookColours: [SIMD3<Float>] = [E.blue.color, E.green.color, E.darkGrey.color, E.red.color, E.blue.color, E.brown.color, E.lightGrey.color, E.green.color,
                                           E.blue.color, E.darkGrey.color]
        // a tall case on the left, a shorter one on the right with the wizard's owl on top
        for (c0, c1, caseTop) in [(Float(80), Float(124), Float(80)), (196, 238, 94)] {
            let plane = Sierra.Plane.flat(z: caseZ)
            mesh.addPicture(rect(c0 - 2, caseTop - 3, c1 + 2, caseTop + 1), on: plane, stage: stage, color: E.brown.color)   // cornice
            mesh.addPicture(rect(c0, caseTop, c1, caseFoot + 0.5), on: plane, stage: stage, color: E.brown.color)
            var shelves: [Float] = []
            var shelfRow = caseTop + 3
            while shelfRow < caseFoot - 12 { shelves.append(shelfRow); shelfRow += 12 }
            shelves.append(caseFoot - 4)
            for s in 0..<(shelves.count - 1) {
                let r0 = shelves[s], r1 = shelves[s + 1] - 2
                mesh.addPicture(rect(c0 + 3, r0, c1 - 3, r1), on: plane, stage: stage, color: E.black.color, layer: 1)
                // books standing on the shelf board at r1; now and then a gap with one leaning into it, or a pile
                // lying flat at the end of the row
                let rowEnd = c1 - 3 - (abs(dice.roll()) > 0.6 ? 9 : 0)
                var bc = c0 + 3 + Float(Int(2 * abs(dice.roll())))
                while bc < rowEnd - 2 {
                    let w = Float(2 + Int(abs(dice.roll()) * 2.5)), h = min(6 + Float(Int(abs(dice.roll()) * 4)), r1 - r0)
                    let colour = bookColours[Int(abs(dice.roll()) * Float(bookColours.count)) % bookColours.count]
                    if abs(dice.roll()) > 0.85 && bc + w + 4 < rowEnd {                                     // a leaning book
                        mesh.addPicture([P(bc + 0.5, r1 - 0.5), P(bc + 2.5, r1 - 0.5), P(bc + 5.5, r1 - h + 1.5), P(bc + 3.5, r1 - h + 0.5)], on: plane, stage: stage,
                                        color: colour, layer: 2)
                        bc += 6
                        continue
                    }
                    mesh.addPicture(block(bc, r1 - h, min(bc + w, rowEnd), r1), on: plane, stage: stage, color: colour, layer: 2)
                    bc += w
                }
                if rowEnd < c1 - 3 {
                    var pr = r1
                    for p in 0..<3 {
                        let colour = bookColours[(p * 3 + Int(r1)) % bookColours.count]
                        mesh.addPicture(block(rowEnd + 1 + Float(p % 2), pr - 2, c1 - 3 - Float(p % 2), pr), on: plane, stage: stage, color: colour, layer: 2)
                        pr -= 2
                    }
                }
            }
            mesh.addPictureLines([P(c0 - 2, caseTop - 3), P(c1 + 2, caseTop - 3), P(c1 + 2, caseTop + 1), P(c1, caseTop + 1), P(c1, caseFoot),
                                  P(c0, caseFoot), P(c0, caseTop + 1), P(c0 - 2, caseTop + 1)], closed: true, on: plane, stage: stage, color: E.black.color, layer: 3)
        }

        // The owl on the right bookcase: a brown body, a pale face with two dark eyes, ear tufts, a pale breast.
        let owlPlane = Sierra.Plane.flat(z: caseZ)
        let ox: Float = 227, ofoot: Float = 91
        let owl: [SIMD2<Float>] = [P(ox - 3.5, ofoot - 0.5), P(ox - 4.5, ofoot - 4), P(ox - 4.5, ofoot - 9), P(ox - 4, ofoot - 12.5), P(ox - 2.5, ofoot - 11),
                                   P(ox + 2.5, ofoot - 11), P(ox + 4, ofoot - 12.5), P(ox + 4.5, ofoot - 9), P(ox + 4.5, ofoot - 4), P(ox + 3.5, ofoot - 0.5)]
        mesh.addPicture(owl, on: owlPlane, stage: stage, color: E.brown.color)
        mesh.addPictureLines(owl, closed: true, on: owlPlane, stage: stage, color: E.black.color, layer: 1)
        for side: Float in [-1, 1] {     // the facial disc: two pale rings with dark eyes
            mesh.addPicture(oval(P(ox + side * 1.7, ofoot - 8.5), 1.6, 1.4, 12), on: owlPlane, stage: stage, color: E.white.color, layer: 2)
            mesh.addPicture(dot(ox + side * 1.7, ofoot - 8.5), on: owlPlane, stage: stage, color: E.black.color, layer: 3)
        }
        mesh.addPicture(dot(ox, ofoot - 7), on: owlPlane, stage: stage, color: E.darkGrey.color, layer: 3)
        mesh.addPicture(block(ox - 2, ofoot - 5, ox + 3, ofoot - 1), on: owlPlane, stage: stage, color: mix(.brown, .lightGrey), layer: 2)

        // Above the left bookcase, a star chart pinned to the wall; above the right one, a shelf of jars and a skull.
        // The chart: a curling sheet with a ring of stars and a five-pointed star drawn in blue.
        let sheet: [SIMD2<Float>] = [P(87, 35), P(102, 36), P(117, 35.5), P(116.5, 50), P(117.5, 65), P(102, 64), P(88, 65.5), P(88.5, 50)]
        mesh.addPicture(sheet, on: back, stage: stage, color: E.white.color, layer: 2)
        mesh.addPictureLines(sheet, closed: true, on: back, stage: stage, color: E.darkGrey.color, layer: 3)
        let chartCentre = P(102.5, 50.5)
        mesh.addPictureLines(oval(chartCentre, 11, 10, 28), closed: true, on: back, stage: stage, color: E.lightGrey.color, layer: 3)
        let star: [SIMD2<Float>] = (0..<5).map { i -> SIMD2<Float> in
            let a = -Float.pi / 2 + Float(i * 2 % 5) * 2 * Float.pi / 5
            return chartCentre + SIMD2(cos(a) * 10.4, sin(a) * 9.2)
        }
        mesh.addPictureLines(star, closed: true, on: back, stage: stage, color: E.blue.color, layer: 4)
        for i in 0..<10 {
            let a = Float(i) / 10 * 2 * Float.pi + 0.3
            mesh.addPicture(dot(chartCentre.x + cos(a) * 13, chartCentre.y + sin(a) * 12), on: back, stage: stage, color: E.blue.color, layer: 4)
        }
        // shelf with jars and a skull
        mesh.addPicture(block(198, 64, 238, 67), on: back, stage: stage, color: E.brown.color, layer: 2)
        mesh.addPictureLine(from: P(198, 67.5), to: P(238, 67.5), on: back, stage: stage, color: E.black.color, layer: 3)
        for (jc, jw, jh, colour) in [(Float(203.5), Float(5), Float(9), E.green.color), (211.5, 4, 6, E.lightGrey.color), (218.5, 6, 7, E.blue.color), (233.5, 4, 10, E.white.color)] {
            let jar: [SIMD2<Float>] = [P(jc - jw / 2 + 0.5, 63.5), P(jc + jw / 2 - 0.5, 63.5), P(jc + jw / 2 - 0.5, 64 - jh + 2.5), P(jc + 0.5, 64 - jh + 1.5),
                                       P(jc + 0.5, 64.5 - jh), P(jc - 0.5, 64.5 - jh), P(jc - 0.5, 64 - jh + 1.5), P(jc - jw / 2 + 0.5, 64 - jh + 2.5)]
            mesh.addPicture(jar, on: back, stage: stage, color: colour, layer: 3)
        }
        mesh.addPicture([P(222.5, 63.5), P(222.5, 58.5), P(223.5, 57.5), P(227.5, 57.5), P(228.5, 58.5), P(228.5, 61.5), P(227.5, 61.5), P(227.5, 63.5)], on: back,
                        stage: stage, color: E.white.color, layer: 3)       // the skull, facing left
        mesh.addPicture(dot(223, 59), on: back, stage: stage, color: E.black.color, layer: 4)
        mesh.addPicture(dot(225, 59), on: back, stage: stage, color: E.black.color, layer: 4)
        mesh.addPicture(dot(224, 62), on: back, stage: stage, color: E.darkGrey.color, layer: 4)

        // The desk under the window, with drawers and a dark kneehole, its top lit; a high-backed chair behind it.
        let deskFront = stage.z(row: 144)
        let deskDepth: Float = 1.1, deskTopY: Float = 0.95
        let deskLeftCol: Float = 122, deskRightCol: Float = 186
        let deskL = stage.point(P(deskLeftCol, 144), on: floor)!.x, deskR = stage.point(P(deskRightCol, 144), on: floor)!.x
        let deskC = SIMD3<Float>((deskL + deskR) / 2, 0, deskFront - deskDepth / 2)
        let deskHalf = (deskR - deskL) / 2
        let dc = (deskLeftCol + deskRightCol) / 2           // the desk's middle column
        // the chair first (it is behind): a pointed back with an inset panel
        let chairZ = deskFront - deskDepth - 0.4
        let chairPlane = Sierra.Plane.flat(z: chairZ)
        let chairBack: [SIMD2<Float>] = [P(dc - 12, 130), P(dc - 12, 108), P(dc - 9, 104), P(dc - 4, 101), P(dc, 97), P(dc + 4, 101), P(dc + 9, 104), P(dc + 12, 108),
                                         P(dc + 12, 130)]
        mesh.addPicture(chairBack, on: chairPlane, stage: stage, color: E.brown.color)
        mesh.addPictureLines(chairBack, on: chairPlane, stage: stage, color: E.black.color)
        mesh.addPicture([P(dc - 8, 130), P(dc - 8, 109), P(dc - 4, 105), P(dc, 102), P(dc + 4, 105), P(dc + 8, 109), P(dc + 8, 130)], on: chairPlane, stage: stage,
                        color: mix(.brown, .darkGrey), layer: 1)
        // the desk
        mesh.addSolidBox(center: deskC + SIMD3(0, deskTopY - 0.05, 0), half: SIMD3(deskHalf, 0.05, deskDepth / 2), front: E.black.color, top: E.brown.color,
                         left: E.black.color, right: E.black.color)
        mesh.addSolidBox(center: deskC + SIMD3(0, (deskTopY - 0.1) / 2, 0.02), half: SIMD3(deskHalf - 0.08, (deskTopY - 0.1) / 2, deskDepth / 2 - 0.06),
                         front: E.brown.color, top: E.brown.color, left: E.black.color, right: E.black.color)
        let frontPlane = Sierra.Plane.flat(z: deskC.z + deskDepth / 2 - 0.04)
        let topRowDesk = pic(0, deskTopY - 0.1, deskFront).y, footRowDesk = pic(0, 0, deskFront).y
        let kneeL = pic(deskC.x - 0.45, 0, deskFront).x, kneeR = pic(deskC.x + 0.45, 0, deskFront).x
        mesh.addPicture(rect(kneeL, topRowDesk + 3, kneeR, footRowDesk + 1), on: frontPlane, stage: stage, color: E.black.color, layer: 1)
        for (d0, d1) in [(deskLeftCol + 3, kneeL - 3), (kneeR + 3, deskRightCol - 3)] {
            var r = topRowDesk + 1
            while r < footRowDesk - 4 {
                mesh.addPictureLines([P(d0, r + 0.5), P(d1, r + 0.5), P(d1, r + 4.5), P(d0, r + 4.5)], closed: true, on: frontPlane, stage: stage,
                                     color: E.black.color, layer: 1)
                mesh.addPicture(rect(((d0 + d1) / 2).rounded(), r + 2, ((d0 + d1) / 2).rounded() + 1, r + 3), on: frontPlane, stage: stage, color: E.black.color, layer: 2)
                r += 5
            }
        }
        // the floor under and behind the desk in shadow
        mesh.addPicture(rect(deskLeftCol - 4, pic(0, 0, deskFront - deskDepth).y - 1, deskRightCol + 4, footRowDesk + 1.5), on: floor, stage: stage,
                        color: mix(.brown, .darkGrey), layer: 2)

        // A summoning circle chalked on the planks in front of the desk: one ring, one pixel wide, with runes.
        let circleZ = deskFront + 1.9, circleR: Float = 1.5
        let ring: [SIMD2<Float>] = (0..<48).map { i -> SIMD2<Float> in
            let a = Float(i) / 48 * 2 * Float.pi
            return pic(cos(a) * circleR * 1.2, 0, circleZ + sin(a) * circleR)
        }
        mesh.addPictureLines(ring, closed: true, on: floor, stage: stage, color: E.lightGrey.color, width: 0.35, layer: 2)
        for i in 0..<6 {
            let a = (Float(i) + 0.5) / 6 * 2 * Float.pi
            let p = pic(cos(a) * circleR * 1.2 * 0.8, 0, circleZ + sin(a) * circleR * 0.8)
            mesh.addPicture(dot(p.x, p.y), on: floor, stage: stage, color: E.lightGrey.color, layer: 2)
        }

        // On the desk: a candle in a dish (the warm accent) on the left, an open book on the right.
        let candle = SIMD3<Float>(deskC.x - 1.05, deskTopY, deskC.z + 0.1)
        mesh.addSolidBox(center: candle + SIMD3(0, 0.03, 0), half: SIMD3(0.17, 0.03, 0.14), front: E.darkGrey.color, top: E.darkGrey.color)
        mesh.addSolidBox(center: candle + SIMD3(0, 0.06 + 0.33, 0), half: SIMD3(0.065, 0.33, 0.065), front: E.white.color, top: E.white.color,
                         left: E.lightGrey.color, right: E.lightGrey.color)
        let wick = pic(candle.x, candle.y + 0.72, candle.z + 0.07)
        let flamePlane = Sierra.Plane.flat(z: candle.z + 0.1)
        let fx = wick.x.rounded(.down) + 0.5, fy = wick.y.rounded(.down) + 0.5        // the flame on whole pixels
        mesh.addPicture([P(fx - 1, fy), P(fx + 1, fy), P(fx + 1, fy - 3), P(fx, fy - 6), P(fx - 1, fy - 3)], on: flamePlane, stage: stage, color: E.yellow.color)
        mesh.addPicture(block(fx - 0.5, fy - 3.5, fx + 0.5, fy - 0.5), on: flamePlane, stage: stage, color: E.white.color, layer: 1)
        // The book lies open on a slanted reading stand, so it faces the viewer: a dark stand, a brown cover showing
        // round the edge, two white pages bowed up from the spine, lines of writing.
        let bookZ = deskC.z + 0.05
        let bookPlane = Sierra.Plane.flat(z: bookZ)
        let bookFoot = pic(0, deskTopY, bookZ).y, bc = pic(deskC.x + 0.68, deskTopY, bookZ).x.rounded() + 0.5
        mesh.addPicture([P(bc - 7, bookFoot + 0.5), P(bc + 7, bookFoot + 0.5), P(bc + 5, bookFoot - 3.5), P(bc - 5, bookFoot - 3.5)], on: bookPlane, stage: stage,
                        color: E.black.color)
        let cover: [SIMD2<Float>] = [P(bc - 11, bookFoot - 3), P(bc, bookFoot - 2), P(bc + 11, bookFoot - 3), P(bc + 10, bookFoot - 10), P(bc, bookFoot - 9),
                                     P(bc - 10, bookFoot - 10)]
        mesh.addPicture(cover, on: bookPlane, stage: stage, color: E.brown.color, layer: 1)
        for side: Float in [-1, 1] {
            let page: [SIMD2<Float>] = [P(bc, bookFoot - 3.5), P(bc + side * 9.5, bookFoot - 4.5), P(bc + side * 9, bookFoot - 10), P(bc + side * 5, bookFoot - 11),
                                        P(bc, bookFoot - 9.5)]
            mesh.addPicture(page, on: bookPlane, stage: stage, color: E.white.color, layer: 2)
            for line in 0..<2 {
                let r = bookFoot - 8.5 + Float(line) * 2
                mesh.addPictureLine(from: P(bc + side * 2.5, r), to: P(bc + side * 7.5, r + 0.5 * (side > 0 ? 1 : 1)), on: bookPlane, stage: stage,
                                    color: E.lightGrey.color, layer: 3)
            }
        }
        mesh.addPictureLine(from: P(bc, bookFoot - 3.5), to: P(bc, bookFoot - 9.5), on: bookPlane, stage: stage, color: E.darkGrey.color, layer: 3)

        // The left wall: an arched doorway to the stairs, a pale stone surround round a black opening.
        func doorway(_ grow: Float) -> [SIMD2<Float>] {
            let z0: Float = -1.6 - grow, z1: Float = 0.3 + grow, spring: Float = 2.3, top = spring + (z1 - z0) / 2
            var points: [SIMD2<Float>] = [pic(leftX, 0, z1), pic(leftX, spring, z1)]
            for i in 1..<12 {
                let a = Float(i) / 12 * Float.pi
                points.append(pic(leftX, spring + sin(a) * (top - spring), (z0 + z1) / 2 + cos(a) * (z1 - z0) / 2))
            }
            points += [pic(leftX, spring, z0), pic(leftX, 0, z0)]
            return points
        }
        // (the surround is wide in the wall's own units because the wall is seen so obliquely: 0.4 units at the
        // far jamb is only two pixels across)
        mesh.addPicture(doorway(0.4), on: left, stage: stage, color: E.lightGrey.color, layer: 2)
        mesh.addPicture(doorway(0), on: left, stage: stage, color: E.black.color, layer: 3)
        mesh.addPictureLines(doorway(0.4), on: left, stage: stage, color: E.black.color, layer: 3)

        // The right wall: the wizard's banner, blue with a white border and a white crescent, hanging from a rod and
        // drawn on the wall's plane so it recedes with it.
        func onRight(_ y: Float, _ z: Float) -> SIMD2<Float> { pic(rightX, y, z) }
        let banner: [SIMD2<Float>] = [onRight(4.5, -1.0), onRight(4.5, 0.6), onRight(1.7, 0.6), onRight(1.25, -0.2), onRight(1.7, -1.0)]
        mesh.addPicture(banner, on: right, stage: stage, color: E.blue.color, layer: 2)
        mesh.addPictureLines(banner, closed: true, on: right, stage: stage, color: E.white.color, layer: 3)
        mesh.addPictureLine(from: onRight(4.55, -1.3), to: onRight(4.55, 0.9), on: right, stage: stage, color: E.black.color, width: 1, layer: 3)
        let moonOnBanner: [SIMD2<Float>] = (0..<14).map { i -> SIMD2<Float> in
            let a = Float(i) / 13 * Float.pi * 1.25 - Float.pi * 0.62
            return onRight(3.25 + sin(a) * 0.55, -0.2 + cos(a) * 0.42)
        }
        mesh.addPictureLines(moonOnBanner, on: right, stage: stage, color: E.white.color, width: 0.9, layer: 3)

        // The cauldron at the front right: black iron on three stubby legs, a dark grey lip, green brew with bubbles,
        // and its shadow on the planks.
        let cauldronRow: Float = 172, cc: Float = 250
        let cauldronZ = stage.z(row: cauldronRow)
        let pot = Sierra.Plane.flat(z: cauldronZ)
        mesh.addPicture(Sierra.blob(P(cc + 2, cauldronRow), radii: SIMD2(26, 4), wobble: 0.15, dice: &dice), on: floor, stage: stage, color: mix(.brown, .darkGrey), layer: 3)
        var body: [SIMD2<Float>] = [P(cc - 18, 154)]
        for i in 0...16 {
            let a = Float(i) / 16 * Float.pi
            body.append(P(cc - cos(a) * 18, 156 + sin(a) * 13))
        }
        body.append(P(cc + 18, 154))
        mesh.addPicture(body, on: pot, stage: stage, color: E.black.color)
        for lx in [cc - 12, cc + 1, cc + 11] {
            mesh.addPicture([P(lx - 1.5, 166), P(lx + 1.5, 166), P(lx + 1, cauldronRow), P(lx - 2, cauldronRow)], on: pot, stage: stage, color: E.black.color)
        }
        mesh.addPicture(oval(P(cc, 154), 19.5, 4.2, 32), on: pot, stage: stage, color: E.darkGrey.color, layer: 1)
        mesh.addPicture(oval(P(cc, 154.5), 16.5, 2.8, 32), on: pot, stage: stage, color: E.green.color, layer: 2)
        for (bx, by) in [(Float(-8), Float(0)), (-1, -1), (6, 0), (10, -1), (-12, -0.5), (2, 1)] {
            mesh.addPicture(rect(cc + bx, 154 + by, cc + bx + 2, 155 + by), on: pot, stage: stage, color: E.lightGreen.color, layer: 3)
        }
        mesh.addPictureLines([P(cc - 14.5, 160), P(cc - 13.5, 164), P(cc - 11, 166.5)], on: pot, stage: stage, color: E.darkGrey.color, layer: 1)
        // two wisps of vapour curling up from the brew
        for (wx, wh) in [(cc - 5, Float(14)), (cc + 6, 10)] {
            let wisp: [SIMD2<Float>] = (0...6).map { i -> SIMD2<Float> in
                let t = Float(i) / 6
                return P(wx + 2 * sin(t * 2 * Float.pi + wx), 151.5 - t * wh)
            }
            mesh.addPictureLines(wisp, on: pot, stage: stage, color: E.lightGreen.color, layer: 1)
        }

        // A dark frame round the room, close to the camera: the room floats on black, as KQ4's rooms do.
        let nearZ = stage.z(row: 205)
        let frame = Sierra.Plane.flat(z: nearZ)
        var top: [SIMD2<Float>] = [P(-20, -20), P(340, -20), P(340, 70), P(311, 70)]
        top += Sierra.ragged(from: P(311, 66), to: P(296, 14), wander: 0.03, steps: 8, dice: &dice)
        top += Sierra.ragged(from: P(286, 7), to: P(34, 6), wander: 0.01, steps: 16, dice: &dice)
        top += Sierra.ragged(from: P(24, 14), to: P(9, 66), wander: 0.03, steps: 8, dice: &dice)
        top += [P(9, 70), P(-20, 70)]
        mesh.addPicture(top, on: frame, stage: stage, color: E.black.color)
        var leftBand: [SIMD2<Float>] = [P(-20, 60)]
        leftBand += Sierra.ragged(from: P(10, 60), to: P(13, 200), wander: 0.02, steps: 14, dice: &dice)
        leftBand += [P(-20, 200)]
        mesh.addPicture(leftBand, on: frame, stage: stage, color: E.black.color)
        var rightBand: [SIMD2<Float>] = [P(340, 60)]
        rightBand += Sierra.ragged(from: P(310, 60), to: P(307, 200), wander: 0.02, steps: 14, dice: &dice)
        rightBand += [P(340, 200)]
        mesh.addPicture(rightBand, on: frame, stage: stage, color: E.black.color)
        // the bottom corners rounded off too, so the room closes in on its middle
        for side: Float in [-1, 1] {
            let corner: [SIMD2<Float>] = [P(-20, 140), P(12, 140), P(13, 158), P(16, 171), P(23, 180), P(35, 185.5), P(52, 188), P(74, 189.5), P(74, 210), P(-20, 210)]
            mesh.addPicture(side < 0 ? corner : corner.map { P(320 - $0.x, $0.y) }.reversed(), on: frame, stage: stage, color: E.black.color)
        }

        // (The scale figure stood at (0, 0) until the camera was checked: 33 rows tall, feet on row 157.)

        var model = BoundModel(mesh: mesh, spacing: Sierra.spacing)
        model.doubleSided = true
        model.framing = (SIMD3(0, 0, 0), Sierra.framingRadius)
        var demo = DemoModel(name: "ega-study", model: model, isAnimated: false) { _ in [matrix_identity_float4x4] }
        demo.sky = E.black.color
        return demo
    }
}
