import AppKit
import simd
import Metal
import UniformTypeIdentifiers

// Usage:
//   SplatViewer [model.ply|.splat|.spz|.glb]
//   SplatViewer model.ply --snapshot out.png [--size 960x720] [--zoom 0.25]   (headless render)
//   SplatViewer model.ply --verify-sort                         (check the GPU culling, depth sort and tile lists)
//   SplatViewer model.ply --benchmark [--size 1920x1440]        (GPU frame times at several zoom levels)
//   SplatViewer model.ply --profile                             (GPU time of each stage of a moving frame)
//   SplatViewer model.ply --verify-gbuffer                      (check the depth and normal output)
//   SplatViewer model.ply --walk-stats                          (measure how long the lists are that pixels walk)
//   SplatViewer model.ply --sort-error                          (measure the depth-order error left in the image)
//   SplatViewer model.ply --shimmer                             (measure how much a slow pan makes the picture crawl)
//   SplatViewer model.ply --popping                             (measure how unevenly a soft picture changes through a slow turn)
//   SplatViewer model.ply --flicker                             (measure pixels that flip colour and flip back in a slow turn)
// In place of a model file, --demo NAME shows a built-in generated model
// (see SceneContent.demos), and --show NAME a scene with a set of options (see Shows.swift).
// Any of these also takes render options; see RenderOptions.swift.

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("error: \(message)\n".utf8))
    exit(1)
}

