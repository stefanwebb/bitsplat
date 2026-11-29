import Foundation
import simd

// A starting point for a one-point interior in the Sierra SCI0 style: a cottage room drawn in picture space onto
// its back wall, side walls, floor and ceiling, with a window, a hearth, a door, a rug, a table, shelves and a dark
// frame round it. Copy to Sources/SplatViewer/Scenes/Sierra<Name>.swift, rename `sierraInterior`, `interior` and
// the SceneDefaults entry, register it in Demos.swift, and replace the room with the picture's own. Uses
// Sources/SplatViewer/Scenes/SierraKit.swift; SierraStudy.swift there is a finished room drawn the same way.
//
// Camera: sierra_camera.mjs --horizon 78 --hero 40 --feet 168 (the defaults: a level camera with a shifted lens,
// so verticals are exactly vertical, and Sierra's 200-row lens).

extension SceneDefaults {
    // The whole picture: the Sierra look (with --dither-pairs, which every `mix` below is authored for) and the
    // camera the Stage was made for. Paste sierra_camera.mjs's SceneDefaults line here whenever the camera changes.
    static let interior = "--perspective --top-k 0 --no-lit --palette ega --palette-match perceptual --dither 1 --dither-pattern checker --dither-pairs --no-supersample --filter 0.05 --no-lod --yaw 0 --pitch 0 --fov 50.8154 --lens-shift 0,-0.08947 --zoom 1 --target 0,3.825,-14.658 --pixels-high 190 --pixel-aspect 0.8333333 --size 1600x1140"
}

