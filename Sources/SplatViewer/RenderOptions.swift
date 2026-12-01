import Foundation
import simd

/// Renderer features that can be switched on and off, from the command line
/// or with keys in the viewer.
struct RenderOptions: Equatable {
    /// Scale each splat's opacity so the low-pass filter spreads its light
    /// instead of adding to it (the 2D filter of Mip-Splatting).
    var compensateOpacity = true
    /// Variance, in square pixels, of the low-pass filter added to every
    /// footprint. 0.3 is the classic value; 0.1 is crisper.
    var filterVariance: Float = 0.3
    /// List a splat only in the tiles its ellipse actually reaches, instead
    /// of every tile its bounding box touches. The image is the same. The
    /// GPU applies it only when splats span enough tiles for it to pay.
    var exactTileTest = true
    /// End a faint splat's footprint where its alpha falls below 1/255,
    /// instead of at the fixed `cutoff`.
    var opacityCutoff = true
    /// The r² at which every footprint ends at the latest. At 4 an opaque
    /// splat is cut where its alpha is still 4.7/255; 5.54 cuts it at 1/255,
    /// for softer edges and 38% more area.
    var cutoff: Float = 4
    /// The shape a soft splat falls off by: the Gaussian, or a polynomial in
    /// r² that reaches zero at its own edge (r² = 2 linear, 3 quadratic),
    /// holding as much in total and peaking at the same opacity. Hard-edged
    /// splats are unaffected.
    var kernel = Kernel.gaussian
    enum Kernel: String, CaseIterable { case gaussian, linear, quadratic }
    /// Shade each splat by its normal with one directional light. Off by
    /// default: models usually come with their shading painted in, and only
    /// flat splats have a meaningful normal.
    var lit = false
    /// The ambient level the pixel-art preset sets: high, so that shadowed
    /// faces keep their colour and stay near entries the palette has.
    static let presetAmbient: Float = 0.85
    /// With lighting, the share of light that reaches a surface facing away
    /// from the light: 0 leaves shadows black, 1 is no shading at all.
    var ambient: Float = 0.35
    /// Whether the ambient level was asked for (on the command line, or by
    /// a scene): then the pixel-art preset leaves it alone.
    var ambientGiven = false
    /// The colour of the sun's light.
    var sunColor = SIMD3<Float>(1, 1, 1)
    /// A lighter backdrop behind the scene, so that a model's dark parts
    /// stand out from it.
    var lightBackdrop = false
    /// The colour of the scene's own sky, if it has one (the viewer sets
    /// this from the demo), and whether to show it in place of the backdrop.
    var sky: SIMD3<Float>?
    /// How far off the scene's horizon begins, if it has one (the viewer
    /// sets this): pixel-art outlines are not drawn on anything farther,
    /// so a sea meets the sky without a line between them.
    var horizon: Float?
    var showSky = true
    var background: SIMD4<Float> {
        if let sky, showSky { return SIMD4(sky, 1) }
        return lightBackdrop ? SIMD4(0.20, 0.23, 0.29, 1) : SIMD4(0.07, 0.08, 0.10, 1)
    }
    /// What the image shows: the colours, or the depth or normal of the
    /// surface each pixel shows.
    var show = Show.color

    enum Show: UInt32, CaseIterable {
        case color, depth, normals, sortError, walk
    }

