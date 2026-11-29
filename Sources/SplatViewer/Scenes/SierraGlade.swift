import Foundation
import simd

// Worked example for the sierra-ega-art skill: an exterior (KQ1/KQ4-like forest clearing), drawn in picture space
// with SierraKit. `--demo ega-glade` renders it with the camera below.
//
// Camera: sierra_camera.mjs --horizon 50 --hero 40 --feet 165 --mode mixed --lens 315.04 (made before bitsplat had
// --fov and --lens-shift, with a taller render cropped; the script's defaults now give Sierra's 200-row lens).

extension SceneDefaults {
    // The whole picture: the Sierra SCI0 look (16 EGA colours, 50% checkerboards of exact pairs, unlit, no
    // supersampling, crisp edges) and the camera the scene's Stage was drawn for, on a 320x190 art grid of pixels
    // 1.2 times as tall as wide. Camera: horizon on row 50, a 40-row hero with feet on row 165, tilted until verticals lean 2 degrees, the lens shifted for the rest.
    // Never add --supersample: it averages the pixels two shapes share into colours the picture was not drawn in.
    static let egaGlade = "--perspective --top-k 0 --no-lit --palette ega --palette-match perceptual --dither 1 --dither-pattern checker --filter 0.05 --no-lod --yaw 0 --pitch 0.0823 --zoom 0.82609 --target 0,2.314,-17.21 --fov 33.5609 --lens-shift 0,-0.1 --pixels-high 190 --pixel-aspect 0.8333333 --size 1600x1140"
}

