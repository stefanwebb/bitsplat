import Foundation
import simd

/// The switchable parts of the pixel-art look. They sit on top of the
/// ordinary renderer: with every one off, nothing here runs.
struct PixelArtOptions: Equatable {
    /// Screen pixels per art pixel, 1 to 16. Above 1 the scene is drawn on a
    /// grid that much coarser and enlarged without smoothing, which is what
    /// makes pixels visible at all; it also divides the rasteriser's work by
    /// the square of the size.
    var pixelSize = 1
    /// Tie the pixels to the model instead of the screen: the scene is
    /// always `pixelsAcross` art pixels across, however near the camera is,
    /// so zooming in makes its pixels bigger instead of giving it more of
    /// them, as with a sprite. Turned on without a number, it takes the
    /// number the scene has at that moment.
    var tiedToModel = false
    var pixelsAcross: Float?
    /// How many times as wide as tall an art pixel is. 2 gives the
    /// double-wide pixels of the 160 x 200 pictures of 16-colour adventure
    /// games: the scene is drawn through a projection that much coarser
    /// across, so everything keeps its shape, in fewer, wider pixels.
    var pixelAspect: Float = 1
    /// The picture is this many art pixels high, whatever the size of the
    /// window, as a screen of 200 lines is: the pixel size follows the
    /// window, the largest whole number of screen pixels that shows them
    /// all (so a window whose height is not a multiple shows a few lines
    /// more). Nil for off.
    var pixelsHigh: Int?
    /// Draw each splat as a flat disc with a crisp rim instead of a soft
    /// blob, at full opacity however small it is.
    var hardEdges = false
    /// Coverage edges: hard-edged splats whose alpha ramps smoothly from a
    /// sixth to a quarter of the Gaussian's height, instead of a crisp rim.
    var coverageEdges = false
    /// No blending: the nearest splat that is at least half opaque at a
    /// pixel is that pixel's colour, whole. For opaque models. The reorder
    /// window has nothing to reorder with this on.
    var ownerTakesAll = false
    /// With winner takes all: the winner is the splat whose surface is
    /// nearest along the pixel's own ray, not the one whose centre is
    /// nearest. Where discs overlap, the boundary between them then stays
    /// put in the scene instead of moving as the camera turns.
    var depthTest = false
    /// Top-k blending, 0 for off or 2 to 4: each pixel blends only its k
    /// nearest surfaces, ordered along the pixel's own ray, in place of
    /// winner takes all (which it overrides). Overlapping splats cross-fade
    /// where they meet instead of one cutting the other off.
    var topK = 0
    /// Draw each splat as a rectangle along its own axes instead of an
    /// ellipse; a round splat becomes a square that is square to the screen.
    var squareSplats: Bool {
        get { splatShape != .circle }
        set { splatShape = newValue ? .square : .circle }
    }
    /// The outline every splat is drawn with, along its own axes and as
    /// wide as its ellipse: `circle` is the ordinary ellipse.
    var splatShape = SplatShape.circle