    /// Each pixel holds back four splats so that it can blend them in the
    /// exact order its own ray meets them, which reduces overlapping splats
    /// popping as the camera turns. Off, splats are blended in order of
    /// their centres, as sorted.
    var sortWindow = false
    /// Skip instances whose bounding sphere is entirely off screen, before
    /// any of their splats are looked at.
    var cullInstances = true
    /// On mesh-bound models that are closed surfaces, skip the splats that
    /// face away from the camera. Models loaded from files are unaffected:
    /// which way their splats' normals point is not defined.
    var cullBackFaces = true
    /// Skip splats that the previous frame shows to be hidden behind opaque
    /// surfaces. Off by default: the gain is modest, and now and then a
    /// splat that the camera's movement uncovers is missing for one frame.
    var occlusionCulling = false
    /// Keep the sun's shadow map and the bounce-light probes from frame to
    /// frame while the scene and the sun stay as they were: neither depends
    /// on the camera. Off, both are made again for every camera move.
    var cacheLightMaps = true
    /// Depth of field: the radius of the lens, and how far beyond what the
    /// camera looks at the depth in focus lies, both in scene radii. An
    /// aperture of 0 is a pinhole, with everything sharp.
    var depthOfField = DepthOfField()
    struct DepthOfField: Equatable {
        var aperture: Float = 0
        var focus: Float = 0
    }
    /// Shadows from the lamps: each of the first eight keeps a map of how
    /// far off the nearest splat is in every direction round it.
    var lampShadows = false
    /// Casters that stand still keep a shadow map of their own, which is
    /// copied each frame before the moving casters are stamped over it. Off,
    /// every caster is stamped again whenever anything in the scene moves.
    var shadowSplit = true
    /// When a mesh-bound model is posed, rebuild only the splats of the
    /// clusters whose bones have moved since the last pose. Off, every
    /// splat of the model is rebuilt whenever any bone moves.
    var partialRebuild = true
    /// The sun's shadow map is stamped from the level of detail whose splats
    /// are about a texel of the map apart, not from the finest.
    var shadowLOD = true
    /// Level of detail: draw each instance of a mesh-bound model with the
    /// coarsest of its levels whose splats are still no more than
    /// `lodPixels` apart on screen.
    var levelOfDetail = true
    var lodPixels: Float = 3
    /// On mesh-bound models, choose the level per cluster of nearby
    /// triangles by its own distance (and skip clusters out of view),
    /// instead of one level for the whole instance.
    var clusterLOD = true
    /// The most splats a frame may send to the cull pass: past it, every
    /// level choice is made coarser together until it fits. 0 for no limit.
    var splatBudget = 0
    /// On mesh-bound models, light each splat by the surface's direction at
    /// its own spot, blended across its triangle, instead of the triangle's
    /// one flat normal. Off, the mesh shows as facets.
    var smoothNormals = true
    /// On surfaces a model marks as having a sheen (water): mirror the
    /// backdrop at glancing angles and glint in the light. Works with
    /// lighting on or off.
    var sheen = true
    /// Bits in the depth sort's key, 16 or 24. 24 takes one more sorting
    /// pass and separates splats that are very close in depth.
    var depthBits = 16
    /// Sort by distance from the camera instead of depth along its axis.
    var radialSort = false
    /// Stable order: a splat keeps last frame's sort depth while its depth
    /// stays within this share of the scene's depth range of it. 0 for off.
    var stableOrder: Float = 0
    /// An orthographic camera: every ray runs parallel to the view axis, so
    /// nothing gets smaller with distance and parallel edges stay parallel,
    /// as in isometric pixel art. The picture is as large as a perspective
    /// camera at the same distance shows what it looks at.
    var orthographic = false
    /// Evaluate each splat as a 3D Gaussian at its densest along the
    /// pixel's own ray, instead of as its projected screen ellipse.
    var raySpace = false
    /// Add the higher spherical-harmonic bands a model file carries, for
    /// colour that changes with the direction it is seen from.
    var sphericalHarmonics = true
    /// Procedural motion, by the scene's clock: every splat twinkles,
    /// shimmers, glows, bobs, falls, rises, orbits, swells, writhes, bends
    /// in the wind, flutters or flaps, `motionAmount` of its model's radius
    /// at `motionSpeed` times the natural pace.
    var motion = Motion.none
    var motionAmount: Float = 0.05
    var motionSpeed: Float = 1
    /// Detail tiles: a 4 x 4 tile of marks (bricks, dots, stripes, checks,
    /// speckle, grain, scales or hatching, one per colour) laid on every
    /// splat along its own axes, lightening or darkening it by this much.
    /// 0 for none.
    var detailTiles: Float = 0
    /// Lamps besides the sun: point, spot and area lamps, placed in units of
    /// the scene's radius from its centre.
    var lamps: [Lamp] = []
    /// The scene's own lamps, set by the scene on show and moved by it as it
    /// is posed: a hearth, a lantern in a hand. They are in the model's
    /// space, and every instance of the model has them.
    var sceneLamps: [Lamp] = []
    /// The sun's strength with lighting on: 1 by day, 0 for a night lit
    /// only by the ambient level and the lamps.
    var sun: Float = 1
    /// Where the sun is: azimuth (degrees round from +z towards +x) and
    /// elevation; with a day length, the sun travels its track by the clock,
    /// rising, crossing the sky as high as the elevation, and setting.
    var sunPosition = SunPosition()

