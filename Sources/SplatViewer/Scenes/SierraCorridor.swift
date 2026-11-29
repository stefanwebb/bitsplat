import Foundation
import simd

extension SceneDefaults {
    // The whole picture: the Sierra SCI0 look (16 EGA colours, 50% checkerboards of exact pairs, unlit, no
    // supersampling, crisp edges) and the camera the scene's Stage was drawn for, on a 320x190 art grid of pixels
    // 1.2 times as tall as wide. Camera: horizon on row 70, a 33-row hero with feet on row 165, tilted until verticals lean half a degree, the lens shifted for the rest.
    // Never add --supersample: it averages the pixels two shapes share into colours the picture was not drawn in.
    static let egaCorridor = "--perspective --top-k 0 --no-lit --palette ega --palette-match perceptual --dither 1 --dither-pattern checker --filter 0.05 --no-lod --yaw 0 --pitch 0.0204 --zoom 0.83333 --target 0,4.278,-14.199 --fov 33.8385 --lens-shift 0,-0.1 --pixels-high 190 --pixel-aspect 0.8333333 --size 1600x1140"
}

/// One plane of the corridor, to draw on: a side wall (x = value), the floor or ceiling (y = value), or an
/// upright flat facing the camera (z = value). Shapes on it are given in its own coordinates: (z, y) on a wall,
/// (x, z) on a level, (x, y) on a front.
private enum CorridorPlane {
    case wall(Float), level(Float), front(Float)

    func point(_ q: SIMD2<Float>) -> SIMD3<Float> {
        switch self {
        case .wall(let x): return SIMD3(x, q.y, q.x)
        case .level(let y): return SIMD3(q.x, y, q.y)
        case .front(let z): return SIMD3(q.x, q.y, z)
        }
    }
    func coords(_ p: SIMD3<Float>) -> SIMD2<Float> {
        switch self {
        case .wall: return SIMD2(p.z, p.y)
        case .level: return SIMD2(p.x, p.z)
        case .front: return SIMD2(p.x, p.y)
        }
    }
    /// The depth of the nearest of some points on the plane (larger z is nearer the camera).
    func nearest(_ qs: [SIMD2<Float>]) -> Float {
        switch self {
        case .wall: return qs.map { $0.x }.max() ?? 0
        case .level: return qs.map { $0.y }.max() ?? 0
        case .front(let z): return z
        }
    }
    /// Where the ray through a picture position (column, row) meets the plane, in the plane's coordinates.
    func at(_ stage: Sierra.Stage, _ picture: SIMD2<Float>) -> SIMD2<Float> {
        let d = stage.ray(row: picture.y, column: picture.x)
        let t: Float
        switch self {
        case .wall(let x): t = (x - stage.eye.x) / d.x
        case .level(let y): t = (y - stage.eye.y) / d.y
        case .front(let z): t = (z - stage.eye.z) / d.z
        }
        return coords(stage.eye + d * t)
    }
}

private extension SkinnedMesh {
    /// A polygon on a plane of the corridor, in the plane's coordinates, cut into triangles small enough to be
    /// covered finely (a big triangle gets at most 64 x 64 splats, which near the camera leaves its edges
    /// lumpy), each covered as coarsely as `grainAt` allows for its nearest depth (Sierra.depthGrain unless a
    /// thin shape asks for finer: a line one pixel wide covered at the depth's grain comes out three wide).
    mutating func add(_ outline: [SIMD2<Float>], on plane: CorridorPlane, color: SIMD3<Float>, facing: SIMD3<Float>,
                      grainAt: (Float) -> Float = Sierra.depthGrain) {
        let before = grain
        defer { grain = before }
        var stack = Sierra.triangulate(outline)
        var splits = 0
        while let (a, b, c) = stack.popLast() {
            let g = grainAt(plane.nearest([a, b, c]))
            let ab = simd_distance(a, b), bc = simd_distance(b, c), ca = simd_distance(c, a)
            let edge = max(ab, bc, ca)
            if edge > 12 * Sierra.spacing * g && splits < 400_000 {
                splits += 1
                if ab == edge { let m = (a + b) / 2; stack.append((a, m, c)); stack.append((m, b, c)) }
                else if bc == edge { let m = (b + c) / 2; stack.append((a, b, m)); stack.append((a, m, c)) }
                else { let m = (c + a) / 2; stack.append((a, b, m)); stack.append((m, b, c)) }
                continue
            }
            grain = before * g
            let pa = plane.point(a), pb = plane.point(b), pc = plane.point(c)
            addFace([pa, pb, pc], color: color, awayFrom: (pa + pb + pc) / 3 - facing)
        }
    }
}