    enum SplatShape: String, CaseIterable {
        case circle, square, diamond, hexagon, triangle, star, cross
        var code: UInt32 { UInt32(SplatShape.allCases.firstIndex(of: self)!) }
    }
    /// Colour ramps: the model's colours are reduced to `rampColors` base
    /// colours, each with `rampSteps` shades from dark to light, and every
    /// splat is drawn in a shade of its base colour's ramp. With lighting
    /// on, the light picks the shade, which gives flat bands that follow
    /// the light; with it off, the shade nearest the splat's own colour.
    var ramps = false
    var rampColors = 8
    var rampSteps = 4
    /// Hue shift along each ramp, in degrees at its ends: shadows turn
    /// towards blue-violet and lights towards yellow, as pixel artists
    /// paint them, instead of only getting darker and lighter. 0 for none.
    var hueShift: Float = 20
    /// Outlines, one art pixel wide: along silhouettes and wherever a nearer
    /// surface stands in front of a farther one, in a much darker shade of
    /// the surface's own colour.
    var outlines = false
    /// Also mark creases, where a surface turns sharply, in a slightly
    /// darker shade. Good on smooth forms; busy on grass and fur.
    var creases = false
    /// Part lines: where the surface folds or steps (the depth bends), a
    /// line one art pixel wide, lighter on the side facing up and left and
    /// darker on the other, as pixel artists draw the joins between parts.
    var partLines = false
    /// Pin the scene to the art grid: the image is drawn with the scene's
    /// centre on a whole art pixel, so that panning the camera moves the
    /// picture by whole pixels instead of making its edges crawl, and the
    /// enlarged image is then slid by the leftover part of a pixel so that
    /// the movement on screen is still smooth.
    var snap = false
    /// With `snap` under a perspective camera: put the picture on the grid by
    /// moving the eye sideways, not by shifting the image, so that it holds
    /// still at every depth between whole-pixel steps of a pan.
    var eyeSnap = true
    /// Put every splat's centre on the centre of the art pixel it falls in.
    var snapSplats = false
    /// Put each of a scene's rigid parts (`BoundModel.rigidParts`) where it
    /// belongs to the nearest whole art pixel, so that a thing drifting
    /// slowly holds still and then moves a pixel all at once, instead of its
    /// edges crawling.
    var snapObjects = false
    /// Turn each rigid part in steps of about one art pixel at its rim.
    var snapTurns = false
    /// Enlarge the art grid onto the screen with art pixels flat inside and
    /// blended over one screen pixel at their borders, instead of each
    /// screen pixel taking the one art pixel its centre falls in. Sliding
    /// the picture by part of an art pixel, as `snap` does, then moves it
    /// smoothly, where otherwise its pixels change width as they go. Nil
    /// leaves it to the pipeline: on for the deferred one, off otherwise.
    var smoothPixels: Bool?
    /// Snap every pixel to the nearest colour of a small palette.
    var palette = Palette.none
    /// How many colours the palette drawn from the model has.
    var paletteSize = 16
    /// Hysteresis on the palette: a pixel keeps the palette colour that bit
    /// of the scene had in the last frame while that colour is still nearly
    /// as close as the nearest, so pixels on the boundary between two
    /// colours do not flicker as the picture moves.
    var hysteresis = false
    /// Surface history: each pixel looks for its own bit of surface in the
    /// last frame, by carrying its point in the scene back through the
    /// camera's and its object's movement, and keeps the palette colour it
    /// had there, while that is still nearly as close as the nearest. Only
    /// if the same object is there at the same depth: what the camera's
    /// movement uncovers starts afresh. It follows turns and moving objects,
    /// where `hysteresis` follows only pans.
    var surfaceHistory = false
    /// Floyd-Steinberg error diffusion to the palette instead of a pattern.
    var errorDiffusion = false
    /// Pair dithering: every 50% checkerboard of two palette entries is a colour of its own, matched at the
    /// two entries' midpoint, so that each pair can be asked for by colour (`PaletteBuilder.pairColor`).
    var ditherPairs = false
    /// Fill pinholes: a pixel that shows nothing, or something far behind,
    /// between two neighbours on one surface takes the nearer one's colour.
    var fillHoles = false
    /// Clean up stray pixels: before the palette (so that dithering is left
    /// alone), a lone pixel clearly unlike all four neighbours, three of
    /// which look alike, takes their colour.
    var cleanPixels = false
    /// Draw the scene at twice the art grid's resolution and resolve each
    /// art pixel from its four samples: averaged inside a surface, and at
    /// its edges, with a palette, by a vote among the covered samples'
    /// palette colours, with an ink tone where half is covered.
    var supersample = false
    /// Ordered dithering, 0 to 1: a colour between two palette entries
    /// becomes a 4 x 4 pattern of both. At 1 every in-between colour is
    /// mixed in proportion; lower values mix only those near the midpoint,
    /// for larger flat areas; 0 turns it off.
    var dither: Float = 0.5
    /// The pattern dithering thresholds by: the 4 x 4 ordered pattern, or
    /// blue noise, evenly spread dots with no grid to them.
    var ditherPattern = DitherPattern.bayer
    /// What the pattern is fixed to: the screen (laid out from the scene's
    /// anchor), a lattice in the world, a lattice in each object, or a plane
    /// facing the camera that turns only in steps of 45 degrees. Fixed to
    /// the scene, the pattern stays on surfaces as the camera moves.
    var ditherSpace = DitherSpace.screen
    /// How closeness to a palette colour is measured: in OKLab
    /// (`perceptual`), in weighted rgb, by lightness alone (`brightness`),
    /// by lightness and colourfulness whatever the hue (`chroma`), or with
    /// hue counting for more than lightness (`hue`).
    var paletteMatch = PaletteMatch.perceptual

    enum PaletteMatch: String, CaseIterable {
        case perceptual, rgb, brightness, chroma, hue
        var code: UInt32 { UInt32(PaletteMatch.allCases.firstIndex(of: self)!) }
    }

    enum DitherPattern: String, CaseIterable {
        case bayer, blue, checker, diagonal, halftone, engraving, stipple
        var code: UInt32 { UInt32(DitherPattern.allCases.firstIndex(of: self)!) }
    }

    enum DitherSpace: String, CaseIterable {
        case screen, world, object, view
        var code: UInt32 { UInt32(DitherSpace.allCases.firstIndex(of: self)!) }
    }

