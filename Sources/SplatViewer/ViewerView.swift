import AppKit
import MetalKit
import UniformTypeIdentifiers

/// The Metal view: owns the camera, handles input, and redraws on demand.
final class ViewerView: MTKView, MTKViewDelegate {
    private let renderer: Renderer
    private var camera = Camera()
    private var bounds3D: (center: SIMD3<Float>, radius: Float) = (.zero, 1)

    init(renderer: Renderer) {
        self.renderer = renderer
        super.init(frame: NSRect(x: 0, y: 0, width: 960, height: 720), device: renderer.device)
        colorPixelFormat = Renderer.colorFormat
        clearColor = Renderer.background
        isPaused = true                    // draw only when something changes
        enableSetNeedsDisplay = true
        delegate = self
        registerForDraggedTypes([.fileURL])
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: Loading

    func open(_ url: URL) {
        do {
            let start = Date()
            let cloud = try loadSplatCloud(url: url)
            try renderer.setCloud(cloud)
            bounds3D = cloud.bounds
            camera = Camera()
            camera.frame(center: bounds3D.center, radius: bounds3D.radius)
            window?.title = "\(url.lastPathComponent) — \(cloud.count.formatted()) splats"
            print(String(format: "Loaded %@: %d splats in %.2fs",
                         url.lastPathComponent, cloud.count, Date().timeIntervalSince(start)))
            needsDisplay = true
        } catch {
            let alert = NSAlert()
            alert.messageText = "Could not open \(url.lastPathComponent)"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    @objc func openDocument(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["ply", "splat", "spz"].compactMap { UTType(filenameExtension: $0) }
        panel.allowsOtherFileTypes = true
        if panel.runModal() == .OK, let url = panel.url { open(url) }
    }

    // MARK: Drawing

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { needsDisplay = true }

    func draw(in view: MTKView) {
        guard let pass = currentRenderPassDescriptor, let drawable = currentDrawable else { return }
        let size = SIMD2(Float(drawableSize.width), Float(drawableSize.height))
        guard let commands = renderer.draw(camera: camera, pass: pass, size: size) else { return }
        commands.present(drawable)
        commands.commit()
    }

    // MARK: Input

    override var acceptsFirstResponder: Bool { true }

    override func mouseDragged(with event: NSEvent) {
        if event.modifierFlags.contains(.shift) {
            pan(event)
        } else {
            camera.orbit(dx: Float(event.deltaX), dy: Float(event.deltaY))
            needsDisplay = true
        }
    }

    override func rightMouseDragged(with event: NSEvent) { pan(event) }

    private func pan(_ event: NSEvent) {
        camera.pan(dx: Float(event.deltaX), dy: -Float(event.deltaY), viewHeight: Float(bounds.height))
        needsDisplay = true
    }

    override func scrollWheel(with event: NSEvent) {
        let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY * 0.005 : event.scrollingDeltaY * 0.05
        camera.zoom(factor: Float(exp(-delta)))
        needsDisplay = true
    }

    override func magnify(with event: NSEvent) {
        camera.zoom(factor: Float(1 - event.magnification))
        needsDisplay = true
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
        default:
            super.keyDown(with: event)
            return
        }
        needsDisplay = true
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
