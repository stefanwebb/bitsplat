import AppKit
import MetalKit
import UniformTypeIdentifiers

/// The Metal view: owns the camera, handles input, and redraws every display refresh.
final class ViewerView: MTKView, MTKViewDelegate {
    private let renderer: Renderer
    private var camera = Camera()
    private var bounds3D: (center: SIMD3<Float>, radius: Float) = (.zero, 1)

    // The scene: the loaded model as a grid of instances, which can be set turning.
    private var content: SceneContent?
    var gridSide = 1
    var spinning = false
    var demo: String?
    /// The show on view, if the scene is one; Tab steps to the next.
    var showIndex: Int?
    /// The camera's direction and distance to begin with, where the command line gives them, and the clock.
    var initialView: (yaw: Float?, pitch: Float?, zoom: Float) = (nil, nil, 1)
    var initialTime: Float?
    var initialTarget: SIMD3<Float>?
    /// Whether the readout shows the camera's view, as the options that bring it back.
    private var showCamera = false
    private var cameraShown = ""
    /// The view as options: the camera's, and how far the model has been turned (P), which the camera does not know.
    private var cameraArguments: String {
        camera.arguments(framedOn: bounds3D.center, radius: bounds3D.radius) + (spinTime != 0 ? String(format: " --turned %.3f", spinTime) : "")
    }
    private var animating = true            // an animated model keeps moving
    var spinTime: Float = 0                 // how long the instances have turned for: it sets their angle
    private var poseTime: Float = 0
    private var lastFrame = CACurrentMediaTime()

    // Frame rate and splat count readout, refreshed twice a second.
    private let statsLabel = OverlayLabel(labelWithString: "")
    private var fps: Double?
    private var splatCount = 0
    private var fpsFrames = 0
    private var fpsStart = CACurrentMediaTime()
    private var showOptions = false

    init(renderer: Renderer) {
        self.renderer = renderer
        renderer.moodFade = 1.2         // a change of palette mood fades in
        super.init(frame: NSRect(x: 0, y: 0, width: 960, height: 720), device: renderer.device)
        colorPixelFormat = Renderer.colorFormat
        framebufferOnly = false            // the compute rasteriser writes straight into the drawable
        preferredFramesPerSecond = NSScreen.main?.maximumFramesPerSecond ?? 60
        delegate = self

        statsLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        statsLabel.textColor = .white
        statsLabel.drawsBackground = true
        statsLabel.backgroundColor = NSColor.black.withAlphaComponent(0.45)
        statsLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(statsLabel)
        NSLayoutConstraint.activate([
            statsLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            statsLabel.topAnchor.constraint(equalTo: topAnchor, constant: 10),
        ])
        updateStats()
        registerForDraggedTypes([.fileURL])
    }

