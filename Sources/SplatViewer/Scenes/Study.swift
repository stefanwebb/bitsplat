import Foundation
import simd

extension SceneDefaults {
    static let study = "--lit --shadows --ambient 0.3 --sun-position 192,38 --glass-below 0.6 --sunbeams 0.25 --bounce 0.8 --contact-shadows 0.4 --ao 0.5 --bloom 0.5 --bloom-threshold 0.7"
}

/// A wizard's study, cut away on two sides to see in: stone walls, bookcases
/// full of books, a desk under a tall arched window of leaded glass with an
/// open book, a quill and a candle, shelves of potions, a cauldron, a raven
/// on a perch, an orrery whose planets go round on bones, and an orb on a
/// stand that glows and changes colour slowly, lighting the room as it does.
extension LowPoly {
    static func study() -> DemoModel {
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        // Bones: the room; the candle's flame; three planets; the orb's three colours.
        let flameBone = 1, planetBone = 2, orbBone = 5
        var mesh = SkinnedMesh()
        mesh.boneCount = 8
        var dice = Dice(173)
        let stone = SIMD3<Float>(0.52, 0.49, 0.52), wood = SIMD3<Float>(0.46, 0.30, 0.19), darkWood = SIMD3<Float>(0.27, 0.17, 0.12)
        let brass = SIMD3<Float>(0.80, 0.62, 0.25), iron = SIMD3<Float>(0.14, 0.13, 0.14), paper = SIMD3<Float>(0.92, 0.87, 0.72)
        let below = SIMD3<Float>(0, -100, 0)
        let left: Float = -2.5, back: Float = -2.0, high: Float = 3.2

        // The floor: planks on a slab, and an oval rug in three colours.
        mesh.grain = 2
        mesh.addBox(center: SIMD3(-0.08, -0.1, -0.08), half: SIMD3(2.58, 0.1, 2.08), color: darkWood, dice: &dice)
        mesh.grain = 1.8
        mesh.addPlanks(corner: SIMD3(left, 0, back), across: 5, deep: 4, color: wood * 0.95, dice: &dice)
        let rug = SIMD3<Float>(0.3, 0, 0.75)
        for (lift, size, color) in [(Float(0.010), Float(1.0), SIMD3<Float>(0.45, 0.12, 0.16)), (0.014, 0.88, SIMD3(0.80, 0.62, 0.25)),
                                    (0.018, 0.8, SIMD3(0.28, 0.16, 0.42)), (0.022, 0.36, SIMD3(0.80, 0.62, 0.25)), (0.026, 0.28, SIMD3(0.45, 0.12, 0.16))] {
            mesh.addFace(ring(rug + y * lift, x * 1.35 * size, z * 0.95 * size, sides: 20), color: color, awayFrom: below)
        }
        mesh.grain = 1

        // The walls, of stone blocks: the left one whole, the back one built round its window.
        let windowX: ClosedRange<Float> = -0.5...0.7, sill: Float = 0.9, spring: Float = 2.1, windowTop: Float = 3.0
        let span = windowX.upperBound - windowX.lowerBound
        func backWall(_ fromX: Float, _ toX: Float, _ fromY: Float, _ toY: Float) {
            mesh.grain = 3
            mesh.addBox(center: SIMD3((fromX + toX) / 2, (fromY + toY) / 2, back - 0.09), half: SIMD3((toX - fromX) / 2, (toY - fromY) / 2, 0.09),
                        color: stone * 0.75, dice: &dice)
            mesh.grain = 2.2
            mesh.addBricks(origin: SIMD3(fromX, fromY, back + 0.006), u: x * (toX - fromX), v: y * (toY - fromY), inside: SIMD3(0, 1, back - 10),
                           color: stone, course: 0.2, length: 0.44, variation: 0.1, dice: &dice)
            mesh.grain = 1
        }
        backWall(left - 0.18, windowX.lowerBound, 0, high)
        backWall(windowX.upperBound, 2.5, 0, high)
        backWall(windowX.lowerBound, windowX.upperBound, 0, sill)
        backWall(windowX.lowerBound, windowX.upperBound, windowTop, high)
        mesh.grain = 3
        mesh.addBox(center: SIMD3(left - 0.09, high / 2, 0), half: SIMD3(0.09, high / 2, 2.0), color: stone * 0.75, dice: &dice)
        mesh.grain = 2.2
        mesh.addBricks(origin: SIMD3(left + 0.006, 0, back), u: z * 4, v: y * high, inside: SIMD3(left - 10, 1, 0), color: stone,
                       course: 0.2, length: 0.44, variation: 0.1, dice: &dice)
        mesh.grain = 1
        // The stone between the square opening and the window's pointed head, front and back of the wall.
        func head(_ at: Float) -> Float { spring + pointedHeight(at - windowX.lowerBound, span: span) }
        let arc = pointedArc(from: SIMD3(windowX.lowerBound, spring, back + 0.006), to: SIMD3(windowX.upperBound, spring, back + 0.006), steps: 6)
        for side in 0..<2 {
            let corner = SIMD3(side == 0 ? windowX.lowerBound : windowX.upperBound, windowTop, back + 0.006)
            let half = side == 0 ? Array(arc[0...6]) : Array(arc[6...12].reversed())
            let outline = [corner] + half + [SIMD3((windowX.lowerBound + windowX.upperBound) / 2, windowTop, back + 0.006)]
            mesh.addFace(outline, color: stone * 0.95, awayFrom: SIMD3(0, 1, back - 10))
            mesh.addFace(outline.map { $0 - z * 0.186 }, color: stone * 0.75, awayFrom: SIMD3(0, 1, back + 10))
        }
        // Its moulding and sill.
        mesh.addArch(arc, wide: z * 0.05, thick: 0.1, color: stone * 1.2, dice: &dice)
        for side: Float in [-1, 1] {
            let at = side < 0 ? windowX.lowerBound - 0.05 : windowX.upperBound + 0.05
            mesh.addBox(center: SIMD3(at, (sill + spring) / 2, back + 0.03), half: SIMD3(0.05, (spring - sill) / 2, 0.04), color: stone * 1.2, dice: &dice)
        }
        mesh.addBox(center: SIMD3((windowX.lowerBound + windowX.upperBound) / 2, sill - 0.04, back + 0.05), half: SIMD3(span / 2 + 0.12, 0.04, 0.09), color: stone * 1.2, dice: &dice)

        // The window: small panes in lead, pale ones with a lozenge of colour up the middle.
        let across = 4, paneWide = span / Float(across), paneHigh: Float = 0.3, glassZ = back - 0.09
        let rows = Int(((spring - sill) / paneHigh).rounded())
        let pale: [SIMD3<Float>] = [SIMD3(0.78, 0.86, 0.66), SIMD3(0.88, 0.82, 0.52)]
        let rich: [SIMD3<Float>] = [SIMD3(0.30, 0.42, 0.92), SIMD3(0.62, 0.28, 0.82), SIMD3(0.90, 0.25, 0.30)]
        mesh.opacity = 0.55
        mesh.glow = 1
        for column in 0..<across {
            let from = windowX.lowerBound + Float(column) * paneWide, to = from + paneWide
            for row in 0..<rows {
                let low = sill + Float(row) * paneHigh
                let middle = (column == 1 || column == 2) && (row == 1 || row == 2)
                mesh.addFin([SIMD3(from + 0.015, low + 0.015, glassZ), SIMD3(to - 0.015, low + 0.015, glassZ),
                             SIMD3(to - 0.015, low + paneHigh - 0.015, glassZ), SIMD3(from + 0.015, low + paneHigh - 0.015, glassZ)],
                            color: middle ? rich[(column + row) % 2] : pale[(column + row) % 2])
            }
            // The pane under the arch follows its curve.
            let inner = column < across / 2 ? to : from
            mesh.addFin([SIMD3(from + 0.015, spring + 0.015, glassZ), SIMD3(to - 0.015, spring + 0.015, glassZ), SIMD3(to - 0.015, max(head(to - 0.015) - 0.01, spring + 0.015), glassZ),
                         SIMD3((from + to) / 2, head((from + to) / 2) - 0.01, glassZ), SIMD3(from + 0.015, max(head(from + 0.015) - 0.01, spring + 0.015), glassZ)],
                        color: abs(inner - (windowX.lowerBound + windowX.upperBound) / 2) < 0.01 ? rich[2] : pale[column % 2])
        }
        mesh.opacity = 1
        mesh.glow = 0
        // The day outside: a bright board standing well behind the wall, low
        // enough that the sun passes over it to the window, where the camera
        // looks down through the panes. Glass shows what is behind it, and
        // there is nothing else out there.
        mesh.glow = 1
        mesh.grain = 4
        for (band, color) in [SIMD3<Float>(0.62, 0.74, 0.60), SIMD3(0.80, 0.90, 0.96), SIMD3(0.66, 0.84, 1.0), SIMD3(0.52, 0.76, 1.0)].enumerated() {
            let low = -0.6 + Float(band) * 0.72
            mesh.addFace([SIMD3(-2.6, low, back - 2.1), SIMD3(1.3, low, back - 2.1), SIMD3(1.3, low + 0.72, back - 2.1), SIMD3(-2.6, low + 0.72, back - 2.1)],
                         color: color, awayFrom: SIMD3(0, 1, back - 10))
        }
        mesh.glow = 0
        mesh.grain = 1
        for column in 1..<across {
            let at = windowX.lowerBound + Float(column) * paneWide
            mesh.addBox(center: SIMD3(at, (sill + head(at)) / 2, glassZ), half: SIMD3(0.015, (head(at) - sill) / 2, 0.02), color: iron, dice: &dice)
        }
        for row in 1...rows {
            mesh.addBox(center: SIMD3((windowX.lowerBound + windowX.upperBound) / 2, sill + Float(row) * paneHigh, glassZ), half: SIMD3(span / 2, 0.015, 0.02), color: iron, dice: &dice)
        }

        // Things used in more than one place: bottles of glass, scrolls, a candle.
        let potions: [SIMD3<Float>] = [SIMD3(0.25, 0.85, 0.45), SIMD3(0.90, 0.25, 0.35), SIMD3(0.30, 0.50, 0.95), SIMD3(0.85, 0.50, 0.95), SIMD3(0.95, 0.75, 0.20)]
        func bottle(_ at: SIMD3<Float>, tall: Float, wide: Float, color: SIMD3<Float>, round: Bool) {
            mesh.opacity = 0.5
            mesh.glow = 0.45
            mesh.smoothing = 1.0
            if round {
                mesh.addLoft([ring(at, x * wide * 0.6, z * wide * 0.6, sides: 7), ring(at + y * wide * 0.7, x * wide, z * wide, sides: 7),
                              ring(at + y * wide * 1.4, x * wide * 0.6, z * wide * 0.6, sides: 7), ring(at + y * wide * 1.7, x * 0.016, z * 0.016, sides: 7),
                              ring(at + y * tall, x * 0.016, z * 0.016, sides: 7)], color: color, dice: &dice)
            } else {
                mesh.addLoft([ring(at, x * wide * 0.8, z * wide * 0.8, sides: 6), ring(at + y * tall * 0.6, x * wide * 0.8, z * wide * 0.8, sides: 6),
                              ring(at + y * tall * 0.75, x * 0.016, z * 0.016, sides: 6), ring(at + y * tall, x * 0.016, z * 0.016, sides: 6)], color: color, dice: &dice)
            }
            mesh.opacity = 1
            mesh.glow = 0
            mesh.smoothing = 0
            mesh.addBox(center: at + y * (tall + 0.012), half: SIMD3(0.014, 0.014, 0.014), color: SIMD3(0.55, 0.40, 0.25), dice: &dice)     // a cork
        }
        func scroll(_ at: SIMD3<Float>, along: SIMD3<Float>, long: Float = 0.3) {
            let along = simd_normalize(along)
            let u = simd_normalize(simd_cross(along, abs(along.y) > 0.9 ? x : y)), v = simd_cross(along, u)
            mesh.addLoft([ring(at - along * long / 2, u * 0.028, v * 0.028, sides: 6), ring(at + along * long / 2, u * 0.028, v * 0.028, sides: 6)],
                         color: paper * (0.95 + 0.05 * dice.roll()), dice: &dice)
            mesh.addLoft([ring(at - along * 0.02, u * 0.031, v * 0.031, sides: 6), ring(at + along * 0.02, u * 0.031, v * 0.031, sides: 6)],
                         color: SIMD3(0.70, 0.15, 0.18), caps: false, dice: &dice)                                                        // its ribbon
        }

        // Bookcases: a carcass, shelves, and on each shelf a row of books of
        // every size and colour, some leaning, with gaps for other things.
        let spines: [SIMD3<Float>] = [SIMD3(0.55, 0.14, 0.14), SIMD3(0.16, 0.30, 0.52), SIMD3(0.18, 0.40, 0.24), SIMD3(0.50, 0.32, 0.14),
                                      SIMD3(0.40, 0.18, 0.46), SIMD3(0.70, 0.56, 0.22), SIMD3(0.20, 0.20, 0.24), SIMD3(0.62, 0.36, 0.30), SIMD3(0.16, 0.42, 0.44)]
        // `corner` is the foot of the case at the wall, `along` the way its shelves run, `out` the way it faces.
        func bookcase(corner: SIMD3<Float>, along: SIMD3<Float>, out: SIMD3<Float>, wide: Float, tall: Float, shelves: Int) {
            let deep: Float = 0.32
            func part(_ a: ClosedRange<Float>, _ b: ClosedRange<Float>, _ c: ClosedRange<Float>, color: SIMD3<Float>) {
                mesh.addSlab(center: corner + along * (a.lowerBound + a.upperBound) / 2 + y * (b.lowerBound + b.upperBound) / 2 + out * (c.lowerBound + c.upperBound) / 2,
                             u: along * (a.upperBound - a.lowerBound) / 2, v: y * (b.upperBound - b.lowerBound) / 2, w: out * (c.upperBound - c.lowerBound) / 2,
                             color: color, dice: &dice)
            }
            part(0...wide, 0...tall, 0...0.03, color: darkWood * 0.8)                       // the back
            part(0...0.04, 0...tall, 0.03...deep, color: darkWood)                          // the sides
            part((wide - 0.04)...wide, 0...tall, 0.03...deep, color: darkWood)
            part(-0.03...(wide + 0.03), tall...(tall + 0.05), 0...(deep + 0.03), color: darkWood * 1.1)   // the top
            part(0.04...(wide - 0.04), 0...0.1, 0.03...deep, color: darkWood)                 // the plinth
            let step = (tall - 0.1) / Float(shelves)
            for shelf in 0..<shelves {
                let floor = 0.1 + Float(shelf) * step
                if shelf > 0 { part(0.04...(wide - 0.04), (floor - 0.03)...floor, 0.03...deep, color: darkWood * 1.05) }
                var at: Float = 0.06
                while at < wide - 0.12 {
                    let roll = dice.roll()
                    if roll > 0.86 {                                                        // a gap, with something in it
                        let centre = corner + along * (at + 0.1) + y * floor + out * 0.18
                        if dice.roll() > 0 {
                            bottle(centre, tall: 0.2, wide: 0.05, color: potions[shelf % potions.count], round: true)
                        } else {
                            scroll(centre + y * 0.03, along: out, long: 0.24)
                            scroll(centre + y * 0.03 + along * 0.06, along: out, long: 0.22)
                            scroll(centre + y * 0.08 + along * 0.03, along: out, long: 0.24)
                        }
                        at += 0.2
                        continue
                    }
                    let thick = 0.035 + 0.025 * abs(dice.roll()), tallness = min(0.24 + 0.1 * abs(dice.roll()), step - 0.06), reach = 0.2 + 0.03 * dice.roll()
                    let color = spines[Int(abs(dice.roll()) * 8.99)] * (0.9 + 0.2 * abs(dice.roll()))
                    if roll < -0.82 && at + 0.2 < wide - 0.1 {                              // a few lying flat in a pile
                        for layer in 0..<3 {
                            part((at + 0.01)...(at + 0.2), (floor + Float(layer) * 0.045)...(floor + Float(layer) * 0.045 + 0.04), 0.06...(0.06 + reach),
                                 color: spines[(layer * 2 + shelf) % spines.count])
                        }
                        at += 0.22
                        continue
                    }
                    guard at + thick < wide - 0.05 else { break }
                    part(at...(at + thick), floor...(floor + tallness), (deep - 0.03 - reach)...(deep - 0.03), color: color)
                    if dice.roll() > 0.3 {                                                  // a gilt band on the spine
                        let low = corner + along * (at + 0.004) + y * (floor + tallness * 0.72) + out * (deep - 0.028)
                        mesh.addFace([low, low + along * (thick - 0.008), low + along * (thick - 0.008) + y * 0.03, low + y * 0.03], color: brass, awayFrom: corner + out * -10)
                    }
                    at += thick + 0.004
                }
            }
        }
        mesh.grain = 1.5
        bookcase(corner: SIMD3(left, 0, -0.72), along: -z, out: x, wide: 1.2, tall: 2.5, shelves: 5)
        bookcase(corner: SIMD3(left, 0, 0.56), along: -z, out: x, wide: 1.2, tall: 2.5, shelves: 5)
        bookcase(corner: SIMD3(1.15, 0, back), along: x, out: z, wide: 1.25, tall: 2.2, shelves: 4)
        mesh.grain = 1
        // On top of them: a skull, a globe of glass, a pile of books.
        mesh.addSkull(at: SIMD3(left + 0.2, 2.55, -1.4), facing: simd_normalize(SIMD3(1, 0, 0.3)), size: 0.085, color: paper, dice: &dice)
        bottle(SIMD3(left + 0.18, 2.55, 0.2), tall: 0.3, wide: 0.1, color: potions[2], round: true)
        for layer in 0..<3 {
            mesh.addBox(center: SIMD3(1.6 + 0.02 * Float(layer), 2.28 + Float(layer) * 0.055, back + 0.17), half: SIMD3(0.14, 0.025, 0.1),
                        color: spines[(layer * 3 + 1) % spines.count], dice: &dice)
        }
        scroll(SIMD3(2.1, 2.28, back + 0.16), along: x)

        // Shelves of potions on the back wall, left of the window, over a chest.
        for height: Float in [1.2, 1.65, 2.1] {
            mesh.addBox(center: SIMD3(-1.45, height, back + 0.11), half: SIMD3(0.6, 0.02, 0.11), color: darkWood, dice: &dice)
            for bracket: Float in [-1.95, -0.95] {
                mesh.addBox(center: SIMD3(bracket, height - 0.07, back + 0.06), half: SIMD3(0.015, 0.05, 0.06), color: iron, dice: &dice)
            }
            var at: Float = -1.95
            while at < -0.92 {
                let wide = 0.04 + 0.025 * abs(dice.roll())
                bottle(SIMD3(at, height + 0.02, back + 0.11), tall: 0.16 + 0.1 * abs(dice.roll()), wide: wide, color: potions[Int(abs(dice.roll()) * 4.99)], round: dice.roll() > 0)
                at += wide * 2 + 0.05 + 0.04 * abs(dice.roll())
            }
        }
        mesh.addCrate(center: SIMD3(-1.45, 0.24, back + 0.32), half: SIMD3(0.42, 0.24, 0.26), color: wood * 0.85, dice: &dice)
        mesh.addBox(center: SIMD3(-1.45, 0.3, back + 0.585), half: SIMD3(0.05, 0.06, 0.012), color: brass, dice: &dice)      // its lock
        scroll(SIMD3(-1.6, 0.52, back + 0.3), along: SIMD3(1, 0, 0.3))
        scroll(SIMD3(-1.35, 0.52, back + 0.38), along: SIMD3(1, 0, -0.2))

        // The desk under the window, and a stool.
        let desk = SIMD3<Float>(0.1, 0, -1.2), top: Float = 0.8
        mesh.addBox(center: desk + y * (top - 0.03), half: SIMD3(0.85, 0.03, 0.4), color: wood, dice: &dice)
        for (i, j) in [(Float(-1), Float(-1)), (1, -1), (-1, 1), (1, 1)] {
            mesh.addBox(center: desk + SIMD3(i * 0.77, (top - 0.06) / 2, j * 0.33), half: SIMD3(0.04, (top - 0.06) / 2, 0.04), color: darkWood, dice: &dice)
        }
        mesh.addBox(center: desk + SIMD3(0.5, top - 0.2, 0), half: SIMD3(0.25, 0.14, 0.34), color: wood * 0.9, dice: &dice)      // drawers
        for drawer: Float in [-0.06, 0.06] {
            mesh.addBox(center: desk + SIMD3(0.5, top - 0.2 + drawer, 0.345), half: SIMD3(0.03, 0.012, 0.012), color: brass, dice: &dice)
        }
        let stool = desk + SIMD3(-0.15, 0, 0.75)
        mesh.addLoft([ring(stool + y * 0.42, x * 0.17, z * 0.17, sides: 8), ring(stool + y * 0.47, x * 0.17, z * 0.17, sides: 8)], color: wood * 0.9, dice: &dice)
        for leg in 0..<3 {
            let out = SIMD3(cos(Float(leg) * 2.09 + 0.4), 0, sin(Float(leg) * 2.09 + 0.4)) * 0.12
            mesh.addLoft([ring(stool + out * 1.3, x * 0.02, z * 0.02, sides: 4), ring(stool + out + y * 0.42, x * 0.02, z * 0.02, sides: 4)], color: darkWood, dice: &dice)
        }
        // On the desk: an open book, its pages lifting from the spine; a quill
        // in an inkwell; a candle; a skull; a scroll half unrolled; two books.
        let book = desk + SIMD3(-0.15, top, 0.05)
        mesh.addBox(center: book + y * 0.012, half: SIMD3(0.24, 0.012, 0.16), color: SIMD3(0.40, 0.14, 0.14), dice: &dice)
        for side: Float in [-1, 1] {
            mesh.addSlab(center: book + SIMD3(side * 0.112, 0.045, 0), u: SIMD3(0.108, side * 0.012, 0), v: SIMD3(0, 0.02, 0), w: z * 0.15, color: paper, dice: &dice)
            for line in 0..<5 {       // lines of writing
                let low = book + SIMD3(side * 0.112, 0.067 + side * 0.0, -0.1 + Float(line) * 0.045)
                mesh.addFace([low + SIMD3(-0.075, -0.008 * side, 0), low + SIMD3(0.075, 0.008 * side, 0), low + SIMD3(0.075, 0.008 * side, 0.016), low + SIMD3(-0.075, -0.008 * side, 0.016)],
                             color: SIMD3(0.25, 0.20, 0.30), awayFrom: below)
            }
        }
        let ink = desk + SIMD3(0.3, top, 0.12)
        mesh.addLoft([ring(ink, x * 0.045, z * 0.045, sides: 7), ring(ink + y * 0.06, x * 0.035, z * 0.035, sides: 7)], color: iron * 1.6, dice: &dice)
        let nib = ink + y * 0.03, plume = ink + SIMD3(0.1, 0.36, -0.06)
        mesh.addLoft([ring(nib, x * 0.005, z * 0.005, sides: 3), ring(plume, x * 0.004, z * 0.004, sides: 3)], color: paper, dice: &dice)
        let barb = simd_normalize(simd_cross(plume - nib, SIMD3(0.3, 0, 1)))
        mesh.addFin([simd_mix(nib, plume, SIMD3(repeating: 0.35)), simd_mix(nib, plume, SIMD3(repeating: 0.5)) + barb * 0.045, plume + barb * 0.03, plume + (plume - nib) * 0.06,
                     plume - barb * 0.03, simd_mix(nib, plume, SIMD3(repeating: 0.5)) - barb * 0.045], color: SIMD3(0.90, 0.90, 0.95))
        let candle = desk + SIMD3(-0.6, top, -0.15)
        mesh.addLoft([ring(candle, x * 0.07, z * 0.07, sides: 8), ring(candle + y * 0.02, x * 0.07, z * 0.07, sides: 8)], color: brass, dice: &dice)
        mesh.addLoft([ring(candle + y * 0.02, x * 0.025, z * 0.025, sides: 6), ring(candle + y * 0.24, x * 0.022, z * 0.022, sides: 6)], color: paper, dice: &dice)
        let wick = candle + y * 0.245
        let candleLight = mesh.addFlame(root: wick, tall: 0.09, wide: 0.02, color: SIMD3(1.0, 0.72, 0.28), dice: &dice, skin: rigid(flameBone))
        mesh.addSkull(at: desk + SIMD3(0.62, top, -0.2), facing: simd_normalize(SIMD3(-0.3, 0, 1)), size: 0.08, color: paper, dice: &dice)
        mesh.addFace([desk + SIMD3(0.1, top + 0.004, -0.33), desk + SIMD3(0.42, top + 0.004, -0.3), desk + SIMD3(0.4, top + 0.004, -0.08), desk + SIMD3(0.08, top + 0.004, -0.11)],
                     color: paper, awayFrom: below)
        scroll(desk + SIMD3(0.42, top + 0.03, -0.19), along: SIMD3(-0.08, 0, 1), long: 0.26)
        mesh.addBox(center: desk + SIMD3(-0.55, top + 0.025, 0.22), half: SIMD3(0.12, 0.025, 0.09), color: spines[1], dice: &dice)
        mesh.addBox(center: desk + SIMD3(-0.56, top + 0.07, 0.21), half: SIMD3(0.1, 0.02, 0.08), color: spines[2], dice: &dice)
        // A tall jar of scrolls beside the desk.
        let jar = SIMD3<Float>(-0.95, 0, -1.45)
        mesh.addLoft([ring(jar, x * 0.12, z * 0.12, sides: 8), ring(jar + y * 0.25, x * 0.16, z * 0.16, sides: 8), ring(jar + y * 0.45, x * 0.12, z * 0.12, sides: 8)],
                     color: SIMD3(0.30, 0.42, 0.50), dice: &dice)
        for (lean, turn) in [(Float(0.1), Float(0.3)), (0.16, 2.2), (0.12, 4.1), (0.05, 5.3)] {
            scroll(jar + SIMD3(cos(turn) * 0.05, 0.5, sin(turn) * 0.05), along: SIMD3(cos(turn) * lean, 1, sin(turn) * lean), long: 0.5)
        }

        // The cauldron by the left wall: an iron pot on three feet, a brew that glows, a ladle.
        let pot = SIMD3<Float>(-1.75, 0, 1.45)
        mesh.smoothing = 1.0
        mesh.addLoft([ring(pot + y * 0.1, x * 0.16, z * 0.16, sides: 10), ring(pot + y * 0.22, x * 0.33, z * 0.33, sides: 10), ring(pot + y * 0.42, x * 0.36, z * 0.36, sides: 10),
                      ring(pot + y * 0.56, x * 0.29, z * 0.29, sides: 10)], color: iron * 1.4, variation: 0.1, dice: &dice)
        mesh.smoothing = 0
        mesh.addHoop(center: pot + y * 0.57, u: x * 0.31, v: z * 0.31, thick: 0.025, color: iron * 1.7, dice: &dice)
        for leg in 0..<3 {
            let out = SIMD3(cos(Float(leg) * 2.09 + 0.5), 0, sin(Float(leg) * 2.09 + 0.5))
            mesh.addLoft([ring(pot + out * 0.3, x * 0.02, z * 0.02, sides: 4), ring(pot + out * 0.2 + y * 0.2, x * 0.035, z * 0.035, sides: 4)], color: iron * 1.4, dice: &dice)
        }
        let brew = SIMD3<Float>(0.35, 1.0, 0.45)
        mesh.glow = 1
        mesh.addFace(ring(pot + y * 0.575, x * 0.28, z * 0.28, sides: 10), color: brew, awayFrom: below)
        for (i, j, size) in [(Float(0.1), Float(0.05), Float(0.045)), (-0.12, 0.1, 0.03), (0.02, -0.14, 0.035)] {      // bubbles
            mesh.addBlob(center: pot + SIMD3(i, 0.58, j), radii: SIMD3(size, size * 0.7, size), color: brew * 1.1, detail: 0, dice: &dice)
        }
        mesh.glow = 0
        mesh.addLoft([ring(pot + SIMD3(0.12, 0.56, -0.1), x * 0.012, z * 0.012, sides: 4), ring(pot + SIMD3(0.42, 0.85, -0.3), x * 0.012, z * 0.012, sides: 4)], color: wood, dice: &dice)
        // Above it, a banner with the stars on, and a shelf of jars.
        mesh.addBox(center: SIMD3(left + 0.04, 2.95, 1.35), half: SIMD3(0.02, 0.02, 0.45), color: darkWood, dice: &dice)
        mesh.addBanner(top: SIMD3(left + 0.045, 2.93, 1.35), side: z, wide: 0.75, drop: 1.1, color: SIMD3(0.20, 0.18, 0.48))
        mesh.glow = 0.5
        for (i, j) in [(Float(-0.2), Float(0.5)), (0.15, 0.6), (0.05, 0.85), (-0.12, 0.95), (0.22, 0.45)] {
            mesh.addFace(ring(SIMD3(left + 0.052, 2.93 - j, 1.35 + i), y * 0.03, z * 0.03, sides: 4), color: brass * 1.2, awayFrom: SIMD3(left - 10, 2, 1.35))
        }
        mesh.glow = 0
        mesh.addBox(center: SIMD3(left + 0.11, 1.5, 1.35), half: SIMD3(0.11, 0.02, 0.45), color: darkWood, dice: &dice)
        for (index, at) in [Float(1.0), 1.22, 1.45, 1.68].enumerated() {
            bottle(SIMD3(left + 0.11, 1.52, at), tall: 0.2 + 0.03 * Float(index % 2), wide: 0.06, color: potions[(index * 2 + 1) % potions.count], round: index % 2 == 0)
        }

        // A raven on a perch.
        let perch = SIMD3<Float>(2.1, 0, -0.75), dark = SIMD3<Float>(0.10, 0.10, 0.15)
        mesh.addLoft([ring(perch, x * 0.16, z * 0.16, sides: 8), ring(perch + y * 0.05, x * 0.05, z * 0.05, sides: 8), ring(perch + y * 1.45, x * 0.025, z * 0.025, sides: 8)],
                     color: darkWood, dice: &dice)
        mesh.addBox(center: perch + y * 1.46, half: SIMD3(0.02, 0.02, 0.24), color: darkWood, dice: &dice)
        let bird = perch + SIMD3(0, 1.6, 0.08)
        mesh.smoothing = 1.1
        mesh.addBlob(center: bird, radii: SIMD3(0.13, 0.11, 0.085), color: dark, detail: 1, jitter: 0.05, dice: &dice)
        mesh.addBlob(center: bird + SIMD3(-0.1, 0.12, 0), radii: SIMD3(0.065, 0.06, 0.055), color: dark * 1.15, detail: 1, jitter: 0.04, dice: &dice)
        mesh.smoothing = 0
        mesh.addLoft([ring(bird + SIMD3(-0.15, 0.115, 0), y * 0.022, z * 0.02, sides: 4), ring(bird + SIMD3(-0.25, 0.09, 0), .zero, .zero, sides: 4)], color: SIMD3(0.25, 0.24, 0.26), caps: false, dice: &dice)
        mesh.addSlab(center: bird + SIMD3(0.19, -0.07, 0), u: SIMD3(0.1, -0.05, 0), v: SIMD3(0.006, 0.012, 0), w: z * 0.045, color: dark * 0.9, dice: &dice)   // tail
        for side: Float in [-1, 1] {
            mesh.addBox(center: bird + SIMD3(0, -0.11, side * 0.03), half: SIMD3(0.008, 0.03, 0.008), color: SIMD3(0.30, 0.28, 0.26), dice: &dice)   // legs
            mesh.glow = 1
            mesh.addBox(center: bird + SIMD3(-0.135, 0.14, side * 0.04), half: SIMD3(0.01, 0.01, 0.008), color: SIMD3(1.0, 0.85, 0.3), dice: &dice)   // eyes
            mesh.glow = 0
        }

        // The orrery: a brass stand, a ring of the heavens round a glowing
        // sun, and three planets on arms, each arm on a bone of its own.
        let stand = SIMD3<Float>(1.55, 0, 0.65), sun = stand + y * 1.3
        mesh.addLoft([ring(stand, x * 0.26, z * 0.26, sides: 8), ring(stand + y * 0.06, x * 0.22, z * 0.22, sides: 8), ring(stand + y * 0.12, x * 0.05, z * 0.05, sides: 8),
                      ring(stand + y * 0.86, x * 0.04, z * 0.04, sides: 8)], color: darkWood, dice: &dice)
        mesh.addLoft([ring(stand + y * 0.86, x * 0.3, z * 0.3, sides: 12), ring(stand + y * 0.9, x * 0.3, z * 0.3, sides: 12)], color: wood, dice: &dice)
        mesh.addLoft([ring(stand + y * 0.9, x * 0.06, z * 0.06, sides: 6), ring(stand + y * 0.96, x * 0.018, z * 0.018, sides: 6), ring(sun, x * 0.018, z * 0.018, sides: 6)],
                     color: brass, dice: &dice)
        mesh.addHoop(center: sun, u: x * 0.5, v: simd_normalize(SIMD3(0, 0.35, 1)) * 0.5, thick: 0.014, color: brass, dice: &dice)
        mesh.addHoop(center: sun, u: simd_normalize(SIMD3(1, 0.9, 0)) * 0.5, v: z * 0.5, thick: 0.012, color: brass * 0.9, dice: &dice)
        for foot: Float in [-1, 1] {      // what holds the rings up
            mesh.addLoft([ring(stand + SIMD3(foot * 0.2, 0.9, 0), x * 0.012, z * 0.012, sides: 4), ring(sun + SIMD3(foot * 0.5, 0, 0), x * 0.012, z * 0.012, sides: 4)], color: brass * 0.9, dice: &dice)
        }
        mesh.glow = 1
        mesh.smoothing = 1.1
        mesh.addBlob(center: sun, radii: SIMD3(repeating: 0.085), color: SIMD3(1.0, 0.82, 0.35), detail: 1, jitter: 0.03, dice: &dice)
        mesh.glow = 0
        let planets: [(reach: Float, lift: Float, size: Float, color: SIMD3<Float>, speed: Float, start: Float)] = [
            (0.19, 0.0, 0.03, SIMD3(0.80, 0.45, 0.30), 1.5, 0.4), (0.31, -0.04, 0.045, SIMD3(0.25, 0.55, 0.85), 0.9, 2.6), (0.42, -0.08, 0.06, SIMD3(0.85, 0.70, 0.45), 0.5, 4.4)]
        for (index, planet) in planets.enumerated() {
            let out = SIMD3(cos(planet.start), 0, sin(planet.start)), skin = rigid(planetBone + index)
            let hub = sun + y * (planet.lift - 0.1), at = sun + out * planet.reach + y * planet.lift
            mesh.smoothing = 0
            mesh.addLoft([ring(hub, y * 0.007, simd_cross(y, out) * 0.007, sides: 4), ring(hub + out * planet.reach, y * 0.007, simd_cross(y, out) * 0.007, sides: 4)],
                         color: brass, dice: &dice, skin: skin)
            mesh.addBox(center: (hub + out * planet.reach + at) / 2, half: SIMD3(0.006, 0.05, 0.006), color: brass, dice: &dice, skin: skin)
            mesh.smoothing = 1.1
            mesh.addBlob(center: at, radii: SIMD3(repeating: planet.size), color: planet.color, detail: 1, jitter: 0.03, dice: &dice, skin: skin)
        }
        mesh.smoothing = 0

        // The orb on its stand: three balls, one inside another, each a
        // colour and each on a bone, so that whichever is swollen shows.
        let pedestal = SIMD3<Float>(-0.75, 0, 0.85), orb = pedestal + y * 1.2, orbRadius: Float = 0.17
        mesh.addBox(center: pedestal + y * 0.05, half: SIMD3(0.2, 0.05, 0.2), color: stone * 1.1, dice: &dice)
        mesh.smoothing = 1.0
        mesh.addLoft([ring(pedestal + y * 0.1, x * 0.13, z * 0.13, sides: 8), ring(pedestal + y * 0.5, x * 0.08, z * 0.08, sides: 8), ring(pedestal + y * 0.9, x * 0.1, z * 0.1, sides: 8)],
                     color: stone * 1.1, dice: &dice)
        mesh.smoothing = 0
        mesh.addLoft([ring(pedestal + y * 0.9, x * 0.17, z * 0.17, sides: 8), ring(pedestal + y * 0.95, x * 0.17, z * 0.17, sides: 8)], color: stone * 1.2, dice: &dice)
        for claw in 0..<4 {       // brass claws that hold it
            let out = SIMD3(cos(Float(claw) * .pi / 2 + 0.6), 0, sin(Float(claw) * .pi / 2 + 0.6))
            mesh.addLoft([ring(pedestal + y * 0.95 + out * 0.08, x * 0.016, z * 0.016, sides: 4), ring(orb + out * (orbRadius + 0.02) - y * 0.08, x * 0.014, z * 0.014, sides: 4),
                          ring(orb + out * (orbRadius - 0.02) + y * 0.05, .zero, .zero, sides: 4)], color: brass, dice: &dice)
        }
        let orbColors: [SIMD3<Float>] = [SIMD3(0.35, 0.90, 1.0), SIMD3(0.66, 0.42, 1.0), SIMD3(1.0, 0.42, 0.80)]
        func swell(_ index: Int, _ phase: Float) -> Float { 1 + 0.1 * cos(phase - Float(index) * 2 * .pi / 3) }
        mesh.glow = 1
        mesh.smoothing = 1.1
        for (index, color) in orbColors.enumerated() {
            mesh.addBlob(center: orb, radii: SIMD3(repeating: orbRadius * swell(index, 0)), color: color, detail: 2, jitter: 0.05, dice: &dice, skin: rigid(orbBone + index))
        }
        mesh.glow = 0
        mesh.smoothing = 0

        var model = BoundModel(mesh: mesh, spacing: LowPoly.spacing)
        model.framing = (SIMD3(0, 1.3, 0), 3.5)         // the room, not the board behind it
        model.doubleSided = true        // the panes, the banner and the quill are seen from both sides
        let cauldronLight = pot + y * 0.75
        var demo = DemoModel(name: "study", model: model, isAnimated: true, pose: { time in
            var bones = [simd_float4x4](repeating: matrix_identity_float4x4, count: 8)
            guard let time else { return bones }
            bones[flameBone] = Flame.bone(root: wick, time: time)
            for (index, planet) in planets.enumerated() {
                bones[planetBone + index] = .turn(-planet.speed * time, about: y, through: sun)
            }
            // The orb's colours swell in turn.
            let phase = time * 0.6
            for index in 0..<3 {
                let size = swell(index, phase) / swell(index, 0)
                bones[orbBone + index] = .translation(orb) * .turn(time * 0.3 * Float(index + 1), about: y, through: .zero) * .scale(SIMD3(repeating: size)) * .translation(-orb)
            }
            return bones
        })
        demo.lamps = { time in
            // The orb's light is the colour that shows, passing smoothly from one to the next.
            let phase = (time ?? 0) * 0.6
            var glow = SIMD3<Float>.zero, total: Float = 0
            for (index, color) in orbColors.enumerated() {
                let weight = exp(5 * cos(phase - Float(index) * 2 * .pi / 3))
                glow += color * weight
                total += weight
            }
            return [Lamp(kind: .point, position: orb, color: glow / total * 2.0, range: 4.2, absolute: true),
                    Flame.lamp(at: candleLight + SIMD3(0, 0.05, 0), color: SIMD3(1.0, 0.72, 0.4), strength: 1.2, range: 2.2, time: time),
                    Lamp(kind: .point, position: cauldronLight, color: brew * 0.5, range: 1.6, absolute: true)]
        }
        return demo
    }
}