/// A corridor aboard a starship, as a Sierra SCI0 background in the manner of Space Quest III: one-point and
/// deep, black, with neon magenta and blue. Structural ribs every five units make a row of frames shrinking to
/// the vanishing point; between them the bays hold sliding doors (magenta frames, blue leaves) and glowing
/// panels (light blue), staggered from one wall to the other. A magenta neon strip runs along both walls, light
/// panels along the ceiling, and the corridor ends in a viewport on the stars. The nearest rib frames the picture
/// in black; the walls dim to blue with distance; the floor near the bottom is left plain for walking on.
extension LowPoly {
    static func sierraCorridor() -> DemoModel {
        typealias E = Ega
        let mix = { (a: Ega, b: Ega) in Sierra.mix(a, b) }
        let stage = Sierra.Stage(eye: SIMD3(0, 4.894, 15.929), pitch: 0.02044, focalRows: 312.3, centreRow: 76)
        var mesh = SkinnedMesh()
        var dice = Dice(1989)
        func P(_ column: Float, _ row: Float) -> SIMD2<Float> { SIMD2(column, row) }
        func picture(_ p: SIMD3<Float>) -> SIMD2<Float> { stage.picture(p) }

        // The corridor: 8 wide, 6.6 high, from beyond the picture's edges (z = 9) back to an end wall.
        let half: Float = 4, high: Float = 6.6, open: Float = 9, end: Float = -61
        let ribs: [Float] = (0..<14).map { 6.5 - 5 * Float($0) }          // 6.5, 1.5, ... -58.5
        let ribHalf: Float = 0.25, ribIn: Float = 0.3, beam: Float = 0.2
        func distance(_ z: Float) -> Float { stage.eye.z - z }
        // How wide to draw a one-pixel line, in art pixels: each splat's disc reaches about 0.4 of a pixel past what
        // it covers (rendered with --filter 0.05), so a line drawn this wide comes out one pixel wide, now and then two.
        let line: Float = 0.45
        let up = SIMD3<Float>(0, 1, 0), down = SIMD3<Float>(0, -1, 0), toCamera = SIMD3<Float>(0, 0, 1)
        func inward(_ side: Float) -> SIMD3<Float> { SIMD3(-side, 0, 0) }

        // Drawing: in a plane's own coordinates, or in picture coordinates laid onto the plane. Thin shapes (lines,
        // frames) are covered with splats about half an art pixel across at any depth, so their edges stay crisp
        // (how wide a line comes out is set mostly by the renderer's low-pass filter: see `line`).
        let thinGrain = { (z: Float) -> Float in max(0.5, min(Sierra.depthGrain(z), (stage.eye.z - z) / 25)) }
        // A layer drawn over a surface is lifted towards the camera so that it wins; a shape given in the surface's
        // own coordinates is carried onto the lifted plane through the picture, so that it covers exactly what it
        // would on the surface (lifted as it stands it would shift by lift x focal / distance, 3 pixels near by).
        func lifted(_ plane: CorridorPlane, by lift: Float) -> CorridorPlane {
            switch plane {
            case .wall(let x): return .wall(x > 0 ? x - lift : x + lift)
            case .level(let y): return .level(y > stage.eye.y ? y - lift : y + lift)
            case .front(let z): return .front(z + lift)
            }
        }
        func world(_ plane: CorridorPlane, _ outline: [SIMD2<Float>], _ color: SIMD3<Float>, _ facing: SIMD3<Float>, thin: Bool = false, lift: Float = 0) {
            let target = lifted(plane, by: lift)
            let shape = lift == 0 ? outline : outline.map { target.at(stage, picture(plane.point($0))) }
            mesh.add(shape, on: target, color: color, facing: facing, grainAt: thin ? thinGrain : Sierra.depthGrain)
        }
        func drawn(_ plane: CorridorPlane, _ outline: [SIMD2<Float>], _ color: SIMD3<Float>, _ facing: SIMD3<Float>, thin: Bool = false) {
            mesh.add(outline.map { plane.at(stage, $0) }, on: plane, color: color, facing: facing, grainAt: thin ? thinGrain : Sierra.depthGrain)
        }
        // A rectangle on a side wall, as it appears in the picture, grown outwards by `e` art pixels (inwards if negative).
        func wallQuad(_ s: Float, near zn: Float, far zf: Float, bottom y0: Float, top y1: Float, grow e: Float) -> [SIMD2<Float>] {
            let an = picture(SIMD3(s * half, y0, zn)), bn = picture(SIMD3(s * half, y1, zn))
            let bf = picture(SIMD3(s * half, y1, zf)), af = picture(SIMD3(s * half, y0, zf))
            return [P(an.x + s * e, an.y + e), P(bn.x + s * e, bn.y - e), P(bf.x - s * e, bf.y - e), P(af.x - s * e, af.y + e)]
        }
        // The same for a rectangle on the floor or ceiling.
        func levelQuad(_ y: Float, x0: Float, x1: Float, near zn: Float, far zf: Float, grow e: Float) -> [SIMD2<Float>] {
            let a = picture(SIMD3(x0, y, zn)), b = picture(SIMD3(x1, y, zn)), c = picture(SIMD3(x1, y, zf)), d = picture(SIMD3(x0, y, zf))
            let nearDown: Float = y > stage.eye.y ? -1 : 1
            return [P(a.x - e, a.y + nearDown * e), P(b.x + e, b.y + nearDown * e), P(c.x + e, c.y - nearDown * e), P(d.x - e, d.y - nearDown * e)]
        }
        func width(_ quad: [SIMD2<Float>]) -> Float { min(abs(quad[0].x - quad[3].x), abs(quad[1].x - quad[2].x)) }
        // A line along a wall at height y, `px` art pixels thick at every depth.
        func wallLine(_ s: Float, y: Float, from za: Float, to zb: Float, px: Float, lift: Float, _ color: SIMD3<Float>) {
            let ha = px * stage.unitsPerRow(z: za) / 2, hb = px * stage.unitsPerRow(z: zb) / 2
            world(.wall(s * half), [SIMD2(za, y - ha), SIMD2(zb, y - hb), SIMD2(zb, y + hb), SIMD2(za, y + ha)], color, inward(s), thin: true, lift: lift)
        }
        // An upright line on a wall at depth z, `px` art pixels wide.
        func wallUpright(_ s: Float, z: Float, from y0: Float, to y1: Float, px: Float, lift: Float, _ color: SIMD3<Float>) {
            let a = picture(SIMD3(s * half, y0, z)), b = picture(SIMD3(s * half, y1, z))
            drawn(.wall(s * (half - lift)), [P(a.x - px / 2, a.y), P(a.x + px / 2, a.y), P(b.x + px / 2, b.y), P(b.x - px / 2, b.y)], color, inward(s), thin: true)
        }
        // A line along the floor at x, `px` art pixels wide.
        func floorLine(x: Float, from za: Float, to zb: Float, px: Float, lift: Float, _ color: SIMD3<Float>) {
            let wa = px * stage.unitsPerColumn(z: za) / 2, wb = px * stage.unitsPerColumn(z: zb) / 2
            world(.level(0), [SIMD2(x - wa, za), SIMD2(x + wa, za), SIMD2(x + wb, zb), SIMD2(x - wb, zb)], color, up, thin: true, lift: lift)
        }

        // 1. The shell. Below the neon strip the walls dim with distance: dark grey, then blue and dark grey, then
        //    blue (the changes hidden behind ribs); above it they are black and blue, black far off. A black
        //    ceiling, a dark grey walkway between floor strips of black and dark grey, a blue end wall.
        let strip: Float = 3.35
        let zones: [(Float, Float, SIMD3<Float>, SIMD3<Float>)] = [(open, -13.5, E.darkGrey.color, mix(.black, .blue)),
                                                                   (-13.5, -28.5, mix(.blue, .darkGrey), mix(.black, .blue)),
                                                                   (-28.5, end, E.blue.color, E.black.color)]
        for s: Float in [-1, 1] {
            for (z0, z1, lower, upper) in zones {
                world(.wall(s * half), [SIMD2(z0, 0), SIMD2(z1, 0), SIMD2(z1, strip), SIMD2(z0, strip)], lower, inward(s))
                world(.wall(s * half), [SIMD2(z0, strip), SIMD2(z1, strip), SIMD2(z1, high), SIMD2(z0, high)], upper, inward(s))
            }
        }
        world(.level(0), [SIMD2(-half, 4.5), SIMD2(half, 4.5), SIMD2(half, end), SIMD2(-half, end)], E.darkGrey.color, up)
        for s: Float in [-1, 1] {
            world(.level(0), [SIMD2(s * 1.7, 4.5), SIMD2(s * half, 4.5), SIMD2(s * half, end), SIMD2(s * 1.7, end)], mix(.black, .darkGrey), up, lift: 0.02)
        }
        world(.level(high), [SIMD2(-half, open), SIMD2(half, open), SIMD2(half, end), SIMD2(-half, end)], E.black.color, down)
        world(.front(end), [SIMD2(-half, 0), SIMD2(half, 0), SIMD2(half, high), SIMD2(-half, high)], E.blue.color, toCamera)

        // 2. The floor: seams along the walkway's edges and across the floor at each rib (only as far as the gaps
        //    between them stay a few rows tall), plain at the bottom of the picture.
        for s: Float in [-1, 1] {
            floorLine(x: s * 1.7, from: 4.5, to: end, px: line, lift: 0.03, E.black.color)
        }
        for r in ribs where r > -24 {
            let zf = r + ribHalf
            let row = picture(SIMD3(0, 0, zf)).y
            let left = picture(SIMD3(-half + ribIn, 0, zf)).x, right = picture(SIMD3(half - ribIn, 0, zf)).x
            drawn(.level(0.04), [P(left, row - line / 2), P(right, row - line / 2), P(right, row + line / 2), P(left, row + line / 2)], E.black.color, up, thin: true)
        }

        // 3. The walls: a black kick plate, the magenta neon strip with a black trim line under it; in the bays, doors and glowing panels,
        //    staggered from one wall to the other. Not all alike: the second door on the left stands open on a dark
        //    room, the second panel on the right glows magenta, and a pipe runs along the top of the left wall.
        for s: Float in [-1, 1] {
            world(.wall(s * half), [SIMD2(open, 0), SIMD2(end, 0), SIMD2(end, 0.45), SIMD2(open, 0.45)], E.black.color, inward(s), lift: 0.02)
            wallLine(s, y: strip, from: open, to: end, px: line, lift: 0.03, E.lightMagenta.color)
            wallLine(s, y: 3.02, from: open, to: end, px: line, lift: 0.03, E.black.color)
            for (i, r) in ribs.dropLast().enumerated() {
                let zc = r - 2.5
                let door = (i + (s > 0 ? 1 : 0)) % 2 == 0
                if door {
                    let zn = zc + 0.9, zf = zc - 0.9, top: Float = 2.75
                    let isOpen = s < 0 && i == 2
                    drawn(.wall(s * (half - 0.04)), wallQuad(s, near: zn, far: zf, bottom: 0, top: top, grow: 1), E.black.color, inward(s), thin: true)
                    drawn(.wall(s * (half - 0.06)), wallQuad(s, near: zn, far: zf, bottom: 0, top: top, grow: 0), E.magenta.color, inward(s), thin: true)
                    let leaves = wallQuad(s, near: zn, far: zf, bottom: 0, top: top, grow: -1.2)
                    if width(leaves) > 1.5 {
                        drawn(.wall(s * (half - 0.08)), leaves, isOpen ? E.black.color : E.blue.color, inward(s), thin: true)
                        if isOpen {
                            // light from the room, on its far wall, seen past the far jamb
                            let jamb = picture(SIMD3(s * half, 0, zf)), head = picture(SIMD3(s * half, top, zf))
                            drawn(.wall(s * (half - 0.1)), [P(jamb.x - s * 1.2, jamb.y - 1.2), P(jamb.x - s * 2.4, jamb.y - 1.2), P(head.x - s * 2.4, head.y + 1.2),
                                                            P(head.x - s * 1.2, head.y + 1.2)], E.lightMagenta.color, inward(s), thin: true)
                        } else {
                            wallUpright(s, z: zc, from: 0, to: top - 0.05, px: line, lift: 0.1, E.black.color)
                        }
                    }
                } else {
                    let zn = zc + 1.6, zf = zc - 1.6, low: Float = 1.0, top: Float = 2.7
                    let pink = s > 0 && i == 2
                    drawn(.wall(s * (half - 0.04)), wallQuad(s, near: zn, far: zf, bottom: low, top: top, grow: 1), E.black.color, inward(s), thin: true)
                    drawn(.wall(s * (half - 0.06)), wallQuad(s, near: zn, far: zf, bottom: low, top: top, grow: 0), pink ? E.magenta.color : E.blue.color, inward(s), thin: true)
                    let glow = wallQuad(s, near: zn, far: zf, bottom: low, top: top, grow: -1.2)
                    if width(glow) > 1.5 {
                        drawn(.wall(s * (half - 0.08)), glow, pink ? E.lightMagenta.color : E.lightBlue.color, inward(s), thin: true)
                        if distance(zc) < 22 {
                            for y: Float in [1.45, 1.85, 2.25] {
                                wallLine(s, y: y, from: zn - 0.15, to: zf + 0.15, px: line, lift: 0.1, pink ? E.magenta.color : E.blue.color)
                            }
                        }
                    }
                }
            }
        }
        // the open door's light, fallen on the floor in front of it as a flat patch of magenta and dark grey
        world(.level(0), [SIMD2(-half, -7.0), SIMD2(-half, -5.0), SIMD2(-2.3, -4.6), SIMD2(-2.6, -7.3)], mix(.magenta, .darkGrey), up, lift: 0.05)
        // the pipe: light grey above, dark grey below, as thick as it is at its depth
        world(.wall(-half), [SIMD2(open, 5.95), SIMD2(end, 5.95), SIMD2(end, 6.08), SIMD2(open, 6.08)], E.lightGrey.color, inward(-1), lift: 0.05)
        world(.wall(-half), [SIMD2(open, 5.8), SIMD2(end, 5.8), SIMD2(end, 5.95), SIMD2(open, 5.95)], E.darkGrey.color, inward(-1), lift: 0.05)
        // on the right, across from the pipe, a vent grille high in the nearest bay
        drawn(.wall(half - 0.04), wallQuad(1, near: 5.5, far: 2.5, bottom: 5.15, top: 6.1, grow: 1), E.black.color, inward(1), thin: true)
        drawn(.wall(half - 0.06), wallQuad(1, near: 5.5, far: 2.5, bottom: 5.15, top: 6.1, grow: 0), E.darkGrey.color, inward(1), thin: true)
        for y: Float in [5.35, 5.6, 5.85] { wallLine(1, y: y, from: 5.3, to: 2.7, px: line, lift: 0.08, E.black.color) }
        // keypads beside the two nearest doors: a light grey box with a light blue lamp
        // (the right-hand one on the door's far side: on its near side the rib hides it)
        for (s, zk) in [(Float(-1), Float(5.15)), (1, -2.65)] {
            drawn(.wall(s * (half - 0.12)), wallQuad(s, near: zk + 0.3, far: zk, bottom: 1.25, top: 1.75, grow: 0), E.lightGrey.color, inward(s), thin: true)
            drawn(.wall(s * (half - 0.14)), wallQuad(s, near: zk + 0.23, far: zk + 0.07, bottom: 1.55, top: 1.68, grow: 0), E.lightBlue.color, inward(s), thin: true)
        }

        // 4. The ribs: a black frame facing the camera, dark grey where it turns in, a neon line round its inside.
        //    From 40 to 55 units only two upright lines are left, dimmer (their beams would run together into one
        //    bar at the top); past 55 none: there the ribs would be closer together than two pixels.
        for r in ribs where distance(r) < 55 {
            let zf = r + ribHalf, zb = r - ribHalf, x = half - ribIn, y = high - beam
            let c1 = picture(SIMD3(-x, 0, zf)), c2 = picture(SIMD3(-x, y, zf)), c3 = picture(SIMD3(x, y, zf)), c4 = picture(SIMD3(x, 0, zf))
            if distance(r) < 40 {
                world(.front(zf), [SIMD2(-half, 0), SIMD2(-x, 0), SIMD2(-x, y), SIMD2(x, y), SIMD2(x, 0), SIMD2(half, 0), SIMD2(half, high), SIMD2(-half, high)],
                      E.black.color, toCamera)
                for s: Float in [-1, 1] {
                    world(.wall(s * x), [SIMD2(zb, 0), SIMD2(zf, 0), SIMD2(zf, y), SIMD2(zb, y)], E.darkGrey.color, inward(s))
                }
                world(.level(y), [SIMD2(-x, zb), SIMD2(x, zb), SIMD2(x, zf), SIMD2(-x, zf)], E.darkGrey.color, down)
                let t = line
                drawn(.front(zf + 0.08), [c1, c2, c3, c4, P(c4.x + t, c4.y), P(c3.x + t, c3.y - t), P(c2.x - t, c2.y - t), P(c1.x - t, c1.y)],
                      E.lightMagenta.color, toCamera, thin: true)
            } else {
                for (bottom, top, s) in [(c1, c2, Float(-1)), (c4, c3, Float(1))] {
                    drawn(.front(zf + 0.08), [bottom, P(bottom.x + s * line, bottom.y), P(top.x + s * line, top.y), top], E.magenta.color, toCamera, thin: true)
                }
            }
        }

        // 5. The ceiling: a light panel in each bay.
        for r in ribs.dropLast() {
            let zc = r - 2.5
            drawn(.level(high - 0.02), levelQuad(high, x0: -0.8, x1: 0.8, near: zc + 1.5, far: zc - 1.5, grow: 0), E.blue.color, down, thin: true)
            drawn(.level(high - 0.04), levelQuad(high, x0: -0.8, x1: 0.8, near: zc + 1.5, far: zc - 1.5, grow: -1), E.lightBlue.color, down, thin: true)
        }

        // 6. The end: a viewport on the stars, framed in light grey.
        let frame = [picture(SIMD3(-2.6, 1.2, end)), picture(SIMD3(2.6, 1.2, end)), picture(SIMD3(2.6, 5.4, end)), picture(SIMD3(-2.6, 5.4, end))]
        drawn(.front(end + 0.1), [P(frame[0].x - 1, frame[0].y + 1), P(frame[1].x + 1, frame[1].y + 1), P(frame[2].x + 1, frame[2].y - 1), P(frame[3].x - 1, frame[3].y - 1)],
              E.lightGrey.color, toCamera, thin: true)
        drawn(.front(end + 0.2), frame, E.black.color, toCamera, thin: true)
        // a small planet low in the window, light blue with its night side in blue
        let planet = P(frame[1].x - 6, frame[1].y - 4)
        drawn(.front(end + 0.25), Sierra.blob(planet, radii: SIMD2(4.2, 3.5), wobble: 0, points: 16, dice: &dice), E.lightBlue.color, toCamera, thin: true)
        drawn(.front(end + 0.27), Sierra.blob(P(planet.x + 1.5, planet.y + 0.6), radii: SIMD2(2.6, 2.9), wobble: 0, points: 16, dice: &dice), E.blue.color, toCamera, thin: true)
        for _ in 0..<7 {
            let c = (frame[0].x + 2 + (frame[1].x - frame[0].x - 4) * abs(dice.roll())).rounded(.down)
            let rw = (frame[2].y + 2 + (frame[1].y - frame[2].y - 4) * abs(dice.roll())).rounded(.down)
            drawn(.front(end + 0.3), [P(c + 0.05, rw + 0.05), P(c + 0.95, rw + 0.05), P(c + 0.95, rw + 0.95), P(c + 0.05, rw + 0.95)], E.white.color, toCamera, thin: true)
        }

        // 7. The one warm accent: a red lamp over the nearest whole door (the second bay's, on the right).
        let lamp = picture(SIMD3(half, 3.0, -1)).rounded(.down)
        drawn(.wall(half - 0.12), [P(lamp.x - 0.95, lamp.y + 0.05), P(lamp.x + 1.95, lamp.y + 0.05), P(lamp.x + 1.95, lamp.y + 1.95), P(lamp.x - 0.95, lamp.y + 1.95)],
              E.lightRed.color, inward(1), thin: true)

        // The scale was checked with a 1.7-unit stand-in at the hero's spot, in a colour the picture does not
        // otherwise use (light magenta is the neon): 33 rows tall, feet on row 165. Put it back to check again:
        // mesh.addScaleFigure(at: SIMD2(0, 0), color: E.yellow.color)   // sierra_check.mjs --measure yellow

        var model = BoundModel(mesh: mesh, spacing: Sierra.spacing)
        model.doubleSided = true
        model.framing = (SIMD3(0, 0, 0), Sierra.framingRadius)
        var demo = DemoModel(name: "ega-corridor", model: model, isAnimated: false) { _ in [matrix_identity_float4x4] }
        demo.sky = E.black.color
        return demo
    }
}
