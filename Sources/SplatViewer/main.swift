import AppKit
import Metal
import UniformTypeIdentifiers

// Usage:
//   SplatViewer [model.ply|.splat|.spz]
//   SplatViewer model.ply --snapshot out.png [--size 960x720]   (headless render)

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("error: \(message)\n".utf8))
    exit(1)
}

var modelPath: String?
var snapshotPath: String?
var snapshotSize = (width: 960, height: 720)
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
    case "-h", "--help":
        print("usage: SplatViewer [model.ply|.splat|.spz] [--snapshot out.png [--size WxH]]")
        exit(0)
    default:
        modelPath = argument
    }
}

guard let device = MTLCreateSystemDefaultDevice() else { fail("Metal is not available on this Mac") }
let renderer: Renderer
do { renderer = try Renderer(device: device) } catch { fail("\(error.localizedDescription)") }

// MARK: Headless snapshot

if let snapshotPath {
    guard let modelPath else { fail("--snapshot needs a model file") }
    do {
        let cloud = try loadSplatCloud(url: URL(fileURLWithPath: modelPath))
        try renderer.setCloud(cloud)
        var camera = Camera()
        camera.frame(center: cloud.bounds.center, radius: cloud.bounds.radius)
        let (width, height) = snapshotSize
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
        print("Wrote \(snapshotPath) (\(cloud.count) splats, \(width)x\(height))")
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
        if let initialURL { view.open(initialURL) } else { view.openDocument(nil) }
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