    private func updateStats() {
        let rate = fps.map { String(format: "%.0f fps", $0) } ?? "– fps"
        let visible = renderer.statistics.visible
        var lines = ["\(rate)", "\(splatCount.formatted()) splats", "\(visible.formatted()) on screen"]
        let instances = renderer.instanceCounts
        if instances.total > 1 { lines.append("\(instances.drawn) of \(instances.total) instances in view") }
        if let triangles = renderer.trianglesDrawn {
            lines[1] = "\(triangles.formatted()) triangles"
            lines.remove(at: 2)
        }
        if let texels = renderer.texelStatistics {
            lines[2] = "\(texels.texels.formatted()) texels on screen"
            lines.append("probes \(texels.side) texels a side, cell \(String(format: "%.3g", texels.cell)), \(texels.faces) faces redrawn")
        }
        var scene = ["G  grid \(gridSide) x \(gridSide)", "P  turning \(spinning ? "on" : "off")"]
        if content?.isAnimated == true { scene.append("A  animation \(animating ? "on" : "off")") }
        scene.append("Tab  next show\(showIndex.map { " (now \(Show.all[$0].name))" } ?? "")")
        if showCamera {
            cameraShown = cameraArguments
            lines.append(cameraShown)
        }
        statsLabel.stringValue = (lines + (showOptions ? [""] + renderer.options.summary + scene : ["H  options", "Tab  shows", "/  camera"])).joined(separator: "\n")
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: Loading

    /// Shows a model file. `atInitialView` is for the file named on the command line, which takes the camera
    /// given there as a demo does; a file opened later, from the picker or a drop, is framed whole.
    func open(_ url: URL, atInitialView: Bool = false) {
        do {
            let start = Date()
            let content = try SceneContent.file(url)
            try show(content)
            if atInitialView { applyInitialView() }
            print(String(format: "Loaded %@: %d splats in %.2fs",
                         url.lastPathComponent, content.splatCount, Date().timeIntervalSince(start)))
        } catch {
            let alert = NSAlert()
            alert.messageText = "Could not open \(url.lastPathComponent)"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    /// Shows the built-in demo named on the command line.
    func openDemo() {
        guard let demo else { return }
        do {
            if showIndex == nil { renderer.options.lit = true }     // the demo's colours are flat; its shading comes from the light
            try show(.demo(demo))
            applyInitialView()
        } catch {
            print("error: \(error.localizedDescription)")
        }
    }

    /// Points the camera as the command line (or a show) asks, and sets the clock.
    private func applyInitialView() {
        camera.distance *= initialView.zoom
        if let yaw = initialView.yaw { camera.yaw = yaw }
        if let pitch = initialView.pitch { camera.pitch = pitch }
        if let initialTarget { camera.target = initialTarget }
        if let initialTime {
            poseTime = initialTime
            content?.pose(in: renderer, time: poseTime)
        }
    }

    /// Steps to the next show, or the one before: its scene, options, camera and clock.
    private func stepShow(by step: Int) {
        let count = Show.all.count
        let next = ((showIndex ?? (step > 0 ? -1 : 0)) + step + count) % count
        let chosen = Show.all[next]
        var options = RenderOptions(), name: String?
        var view: (yaw: Float?, pitch: Float?, zoom: Float) = (nil, nil, 1), time: Float?, target: SIMD3<Float>?
        var fov: Float?, lensShift: SIMD2<Float>?
        var arguments = chosen.arguments[...]
        do {
            while let argument = arguments.popFirst() {
                switch argument {
                case "--demo":
                    name = arguments.popFirst()
                    arguments = (DemoModel.defaultArguments(for: name ?? "") + arguments)[...]
                case "--yaw": view.yaw = Float(arguments.popFirst() ?? "")
                case "--pitch": view.pitch = Float(arguments.popFirst() ?? "")
                case "--zoom": view.zoom = Float(arguments.popFirst() ?? "") ?? 1
                case "--fov": fov = Float(arguments.popFirst() ?? "").map { $0 * .pi / 180 }
                case "--lens-shift":
                    let numbers = (arguments.popFirst() ?? "").split(separator: ",").compactMap { Float($0) }
                    if numbers.count == 2 { lensShift = SIMD2(numbers[0], numbers[1]) }
                case "--target":
                    let numbers = (arguments.popFirst() ?? "").split(separator: ",").compactMap { Float($0) }
                    if numbers.count == 3 { target = SIMD3(numbers[0], numbers[1], numbers[2]) }
                case "--time": time = Float(arguments.popFirst() ?? "")
                default: _ = try options.parse(argument, value: { arguments.popFirst() })
                }
            }
            guard let name else { return }
            renderer.options = options
            (camera.fovY, camera.lensShift) = (fov ?? Camera.fieldOfView, lensShift ?? Camera.lensShift)
            (showIndex, demo, initialView, initialTime, gridSide) = (next, name, view, time, 1)
            initialTarget = target
            try show(.demo(name))
            applyInitialView()
            window?.title = "\(chosen.name) — \(chosen.about)"
            print("\(chosen.name): \(chosen.about)\n  --show \(chosen.name)  =  \(chosen.arguments.joined(separator: " "))")
            updateStats()
        } catch {
            print("error: \(error.localizedDescription)")
        }
    }

    private func show(_ content: SceneContent) throws {
        try setScene(content, side: gridSide)
        camera = Camera()
        camera.frame(center: bounds3D.center, radius: bounds3D.radius)
        window?.title = "\(content.name) — \(content.splatCount.formatted()) splats"
    }

    private func setScene(_ content: SceneContent, side: Int) throws {
        try content.install(in: renderer, side: side, turned: spinTime)
        content.pose(in: renderer, time: poseTime)
        self.content = content
        gridSide = side
        bounds3D = renderer.sceneBounds()
        splatCount = content.splatCount * side * side
        updateStats()
    }

    @objc func openDocument(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["ply", "splat", "spz", "glb"].compactMap { UTType(filenameExtension: $0) }
        panel.allowsOtherFileTypes = true
        // Start in the bundled models, if the app was launched from the project folder.
        let models = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Models/pixel-dino-splats", isDirectory: true)
        if FileManager.default.fileExists(atPath: models.path) { panel.directoryURL = models }
        if panel.runModal() == .OK, let url = panel.url { open(url) }
    }

    // MARK: Drawing

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        let elapsed = Float(min(now - lastFrame, 0.1))
        if spinning, let content {
            spinTime += elapsed
            renderer.setInstances(DemoScene.grid(side: gridSide, radius: content.radius, time: spinTime))
        }
        if animating, let content {
            poseTime += elapsed
            // The clock runs for effects that move with it even when the model does not.
            if content.isAnimated { content.pose(in: renderer, time: poseTime) } else { renderer.time = poseTime }
        }
        lastFrame = now
        if showCamera, cameraArguments != cameraShown { updateStats() }       // the readout follows the camera
        guard let drawable = currentDrawable,
              let commands = renderer.draw(camera: camera, target: drawable.texture) else { return }
        commands.present(drawable)
        commands.commit()

        fpsFrames += 1
        if now - fpsStart >= 0.5 {
            fps = Double(fpsFrames) / (now - fpsStart)
            updateStats()
            fpsFrames = 0
            fpsStart = now
        }
    }

    // MARK: Input

    override var acceptsFirstResponder: Bool { true }

    override func mouseDragged(with event: NSEvent) {
        if event.modifierFlags.contains(.shift) {
            pan(event)
        } else {
            camera.orbit(dx: Float(event.deltaX), dy: Float(event.deltaY))
        }
    }

    override func rightMouseDragged(with event: NSEvent) { pan(event) }

    private func pan(_ event: NSEvent) {
        camera.pan(dx: Float(event.deltaX), dy: -Float(event.deltaY), viewHeight: Float(bounds.height))
    }

    override func scrollWheel(with event: NSEvent) {
        let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY * 0.005 : event.scrollingDeltaY * 0.05
        camera.zoom(factor: Float(exp(-delta)))
    }

    override func magnify(with event: NSEvent) {
        camera.zoom(factor: Float(1 - event.magnification))
    }

    override func keyDown(with event: NSEvent) {
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "f":                          // flip a model that loads upside down
            camera.flipped.toggle()
            camera.frame(center: bounds3D.center, radius: bounds3D.radius)
        case "r":                          // reset the view
            let flipped = camera.flipped
            camera = Camera()
            camera.flipped = flipped
            camera.frame(center: bounds3D.center, radius: bounds3D.radius)
        case "g":                          // show the model as a larger grid of instances
            guard let content else { return }
            let next = [1: 2, 2: 3, 3: 5][gridSide] ?? 1
            do {
                try setScene(content, side: next)
            } catch {
                try? setScene(content, side: 1)
            }
            camera.frame(center: bounds3D.center, radius: bounds3D.radius)
            showOptions = true
            updateStats()
        case "a":                          // stop or start an animated model
            animating.toggle()
            showOptions = true
            updateStats()
        case "p":                          // set the instances turning
            spinning.toggle()
            showOptions = true
            updateStats()
        case "\t", "\u{19}":               // Tab: the next show; with Shift, the one before
            stepShow(by: event.modifierFlags.contains(.shift) ? -1 : 1)
        case "/":                          // show or hide the camera's view, as options; it is printed too
            showCamera.toggle()
            if showCamera { print(cameraArguments) }
            updateStats()
        case "?":                          // copy the view to the clipboard (and show it)
            copyCamera(nil)
        case "h":                          // show or hide the render options
            showOptions.toggle()
            updateStats()
        case let key?:
            guard renderer.options.handleKey(key) else {
                super.keyDown(with: event)
                return
            }
            // A cloud of splats from a file has no mesh for the triangle pipeline: the key passes it over.
            if !renderer.hasTriangles {
                if renderer.options.pipeline == .triangles { _ = renderer.options.handleKey("`") }
                if renderer.options.compare == .triangles || renderer.options.pipeline == .triangles { renderer.options.compare = nil }
            }
            showOptions = true
            updateStats()
        default:
            super.keyDown(with: event)
            return
        }
    }

    /// Copies the camera's view to the clipboard, as the options that bring
    /// it back, and shows it in the readout. Cmd+C (Edit > Copy Camera View) and `?`.
    @objc func copyCamera(_ sender: Any?) {
        showCamera = true
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(cameraArguments, forType: .string)
        print("copied: \(cameraArguments)")
        updateStats()
    }

    // MARK: Drag and drop

    private func droppedURL(_ sender: NSDraggingInfo) -> URL? {
        sender.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                              options: [.urlReadingFileURLsOnly: true])?.first as? URL
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        droppedURL(sender) == nil ? [] : .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let url = droppedURL(sender) else { return false }
        open(url)
        return true
    }
}

/// A label that lets mouse events through to the view underneath.
private final class OverlayLabel: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
