import Foundation
import simd

// A starting point for an exterior in the Sierra SCI0 style, drawn in picture space. Copy to
// Sources/SplatViewer/Scenes/Sierra<Name>.swift, rename `sierraTemplate`, `template` and the SceneDefaults entry
// (pick a name not already in DemoModel.names), register it in Demos.swift (see references/building-scenes.md),
// and replace every layer with the picture's own. Uses Sources/SplatViewer/Scenes/SierraKit.swift. For a
// one-point room start from InteriorTemplate.swift instead; the ega-* demos' scenes (Sources/SplatViewer/Scenes/
// Sierra*.swift) are finished pictures to learn from.
//
// Camera: sierra_camera.mjs --horizon 50 --hero 40 --feet 165 (the defaults: a level camera with a shifted lens and
// Sierra's 200-row lens).

extension SceneDefaults {
    // The whole picture: the Sierra look (with --dither-pairs, which every `mix` below is authored for) and the
    // camera the Stage was made for, so `--demo template --snapshot out.png` renders the finished picture. Paste
    // sierra_camera.mjs's SceneDefaults line here whenever the camera changes. Never add --supersample: it averages
    // the pixels two shapes share into a colour the picture was not drawn in.
    static let template = "--perspective --top-k 0 --no-lit --palette ega --palette-match perceptual --dither 1 --dither-pattern checker --dither-pairs --no-supersample --filter 0.05 --no-lod --yaw 0 --pitch 0 --fov 50.8154 --lens-shift 0,-0.23684 --zoom 1 --target 0,4.888,-14.658 --pixels-high 190 --pixel-aspect 0.8333333 --size 1600x1140"
}

extension LowPoly {
    static func sierraTemplate() -> DemoModel {
        typealias E = Ega
        let match: Sierra.Match = .pairs               // keep in step with sierra_render.mjs --match (pairs by default)
        let mix = { (a: Ega, b: Ega) in Sierra.mix(a, b, match: match) }
        // Paste the line sierra_camera.mjs printed for this scene's --horizon, --hero and --feet (and --lens or
        // --mode), and render with the same options: the Stage and the camera must agree.
        let stage = Sierra.Stage(eye: SIMD3(0, 4.888, 8.5), pitch: 0, focalRows: 200, centreRow: 50)
        var mesh = SkinnedMesh()
        var dice = Dice(1989)
        func P(_ column: Float, _ row: Float) -> SIMD2<Float> { SIMD2(column, row) }

        // 1. Plan in rows. The horizon row is fixed by the camera; choose the row where each layer stands on the
        //    ground, and take its depth from the Stage. A flat's foot goes a row or two below its ground row, so
        //    nothing farther shows through a seam.
        let skyZ = stage.z(row: 60), farZ = stage.z(row: 66), wallZ = stage.z(row: 80)
        let nearZ = stage.z(row: 205)                   // just below the picture: things standing here are cut by its bottom edge
        let ground = Sierra.Plane.level(y: 0)

        // 2. Sky: the farthest layer (nothing beyond it shows), with lumpy clouds a layer up.
        mesh.addPicture([P(-20, -20), P(340, -20), P(340, 62), P(-20, 62)], on: .flat(z: skyZ), stage: stage, color: E.lightBlue.color)
        mesh.addPicture(Sierra.blob(P(200, 12), radii: SIMD2(24, 4), wobble: 0.3, points: 22, dice: &dice), on: .flat(z: skyZ), stage: stage,
                        color: E.white.color, layer: 1)

        // 3. Far: a silhouette line in a dim colour.
        mesh.addPicture(Sierra.scallop(from: -20, to: 340, base: 50, rise: -8, bump: 9, floor: 68, dice: &dice), on: .flat(z: farZ), stage: stage,
                        color: mix(.black, .blue))

        // 4. Middle: the wall of the scene (trees, buildings, a cliff), drawn as flats or built as solids.
        mesh.addPicture(Sierra.scallop(from: -20, to: 340, base: 44, rise: -14, bump: 14, floor: 82, dice: &dice), on: .flat(z: wallZ), stage: stage,
                        color: E.green.color)

        // 5. Ground: one base colour to the far layer, then streaks a layer up, 3-7 rows thick at any depth.
        mesh.addPicture([P(-20, 64), P(340, 64), P(340, 200), P(-20, 200)], on: ground, stage: stage, color: E.green.color)
        var row: Float = 84
        while row < 192 {
            let thick = 2.5 + 0.035 * (row - 80)
            for _ in 0..<2 {
                let r = abs(dice.roll())
                mesh.addPicture(Sierra.blob(P(320 * abs(dice.roll()), row), radii: SIMD2(20 + 0.4 * (row - 70), thick), wobble: 0.35, points: 14, dice: &dice),
                                on: ground, stage: stage, color: r > 0.5 ? E.lightGreen.color : mix(.green, .lightGreen), layer: 1)
            }
            row += thick * 1.6
        }

        // 6. Props: solids in exact colours where depth matters, placed by picture position, with a flat shadow.
        if let foot = stage.ground(row: 140, column: 220) {
            // The shadow patch: black mixed with the grass, Sierra's own shade tone (needs --dither-pairs).
            mesh.addPicture(Sierra.blob(P(226, 142), radii: SIMD2(18, 4), dice: &dice), on: ground, stage: stage, color: mix(.black, .green), layer: 2)
            mesh.addBlob(center: SIMD3(foot.x, 0.3, foot.y), radii: SIMD3(0.6, 0.35, 0.45), color: E.lightGrey.color, detail: 0, jitter: 0.2, variation: 0, dice: &dice)
        }

        // 7. Foreground frame: dark silhouettes at the edges, close to the camera, with one-pixel lines on them.
        mesh.addPicture([P(-10, 200), P(40, 200), P(30, 120), P(36, 40), P(20, -10), P(-10, -10)], on: .flat(z: nearZ), stage: stage, color: E.black.color)
        mesh.addPictureLine(from: P(14.5, 190), to: P(18.5, 90), on: .flat(z: nearZ), stage: stage, color: E.brown.color)

        // Take this out before the final render: a 1.7-unit stand-in at the hero's spot, to check the scale with
        // sierra_check.mjs --measure lightMagenta (it should be --hero rows tall with its feet on --feet). Change its
        // colour (and the --measure colour) if the picture uses light magenta.
        mesh.addScaleFigure(at: SIMD2(0, 0))

        var model = BoundModel(mesh: mesh, spacing: Sierra.spacing)
        model.doubleSided = true
        model.framing = (SIMD3(0, 0, 0), Sierra.framingRadius)
        var demo = DemoModel(name: "template", model: model, isAnimated: false) { _ in [matrix_identity_float4x4] }
        demo.sky = E.lightBlue.color
        return demo
    }
}