extension LowPoly {
    static func sierraInterior() -> DemoModel {
        typealias E = Ega
        let match: Sierra.Match = .pairs               // keep in step with --match (sierra_render.mjs renders pairs by default)
        let mix = { (a: Ega, b: Ega) in Sierra.mix(a, b, match: match) }
        let stage = Sierra.Stage(eye: SIMD3(0, 3.825, 8.5), pitch: 0, focalRows: 200, centreRow: 78)
        var mesh = SkinnedMesh()
        var dice = Dice(1990)
        func P(_ column: Float, _ row: Float) -> SIMD2<Float> { SIMD2(column, row) }

        // The room, planned on the picture: the back wall's foot on row 124 between columns 84 and 236, its top on
        // row 38. Everything else follows from those four numbers.
        let backZ = stage.z(row: 124)
        let leftX = stage.point(P(84, 124), on: .level(y: 0))!.x, rightX = stage.point(P(236, 124), on: .level(y: 0))!.x
        let height = stage.point(P(160, 38), on: .flat(z: backZ))!.y
        let back = Sierra.Plane.flat(z: backZ), floor = Sierra.Plane.level(y: 0), ceiling = Sierra.Plane.level(y: height)
        let left = Sierra.Plane.wall(x: leftX), right = Sierra.Plane.wall(x: rightX)
        // Where a line along the room (fixed x on the floor) crosses a row, for plank joints and the side walls' feet.
        func floorColumn(x: Float, row: Float) -> Float { stage.picture(SIMD3(x, 0, stage.z(row: row))).x }

        // Surfaces: each plane drawn well past its edges; where two meet, the depth test cuts them cleanly.
        mesh.addPicture([P(-40, -40), P(360, -40), P(360, 132), P(-40, 132)], on: back, stage: stage, color: mix(.brown, .lightGrey))
        mesh.addPicture([P(-80, -200), P(87, 38), P(87, 126), P(-80, 400)], on: left, stage: stage, color: E.brown.color)
        mesh.addPicture([P(400, -200), P(233, 38), P(233, 126), P(400, 400)], on: right, stage: stage, color: E.brown.color)
        mesh.addPicture([P(-200, 122), P(520, 122), P(520, 400), P(-200, 400)], on: floor, stage: stage, color: mix(.lightGrey, .darkGrey))
        mesh.addPicture([P(-200, -300), P(520, -300), P(520, 40), P(-200, 40)], on: ceiling, stage: stage, color: mix(.brown, .darkGrey))

        // Lines: the room's corners, plank joints running to the vanishing point, beams across the ceiling.
        mesh.addPictureLines([P(84, 38), P(84, 124), P(236, 124), P(236, 38), P(84, 38)], on: back, stage: stage, color: E.black.color, layer: 2)
        for k in 0..<7 {
            let x = leftX + (rightX - leftX) * (Float(k) + 0.5) / 7
            mesh.addPictureLine(from: P(floorColumn(x: x, row: 124.5), 124.5), to: P(floorColumn(x: x, row: 200), 200), on: floor, stage: stage,
                                color: E.darkGrey.color)
        }
        for z in stride(from: backZ + 2, to: stage.eye.z - 2, by: 2.4) {        // beams up to just in front of the eye
            let near = stage.picture(SIMD3(0, height, z)).y
            mesh.addPicture([P(-40, near - 3), P(360, near - 3), P(360, near + 1), P(-40, near + 1)], on: ceiling, stage: stage, color: E.black.color, layer: 1)
        }

        // The back wall: a window with sky and a white frame, a hearth with a fire (the accent), shelves.
        mesh.addPicture([P(110, 56), P(146, 56), P(146, 92), P(110, 92)], on: back, stage: stage, color: E.lightBlue.color, layer: 1)
        mesh.addPicture(Sierra.blob(P(132, 64), radii: SIMD2(9, 2.5), wobble: 0.3, dice: &dice), on: back, stage: stage, color: E.white.color, layer: 2)
        mesh.addPictureLines([P(110, 56), P(146, 56), P(146, 92), P(110, 92)], closed: true, on: back, stage: stage, color: E.white.color, width: 1.2, layer: 3)
        mesh.addPictureLine(from: P(128.5, 56), to: P(128.5, 92), on: back, stage: stage, color: E.white.color, width: 1, layer: 3)
        mesh.addPictureLine(from: P(110, 74.5), to: P(146, 74.5), on: back, stage: stage, color: E.white.color, width: 1, layer: 3)
        mesh.addPicture([P(176, 124), P(222, 124), P(222, 80), P(176, 80)], on: back, stage: stage, color: mix(.lightGrey, .darkGrey), layer: 1)
        mesh.addPicture([P(184, 124), P(214, 124), P(214, 94), P(184, 94)], on: back, stage: stage, color: E.black.color, layer: 2)
        mesh.addPicture(Sierra.scallop(from: 188, to: 210, base: 120, rise: -10, bump: 4, floor: 124, dice: &dice), on: back, stage: stage, color: E.red.color, layer: 3)
        mesh.addPicture(Sierra.scallop(from: 192, to: 206, base: 121, rise: -6, bump: 3, floor: 124, dice: &dice), on: back, stage: stage, color: E.yellow.color, layer: 4)
        for (row, from, to) in [(Float(60), Float(156), Float(172)), (72, 156, 172)] {
            mesh.addPicture([P(from, row), P(to, row), P(to, row + 2), P(from, row + 2)], on: back, stage: stage, color: E.brown.color, layer: 1)
            for jar in 0..<3 {
                let c = from + 3 + Float(jar) * 5
                mesh.addPicture([P(c - 1.5, row), P(c + 1.5, row), P(c + 1.5, row - 4), P(c - 1.5, row - 4)], on: back, stage: stage,
                                color: jar == 1 ? E.lightGrey.color : E.white.color, layer: 2)
            }
        }

        // The right wall: a door, drawn on the wall's plane so it recedes with it.
        mesh.addPicture([P(262, 150), P(286, 168), P(286, 66), P(262, 62)], on: right, stage: stage, color: mix(.brown, .darkGrey), layer: 1)
        mesh.addPictureLines([P(262, 150), P(286, 168), P(286, 66), P(262, 62)], closed: true, on: right, stage: stage, color: E.black.color, width: 1, layer: 2)
        mesh.addPicture([P(266, 112), P(269, 114), P(269, 117), P(266, 115)], on: right, stage: stage, color: E.yellow.color, layer: 2)

        // The floor: a rug (red with a brown border) and the table's shadow. Layers go up in drawing order: the
        // floor is 0, the plank joints on it 1, so things lying over the joints start at 2.
        mesh.addPicture([P(118, 146), P(204, 146), P(222, 176), P(100, 176)], on: floor, stage: stage, color: mix(.red, .brown), layer: 2)
        mesh.addPicture([P(124, 149), P(198, 149), P(212, 172), P(110, 172)], on: floor, stage: stage, color: E.red.color, layer: 3)
        // Shade is black mixed with the floor's colour, as Sierra painted it (only --dither-pairs reaches black pairs).
        mesh.addPicture(Sierra.blob(P(96, 142), radii: SIMD2(26, 4), wobble: 0.15, dice: &dice), on: floor, stage: stage, color: mix(.black, .darkGrey), layer: 2)

        // A table, solid, with painted light and shade: a light top, a darker front, a dark side, legs.
        if let foot = stage.ground(row: 140, column: 96) {
            let t = SIMD3<Float>(foot.x, 0, foot.y)
            mesh.addSolidBox(center: t + SIMD3(0, 0.95, 0), half: SIMD3(0.9, 0.06, 0.5), front: mix(.brown, .darkGrey), top: E.brown.color,
                             left: mix(.brown, .darkGrey), right: E.black.color)
            for (dx, dz) in [(Float(-0.8), Float(0.4)), (0.8, 0.4), (-0.8, -0.4), (0.8, -0.4)] {
                mesh.addSolidBox(center: t + SIMD3(dx, 0.45, dz), half: SIMD3(0.05, 0.45, 0.05), front: E.black.color)
            }
            mesh.addSolidBox(center: t + SIMD3(0.2, 1.12, 0.1), half: SIMD3(0.12, 0.11, 0.12), front: E.lightGrey.color, top: E.white.color,
                             right: E.darkGrey.color)
        }

        // A dark frame round the room, close to the camera: the picture is a vignette on black, as in KQ4's rooms.
        let nearZ = stage.z(row: 205)
        let frame = Sierra.Plane.flat(z: nearZ)
        mesh.addPicture([P(-20, -20), P(340, -20), P(340, 14), P(-20, 14)], on: frame, stage: stage, color: E.black.color)
        mesh.addPicture([P(-20, 180), P(340, 180), P(340, 210), P(-20, 210)], on: frame, stage: stage, color: E.black.color)
        mesh.addPicture([P(-20, -20), P(18, -20), P(14, 30), P(18, 160), P(10, 210), P(-20, 210)], on: frame, stage: stage, color: E.black.color)
        mesh.addPicture([P(340, -20), P(302, -20), P(306, 30), P(302, 160), P(310, 210), P(340, 210)], on: frame, stage: stage, color: E.black.color)

        var model = BoundModel(mesh: mesh, spacing: Sierra.spacing)
        model.doubleSided = true
        model.framing = (SIMD3(0, 0, 0), Sierra.framingRadius)
        var demo = DemoModel(name: "interior", model: model, isAnimated: false) { _ in [matrix_identity_float4x4] }
        demo.sky = E.black.color
        return demo
    }
}