var modelPath: String?
var snapshotPath: String?
var snapshotSize = (width: 960, height: 720)
var snapshotZoom: Float = 1         // camera distance multiplier; below 1 moves closer
var verifySort = false
var benchmark = false
var profile = false
var verifyGBuffer = false
var measureSortError = false
var measureWalks = false
var measureShimmer = false
var measureFlicker = false
var measurePopping = false
var gridSide = 1                    // show the model as a grid of this many instances a side
var spin = false                    // keep the instances turning
var demo: String?                   // a built-in animated model instead of a file
var poseTime: Float?                // the moment an animated model is posed for; nil is its rest pose
var orbitFrames = 0                 // frames of camera movement rendered before a snapshot's view is reached
var orbitStep: Float = 0.02         // radians the camera turns per such frame
var dofReference = 0                // lens samples a snapshot averages over, as the reference for --dof
var windowTitle: String?            // the window's title, in place of the app's name: for telling several apart
var windowPlace: [CGFloat]?         // where the window opens and how large: x, y from the screen's top left, width, height, in points
var animateFrames = 0               // frames of the scene's animation rendered before a snapshot's moment is reached
var printPairColors = false        // --pair-colors: list the colour to author for each pair, and stop
var snapshotYaw: Float?             // the snapshot camera's direction, in place of the default
var snapshotPitch: Float?
var snapshotTarget: SIMD3<Float>?   // what the camera looks at, in place of the scene's centre
var turnedTime: Float = 0           // how long the model has been turning (the viewer's P), in seconds: it sets its angle
var recordPath: String?             // a video to render, frame by frame, instead of opening a window
var recordSeconds: Double = 20
var recordHold: Double = 3          // seconds the camera stays put before it starts to turn
var recordTurn: Float = 0.1         // radians a second it then turns (the viewer's P turns the model at 0.8)
var recordAudio: String?            // a sound file to lay under it
var showDemoPending = false         // the next --demo is a show's own, and takes no preset
var showName: String?               // the show the arguments began with, for the window to step on from
var renderOptions = RenderOptions()
var arguments = CommandLine.arguments.dropFirst()
while let argument = arguments.popFirst() {
    switch argument {
    case "--snapshot":
        guard let path = arguments.popFirst() else { fail("--snapshot needs an output path") }
        snapshotPath = path
    case "--size":
        let parts = (arguments.popFirst() ?? "").split(separator: "x").compactMap { Int($0) }
        guard parts.count == 2, parts.allSatisfy({ (1...16384).contains($0) }) else { fail("--size expects WIDTHxHEIGHT") }
        snapshotSize = (parts[0], parts[1])
    case "--zoom":
        guard let zoom = Float(arguments.popFirst() ?? ""), zoom > 0 else { fail("--zoom expects a positive number") }
        snapshotZoom = zoom
    case "--verify-sort":
        verifySort = true
    case "--benchmark":
        benchmark = true
    case "--profile":
        profile = true
    case "--verify-gbuffer":
        verifyGBuffer = true
    case "--walk-stats":
        measureWalks = true
    case "--sort-error":
        measureSortError = true
    case "--shimmer":
        measureShimmer = true
    case "--flicker":
        measureFlicker = true
    case "--popping":
        measurePopping = true
    case "--grid":
        guard let side = Int(arguments.popFirst() ?? ""), (1...64).contains(side) else { fail("--grid expects a number from 1 to 64") }
        gridSide = side
    case "--spin":
        spin = true
    case "--show":
        // A show stands for its arguments; whatever follows it adjusts it.
        guard let name = arguments.popFirst(), let show = Show.named(name) else {
            fail("--show expects one of: \(Show.all.map(\.name).joined(separator: ", "))")
        }
        arguments = (show.arguments + arguments)[...]
        showName = name
        showDemoPending = true
    case "--shows":
        for show in Show.all { print("\(show.name.padding(toLength: 14, withPad: " ", startingAt: 0)) \(show.about)") }
        exit(0)
    case "--demo":
        guard let name = arguments.popFirst(), SceneContent.demos.contains(name) else {
            fail("--demo expects one of: \(SceneContent.demos.joined(separator: ", "))")
        }
        demo = name
        // A demo starts out in the pixel-art preset; then come the options its
        // scene asks for, then whatever follows. A show's demo does not: a show
        // is its own look, spelled out in full.
        let preset = showDemoPending ? [] : ["--pixel-art"]
        showDemoPending = false
        arguments = (preset + DemoModel.defaultArguments(for: name) + arguments)[...]
    case "--yaw":
        guard let angle = Float(arguments.popFirst() ?? "") else { fail("--yaw expects radians") }
        snapshotYaw = angle
    case "--pitch":
        guard let angle = Float(arguments.popFirst() ?? "") else { fail("--pitch expects radians") }
        snapshotPitch = angle
    case "--target":
        let numbers = (arguments.popFirst() ?? "").split(separator: ",").compactMap { Float($0) }
        guard numbers.count == 3 else { fail("--target expects X,Y,Z") }
        snapshotTarget = SIMD3(numbers[0], numbers[1], numbers[2])
    case "--fov":
        guard let degrees = Float(arguments.popFirst() ?? ""), (5...150).contains(degrees) else {
            fail("--fov expects a vertical field of view from 5 to 150 degrees")
        }
        Camera.fieldOfView = degrees * .pi / 180
    case "--lens-shift":
        let numbers = (arguments.popFirst() ?? "").split(separator: ",").compactMap { Float($0) }
        guard numbers.count == 2, numbers.allSatisfy({ abs($0) <= 2 }) else {
            fail("--lens-shift expects X,Y in picture heights, each from -2 to 2")
        }
        Camera.lensShift = SIMD2(numbers[0], numbers[1])
    case "--turned":
        guard let seconds = Float(arguments.popFirst() ?? "") else { fail("--turned expects seconds of turning") }
        turnedTime = seconds
    case "--orbit":
        guard let frames = Int(arguments.popFirst() ?? ""), (0...1000).contains(frames) else { fail("--orbit expects a number of frames") }
        orbitFrames = frames
    case "--animate":
        guard let frames = Int(arguments.popFirst() ?? ""), (0...1000).contains(frames) else { fail("--animate expects a number of frames") }
        animateFrames = frames
    case "--dof-reference":
        guard let samples = Int(arguments.popFirst() ?? ""), (1...4096).contains(samples) else { fail("--dof-reference expects a number of lens samples") }
        dofReference = samples
    case "--title":
        guard let title = arguments.popFirst() else { fail("--title needs the window's title") }
        windowTitle = title
    case "--place":
        let numbers = (arguments.popFirst() ?? "").split(separator: ",").compactMap { Double($0) }.map { CGFloat($0) }
        guard numbers.count == 4, numbers[2] >= 100, numbers[3] >= 100 else { fail("--place expects X,Y,WIDTH,HEIGHT in points, from the screen's top left") }
        windowPlace = numbers
    case "--orbit-step":
        guard let step = Float(arguments.popFirst() ?? "") else { fail("--orbit-step expects radians per frame") }
        orbitStep = step
    case "--record":
        guard let path = arguments.popFirst() else { fail("--record needs an output path") }
        recordPath = path
    case "--seconds":
        guard let seconds = Double(arguments.popFirst() ?? ""), (0.1...600).contains(seconds) else { fail("--seconds expects a length from 0.1 to 600") }
        recordSeconds = seconds
    case "--hold":
        guard let seconds = Double(arguments.popFirst() ?? ""), seconds >= 0 else { fail("--hold expects a number of seconds") }
        recordHold = seconds
    case "--turn":
        guard let rate = Float(arguments.popFirst() ?? "") else { fail("--turn expects radians a second") }
        recordTurn = rate
    case "--audio":
        guard let path = arguments.popFirst() else { fail("--audio needs a sound file") }
        recordAudio = path
    case "--time":
        guard let time = Float(arguments.popFirst() ?? "") else { fail("--time expects a number of seconds") }
        poseTime = time
    case "--pair-colors":
        printPairColors = true
    case "--spacing":
        guard let spacing = Float(arguments.popFirst() ?? ""), spacing > 0, spacing.isFinite else { fail("--spacing expects the distance between splats on a .glb mesh, in its units (metres from Blender)") }
        BoundModel.fileSpacing = spacing
    case "--mesh-splats":
        guard let count = Int(arguments.popFirst() ?? ""), (1_000...50_000_000).contains(count) else { fail("--mesh-splats expects a number of splats from 1000 to 50000000") }
        BoundModel.fileSplatBudget = count
    case "-h", "--help":
        print("usage: SplatViewer [model.ply|.splat|.spz|.glb] [--snapshot out.png [--size WxH] [--zoom Z] [--yaw RADIANS] [--pitch RADIANS] [--target X,Y,Z] [--turned SECONDS] [--fov DEGREES] [--lens-shift X,Y]] [--verify-sort] [--benchmark]")
        print("shows: [--show \(Show.all.map(\.name).joined(separator: "|"))] [--shows]   (a scene with the options that bring out a group of features)")
        print("scene: [--demo \(SceneContent.demos.joined(separator: "|")) [--time SECONDS]] [--grid N] [--spin]")
        print("mesh: [--mesh-splats N] [--spacing DISTANCE]   (a .glb's splats: how many at most, 2 million by default, spread by distance from NAME.camera.json if it is there; or this far apart everywhere, in the file's units)")
        print("snapshot: [--orbit FRAMES [--orbit-step RADIANS]] [--animate FRAMES]   (turn the camera into the view first; run the animation up to the moment first)")
        print("window: [--title TEXT] [--place X,Y,WIDTH,HEIGHT]   (its title, and where it opens: for several side by side)")
        print("video: --record out.mp4 [--size WxH] [--zoom Z] [--yaw RADIANS] [--pitch RADIANS] [--seconds S] [--hold S] [--turn RADIANS_PER_SECOND] [--audio FILE]   (needs ffmpeg)")
        print("render options: \(RenderOptions.usage)")
        exit(0)
    default:
        do {
            if try !renderOptions.parse(argument, value: { arguments.popFirst() }) {
                guard !argument.hasPrefix("--") else { fail("unknown option \(argument)") }
                modelPath = argument
            }
        } catch { fail(error.localizedDescription) }
    }
}