    enum Palette: String, CaseIterable {
        case none
        case model          // drawn from the model's own colours
        case pico8, sweetie16, gameboy
        case hercules       // the Hercules card's two: black and the green of its monitor's phosphor
        case herculesAmber = "hercules-amber"    // the same on an amber monitor
        case cga            // the four colours of the CGA's 320 x 200 mode in its best-known set: black, cyan, magenta and white, at high intensity
        case ega            // the 16 colours of the IBM EGA and CGA
        case ega64          // all 64 colours an EGA card can show: four levels of each of red, green and blue
        case u7             // the 256 colours of Ultima VII by day; its moods are the game's own palettes
        case vga            // the 256 colours a VGA card starts with in mode 13h

        /// The fixed palettes, as sRGB hex.
        var hex: [UInt32]? {
            switch self {
            case .none, .model: return nil
            case .pico8: return [0x000000, 0x1D2B53, 0x7E2553, 0x008751, 0xAB5236, 0x5F574F, 0xC2C3C7, 0xFFF1E8,
                                 0xFF004D, 0xFFA300, 0xFFEC27, 0x00E436, 0x29ADFF, 0x83769C, 0xFF77A8, 0xFFCCAA]
            case .sweetie16: return [0x1A1C2C, 0x5D275D, 0xB13E53, 0xEF7D57, 0xFFCD75, 0xA7F070, 0x38B764, 0x257179,
                                     0x29366F, 0x3B5DC9, 0x41A6F6, 0x73EFF7, 0xF4F4F4, 0x94B0C2, 0x566C86, 0x333C57]
            case .gameboy: return [0x0F380F, 0x306230, 0x8BAC0F, 0x9BBC0F]
            case .hercules: return [0x000000, 0x33FF33]
            case .herculesAmber: return [0x000000, 0xFFB000]
            case .cga: return [0x000000, 0x55FFFF, 0xFF55FF, 0xFFFFFF]
            case .ega: return Palette.egaColors
            case .ega64: return Palette.ega64Colors
            case .u7: return Ultima7.day
            case .vga: return Palette.vgaColors
            }
        }

        /// For a palette that has palettes of its own for the moods: what its
        /// entries show under one, entry for entry.
        func hex(under mood: Mood) -> [UInt32]? {
            guard self == .u7 else { return nil }
            switch mood {
            case .day: return Ultima7.day
            case .twilight: return Ultima7.dusk
            case .night: return Ultima7.night
            case .rain: return Ultima7.overcast
            case .snow: return Ultima7.fog
            }
        }

        private static let egaColors: [UInt32] = [0x000000, 0x0000AA, 0x00AA00, 0x00AAAA, 0xAA0000, 0xAA00AA, 0xAA5500, 0xAAAAAA,
                                                  0x555555, 0x5555FF, 0x55FF55, 0x55FFFF, 0xFF5555, 0xFF55FF, 0xFFFF55, 0xFFFFFF]

        /// The EGA's whole gamut: two bits a channel, so levels 0x00, 0x55, 0xAA and 0xFF.
        private static let ega64Colors: [UInt32] = (0..<64).map { (index: UInt32) in
            (index >> 4 & 3) * 0x55 << 16 | (index >> 2 & 3) * 0x55 << 8 | (index & 3) * 0x55
        }

        /// The VGA's default palette is made by rule: the 16 EGA colours, 16
        /// greys, then 24 hues around the colour wheel at three saturations
        /// and three brightnesses. (Its last 8 entries are black, and some
        /// colours occur twice; each is listed once here, 244 in all.)
        private static let vgaColors: [UInt32] = {
            // Levels are the card's own 6-bit ones.
            let greys: [UInt32] = [0, 5, 8, 11, 14, 17, 20, 24, 28, 32, 36, 40, 45, 50, 56, 63]
            // From the dimmest to the brightest channel of a hue, in five
            // steps: full, medium and low saturation, for each brightness.
            let ranges: [[UInt32]] = [[0, 16, 31, 47, 63], [31, 39, 47, 55, 63], [45, 49, 54, 58, 63],
                                      [0, 7, 14, 21, 28], [14, 17, 21, 24, 28], [20, 22, 24, 26, 28],
                                      [0, 4, 8, 12, 16], [8, 10, 12, 14, 16], [11, 12, 13, 15, 16]]
            // Blue, round through magenta, red, yellow, green and cyan: which
            // step of the range each channel takes.
            var wheel: [(Int, Int, Int)] = []
            for step in 0..<4 { wheel.append((step, 0, 4)) }
            for step in 0..<4 { wheel.append((4, 0, 4 - step)) }
            for step in 0..<4 { wheel.append((4, step, 0)) }
            for step in 0..<4 { wheel.append((4 - step, 4, 0)) }
            for step in 0..<4 { wheel.append((0, 4, step)) }
            for step in 0..<4 { wheel.append((0, 4 - step, 4)) }
            func eight(_ six: UInt32) -> UInt32 { six << 2 | six >> 4 }
            var colors = egaColors
            colors += greys.map { eight($0) << 16 | eight($0) << 8 | eight($0) }
            for range in ranges {
                colors += wheel.map { eight(range[$0.0]) << 16 | eight(range[$0.1]) << 8 | eight(range[$0.2]) }
            }
            var seen = Set<UInt32>()
            return colors.filter { seen.insert($0).inserted }
        }()
    }

