import AppKit
import Metal
import UniformTypeIdentifiers

// Usage:
//   SplatViewer [model.ply|.splat|.spz]
//   SplatViewer model.ply --snapshot out.png [--size 960x720] [--zoom 0.25]   (headless render)
//   SplatViewer model.ply --verify-sort                         (check the GPU culling, depth sort and tile lists)
//   SplatViewer model.ply --benchmark [--size 1920x1440]        (GPU frame times at several zoom levels)
//   SplatViewer model.ply --verify-gbuffer                      (check the depth and normal output)
//   SplatViewer model.ply --sort-error                          (measure the depth-order error left in the image)
// In place of a model file, --demo anemone shows a built-in animated model.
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
var verifyGBuffer = false
var measureSortError = false
var gridSide = 1                    // show the model as a grid of this many instances a side
var spin = false                    // keep the instances turning
var demo: String?                   // a built-in animated model instead of a file
var poseTime: Float?                // the moment an animated model is posed for; nil is its rest pose
var orbitFrames = 0                 // frames of camera movement rendered before a snapshot's view is reached
var orbitStep: Float = 0.02         // radians the camera turns per such frame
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
    case "--verify-gbuffer":
        verifyGBuffer = true
    case "--sort-error":
        measureSortError = true
    case "--grid":
        guard let side = Int(arguments.popFirst() ?? ""), (1...64).contains(side) else { fail("--grid expects a number from 1 to 64") }
        gridSide = side
    case "--spin":
        spin = true
    case "--demo":
        guard let name = arguments.popFirst(), SceneContent.demos.contains(name) else {
            fail("--demo expects one of: \(SceneContent.demos.joined(separator: ", "))")
        }
        demo = name
    case "--orbit":
        guard let frames = Int(arguments.popFirst() ?? ""), (0...1000).contains(frames) else { fail("--orbit expects a number of frames") }
        orbitFrames = frames
    case "--orbit-step":
        guard let step = Float(arguments.popFirst() ?? "") else { fail("--orbit-step expects radians per frame") }
        orbitStep = step
    case "--time":
        guard let time = Float(arguments.popFirst() ?? "") else { fail("--time expects a number of seconds") }
        poseTime = time
    case "-h", "--help":
        print("usage: SplatViewer [model.ply|.splat|.spz] [--snapshot out.png [--size WxH] [--zoom Z]] [--verify-sort] [--benchmark]")
        print("scene: [--demo anemone [--time SECONDS]] [--grid N] [--spin]")
        print("snapshot: [--orbit FRAMES [--orbit-step RADIANS]]   (turn the camera into the view first)")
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
        content = .cloud(try loadSplatCloud(url: URL(fileURLWithPath: modelPath)), name: (modelPath as NSString).lastPathComponent)
    } else {
        fail("\(mode) needs a model file or --demo")
    }
    try content.install(in: renderer, side: gridSide)
    content.pose(in: renderer, time: poseTime)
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
        let (width, height) = snapshotSize
        // Arrive at the view by turning the camera, as it would in use, so
        // that anything carried over from frame to frame is exercised.
        for frame in stride(from: orbitFrames, to: 0, by: -1) {
            var approaching = camera
            approaching.yaw -= Float(frame) * orbitStep
            _ = renderer.snapshot(camera: approaching, width: width, height: height)
        }
        guard var pixels = renderer.snapshot(camera: camera, width: width, height: height) else {
            fail("offscreen render failed")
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
        window = NSWindow(contentRect: view.frame,
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        self.initialURL = initialURL
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        window.title = "Splat Viewer"
        window.contentView = view
        window.center()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
        NSApp.activate(ignoringOtherApps: true)
        if view.demo != nil { view.openDemo() } else if let initialURL { view.open(initialURL) } else { view.openDocument(nil) }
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
app.mainMenu = menu

let delegate = AppDelegate(renderer: renderer, initialURL: modelPath.map { URL(fileURLWithPath: $0) })
app.delegate = delegate
app.run()