// The colour to author for each entry and each 50% pair of the chosen palette, for --dither-pairs.
if printPairColors {
    guard let hex = renderOptions.pixel.palette.hex else { fail("--pair-colors needs a fixed palette, such as --palette ega") }
    let colors = PaletteBuilder.colors(hex: hex)
    func code(_ c: SIMD3<Float>) -> String {
        let v = simd_clamp(c, SIMD3(repeating: 0), SIMD3(repeating: 1)) * 255 + 0.5
        return String(format: "%02x%02x%02x", Int(v.x), Int(v.y), Int(v.z))
    }
    print("entry a  entry b  author as")
    for a in colors.indices {
        for b in a..<colors.count {
            print(String(format: "%2d %@  %2d %@  %@", a, code(colors[a]), b, code(colors[b]), code(PaletteBuilder.pairColor(colors[a], colors[b]))))
        }
    }
    exit(0)
}

// Catch a mistyped path here, in the terminal, before any window opens.
if demo == nil, let modelPath {
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: modelPath, isDirectory: &isDirectory) else {
        fail("no such file: \(modelPath)")
    }
    guard !isDirectory.boolValue else { fail("\(modelPath) is a folder, not a model file") }
    guard FileManager.default.isReadableFile(atPath: modelPath) else { fail("cannot read \(modelPath)") }
}

guard let device = MTLCreateSystemDefaultDevice() else { fail("Metal is not available on this Mac") }
let renderer: Renderer
do { renderer = try Renderer(device: device) } catch { fail("\(error.localizedDescription)") }
renderer.options = renderOptions

/// Loads the model or builds the demo, and sets up the scene: one instance,
/// or a grid of them, posed for `poseTime` if the model is animated.
func loadScene(for mode: String) throws -> SceneContent {
    let content: SceneContent
    if let demo {
        content = try .demo(demo)
    } else if let modelPath {
        content = try .file(URL(fileURLWithPath: modelPath))
    } else {
        fail("\(mode) needs a model file or --demo")
    }
    try content.install(in: renderer, side: gridSide, turned: turnedTime)
    content.pose(in: renderer, time: poseTime)
    if !renderer.hasTriangles, renderer.options.pipeline == .triangles || renderer.options.compare == .triangles {
        fail("\(content.name) is a cloud of splats with no mesh under it, so the triangle pipeline has nothing to draw. It draws .glb files and the built-in demos other than opal and galaxy.")
    }
    return content
}

// MARK: Sort check

if verifySort {
    do {
        let cloud = try loadScene(for: "--verify-sort")
        var camera = Camera()
        camera.frame(center: renderer.sceneBounds().center, radius: renderer.sceneBounds().radius)
        var fewest = Int.max, most = 0, mostEntries = 0
        for step in 0..<12 {                // viewpoints around the model, moving closer
            camera.yaw = Float(step) * 0.8
            camera.pitch = Float(step % 3 - 1) * 0.6
            if step >= 4 { camera.distance *= 0.6 }
            guard let result = renderer.verify(camera: camera, width: snapshotSize.width, height: snapshotSize.height) else {
                fail("the check did not run")
            }
            if let failure = result.failure { fail("viewpoint \(step): \(failure)") }
            fewest = min(fewest, result.visible)
            most = max(most, result.visible)
            mostEntries = max(mostEntries, result.entries)
        }
        print("\(cloud.name): \(cloud.splatCount) splats, \(fewest)-\(most) visible, "
              + "up to \(mostEntries) tile entries; culling, depth order and tile lists are correct")
        exit(0)
    } catch {
        fail(error.localizedDescription)
    }
}

// MARK: G-buffer check

if verifyGBuffer {
    do {
        let cloud = try loadScene(for: "--verify-gbuffer")
        var camera = Camera()
        camera.frame(center: renderer.sceneBounds().center, radius: renderer.sceneBounds().radius)
        for step in 0..<8 {
            camera.yaw = Float(step) * 0.8
            camera.pitch = Float(step % 3 - 1) * 0.6
            if step >= 4 { camera.distance *= 0.7 }
            guard let result = renderer.verifyGBuffer(camera: camera, width: snapshotSize.width, height: snapshotSize.height) else {
                fail("the check did not run")
            }
            if let failure = result.failure { fail("viewpoint \(step): \(failure)") }
            print(String(format: "  viewpoint %d: %2.0f%% of pixels show a surface, depth %.3f to %.3f (camera %.3f from the centre)",
                         step, result.coverage * 100, result.depths.lowerBound, result.depths.upperBound, camera.distance))
        }
        print("\(cloud.name): depths and normals are consistent")
        exit(0)
    } catch {
        fail(error.localizedDescription)
    }
}

// MARK: Walk lengths