/// A clearing in a forest by day, as a Sierra SCI0 background. Composed on the picture, then built in the scene:
/// dark in front (a black oak on the left, leaves across the top, a dark bush at the lower right), lit in the
/// middle (the clearing, and a sunny meadow seen through a gap in the trees), dim far off (a blue tree line).
/// The ground is streaks of greens that perspective draws closer together with distance; a stone well stands
/// by the path; magenta flowers by it are the picture's one accent.
extension LowPoly {
    static func sierraGlade() -> DemoModel {
        typealias E = Ega
        let mix = { (a: Ega, b: Ega) in Sierra.mix(a, b) }
        let stage = Sierra.Stage(eye: SIMD3(0, 4.792, 12.822), pitch: 0.08233, focalRows: 315.04, centreRow: 76)
        var mesh = SkinnedMesh()
        var dice = Dice(1988)
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        func P(_ column: Float, _ row: Float) -> SIMD2<Float> { SIMD2(column, row) }

        // Depths of the layers. The wall of trees stands where row 76 meets the ground.
        let wallZ = stage.z(row: 76), farZ = stage.z(row: 64), skyZ = stage.z(row: 58)

        // Sky, two clouds, a blue tree line and a sunny meadow below it.
        mesh.addPicture([P(-20, -20), P(340, -20), P(340, 58), P(-20, 58)], on: .flat(z: skyZ), stage: stage, color: E.lightBlue.color)
        for (cx, cy, w) in [(Float(150), Float(9), Float(26)), (232, 14, 20)] {
            mesh.addPicture(Sierra.blob(P(cx, cy), radii: SIMD2(w, 4.5), wobble: 0.3, points: 22, dice: &dice), on: .flat(z: skyZ + 1), stage: stage, color: E.white.color)
            mesh.addPicture(Sierra.blob(P(cx + 3, cy + 2.5), radii: SIMD2(w * 0.75, 1.8), wobble: 0.2, dice: &dice), on: .flat(z: skyZ + 1.5), stage: stage, color: mix(.lightBlue, .white))
        }
        mesh.addPicture(Sierra.scallop(from: -20, to: 340, base: 40, rise: -9, bump: 9, floor: 64.5, dice: &dice), on: .flat(z: farZ), stage: stage, color: mix(.black, .blue))
        mesh.addPicture(Sierra.scallop(from: -20, to: 340, base: 50, rise: -5, bump: 6, floor: 64.5, dice: &dice), on: .flat(z: farZ + 1), stage: stage, color: E.blue.color)
        mesh.addPicture([P(-20, 63.5), P(340, 63.5), P(340, 76), P(-20, 76)], on: .level(y: 0), stage: stage, color: mix(.yellow, .white), layer: 0)

        // The wall of trees, open between columns 128 and 190 onto the meadow.
        for (from, to) in [(Float(-20), Float(128)), (190, 340)] {
            mesh.addPicture(Sierra.scallop(from: from, to: to, base: 36, rise: -13, bump: 14, floor: 77, dice: &dice), on: .flat(z: wallZ), stage: stage, color: E.green.color)
            mesh.addPicture(Sierra.scallop(from: from, to: to, base: 50, rise: -8, bump: 9, floor: 77, dice: &dice), on: .flat(z: wallZ + 0.3), stage: stage, color: mix(.green, .darkGrey))
            mesh.addPicture([P(from, 62), P(to, 62), P(to, 77), P(from, 77)], on: .flat(z: wallZ + 0.5), stage: stage, color: E.black.color)
            var tx = from + 6
            while tx < to - 4 {                                 // trunks, leaning a little, each its own width
                let w = 2 + 2.5 * abs(dice.roll()), lean = 3 * dice.roll()
                mesh.addPicture([P(tx - w, 77), P(tx + w, 77), P(tx + w * 0.6 + lean, 40), P(tx - w * 0.6 + lean, 40)], on: .flat(z: wallZ + 0.6), stage: stage, color: E.brown.color)
                mesh.addPicture([P(tx + w * 0.2, 76), P(tx + w * 0.6, 76), P(tx + w * 0.4 + lean, 42), P(tx + lean, 42)], on: .flat(z: wallZ + 0.65), stage: stage, color: E.black.color)
                tx += 14 + 16 * abs(dice.roll())
            }
            for _ in 0..<Int((to - from) / 24) {               // clumps catching the sun along the canopy
                let cx = from + (to - from) * abs(dice.roll())
                mesh.addPicture(Sierra.blob(P(cx, 32 + 5 * dice.roll()), radii: SIMD2(9, 4), wobble: 0.35, dice: &dice), on: .flat(z: wallZ + 0.8), stage: stage, color: mix(.green, .lightGreen))
            }
            var bx = from - 4                                     // bushes along the foot of the wall
            while bx < to {
                let w = 8 + 10 * abs(dice.roll())
                mesh.addPicture(Sierra.scallop(from: bx, to: bx + w, base: 76, rise: -(5 + 5 * abs(dice.roll())), bump: 4, floor: 80, dice: &dice), on: .flat(z: wallZ + 1.2), stage: stage, color: abs(dice.roll()) > 0.4 ? E.green.color : mix(.green, .darkGrey))
                bx += w * 0.8
            }
        }
        // the gap's sides: a leaning trunk and a bush on each, so the opening is not cut straight
        for (gx, lean) in [(Float(130), Float(-4)), (188, 5)] {
            mesh.addPicture([P(gx - 3, 78), P(gx + 3, 78), P(gx + 2 + lean, 34), P(gx - 2 + lean, 34)], on: .flat(z: wallZ + 1.4), stage: stage, color: E.black.color)
            mesh.addPicture(Sierra.blob(P(gx, 74), radii: SIMD2(11, 6), wobble: 0.3, dice: &dice), on: .flat(z: wallZ + 1.6), stage: stage, color: E.green.color)
        }

        // The ground: green, lit in the middle of the clearing, streaked with light green and the mix, shaded
        // near the trees; the streaks are drawn in picture space so each is 3 to 7 rows thick at any depth.
        mesh.addPicture([P(-20, 75), P(340, 75), P(340, 200), P(-20, 200)], on: .level(y: 0), stage: stage, color: E.green.color, layer: 0)
        mesh.addPicture(Sierra.blob(P(165, 128), radii: SIMD2(120, 34), wobble: 0.2, points: 26, dice: &dice), on: .level(y: 0), stage: stage, color: mix(.green, .lightGreen), layer: 1)
        var row: Float = 80
        while row < 192 {
            let thick = 2.5 + 0.035 * (row - 80)
            for _ in 0..<(row > 140 ? 2 : 3) {
                let column = 320 * abs(dice.roll()), wide = 14 + 0.45 * (row - 70) * (0.6 + abs(dice.roll()))
                let r = abs(dice.roll())
                let colour = r > 0.6 ? E.lightGreen.color : r > 0.3 ? mix(.green, .lightGreen) : mix(.green, .darkGrey)
                mesh.addPicture(Sierra.blob(P(column, row), radii: SIMD2(wide, thick), wobble: 0.35, points: 14, dice: &dice), on: .level(y: 0), stage: stage, color: colour, layer: 2)
            }
            row += thick * 1.6
        }
        // shade under the trees in front and along the wall
        mesh.addPicture(Sierra.blob(P(40, 176), radii: SIMD2(80, 20), wobble: 0.3, dice: &dice), on: .level(y: 0), stage: stage, color: mix(.green, .darkGrey), layer: 3)
        mesh.addPicture(Sierra.blob(P(300, 182), radii: SIMD2(70, 14), wobble: 0.3, dice: &dice), on: .level(y: 0), stage: stage, color: mix(.green, .darkGrey), layer: 3)
        mesh.addPicture([P(-20, 77), P(340, 77), P(340, 84), P(-20, 84)], on: .level(y: 0), stage: stage, color: mix(.green, .darkGrey), layer: 2)

        // The path: wide at the bottom, narrowing as it winds up to the gap; a darker rut on one side.
        var left: [SIMD2<Float>] = [], right: [SIMD2<Float>] = []
        for k in 0...24 {
            let t = Float(k) / 24, prow = 191 - t * (191 - 64)
            let centre = 160 + 34 * sin(t * 3.4 + 0.4) * (1 - t) - 4 * t
            let half = 44 * (1 - t) + 5 + 3 * sin(t * 11)
            left.append(P(centre - half, prow)); right.append(P(centre + half * (1 + 0.15 * sin(t * 7)), prow))
        }
        mesh.addPicture(left + right.reversed(), on: .level(y: 0), stage: stage, color: E.brown.color, layer: 3)
        mesh.addPicture(left.map { P($0.x + 2, $0.y) } + left.reversed().map { P($0.x + 9, $0.y) }, on: .level(y: 0), stage: stage, color: mix(.brown, .darkGrey), layer: 4)
        for _ in 0..<12 {
            let t = abs(dice.roll()) * 0.85, prow = 191 - t * 127
            let centre = 160 + 34 * sin(t * 3.4 + 0.4) * (1 - t) - 4 * t
            mesh.addPicture(Sierra.blob(P(centre + 30 * (1 - t) * dice.roll(), prow), radii: SIMD2(6 * (1 - t) + 2, 1.2 + 1.5 * (1 - t)), wobble: 0.3,
                                                            points: 10, dice: &dice), on: .level(y: 0), stage: stage, color: mix(.brown, .lightGrey), layer: 5)
        }

        // The well, right of the path, its foot on row 130.
        let foot = stage.ground(row: 130, column: 238)!
        let well = SIMD3<Float>(foot.x, 0, foot.y)
        mesh.addPicture(Sierra.blob(P(248, 133), radii: SIMD2(30, 6), wobble: 0.25, dice: &dice), on: .level(y: 0), stage: stage, color: mix(.green, .darkGrey), layer: 3)
        mesh.addLoft([ring(well, x * 0.95, z * 0.95, sides: 16), ring(well + y * 0.8, x * 0.95, z * 0.95, sides: 16)], color: mix(.lightGrey, .darkGrey), caps: false,
                     variation: 0, dice: &dice)
        for course in [Float(0.26), 0.53] {
            mesh.addLoft([ring(well + y * course, x * 0.965, z * 0.965, sides: 16), ring(well + y * (course + 0.04), x * 0.965, z * 0.965, sides: 16)], color: E.darkGrey.color,
                         caps: false, variation: 0, dice: &dice)
        }
        mesh.addLoft([ring(well + y * 0.8, x * 1.03, z * 1.03, sides: 16), ring(well + y * 0.92, x * 1.03, z * 1.03, sides: 16)], color: E.lightGrey.color, caps: true,
                     variation: 0, dice: &dice)
        mesh.addFace(ring(well + y * 0.93, x * 0.78, z * 0.78, sides: 16), color: E.black.color, awayFrom: well)
        for side: Float in [-1, 1] { mesh.addBox(center: well + SIMD3(side * 0.95, 1.3, 0), half: SIMD3(0.07, 1.3, 0.07), color: E.brown.color, dice: &dice) }
        mesh.addBox(center: well + SIMD3(0, 2.0, 0), half: SIMD3(1.0, 0.045, 0.045), color: mix(.brown, .darkGrey), dice: &dice)
        mesh.addBox(center: well + SIMD3(0, 1.72, 0), half: SIMD3(0.006, 0.28, 0.006), color: E.black.color, dice: &dice)
        mesh.addBox(center: well + SIMD3(0, 1.32, 0), half: SIMD3(0.16, 0.13, 0.16), color: mix(.brown, .darkGrey), dice: &dice)
        // a roof of two pitches: the front one faces the camera, the back one shows as a dark ridge
        mesh.addFace([well + SIMD3(-1.3, 2.75, -0.05), well + SIMD3(1.3, 2.75, -0.05), well + SIMD3(1.4, 2.15, 0.7), well + SIMD3(-1.4, 2.15, 0.7)], color: E.brown.color,
                     awayFrom: well + SIMD3(0, 0, -2))
        mesh.addFace([well + SIMD3(-1.3, 2.75, -0.05), well + SIMD3(1.3, 2.75, -0.05), well + SIMD3(1.4, 2.15, -0.75), well + SIMD3(-1.4, 2.15, -0.75)],
                     color: mix(.brown, .darkGrey), awayFrom: well + SIMD3(0, 0, 2))
        // Flowers: clumps of single pixels in the accent colours, at the well's foot and by the path.
        for (fc, fr, count) in [(Float(214), Float(134), 9), (96, 150, 7), (232, 176, 6)] {
            for _ in 0..<count {
                let at = SIMD2<Int>(Int(fc + 14 * dice.roll()), Int(fr + 3 * dice.roll()))
                mesh.addPixels([at], on: .level(y: 0), stage: stage, color: abs(dice.roll()) > 0.4 ? E.lightMagenta.color : E.magenta.color, layer: 4)
            }
        }
        // Rocks with dark undersides, left of the path.
        for (rc, rr, size) in [(Float(82), Float(142), Float(0.42)), (66, 146, 0.26), (120, 96, 0.5)] {
            let g = stage.ground(row: rr, column: rc)!
            mesh.addBlob(center: SIMD3(g.x, size * 0.45, g.y), radii: SIMD3(size * 1.3, size * 0.7, size), color: E.lightGrey.color, detail: 0, jitter: 0.2, variation: 0, dice: &dice)
            mesh.addBlob(center: SIMD3(g.x + 0.05, size * 0.18, g.y + 0.05), radii: SIMD3(size * 1.25, size * 0.3, size * 0.95), color: E.darkGrey.color, detail: 0, jitter: 0.2,
                         variation: 0, dice: &dice)
        }

        // In front, all drawn in picture space on flats about ten units from the camera.
        let nearZ: Float = 3
        // the oak: a trunk up the left edge with a root, two boughs, and bark lines in brown
        mesh.addPicture([P(-10, 192), P(62, 192), P(44, 176), P(36, 150), P(38, 104), P(46, 70), P(70, 46), P(104, 30), P(98, 24), P(64, 38),
                                                     P(40, 54), P(32, 30), P(36, 0), P(-10, 0)], on: .flat(z: nearZ), stage: stage, color: E.black.color)
        for k in 0..<3 {
            let bx = 10 + Float(k) * 9 + 2 * dice.roll(), top = 96 + 40 * abs(dice.roll()), bottom = 170 - 16 * abs(dice.roll())
            mesh.addPicture([P(bx, bottom), P(bx + 1, bottom), P(bx + 3 + 0.5 * Float(k), top), P(bx + 2 + 0.5 * Float(k), top)], on: .flat(z: nearZ + 0.05), stage: stage, color: E.brown.color)
        }
        // leaves across the top: a black mass with a dark-green edge, lowest at the upper left
        let canopy = Sierra.scallop(from: -20, to: 236, base: 4, rise: 8, bump: 10, floor: -20, dice: &dice).map { P($0.x, $0.y + 30 * max(0, 1 - abs($0.x - 30) / 180)) } + [P(236, -20)]
        mesh.addPicture(canopy.map { P($0.x, $0.y + 4) }, on: .flat(z: nearZ - 0.15), stage: stage, color: mix(.green, .darkGrey))
        mesh.addPicture(canopy, on: .flat(z: nearZ - 0.05), stage: stage, color: E.black.color)
        // a dark bush at the lower right
        mesh.addPicture(Sierra.scallop(from: 262, to: 340, base: 178, rise: -16, bump: 8, floor: 195, dice: &dice), on: .flat(z: nearZ), stage: stage, color: E.black.color)
        mesh.addPicture(Sierra.scallop(from: 270, to: 340, base: 170, rise: -14, bump: 7, floor: 195, dice: &dice), on: .flat(z: nearZ - 0.05), stage: stage, color: mix(.green, .darkGrey))

        var model = BoundModel(mesh: mesh, spacing: Sierra.spacing)
        model.doubleSided = true
        model.framing = (SIMD3(0, 0, 0), Sierra.framingRadius)
        var demo = DemoModel(name: "ega-glade", model: model, isAnimated: false) { _ in [matrix_identity_float4x4] }
        demo.sky = E.lightBlue.color
        return demo
    }
}