/// Points along a pointed arch from one springer to the other, by way of its
/// apex: two arcs, each struck from a centre `sharp` of the span along from
/// its own springer (0.5 would be a round arch). `2 * steps + 1` points.
fileprivate func pointedArc(from: SIMD3<Float>, to: SIMD3<Float>, sharp: Float = 0.75, steps: Int = 6) -> [SIMD3<Float>] {
    let span = simd_length(to - from), along = (to - from) / span
    return (0...(2 * steps)).map { index in
        let reach = span * Float(index) / Float(2 * steps)
        return from + along * reach + SIMD3(0, pointedHeight(reach, span: span, sharp: sharp), 0)
    }
}

/// How high such an arch stands above its springing line, `reach` along its span.
fileprivate func pointedHeight(_ reach: Float, span: Float, sharp: Float = 0.75) -> Float {
    let radius = sharp * span, offset = min(reach, span - reach)
    let across = radius - max(offset, 0)
    return sqrt(max(radius * radius - across * across, 0))
}

fileprivate extension SkinnedMesh {
    /// A box that need not lie along the axes: `u`, `v` and `w` are its half-edges.
    mutating func addSlab(center: SIMD3<Float>, u: SIMD3<Float>, v: SIMD3<Float>, w: SIMD3<Float>, color: SIMD3<Float>, dice: inout Dice, skin: Skin = rigid(0)) {
        let face = { (c: SIMD3<Float>) in [c - u - w, c + u - w, c + u + w, c - u + w] }
        addLoft([face(center - v), face(center + v)], color: color, dice: &dice, skin: skin)
    }

    /// The stones of an arch along `points`: `wide` is half its depth, `thick` how far the stones stand above the curve.
    mutating func addArch(_ points: [SIMD3<Float>], wide: SIMD3<Float>, thick: Float, color: SIMD3<Float>, dice: inout Dice) {
        let middle = points.count / 2
        var rings: [[SIMD3<Float>]] = []
        for (index, point) in points.enumerated() {
            // Each stone stands square to the curve; at the apex, straight up.
            var out = SIMD3<Float>(0, 1, 0)
            if index != middle {
                let tangent = simd_normalize(points[min(index + 1, points.count - 1)] - points[max(index - 1, 0)])
                out = simd_normalize(simd_cross(wide, tangent))
                if out.y < 0 { out = -out }
            }
            rings.append([point - wide, point + wide, point + wide + out * thick, point - wide + out * thick])
        }
        addLoft(rings, color: color, variation: 0.1, dice: &dice)
    }

    /// A hoop of thin square rod: `u` and `v` are its radii.
    mutating func addHoop(center: SIMD3<Float>, u: SIMD3<Float>, v: SIMD3<Float>, thick: Float, color: SIMD3<Float>, sides: Int = 20, dice: inout Dice) {
        let axis = simd_normalize(simd_cross(u, v))
        let rings = (0...sides).map { side -> [SIMD3<Float>] in
            let angle = Float(side % sides) / Float(sides) * 2 * .pi
            let at = center + u * cos(angle) + v * sin(angle)
            return ring(at, simd_normalize(at - center) * thick, axis * thick, sides: 4)
        }
        addLoft(rings, color: color, caps: false, dice: &dice)
    }

    /// A skull resting on `at`, looking along `facing`: a cranium, a jaw, dark sockets.
    mutating func addSkull(at: SIMD3<Float>, facing: SIMD3<Float>, size: Float, color: SIMD3<Float>, dice: inout Dice) {
        let up = SIMD3<Float>(0, 1, 0), side = simd_normalize(simd_cross(up, facing))
        let centre = at + up * size * 1.05
        let before = smoothing
        smoothing = 1.1
        addBlob(center: centre, radii: SIMD3(repeating: size), color: color, detail: 1, jitter: 0.04, dice: &dice)
        smoothing = before
        addSlab(center: centre + facing * size * 0.5 - up * size * 0.78, u: side * size * 0.5, v: up * size * 0.27, w: facing * size * 0.42, color: color * 0.92, dice: &dice)
        let hollow = SIMD3<Float>(0.05, 0.04, 0.04)
        for eye: Float in [-1, 1] {
            addSlab(center: centre + facing * size * 0.84 + side * eye * size * 0.4 + up * size * 0.02, u: side * size * 0.24, v: up * size * 0.22,
                    w: facing * size * 0.13, color: hollow, dice: &dice)
        }
        addSlab(center: centre + facing * size * 0.9 - up * size * 0.36, u: side * size * 0.1, v: up * size * 0.13, w: facing * size * 0.08, color: hollow, dice: &dice)
    }
}