// How long the lists are that pixels actually walk, at the benchmark's zoom
// levels: whether a few blocks of pixels walk far longer lists than the rest,
// which is the case splitting dense tiles into chunks would help. A SIMD group
// (16 x 2 pixels of a 16 x 16 thread group) runs as long as its longest walk,
// and a thread group as long as its slowest SIMD group.
if measureWalks {
    do {
        let scene = try loadScene(for: "--walk-stats")
        let (width, height) = snapshotSize
        print("\(scene.name) at \(width)x\(height): list entries walked per pixel")
        print("  zoom   mean    p99     max   SIMD use   block mean  block max  beyond 256  heaviest blocks' share")
        for zoom: Float in [1, 0.5, 0.25, 0.1] {
            var camera = Camera()
            camera.frame(center: renderer.sceneBounds().center, radius: renderer.sceneBounds().radius)
            camera.distance *= zoom
            camera.yaw += 0.2
            guard let walked = renderer.walkLengths(camera: camera, width: width, height: height) else {
                fail("the measurement did not run")
            }
            let sorted = walked.sorted()
            let mean = walked.reduce(0.0) { $0 + Double($1) } / Double(walked.count)
            // Per SIMD group and per 16 x 16 block, the longest walk in it.
            let blocksX = (width + 15) / 16, blocksY = (height + 15) / 16
            var simdCost = 0.0
            var blockCost = [Double](repeating: 0, count: blocksX * blocksY)
            for by in 0..<blocksY {
                for bx in 0..<blocksX {
                    var slowest = 0.0
                    for row in stride(from: 0, to: min(16, height - by * 16), by: 2) {
                        var longest: Float = 0
                        for y in (by * 16 + row)..<min(by * 16 + row + 2, height) {
                            for x in (bx * 16)..<min(bx * 16 + 16, width) { longest = max(longest, walked[y * width + x]) }
                        }
                        simdCost += 32 * Double(longest)
                        slowest = max(slowest, Double(longest))
                    }
                    blockCost[by * blocksX + bx] = slowest
                }
            }
            let blockMean = blockCost.reduce(0, +) / Double(blockCost.count)
            let byCost = blockCost.sorted(by: >)
            let top = max(1, byCost.count / 100)
            let topShare = byCost.prefix(top).reduce(0, +) / max(blockCost.reduce(0, +), 1)
            // Of all the steps pixels take, the share past their 256th.
            let beyond = walked.reduce(0.0) { $0 + Double(max($1 - 256, 0)) } / max(walked.reduce(0.0) { $0 + Double($1) }, 1)
            print(String(format: "  %4.2fx  %5.1f  %6.0f  %6.0f   %5.1f%%   %9.1f  %9.0f   %8.1f%%   %5.1f%% of block time in the top 1%%",
                         zoom, mean, Double(sorted[sorted.count * 99 / 100]), Double(sorted.last ?? 0),
                         100 * walked.reduce(0.0) { $0 + Double($1) } / max(simdCost, 1), blockMean, byCost.first ?? 0, 100 * beyond, 100 * topShare))
        }
        exit(0)
    } catch {
        fail(error.localizedDescription)
    }
}

// MARK: Sort error

if measureSortError {
    do {
        let scene = try loadScene(for: "--sort-error")
        var camera = Camera()
        camera.frame(center: renderer.sceneBounds().center, radius: renderer.sceneBounds().radius)
        camera.distance *= snapshotZoom
        var mean = 0.0, affected = 0.0
        let views = 8
        for step in 0..<views {
            camera.yaw = Float(step) * 0.8
            camera.pitch = Float(step % 3 - 1) * 0.6
            guard let result = renderer.sortError(camera: camera, width: snapshotSize.width, height: snapshotSize.height) else {
                fail("the measurement did not run")
            }
            mean += result.mean / Double(views)
            affected += result.affected / Double(views)
        }
        print(String(format: "%@: window %@, %d-bit keys: mean depth-order error %.5f%% of the depth range, %.2f%% of pixels above 0.01%%",
                     scene.name, renderer.options.sortWindow ? "on" : "off", renderer.options.depthBits, mean * 100, affected * 100))
        exit(0)
    } catch {
        fail(error.localizedDescription)
    }
}

// MARK: Shimmer

