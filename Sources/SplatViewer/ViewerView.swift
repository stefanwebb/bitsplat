import AppKit
import MetalKit
import UniformTypeIdentifiers

/// The Metal view: owns the camera, handles input, and redraws every display refresh.
final class ViewerView: MTKView, MTKViewDelegate {
    private let renderer: Renderer
    private var camera = Camera()
    private var bounds3D: (center: SIMD3<Float>, radius: Float) = (.zero, 1)

    // The scene: the loaded model as a grid of instances, which can be set turning.
    private var cloud: SplatCloud?
    var gridSide = 1
    var spinning = false
    private var spinTime: Float = 0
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
        let lines = ["\(rate)", "\(splatCount.formatted()) splats", "\(visible.formatted()) on screen"]
        let scene = ["G  grid \(gridSide) x \(gridSide)", "P  turning \(spinning ? "on" : "off")"]
        statsLabel.stringValue = (lines + (showOptions ? [""] + renderer.options.summary + scene : ["H  options"])).joined(separator: "\n")
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: Loading

    func open(_ url: URL) {
        do {
            let start = Date()
            let cloud = try loadSplatCloud(url: url)
            try setScene(cloud, side: gridSide)
            camera = Camera()
            camera.frame(center: bounds3D.center, radius: bounds3D.radius)
            window?.title = "\(url.lastPathComponent) — \(cloud.count.formatted()) splats"
            print(String(format: "Loaded %@: %d splats in %.2fs",
                         url.lastPathComponent, cloud.count, Date().timeIntervalSince(start)))
        } catch {
            let alert = NSAlert()
            alert.messageText = "Could not open \(url.lastPathComponent)"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    private func setScene(_ cloud: SplatCloud, side: Int) throws {
        try renderer.setScene(models: [cloud], instances: DemoScene.grid(side: side, radius: cloud.bounds.radius, time: spinTime))
        self.cloud = cloud
        gridSide = side
        bounds3D = renderer.sceneBounds()
        splatCount = cloud.count * side * side
        updateStats()
    }

    @objc func openDocument(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["ply", "splat", "spz"].compactMap { UTType(filenameExtension: $0) }
        panel.allowsOtherFileTypes = true
        if panel.runModal() == .OK, let url = panel.url { open(url) }
    }

    // MARK: Drawing

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        if spinning, let cloud {
            spinTime += Float(min(now - lastFrame, 0.1))
            renderer.setInstances(DemoScene.grid(side: gridSide, radius: cloud.bounds.radius, time: spinTime))
        }
        lastFrame = now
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
            guard let cloud else { return }
            let next = [1: 2, 2: 3, 3: 5][gridSide] ?? 1
            do {
                try setScene(cloud, side: next)
            } catch {
                try? setScene(cloud, side: 1)
            }
            camera.frame(center: bounds3D.center, radius: bounds3D.radius)
            showOptions = true
            updateStats()
        case "p":                          // set the instances turning
            spinning.toggle()
            showOptions = true
            updateStats()
        case "h":                          // show or hide the render options
            showOptions.toggle()
            updateStats()
        case let key?:
            guard renderer.options.handleKey(key) else {
                super.keyDown(with: event)
                return
            }
            showOptions = true
            updateStats()
        default:
            super.keyDown(with: event)
            return
        }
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