    /// The palette shifted for a time of day or the weather, the way games
    /// drawn in 256 colours did it (Ultima VII among them): the picture keeps
    /// its palette entries, and the colours those entries stand for change.
    /// Every pixel is still matched against the daytime palette, so nothing
    /// in the picture moves or re-dithers; it only changes colour. Needs a
    /// palette, and works with any of them.
    var mood = Mood.day
    /// Palette cycling: `cycle.length` entries from `cycle.start` (counted
    /// in the palette's order, from 0) show each other's colours in turn,
    /// `cycle.rate` steps a second, as 256-colour games animated water and
    /// fire. Nil for none.
    var cycle: PaletteCycle?

    struct PaletteCycle: Equatable {
        var start: Int
        var length: Int
        var rate: Float
    }

    enum Mood: String, CaseIterable {
        case day, twilight, night, rain, snow

        /// What a daytime palette colour becomes, in display-space rgb.
        func shift(_ color: SIMD3<Float>) -> SIMD3<Float> {
            let grey = SIMD3<Float>(repeating: simd_dot(color, SIMD3(0.30, 0.59, 0.11)))
            func faded(_ amount: Float) -> SIMD3<Float> { simd_mix(color, grey, SIMD3(repeating: amount)) }
            let shifted: SIMD3<Float>
            switch self {
            case .day: return color
            // Low orange light, with violet filling the shadows.
            case .twilight: shifted = faded(0.15) * SIMD3(0.95, 0.66, 0.58) + SIMD3(0.07, 0.02, 0.11) * (1 - grey)
            // Dark, blue, and with little colour left.
            case .night: shifted = faded(0.55) * SIMD3(0.28, 0.36, 0.62) + SIMD3(0.01, 0.015, 0.04)
            // Overcast: dimmer, greyer, slightly cold.
            case .rain: shifted = faded(0.5) * SIMD3(0.58, 0.65, 0.72)
            // Everything paler and cooler, as under a white sky.
            case .snow: shifted = simd_mix(faded(0.35), SIMD3(0.90, 0.94, 1.0), SIMD3(repeating: 0.3))
            }
            return simd_clamp(shifted, .zero, SIMD3(repeating: 1))
        }
    }

    /// A set of options that go well together: a 4-pixel grid, hard-edged
    /// splats, each pixel a blend of its three nearest surfaces along its
    /// own ray, the Ultima VII palette, and both kinds of steadying. (Outlines are left
    /// off: `--outlines` or `O` adds them.)
    /// Winner takes all and the depth test are on underneath top-k, so
    /// turning top-k off (`I`) leaves a single depth-tested winner.
    static var preset: PixelArtOptions {
        var options = PixelArtOptions()
        options.pixelSize = 4
        options.hardEdges = true
        options.ownerTakesAll = true
        options.depthTest = true
        options.topK = 3
        options.palette = .u7
        options.snap = true
        options.snapObjects = true
        options.snapTurns = true
        options.hysteresis = true
        return options
    }

    /// Whether the image goes through the art grid (as opposed to straight
    /// into the target).
    var usesArtGrid: Bool { pixelSize > 1 || tiedToModel || stylises || supersample || pixelAspect != 1 || pixelsHigh != nil }

    /// Whether the image needs the pass that works on finished art pixels.
    var stylises: Bool { palette != .none || outlines || creases || partLines || fillHoles || cleanPixels }

    var summary: [String] {
        ["0  pixel-art preset",
         tiedToModel ? "Z X  model \(pixelsAcross.map { String(format: "%.0f", $0) } ?? "–") pixels across"
                     : pixelsHigh != nil ? "Z X  picture \(pixelsHigh!) pixels high\(pixelAspect == 1 ? "" : String(format: ", each %g times as wide", pixelAspect))"
                     : "Z X  pixel size \(pixelSize)\(pixelAspect == 1 ? "" : String(format: ", %g times as wide", pixelAspect))",
         "K  pixels tied to \(tiedToModel ? "the model" : "the screen")",
         "E  hard edges \(hardEdges ? "on" : "off")",
         "T  winner takes all \(ownerTakesAll ? "on" : "off")\(ownerTakesAll && topK > 0 ? " (top-k in charge)" : "")",
         "I  top-k blending \(topK == 0 ? "off" : "nearest \(topK)")",
         "J  depth test \(depthTest ? "on" : "off")\(depthTest && topK > 0 ? " (top-k in charge)" : depthTest && !ownerTakesAll ? " (needs winner takes all)" : "")",
         "Q  splat shape \(splatShape.rawValue)",
         "M  colour ramps \(ramps ? "\(rampColors) x \(rampSteps) shades" : "off")",
         "U  hue shift \(hueShift > 0 ? String(format: "%.0f°", hueShift) : "off")",
         "S  snap to grid \(snap ? "on" : "off")\(snapObjects ? snapTurns ? ", objects and their turning too" : ", objects too" : snapTurns ? ", objects' turning too" : "")",
         "O  outlines \(creases ? "and creases" : outlines ? "on" : "off")",
         "C  palette \(palette.rawValue)\(palette == .model ? ", \(paletteSize) colours" : "")",
         "D  dither \(dither > 0 ? String(format: "%.2f", dither) : "off")",
         "9  palette mood \(mood.rawValue)\(palette == .none && mood != .day ? " (needs a palette)" : "")",
         "Y  palette hysteresis \(hysteresis ? "on" : "off")"]
    }