    struct SunPosition: Equatable {
        var set = false
        var azimuth: Float = 48
        var elevation: Float = 53
        var dayLength: Float = 0
    }
    /// How every surface reflects light; see Material.
    var material = Material()
    /// Shadows from the sun, through a shadow map the splats are stamped into.
    var shadows = false
    /// Subsurface scattering: sunlight through thin parts lights them from
    /// behind, fading to a third by `subsurfaceDepth` of the scene's radius.
    var subsurface: Float = 0
    var subsurfaceDepth: Float = 0.1
    /// Bounce light: light the scene's own surfaces send back, gathered into
    /// a grid of probes, added to every surface at this strength.
    var bounce: Float = 0

    enum Motion: String, CaseIterable {
        case none, twinkle, shimmer, glow, bob, fall, rise, orbit, swell, writhe, wind, flutter, flap
        var code: UInt32 { UInt32(Motion.allCases.firstIndex(of: self)!) }
    }
    /// Splats smaller than this many pixels on screen fade out, and are
    /// dropped below half of it. 0 for off.
    var minSplatPixels: Float = 0

    /// Which pipeline draws the frame, and the texel pipeline's settings; see TexelSplat.swift.
    var pipeline = Pipeline.tiles
    var texel = TexelOptions()
    /// The deferred pipeline's settings; see Deferred.swift.
    var deferred = DeferredOptions()
    /// Whether surfaces are shaded by the light: by the cull pass, splat by
    /// splat, or by the deferred pipeline, pixel by pixel.
    var shaded: Bool { lit || pipeline == .deferred || pipeline == .triangles }
    /// A second pipeline to draw the same view with, beside the first: the
    /// picture is then two halves, `pipeline`'s on the left and this one's
    /// on the right, each half the width (`--compare`).
    var compare: Pipeline?
    /// The pixel-art look; see PixelArt.swift.
    var pixel = PixelArtOptions()
    /// Effects on the drawn image; see Effects.swift.
    var effects = EffectOptions()

    /// Bit flags as the shaders read them. Must match the FLAG_ constants in Shaders.metal.
    var flags: UInt32 {
        (compensateOpacity ? 1 : 0) | (exactTileTest ? 2 : 0) | (kernel == .linear ? 262144 : kernel == .quadratic ? 524288 : 0) | (opacityCutoff ? 4 : 0) | (lit ? 8 : 0) | (sheen ? 1024 : 0) | (radialSort ? 8192 : 0) | (raySpace && !orthographic ? 16384 : 0) | (effects.sky.on ? 65536 : 0) | (pipeline == .deferred ? 1048576 : 0) | pixel.flags
    }