// Pans the camera a fraction of an art pixel per frame and measures how much
// of the picture changes other than by moving. Each frame is compared with
// the one before, slid by the whole number of screen pixels the scene's
// centre moved; what still differs is edges crawling and pixels flickering.
if measureShimmer {
    do {
        let scene = try loadScene(for: "--shimmer")
        var camera = Camera()
        let framing = renderer.sceneBounds()
        camera.frame(center: framing.center, radius: framing.radius)
        camera.distance *= snapshotZoom
        let (width, height) = snapshotSize
        let step = Float(max(renderer.options.pixel.pixelSize, 1))
        func centreOnScreen() -> SIMD2<Float> {
            let v = camera.viewMatrix * SIMD4(framing.center, 1)
            let focal = Float(height) / (2 * tan(camera.fovY / 2))
            let shift = -camera.lensShift * Float(height)
            return SIMD2(Float(width) / 2 + focal * v.x / -v.z + shift.x, Float(height) / 2 - focal * v.y / -v.z - shift.y)
        }
        let background = (UInt8(renderer.options.background.z * 255), UInt8(renderer.options.background.y * 255), UInt8(renderer.options.background.x * 255))
        var previous: (pixels: [UInt8], centre: SIMD2<Float>)?
        var changed = 0.0, drawn = 0.0
        var heldChanged = 0.0, heldDrawn = 0.0      // the same, over the frames in which the picture did not step
        let frames = 40
        for frame in 0...frames {
            if scene.isAnimated { scene.pose(in: renderer, time: poseTime) }
            guard let pixels = renderer.snapshot(camera: camera, width: width, height: height) else { fail("render failed") }
            let centre = centreOnScreen()
            if let previous {
                let moved = SIMD2(Int((centre.x).rounded() - (previous.centre.x).rounded()), Int((centre.y).rounded() - (previous.centre.y).rounded()))
                let margin = 3 * Int(step) + 3
                // Rounding can put the picture a screen pixel either side of
                // where its centre says, so try the offsets around it and
                // keep the one that matches best.
                var best = (changed: Double.infinity, drawn: 0.0)
                for oy in -1...1 {
                    for ox in -1...1 {
                        var differing = 0.0, covered = 0.0
                        for y in margin..<(height - margin) {
                            for x in margin..<(width - margin) {
                                let now = 4 * (y * width + x), before = 4 * ((y - moved.y - oy) * width + x - moved.x - ox)
                                let same = pixels[now] == previous.pixels[before] && pixels[now + 1] == previous.pixels[before + 1]
                                    && pixels[now + 2] == previous.pixels[before + 2]
                                let empty = abs(Int(pixels[now]) - Int(background.0)) <= 2 && abs(Int(pixels[now + 1]) - Int(background.1)) <= 2
                                    && abs(Int(pixels[now + 2]) - Int(background.2)) <= 2
                                if empty && same { continue }
                                covered += 1
                                if !same { differing += 1 }
                            }
                        }
                        if differing < best.changed { best = (differing, covered) }
                    }
                }
                changed += best.changed
                drawn += best.drawn
                // The art grid steps when the centre crosses from one art pixel to the next.
                if (centre / step).rounded(.toNearestOrEven) == (previous.centre / step).rounded(.toNearestOrEven) {
                    heldChanged += best.changed
                    heldDrawn += best.drawn
                }
            }
            previous = (pixels, centre)
            _ = frame
            // 0.37 of an art pixel across and 0.21 down, so that every phase of the grid is visited.
            camera.pan(dx: 0.37 * step, dy: 0.21 * step, viewHeight: Float(height))
        }
        print(String(format: "%@: panning 0.43 art pixels a frame for %d frames, %.2f%% of the drawn pixels changed per frame other than by moving, %.2f%% in frames between steps",
                     scene.name, frames, 100 * changed / max(drawn, 1), 100 * heldChanged / max(heldDrawn, 1)))
        exit(0)
    } catch {
        fail(error.localizedDescription)
    }
}

// MARK: Flicker

// Turns the camera very slowly and counts pixels that change colour and
// change straight back: A, B, A over three frames. A real change in what a
// pixel shows goes one way; this is the picture dithering in time.
if measureFlicker {
    do {
        let scene = try loadScene(for: "--flicker")
        var camera = Camera()
        let framing = renderer.sceneBounds()
        camera.frame(center: framing.center, radius: framing.radius)
        camera.distance *= snapshotZoom
        let (width, height) = snapshotSize
        var frames: [[UInt8]] = []
        var flickers = 0.0, changes = 0.0, pixelFrames = 0.0
        let count = 60
        for _ in 0..<count {
            if scene.isAnimated { scene.pose(in: renderer, time: poseTime) }
            guard let pixels = renderer.snapshot(camera: camera, width: width, height: height) else { fail("render failed") }
            frames.append(pixels)
            if frames.count == 3 {
                for i in stride(from: 0, to: pixels.count, by: 4) {
                    func same(_ a: [UInt8], _ b: [UInt8]) -> Bool { a[i] == b[i] && a[i + 1] == b[i + 1] && a[i + 2] == b[i + 2] }
                    pixelFrames += 1
                    if !same(frames[1], frames[2]) { changes += 1 }
                    if same(frames[0], frames[2]) && !same(frames[0], frames[1]) { flickers += 1 }
                }
                frames.removeFirst()
            }
            camera.yaw += 0.0015
        }
        print(String(format: "%@: turning 0.0015 rad a frame for %d frames, %.3f%% of pixels changed per frame and %.3f%% changed and changed straight back",
                     scene.name, count, 100 * changes / pixelFrames, 100 * flickers / pixelFrames))
        exit(0)
    } catch {
        fail(error.localizedDescription)
    }
}

// MARK: Profile

// What each stage of a moving frame costs: frames are cut off after
// successive stages (`Renderer.profileStage`) and timed, and a stage's cost is
// what its frame took beyond the one cut off before it. The last line is the
// rasteriser, from whole frames.
if profile {
    do {
        let cloud = try loadScene(for: "--profile")
        let (width, height) = snapshotSize
        func median(_ values: [Double]) -> Double { values.sorted()[values.count / 2] * 1000 }
        let copies = gridSide > 1 ? " x \(gridSide * gridSide) instances" : ""
        print("\(cloud.name): \(cloud.splatCount) splats\(copies) at \(width)x\(height), median GPU ms per stage of a moving frame")
        let zooms: [Float] = [1, 0.5, 0.25, 0.1]
        print("  stage              " + zooms.map { String(format: "%7.2fx", $0) }.joined())
        var columns: [[Double]] = []
        for zoom in zooms {
            var times: [Double] = []
            for stage in Array(Renderer.profileStages.indices).map(Optional.some) + [nil] {
                renderer.profileStage = stage
                var camera = Camera()
                camera.frame(center: renderer.sceneBounds().center, radius: renderer.sceneBounds().radius)
                camera.distance *= zoom
                var moving: [Double] = []
                for frame in 0..<14 {
                    camera.yaw += 0.02
                    if cloud.isAnimated { cloud.pose(in: renderer, time: (poseTime ?? 0) + Float(frame) / 60) }
                    guard let time = renderer.gpuFrameTime(camera: camera, width: width, height: height) else { fail("render failed") }
                    if frame >= 2 { moving.append(time) }
                }
                times.append(median(moving))
            }
            columns.append(times)
        }
        for (row, name) in (Renderer.profileStages + ["rasterise", "whole frame"]).enumerated() {
            let cells = columns.map { times -> String in
                let value = row == times.count ? times[row - 1] : row == 0 ? times[0] : times[row] - times[row - 1]
                return String(format: "%8.2f", value)
            }
            print("  " + name.padding(toLength: 19, withPad: " ", startingAt: 0) + cells.joined())
        }
        exit(0)
    } catch {
        fail(error.localizedDescription)
    }
}