    static let usage = "[--pixel-art] [--pixel-size N] [--pixels-across N] [--pixels-high N] [--pixel-aspect A] [--hard-edges] [--coverage-edges] [--winner-takes-all] [--depth-test] [--top-k 0|2|3|4] [--square-splats] [--splat-shape circle|square|diamond|hexagon|triangle|star|cross] [--ramps] [--ramp-colors N] [--ramp-steps N] [--hue-shift DEGREES] [--outlines] [--no-outlines] [--creases] [--part-lines] [--snap] [--no-snap] [--no-eye-snap] [--snap-splats] [--snap-objects] [--no-snap-objects] [--snap-turns] [--no-snap-turns] [--smooth-pixels] [--no-smooth-pixels] [--palette none|model|pico8|sweetie16|gameboy|hercules|hercules-amber|cga|ega|ega64|u7|vga] [--palette-size N] [--mood day|twilight|night|rain|snow] [--cycle START,LENGTH[,RATE]] [--dither AMOUNT] [--dither-pairs] [--no-dither-pairs] [--surface-history] [--error-diffusion] [--fill-holes] [--clean-pixels] [--supersample] [--no-supersample] [--dither-pattern bayer|blue|checker|diagonal|halftone|engraving|stipple] [--dither-space screen|world|object|view] [--palette-match perceptual|rgb|brightness|chroma|hue] [--hysteresis]"

    /// Bits added to RenderOptions.flags. Must match the FLAG_ constants in Shaders.metal.
    var flags: UInt32 { (hardEdges || coverageEdges ? 64 : 0) | (ownerTakesAll && topK == 0 ? 128 : 0) | (squareSplats ? 256 : 0) | (ramps ? 512 : 0) | (snapSplats ? 4096 : 0) }

    static let mostColors = 64      // must match PALETTE_MAX