    /// One line per option, for the viewer's overlay.
    var summary: [String] {
        ["1  opacity compensation \(compensateOpacity ? "on" : "off")",
         "[ ]  filter \(String(format: "%.2f", filterVariance)) px²",
         "2  exact tile test \(exactTileTest ? "on" : "off")",
         "3  opacity-aware cut-off \(opacityCutoff ? "on" : "off")",
         "- =  cut-off r² \(String(format: "%.2f", cutoff))",
         "L  lighting \(pipeline == .deferred || pipeline == .triangles ? "per pixel (the \(pipeline.rawValue) pipeline's)" : lit ? "on" : "off")",
         ", .  ambient light \(String(format: "%.2f", ambient))\(shaded ? "" : " (needs lighting)")",
         "8  backdrop \(sky != nil && showSky ? "sky" : lightBackdrop ? "light" : "dark")",
         "V  view: \(show)",
         "W  reorder window \(sortWindow ? "on" : "off")",
         "\\  camera \(pipeline == .texels ? "perspective (the texel pipeline's)" : orthographic ? "orthographic" : "perspective")",
         "B  depth key \(depthBits) bits",
         "4  instance culling \(cullInstances ? "on" : "off")",
         "5  back-face culling \(cullBackFaces ? "on" : "off")",
         "6  occlusion culling \(occlusionCulling ? "on" : "off")",
         "N  smooth normals \(smoothNormals ? "on" : "off")",
         ";  sheen on water \(sheen ? "on" : "off")",
         "7  level of detail \(levelOfDetail ? "on, \(String(format: "%.1f", lodPixels)) px" : "off")",
         "`  pipeline: \(pipeline.rawValue)\(pipeline == .deferred || pipeline == .triangles ? " (light in \(deferred.bands == 0 ? "smooth shades" : "\(deferred.bands) steps"), lines \(deferred.edgeShade > 0 || deferred.edgeLight > 0 ? "on" : "off"))" : "")",
         "'  side by side \(compare.map { "on: \(pipeline.rawValue) left, \($0.rawValue) right" } ?? "off")"] + pixel.summary
    }

    /// Handles a command-line flag. Returns false if it is not a render option.
    mutating func parse(_ flag: String, value: () -> String?) throws -> Bool {
        // The preset is lit, softly, and seen through an orthographic camera;
        // --no-lit, --ambient or --perspective after it changes that.
        if flag == "--pixel-art" {
            lit = true
            orthographic = true
            if !ambientGiven { ambient = RenderOptions.presetAmbient }
        }
        if try pixel.parse(flag, value: value) { return true }
        if try effects.parse(flag, value: value) { return true }
        if try texel.parse(flag, value: value) { return true }
        if try deferred.parse(flag, value: value) { return true }
        switch flag {
        case "--pipeline":
            guard let choice = Pipeline(rawValue: value() ?? "") else {
                throw LoadError("--pipeline expects one of: \(Pipeline.allCases.map(\.rawValue).joined(separator: ", "))")
            }
            pipeline = choice
            // The deferred pipeline brings its look with it, as the preset does; what follows adjusts it.
            // The triangle pipeline is lit by the same pass, and takes the same look.
            if choice == .deferred || choice == .triangles { DeferredOptions.enter(&self) }
        case "--compare":
            guard let choice = Pipeline(rawValue: value() ?? "") else {
                throw LoadError("--compare expects one of: \(Pipeline.allCases.map(\.rawValue).joined(separator: ", "))")
            }
            compare = choice
        case "--no-compensation": compensateOpacity = false
        case "--no-tile-test": exactTileTest = false
        case "--no-opacity-cutoff": opacityCutoff = false
        case "--lit": lit = true
        case "--no-lit": lit = false
        case "--ambient":
            guard let v = Float(value() ?? ""), (0...1).contains(v) else { throw LoadError("--ambient expects a level from 0 to 1") }
            (ambient, ambientGiven) = (v, true)
        case "--sun-color":
            let numbers = (value() ?? "").split(separator: ",").compactMap { Float($0) }
            guard numbers.count == 3 else { throw LoadError("--sun-color expects R,G,B") }
            sunColor = SIMD3(numbers[0], numbers[1], numbers[2])
        case "--light-backdrop": lightBackdrop = true
        case "--no-sky": showSky = false
        case "--view":
            guard let name = value(), let choice = Show.allCases.first(where: { "\($0)" == name }) else {
                throw LoadError("--view expects one of: \(Show.allCases.map { "\($0)" }.joined(separator: ", "))")
            }
            show = choice
        case "--window": sortWindow = true
        case "--kernel":
            guard let name = value(), let choice = Kernel(rawValue: name) else {
                throw LoadError("--kernel expects one of: \(Kernel.allCases.map(\.rawValue).joined(separator: ", "))")
            }
            kernel = choice
        case "--no-instance-culling": cullInstances = false
        case "--no-backface-culling": cullBackFaces = false
        case "--occlusion-culling": occlusionCulling = true
        case "--no-light-cache": cacheLightMaps = false
        case "--no-shadow-lod": shadowLOD = false
        case "--rebuild-all": partialRebuild = false
        case "--no-shadow-split": shadowSplit = false
        case "--lamp-shadows": lampShadows = true
        case "--dof":
            let numbers = (value() ?? "").split(separator: ",").compactMap { Float($0) }
            guard numbers.count == 1 || numbers.count == 2, (0...1).contains(numbers[0]) else {
                throw LoadError("--dof expects APERTURE[,FOCUS]: the lens's radius from 0 to 1, and how far beyond the camera's target the focus lies, in scene radii")
            }
            depthOfField = DepthOfField(aperture: numbers[0], focus: numbers.count == 2 ? numbers[1] : 0)
        case "--no-lamp-shadows": lampShadows = false
        case "--flat-normals": smoothNormals = false
        case "--no-sheen": sheen = false
        case "--radial-sort": radialSort = true
        case "--stable-order":
            guard let v = Float(value() ?? ""), (0...0.1).contains(v) else { throw LoadError("--stable-order expects a share of the depth range from 0 to 0.1") }
            stableOrder = v
        case "--ray-space": raySpace = true
        case "--orthographic": orthographic = true
        case "--perspective": orthographic = false
        // Undoes the preset, for a demo, which starts out with it.
        case "--no-pixel-art":
            (pixel, orthographic) = (PixelArtOptions(), false)
            if !ambientGiven { ambient = RenderOptions().ambient }
        case "--no-sh": sphericalHarmonics = false
        case "--motion":
            guard let choice = Motion(rawValue: value() ?? "") else {
                throw LoadError("--motion expects one of: \(Motion.allCases.map(\.rawValue).joined(separator: ", "))")
            }
            motion = choice
        case "--motion-amount":
            guard let v = Float(value() ?? ""), (0...2).contains(v) else { throw LoadError("--motion-amount expects a share of the model's radius from 0 to 2") }
            motionAmount = v
        case "--lamp", "--spot", "--area":
            lamps.append(try Lamp.parse(kind: flag == "--lamp" ? .point : flag == "--spot" ? .spot : .area, value() ?? ""))
        case _ where try material.parse(flag, value: value): break
        case "--shadows": shadows = true
        case "--bounce":
            guard let v = Float(value() ?? ""), (0...4).contains(v) else { throw LoadError("--bounce expects a strength from 0 to 4") }
            bounce = v
        case "--subsurface":
            let numbers = (value() ?? "").split(separator: ",").compactMap { Float($0) }
            guard numbers.count == 1 || numbers.count == 2, (0...1).contains(numbers[0]) else { throw LoadError("--subsurface expects S[,DEPTH]") }
            subsurface = numbers[0]
            if numbers.count == 2 { subsurfaceDepth = max(numbers[1], 1e-4) }
        case "--sun-position":
            let numbers = (value() ?? "").split(separator: ",").compactMap { Float($0) }
            guard numbers.count == 2, (-90...90).contains(numbers[1]) else { throw LoadError("--sun-position expects AZIMUTH,ELEVATION in degrees") }
            sunPosition.set = true
            (sunPosition.azimuth, sunPosition.elevation) = (numbers[0], numbers[1])
        case "--day-length":
            guard let v = Float(value() ?? ""), v >= 0 else { throw LoadError("--day-length expects seconds") }
            sunPosition.dayLength = v
        case "--sun":
            guard let v = Float(value() ?? ""), (0...2).contains(v) else { throw LoadError("--sun expects a strength from 0 to 2") }
            sun = v
        case "--detail-tiles":
            guard let v = Float(value() ?? ""), (0...1).contains(v) else { throw LoadError("--detail-tiles expects a strength from 0 to 1") }
            detailTiles = v
        case "--motion-speed":
            guard let v = Float(value() ?? ""), (0...20).contains(v) else { throw LoadError("--motion-speed expects a factor from 0 to 20") }
            motionSpeed = v
        case "--min-splat-pixels":
            guard let v = Float(value() ?? ""), (0...64).contains(v) else { throw LoadError("--min-splat-pixels expects a size from 0 to 64 pixels") }
            minSplatPixels = v
        case "--no-lod": levelOfDetail = false
        case "--no-cluster-lod": clusterLOD = false
        case "--splat-budget":
            guard let v = value().flatMap({ Int($0) }), v >= 0 else { throw LoadError("--splat-budget expects a number of splats") }
            splatBudget = v
        case "--lod-pixels":
            guard let v = Float(value() ?? ""), (0.1...64).contains(v) else { throw LoadError("--lod-pixels expects a spacing between 0.1 and 64 pixels") }
            lodPixels = v
        case "--depth-bits":
            guard let bits = Int(value() ?? ""), bits == 16 || bits == 24 else { throw LoadError("--depth-bits expects 16 or 24") }
            depthBits = bits
        case "--cutoff":
            guard let v = Float(value() ?? ""), (1...9).contains(v) else {
                throw LoadError("--cutoff expects an r² between 1 and 9")
            }
            cutoff = v
        case "--filter":
            guard let v = Float(value() ?? ""), (0.05...2).contains(v) else {
                throw LoadError("--filter expects a variance between 0.05 and 2 square pixels")
            }
            filterVariance = v
        default: return false
        }
        return true
    }

    static let usage = "[--no-compensation] [--filter VARIANCE] [--no-tile-test] [--no-opacity-cutoff] [--cutoff R2] [--kernel gaussian|linear|quadratic] [--lit] [--no-lit] [--ambient LEVEL] [--light-backdrop] [--no-sky] [--view color|depth|normals|sortError|walk] [--window] [--depth-bits 16|24] [--no-instance-culling] [--no-backface-culling] [--occlusion-culling] [--no-light-cache] [--no-shadow-lod] [--rebuild-all] [--no-shadow-split] [--no-lod] [--lod-pixels SPACING] [--no-cluster-lod] [--splat-budget N] [--flat-normals] [--no-sheen] [--radial-sort] [--stable-order SHARE] [--ray-space] [--orthographic] [--perspective] [--no-pixel-art] [--no-sh] [--motion KIND] [--motion-amount A] [--motion-speed S] [--detail-tiles STRENGTH] [--sun STRENGTH] [--sun-color R,G,B] [--sun-position AZIMUTH,ELEVATION] [--day-length SECONDS] [--shadows] [--lamp-shadows] [--dof APERTURE[,FOCUS]] [--bounce S] [--subsurface S[,DEPTH]] \(Material.usage) [--lamp X,Y,Z[,R,G,B[,RANGE]]] [--spot X,Y,Z,TX,TY,TZ,ANGLE[,bars|leaves|dots|window]] [--area X,Y,Z,W,H[,R,G,B]] [--min-splat-pixels P] " + PixelArtOptions.usage + " " + EffectOptions.usage + " " + TexelOptions.usage + " " + DeferredOptions.usage

    /// Handles a key press in the viewer. Returns false if the key is not bound.
    mutating func handleKey(_ key: String) -> Bool {
        if pixel.handleKey(key) {
            if key == "0" {         // the preset's lighting and its camera go on and off with it
                lit = pixel != PixelArtOptions()
                orthographic = lit
                if !ambientGiven { ambient = lit ? RenderOptions.presetAmbient : RenderOptions().ambient }
            }
            return true
        }
        switch key {
        case "1": compensateOpacity.toggle()
        case "2": exactTileTest.toggle()
        case "3": opacityCutoff.toggle()
        case "l": lit.toggle()
        case ",": ambient = max(0, ((ambient - 0.05) * 20).rounded() / 20)
        case ".": ambient = min(1, ((ambient + 0.05) * 20).rounded() / 20)
        case "8":           // sky (if the scene has one), dark, light
            if sky != nil && showSky { (showSky, lightBackdrop) = (false, false) }
            else if !lightBackdrop { lightBackdrop = true }
            else { (showSky, lightBackdrop) = (true, false) }
        case "w": sortWindow.toggle()
        case "`":           // tiles, texels, deferred, triangles
            pipeline = Pipeline.allCases[(Pipeline.allCases.firstIndex(of: pipeline)! + 1) % Pipeline.allCases.count]
            if pipeline == .deferred || pipeline == .triangles { DeferredOptions.enter(&self) }
        case "'":           // side by side: splats against triangles
            compare = compare != nil ? nil : pipeline == .triangles ? .deferred : .triangles
        case "\\": orthographic.toggle()
        case "4": cullInstances.toggle()
        case "5": cullBackFaces.toggle()
        case "6": occlusionCulling.toggle()
        case "7": levelOfDetail.toggle()
        case "n": smoothNormals.toggle()
        case ";": sheen.toggle()
        case "b": depthBits = depthBits == 16 ? 24 : 16
        case "v": show = Show(rawValue: (show.rawValue + 1) % UInt32(Show.allCases.count))!
        case "-": cutoff = cutoff > 4.5 ? 4 : cutoff
        case "=": cutoff = cutoff < 4.5 ? 5.54 : cutoff
        case "[": filterVariance = max(0.1, filterVariance - 0.1)
        case "]": filterVariance = min(1.0, filterVariance + 0.1)
        default: return false
        }
        return true
    }
}