// MARK: Popping

// Turns the camera slowly and compares how much each pixel changes from one
// frame to the next with how much that change itself changes. Through a
// smooth turn a pixel's colour drifts evenly, and the second difference
// (frame before, minus twice this frame, plus frame after) is small beside
// the first. Where splats swap places in the blending order a pixel jumps
// in one frame and is still in the next, and the second difference is as
// large as the first. This is for soft, blended pictures; `--flicker` is the
// measure for palette pictures, whose every change is a jump.
if measurePopping {
    do {
        let scene = try loadScene(for: "--popping")
        var camera = Camera()
        let framing = renderer.sceneBounds()
        camera.frame(center: framing.center, radius: framing.radius)
        camera.distance *= snapshotZoom
        if let snapshotYaw { camera.yaw = snapshotYaw }
        if let snapshotPitch { camera.pitch = snapshotPitch }
        let (width, height) = snapshotSize
        var frames: [[UInt8]] = []
        var first = 0.0, second = 0.0, jumps = 0.0, samples = 0.0
        let count = 40
        for _ in 0..<count {
            if scene.isAnimated { scene.pose(in: renderer, time: poseTime) }
            guard let pixels = renderer.snapshot(camera: camera, width: width, height: height) else { fail("render failed") }
            frames.append(pixels)
            if frames.count == 3 {
                for i in stride(from: 0, to: pixels.count, by: 4) {
                    var step = 0.0, bend = 0.0
                    for c in 0..<3 {
                        let a = Double(frames[0][i + c]), b = Double(frames[1][i + c]), d = Double(frames[2][i + c])
                        step += abs(d - b)
                        bend += abs(a - 2 * b + d)
                    }
                    first += step
                    second += bend
                    if bend >= 12 { jumps += 1 }        // four levels a channel, out of step with its neighbours in time
                    samples += 1
                }
                frames.removeFirst()
            }
            camera.yaw += 0.0005
        }
        print(String(format: "%@: turning 0.0005 rad a frame for %d frames, pixels change by %.3f levels a frame and that change by %.3f (%.0f%% of it); %.3f%% of pixels jump",
                     scene.name, count, first / samples / 3, second / samples / 3, 100 * second / max(first, 1e-9), 100 * jumps / samples))
        exit(0)
    } catch {
        fail(error.localizedDescription)
    }
}

// MARK: Benchmark

if benchmark {
    do {
        let cloud = try loadScene(for: "--benchmark")
        let (width, height) = snapshotSize
        func median(_ values: [Double]) -> Double { values.sorted()[values.count / 2] * 1000 }
        let copies = gridSide > 1 ? " x \(gridSide * gridSide) instances" : ""
        print("\(cloud.name): \(cloud.splatCount) splats\(copies) at \(width)x\(height), median GPU ms per frame")
        print(spin || cloud.isAnimated ? "  zoom   camera moving          camera still, scene moving      visible  tile  tile entries"
                   : "  zoom   moving (all passes)    still (raster only)   visible  tile  tile entries")
        var total = 0.0
        for zoom: Float in [1, 0.5, 0.25, 0.1] {
            var camera = Camera()
            camera.frame(center: renderer.sceneBounds().center, radius: renderer.sceneBounds().radius)
            camera.distance *= zoom
            var moving: [Double] = [], still: [Double] = []
            for frame in 0..<12 {
                camera.yaw += 0.02
                guard let time = renderer.gpuFrameTime(camera: camera, width: width, height: height) else { fail("render failed") }
                if frame >= 2 { moving.append(time) }       // skip warm-up frames
            }
            for frame in 0..<10 {
                if spin {
                    renderer.setInstances(DemoScene.grid(side: gridSide, radius: cloud.radius, time: Float(frame) / 60))
                }
                if cloud.isAnimated { cloud.pose(in: renderer, time: (poseTime ?? 0) + Float(frame) / 60) }
                guard let time = renderer.gpuFrameTime(camera: camera, width: width, height: height) else { fail("render failed") }
                still.append(time)
            }
            total += median(moving)
            let stats = renderer.statistics
            if let triangles = renderer.trianglesDrawn {
                // The triangle pipeline has no splats in view, tiles or tile entries to report.
                print(String(format: "  %4.2fx  %8.2f               %8.2f        %9d triangles", zoom, median(moving), median(still), triangles))
                continue
            }
            print(String(format: "  %4.2fx  %8.2f               %8.2f        %9d  %4d  %10d", zoom, median(moving), median(still),
                         stats.visible, stats.tileSize, stats.entries))
        }
        print(String(format: "  total moving: %.2f ms", total))
        exit(0)
    } catch {
        fail(error.localizedDescription)
    }
}

// MARK: Headless snapshot