    mutating func parse(_ flag: String, value: () -> String?) throws -> Bool {
        switch flag {
        case "--pixel-art": self = .preset       // options after it adjust the preset
        case "--pixel-size":
            guard let size = Int(value() ?? ""), (1...16).contains(size) else { throw LoadError("--pixel-size expects a number from 1 to 16") }
            pixelSize = size
        case "--pixels-across":
            guard let across = Float(value() ?? ""), (4...4096).contains(across) else {
                throw LoadError("--pixels-across expects a number of art pixels from 4 to 4096")
            }
            (tiedToModel, pixelsAcross) = (true, across)
        case "--pixels-high":
            guard let high = Int(value() ?? ""), (8...4096).contains(high) else { throw LoadError("--pixels-high expects a number of art pixels from 8 to 4096") }
            pixelsHigh = high
        case "--pixel-aspect":
            guard let aspect = Float(value() ?? ""), (0.25...4).contains(aspect) else { throw LoadError("--pixel-aspect expects a width over height from 0.25 to 4") }
            pixelAspect = aspect
        case "--hard-edges": hardEdges = true
        case "--coverage-edges": coverageEdges = true
        case "--winner-takes-all": ownerTakesAll = true
        case "--depth-test": (ownerTakesAll, depthTest) = (true, true)
        case "--top-k":
            guard let k = Int(value() ?? ""), k == 0 || (2...4).contains(k) else { throw LoadError("--top-k expects 2, 3 or 4, or 0 for off") }
            topK = k
        case "--square-splats": squareSplats = true
        case "--splat-shape":
            guard let choice = SplatShape(rawValue: value() ?? "") else {
                throw LoadError("--splat-shape expects one of: \(SplatShape.allCases.map(\.rawValue).joined(separator: ", "))")
            }
            splatShape = choice
        case "--ramps": ramps = true
        case "--ramp-colors":
            guard let n = Int(value() ?? ""), (1...32).contains(n) else { throw LoadError("--ramp-colors expects a number from 1 to 32") }
            rampColors = n
        case "--ramp-steps":
            guard let n = Int(value() ?? ""), (2...8).contains(n) else { throw LoadError("--ramp-steps expects a number from 2 to 8") }
            rampSteps = n
        case "--hue-shift":
            guard let degrees = Float(value() ?? ""), (0...90).contains(degrees) else { throw LoadError("--hue-shift expects 0 to 90 degrees") }
            hueShift = degrees
        case "--snap": snap = true
        case "--no-snap": snap = false         // the preset turns snapping on; this takes it off again
        case "--no-eye-snap": eyeSnap = false
        case "--snap-splats": snapSplats = true
        case "--snap-objects": snapObjects = true
        case "--no-snap-objects": snapObjects = false
        case "--snap-turns": snapTurns = true
        case "--no-snap-turns": snapTurns = false
        case "--smooth-pixels": smoothPixels = true
        case "--no-smooth-pixels": smoothPixels = false
        case "--outlines": outlines = true
        case "--no-outlines": (outlines, creases) = (false, false)
        case "--creases": (outlines, creases) = (true, true)
        case "--part-lines": partLines = true
        case "--palette":
            guard let choice = Palette(rawValue: value() ?? "") else {
                throw LoadError("--palette expects one of: \(Palette.allCases.map(\.rawValue).joined(separator: ", "))")
            }
            palette = choice
        case "--palette-size":
            guard let size = Int(value() ?? ""), (2...PixelArtOptions.mostColors).contains(size) else {
                throw LoadError("--palette-size expects a number from 2 to \(PixelArtOptions.mostColors)")
            }
            paletteSize = size
        case "--mood":
            guard let choice = Mood(rawValue: value() ?? "") else {
                throw LoadError("--mood expects one of: \(Mood.allCases.map(\.rawValue).joined(separator: ", "))")
            }
            mood = choice
        case "--hysteresis": hysteresis = true
        case "--cycle":
            let numbers = (value() ?? "").split(separator: ",").compactMap { Float($0) }
            guard numbers.count == 2 || numbers.count == 3, numbers[0] >= 0, numbers[1] >= 2 else { throw LoadError("--cycle expects START,LENGTH[,RATE]") }
            cycle = PaletteCycle(start: Int(numbers[0]), length: Int(numbers[1]), rate: numbers.count == 3 ? numbers[2] : 8)
        case "--surface-history": surfaceHistory = true
        case "--error-diffusion": errorDiffusion = true
        case "--dither-pairs": ditherPairs = true
        case "--no-dither-pairs": ditherPairs = false
        case "--fill-holes": fillHoles = true
        case "--clean-pixels": cleanPixels = true
        case "--supersample": supersample = true
        case "--no-supersample": supersample = false   // for a scene whose defaults ask for it
        case "--dither-pattern":
            guard let choice = DitherPattern(rawValue: value() ?? "") else {
                throw LoadError("--dither-pattern expects one of: \(DitherPattern.allCases.map(\.rawValue).joined(separator: ", "))")
            }
            ditherPattern = choice
        case "--palette-match":
            guard let choice = PaletteMatch(rawValue: value() ?? "") else {
                throw LoadError("--palette-match expects one of: \(PaletteMatch.allCases.map(\.rawValue).joined(separator: ", "))")
            }
            paletteMatch = choice
        case "--dither-space":
            guard let choice = DitherSpace(rawValue: value() ?? "") else { throw LoadError("--dither-space expects screen, world, object or view") }
            ditherSpace = choice
        case "--dither":
            guard let amount = Float(value() ?? ""), (0...1).contains(amount) else { throw LoadError("--dither expects an amount from 0 to 1") }
            dither = amount
        default: return false
        }
        return true
    }

    mutating func handleKey(_ key: String) -> Bool {
        switch key {
        case "0": self = self == PixelArtOptions() ? .preset : PixelArtOptions()
        // Tied to the model, the same keys make the model finer or coarser.
        case "z":
            if tiedToModel { pixelsAcross = pixelsAcross.map { min($0 * 1.25, 4096) } }
            else if let high = pixelsHigh { pixelsHigh = min(high * 5 / 4, 4096) }
            else { pixelSize = max(1, pixelSize - 1) }
        case "x":
            if tiedToModel { pixelsAcross = pixelsAcross.map { max($0 / 1.25, 4) } }
            else if let high = pixelsHigh { pixelsHigh = max(high * 4 / 5, 8) }
            else { pixelSize = min(16, pixelSize + 1) }
        case "k": (tiedToModel, pixelsAcross) = (!tiedToModel, nil)
        case "e": hardEdges.toggle()
        case "t": ownerTakesAll.toggle()
        case "j": depthTest.toggle()
        case "i": topK = topK == 0 ? 2 : topK == 4 ? 0 : topK + 1
        case "q": squareSplats.toggle()
        case "m": ramps.toggle()
        // Off; the camera; and moving objects; and their turning.
        case "s": (snap, snapObjects, snapTurns) = !snap ? (true, false, false) : !snapObjects ? (true, true, false) : !snapTurns ? (true, true, true) : (false, false, false)
        case "o": (outlines, creases) = creases ? (false, false) : outlines ? (true, true) : (true, false)
        case "u": hueShift = hueShift > 0 ? 0 : 20
        case "c": palette = Palette.allCases[(Palette.allCases.firstIndex(of: palette)! + 1) % Palette.allCases.count]
        case "9": mood = Mood.allCases[(Mood.allCases.firstIndex(of: mood)! + 1) % Mood.allCases.count]
        case "d": dither = dither > 0 ? 0 : 0.5
        case "y": hysteresis.toggle()
        default: return false
        }
        return true
    }
}

/// Must match `Present` in Shaders.metal: how the art grid maps onto the target.
struct PresentUniforms {
    var targetSize: SIMD2<Float>
    var artSize: SIMD2<Float>
    var shift: SIMD2<Float>         // art pixels the image is slid by, for sub-pixel camera moves
    var pixelSize: Float            // target pixels per art pixel, down
    var aspect: Float = 1           // how many times as wide as tall an art pixel is
}

/// Must match `PresentSky` in Effects.metal.
struct PresentSkyUniforms {
    var viewToWorld: simd_float4x4
    var targetSize: SIMD2<Float>
    var artSize: SIMD2<Float>
    var shift: SIMD2<Float>
    var pixelSize: Float
    var focal: Float
    var aspect: Float = 1
    var pad: (Float, Float, Float) = (0, 0, 0)
}

/// Must match `PresentText` in Effects.metal.
struct PresentTextUniforms {
    var targetSize: SIMD2<Float>
    var artSize: SIMD2<Float>
    var shift: SIMD2<Float>
    var pixelSize: Float
    var cell: Float
    var aspect: Float = 1
    var pad: Float = 0
}

/// Must match `Stylise` in Shaders.metal.
struct StyliseUniforms {
    var size: SIMD2<UInt32>
    var paletteCount: UInt32
    var dither: Float
    var chromaWeight: Float = 1     // how much colourfulness counts when matching, against lightness
    var lightnessScale: Float = 1   // lightness is put through scale * L + offset before matching
    var lightnessOffset: Float = 0
    var outlines: UInt32 = 0        // bit 0: draw outlines; bit 1: draw creases; bit 2: last frame's palette choices are usable
    var anchor: SIMD2<Int32> = .zero    // the art pixel a fixed point of the scene is pinned to
    var history: SIMD2<Int32> = .zero   // how far that pixel has moved since last frame
    var background: SIMD4<Float> = .zero    // what shows where nothing is drawn
    var horizon: Float = .infinity          // nothing farther off than this is outlined
    var ditherPattern: UInt32 = 0
    var ditherSpace: UInt32 = 0
    var cell: Float = 1                     // the pattern's cell in world, object and view space, in world units
    var focal: Float = 1                    // the art grid's focal length, and the shift it was drawn with
    var shift: SIMD2<Float> = .zero
    var viewToWorld = matrix_identity_float4x4
    var viewToSnapped = matrix_identity_float4x4
    var match: UInt32 = 0
    var previousFocal: Float = 0            // how the last frame was drawn, for surface history
    var previousSize: SIMD2<Float> = .zero
    var previousShift: SIMD2<Float> = .zero
    var cycleStart: UInt32 = 0
    var cycleLength: UInt32 = 0
    var cycleShift: UInt32 = 0
    var stretch: Float = 1          // the grid's horizontal focal length over `focal`
    var ortho: Float = 0            // orthographic projection: the depth points are projected as if at
    var pairs: UInt32 = 0          // pair dithering
    var padB: Float = 0, padC: Float = 0
}

/// Must match `Resolve` in Effects.metal.
struct ResolveUniforms {
    var size: SIMD2<UInt32>
    var paletteCount: UInt32
    var match: UInt32
    var chromaWeight: Float
    var lightnessScale: Float
    var lightnessOffset: Float
    var pad: Float = 0
    var background: SIMD4<Float>
}

/// Colour in OKLab, where distances match how different colours look.
enum OKLab {
    /// From display-space (sRGB-encoded) rgb, 0 to 1.
    static func from(srgb: SIMD3<Float>) -> SIMD3<Float> {
        func linear(_ c: Float) -> Float { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let c = SIMD3(linear(srgb.x), linear(srgb.y), linear(srgb.z))
        let l = cbrt(0.4122214708 * c.x + 0.5363325363 * c.y + 0.0514459929 * c.z)
        let m = cbrt(0.2119034982 * c.x + 0.6806995451 * c.y + 0.1073969566 * c.z)
        let s = cbrt(0.0883024619 * c.x + 0.2817188376 * c.y + 0.6299787005 * c.z)
        return SIMD3(0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                     1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                     0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)
    }

    static func toSRGB(_ lab: SIMD3<Float>) -> SIMD3<Float> {
        let l = pow(lab.x + 0.3963377774 * lab.y + 0.2158037573 * lab.z, 3)
        let m = pow(lab.x - 0.1055613458 * lab.y - 0.0638541728 * lab.z, 3)
        let s = pow(lab.x - 0.0894841775 * lab.y - 1.2914855480 * lab.z, 3)
        let c = SIMD3(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
                      -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
                      -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)
        func encoded(_ v: Float) -> Float {
            let x = min(max(v, 0), 1)
            return x <= 0.0031308 ? x * 12.92 : 1.055 * pow(x, 1 / 2.4) - 0.055
        }
        return SIMD3(encoded(c.x), encoded(c.y), encoded(c.z))
    }
}

enum PaletteBuilder {
    static func colors(hex: [UInt32]) -> [SIMD3<Float>] {
        hex.map { SIMD3(Float(($0 >> 16) & 255), Float(($0 >> 8) & 255), Float($0 & 255)) / 255 }
    }