if let snapshotPath {
    do {
        let cloud = try loadScene(for: "--snapshot")
        var camera = Camera()
        camera.frame(center: renderer.sceneBounds().center, radius: renderer.sceneBounds().radius)
        camera.distance *= snapshotZoom
        if let snapshotYaw { camera.yaw = snapshotYaw }
        if let snapshotPitch { camera.pitch = snapshotPitch }
        if let snapshotTarget { camera.target = snapshotTarget }
        let (width, height) = snapshotSize
        // Arrive at the view by turning the camera, as it would in use, so
        // that anything carried over from frame to frame is exercised.
        for frame in stride(from: orbitFrames, to: 0, by: -1) {
            var approaching = camera
            approaching.yaw -= Float(frame) * orbitStep
            _ = renderer.snapshot(camera: approaching, width: width, height: height)
        }
        // And at the moment by letting the scene's animation run up to it, a
        // sixtieth of a second a frame, for what is carried from pose to pose.
        if cloud.isAnimated {
            for frame in stride(from: animateFrames, to: 0, by: -1) {
                cloud.pose(in: renderer, time: (poseTime ?? 0) - Float(frame) / 60)
                _ = renderer.snapshot(camera: camera, width: width, height: height)
            }
            if animateFrames > 0 { cloud.pose(in: renderer, time: poseTime) }
        }
        guard var pixels = renderer.snapshot(camera: camera, width: width, height: height) else {
            fail("offscreen render failed")
        }
        // The reference for depth of field: what a real lens does. The scene
        // is drawn through a pinhole from many points spread evenly over the
        // lens's disc, each turned to keep the camera's target where it was
        // (which is where the lens is focused), and the pictures averaged.
        if dofReference > 0 {
            let lens = renderer.options.depthOfField.aperture * renderer.sceneBounds().radius
            renderer.options.depthOfField.aperture = 1e-12      // a pinhole, but through the same passes
            var sum = [Double](repeating: 0, count: pixels.count)
            for sample in 0..<dofReference {
                let radius = lens * ((Float(sample) + 0.5) / Float(dofReference)).squareRoot(), angle = Float(sample) * 2.399963     // the golden angle
                var through = camera
                through.yaw += radius * cos(angle) / (camera.distance * cos(camera.pitch))
                through.pitch += radius * sin(angle) / camera.distance
                guard let seen = renderer.snapshot(camera: through, width: width, height: height) else { fail("offscreen render failed") }
                for i in seen.indices { sum[i] += Double(seen[i]) }
            }
            for i in pixels.indices { pixels[i] = UInt8((sum[i] / Double(dofReference)).rounded()) }
        }
        let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue   // BGRX
        guard let context = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: info),
              let image = context.makeImage(),
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            fail("could not encode the PNG")
        }
        try png.write(to: URL(fileURLWithPath: snapshotPath))
        if !renderer.paletteColors.isEmpty {
            print("palette: " + renderer.paletteColors.map { c in
                String(format: "#%02X%02X%02X", Int(c.x * 255 + 0.5), Int(c.y * 255 + 0.5), Int(c.z * 255 + 0.5))
            }.joined(separator: " "))
        }
        print("Wrote \(snapshotPath) (\(cloud.splatCount) splats, \(width)x\(height))")
        exit(0)
    } catch {
        fail(error.localizedDescription)
    }
}

// MARK: Video