    /// The colour to give a surface that pair dithering (`--dither-pairs`) is to draw as a 50% checkerboard of
    /// palette entries `a` and `b`, in display space: their midpoint in OKLab. It is exact for the perceptual and
    /// hue matches, whose match spaces are OKLab scaled. `pairColor(a, a)` is `a`.
    static func pairColor(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> {
        simd_clamp(OKLab.toSRGB((OKLab.from(srgb: a) + OKLab.from(srgb: b)) / 2), SIMD3(repeating: 0), SIMD3(repeating: 1))
    }

    /// A palette of `count` colours that represents a set of colours well:
    /// k-means in OKLab, started from colours spread as far apart as
    /// possible so that small but distinct accents get an entry. The same
    /// input always gives the same palette.
    static func fit(_ samples: [SIMD3<Float>], count: Int) -> [SIMD3<Float>] {
        guard !samples.isEmpty else { return [SIMD3(repeating: 0)] }
        let points = samples.map(OKLab.from(srgb:))
        var centres = [points[0]]
        var nearest = points.map { simd_distance_squared($0, centres[0]) }
        while centres.count < min(count, points.count) {
            guard let far = nearest.indices.max(by: { nearest[$0] < nearest[$1] }), nearest[far] > 1e-8 else { break }
            centres.append(points[far])
            for i in points.indices { nearest[i] = min(nearest[i], simd_distance_squared(points[i], centres.last!)) }
        }
        for _ in 0..<12 {
            var sums = [SIMD3<Float>](repeating: .zero, count: centres.count), members = [Float](repeating: 0, count: centres.count)
            for point in points {
                var best = 0, bestDistance = Float.infinity
                for (index, centre) in centres.enumerated() {
                    let distance = simd_distance_squared(point, centre)
                    if distance < bestDistance { bestDistance = distance; best = index }
                }
                sums[best] += point
                members[best] += 1
            }
            for index in centres.indices where members[index] > 0 { centres[index] = sums[index] / members[index] }
        }
        // Dark to light, so the palette reads as a ramp when listed.
        return centres.sorted { $0.x < $1.x }.map(OKLab.toSRGB)
    }
}

enum RampBuilder {
    /// A ramp of `steps` shades of a colour, dark to light, as display-space
    /// rgb. The colour itself sits near the top, as the shade a surface has
    /// in the light; lightness runs from well below it to a little above,
    /// and the extremes lose some colourfulness, as shadows and highlights do.
    ///
    /// With a hue shift, the shades below the colour turn towards a cool
    /// blue-violet and those above towards a warm yellow, by up to
    /// `hueShift` degrees at the ends of the ramp and never past the target;
    /// a colour with no hue of its own is tinted slightly instead.
    static func shades(of color: SIMD3<Float>, steps: Int, hueShift: Float = 0) -> [SIMD3<Float>] {
        let lab = OKLab.from(srgb: color)
        let baseChroma = simd_length(SIMD2(lab.y, lab.z)), baseHue = atan2(lab.z, lab.y)
        let cool: Float = 275 * .pi / 180, warm: Float = 100 * .pi / 180     // OKLab hue angles
        return (0..<steps).map { step in
            let along = (Float(step) + 0.5) / Float(steps) - 0.78      // where the base colour sits
            let lightness = min(max(lab.x + along * 0.6, 0.04), 0.98)
            var chroma = baseChroma * (1 - 0.35 * abs(along)), hue = baseHue
            if hueShift > 0 {
                // How far along the ramp this shade is from the colour, 0 to 1.
                let reach = min(abs(along) / (along < 0 ? 0.78 : 0.22), 1)
                let target = along < 0 ? cool : warm
                var turn = target - hue
                turn -= 2 * .pi * (turn / (2 * .pi)).rounded()            // the short way round
                let most = hueShift * .pi / 180 * reach
                hue += min(max(turn, -most), most)
                chroma = max(chroma, 0.02 * reach * hueShift / 20)       // greys pick up a tint
            }
            return OKLab.toSRGB(SIMD3(lightness, chroma * cos(hue), chroma * sin(hue)))
        }
    }
}