// Renders a video frame by frame at 60 frames a second and hands the frames
// to ffmpeg: the camera holds its view, then turns slowly about the scene,
// while the scene's animation runs. The viewer's folded-up readout is drawn
// on each frame as the window would show it at two pixels to the point; its
// frame rate is the one measured while rendering (GPU time per frame), which
// a window can show no higher than the display's refresh rate.
if let recordPath {
    do {
        let cloud = try loadScene(for: "--record")
        var camera = Camera()
        camera.frame(center: renderer.sceneBounds().center, radius: renderer.sceneBounds().radius)
        camera.distance *= snapshotZoom
        if let snapshotYaw { camera.yaw = snapshotYaw }
        if let snapshotPitch { camera.pitch = snapshotPitch }
        if let snapshotTarget { camera.target = snapshotTarget }
        let (width, height) = snapshotSize, rate = 60.0, start = camera.yaw
        guard let ffmpeg = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg", "/usr/bin/ffmpeg"].first(where: FileManager.default.isExecutableFile) else {
            fail("--record needs ffmpeg")
        }
        // The frames first go, losslessly and with as little work as can
        // be, to a file beside the video; the real encoding is done once
        // rendering is over, so that it does not slow the frames being timed.
        let rough = recordPath + ".frames.mkv"
        let encoder = Process(), frames = Pipe()
        encoder.executableURL = URL(fileURLWithPath: ffmpeg)
        encoder.arguments = ["-y", "-loglevel", "error", "-f", "rawvideo", "-pixel_format", "bgra", "-video_size", "\(width)x\(height)",
                             "-framerate", "\(Int(rate))", "-i", "pipe:0", "-c:v", "libx264rgb", "-preset", "ultrafast", "-qp", "0", "-threads", "2", rough]
        var inputs = ["-y", "-loglevel", "error", "-i", rough]
        var sound: [String] = []
        if let recordAudio {
            inputs += ["-i", recordAudio]
            let fade = min(1.5, recordSeconds / 4)
            sound = ["-af", "afade=t=in:d=\(fade),afade=t=out:st=\(recordSeconds - fade):d=\(fade)", "-c:a", "aac", "-b:a", "192k"]
        }
        // Dithered pixel art is hard on a video codec, so it is given plenty of bits.
        let finish = Process()
        finish.executableURL = encoder.executableURL
        finish.arguments = inputs + ["-c:v", "libx264", "-preset", "slow", "-crf", "14", "-pix_fmt", "yuv420p",
                                      "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709", "-color_range", "tv",
                                      "-vf", "scale=out_color_matrix=bt709:out_range=tv",
                                      "-movflags", "+faststart"] + sound + ["-t", "\(recordSeconds)", recordPath]
        encoder.standardInput = frames
        try encoder.run()

        let font = NSFont.monospacedDigitSystemFont(ofSize: 24, weight: .medium), ceiling = Double(NSScreen.main?.maximumFramesPerSecond ?? 60)
        var shown: String?, spent = 0.0, counted = 0
        let total = Int((recordSeconds * rate).rounded())
        for frame in 0..<total {
            let now = Double(frame) / rate
            // The turn eases in over two seconds, so the camera does not lurch off.
            let turning = max(now - recordHold, 0), eased = turning < 2 ? turning * turning / 4 : turning - 1
            camera.yaw = start + recordTurn * Float(eased)
            if cloud.isAnimated { cloud.pose(in: renderer, time: (poseTime ?? 0) + Float(now)) }
            guard var (pixels, seconds) = renderer.timedSnapshot(camera: camera, width: width, height: height) else { fail("render failed") }
            spent += seconds
            counted += 1
            if shown == nil || frame % 30 == 0 {            // the readout is refreshed twice a second, as in the window
                let fps = frame == 0 ? "– fps" : String(format: "%.0f fps", min(Double(counted) / spent, ceiling))
                shown = [fps, "\(cloud.splatCount.formatted()) splats", "\(renderer.statistics.visible.formatted()) on screen", "H  options"].joined(separator: "\n")
                if frame > 0 { (spent, counted) = (0, 0) }
            }
            let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue
            if let context = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                       space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info), let shown {
                let text = NSAttributedString(string: shown, attributes: [.font: font, .foregroundColor: NSColor.white])
                let size = text.boundingRect(with: NSSize(width: 4000, height: 4000), options: [.usesLineFragmentOrigin]).size
                let box = CGRect(x: 20, y: CGFloat(height) - 20 - ceil(size.height), width: ceil(size.width) + 8, height: ceil(size.height))
                context.setFillColor(NSColor.black.withAlphaComponent(0.45).cgColor)
                context.fill(box)
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
                text.draw(with: box.insetBy(dx: 4, dy: 0), options: [.usesLineFragmentOrigin])
                NSGraphicsContext.restoreGraphicsState()
            }
            try frames.fileHandleForWriting.write(contentsOf: Data(pixels))
        }
        try frames.fileHandleForWriting.close()
        encoder.waitUntilExit()
        guard encoder.terminationStatus == 0 else { fail("ffmpeg failed") }
        try finish.run()
        finish.waitUntilExit()
        try? FileManager.default.removeItem(atPath: rough)
        guard finish.terminationStatus == 0 else { fail("ffmpeg failed") }
        print("Wrote \(recordPath) (\(total) frames, \(width)x\(height))")
        exit(0)
    } catch {
        fail(error.localizedDescription)
    }
}

// MARK: Window

final class AppDelegate: NSObject, NSApplicationDelegate {
    let window: NSWindow
    let view: ViewerView
    let initialURL: URL?

    init(renderer: Renderer, initialURL: URL?) {
        view = ViewerView(renderer: renderer)
        view.gridSide = gridSide
        view.spinning = spin
        view.demo = demo
        view.showIndex = showName.flatMap { name in Show.all.firstIndex { $0.name == name } }
        view.initialView = (snapshotYaw, snapshotPitch, snapshotZoom)
        view.initialTarget = snapshotTarget
        view.spinTime = turnedTime
        view.initialTime = poseTime
        window = NSWindow(contentRect: view.frame,
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        self.initialURL = initialURL
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        window.title = windowTitle ?? "Splat Viewer"
        window.contentView = view
        window.center()
        if let place = windowPlace, let screen = window.screen ?? NSScreen.main {
            window.setContentSize(NSSize(width: place[2], height: place[3]))
            window.setFrameTopLeftPoint(NSPoint(x: screen.visibleFrame.minX + place[0], y: screen.visibleFrame.maxY - place[1]))
        }
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
        NSApp.activate(ignoringOtherApps: true)
        if view.demo != nil { view.openDemo() } else if let initialURL { view.open(initialURL, atInitialView: true) } else { view.openDocument(nil) }
        if let windowTitle { window.title = windowTitle }       // opening a scene names the window after it; --title wins
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)

let menu = NSMenu()
let appItem = NSMenuItem()
appItem.submenu = NSMenu()
appItem.submenu?.addItem(withTitle: "Quit Splat Viewer", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
menu.addItem(appItem)
let fileItem = NSMenuItem()
fileItem.submenu = NSMenu(title: "File")
fileItem.submenu?.addItem(withTitle: "Open…", action: #selector(ViewerView.openDocument(_:)), keyEquivalent: "o")
menu.addItem(fileItem)
let editItem = NSMenuItem()
editItem.submenu = NSMenu(title: "Edit")
editItem.submenu?.addItem(withTitle: "Copy Camera View", action: #selector(ViewerView.copyCamera(_:)), keyEquivalent: "c")
menu.addItem(editItem)
app.mainMenu = menu

let delegate = AppDelegate(renderer: renderer, initialURL: modelPath.map { URL(fileURLWithPath: $0) })
app.delegate = delegate
app.run()
