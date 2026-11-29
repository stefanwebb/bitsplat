import Foundation
import simd

/// One placement of a model in the scene.
struct SplatInstance {
    var model: Int                  // index into the scene's models
    var transform: simd_float4x4    // model -> world; any affine transform
}

/// Must match `Instance` in Shaders.metal: what the cull pass needs to place
/// one instance's splats, rebuilt whenever the camera or the instance moves.
struct GPUInstance {
    var modelView: simd_float4x4    // model -> view
    var normal0: SIMD4<Float>       // columns of the matrix taking model-space normals to view space
    var normal1: SIMD4<Float>
    var normal2: SIMD4<Float>
    var eye: SIMD4<Float>           // the camera's position in model space
    var first: UInt32               // number of the instance's first splat among all instances' splats
    var splat: UInt32               // index of the model's first splat in the splat buffer
    var count: UInt32
    var flags: UInt32 = 0           // bit 0: drop splats that face away (INSTANCE_CULL_BACK)
    var index: UInt32 = 0           // its place among the scene's instances, culled or not
    var pad0: UInt32 = 0, pad1: UInt32 = 0, pad2: UInt32 = 0
    var bounds = SIMD4<Float>.zero  // its model's bounding sphere in model space
}

extension simd_float4x4 {
    var linear: simd_float3x3 {
        simd_float3x3(SIMD3(columns.0.x, columns.0.y, columns.0.z),
                      SIMD3(columns.1.x, columns.1.y, columns.1.z),
                      SIMD3(columns.2.x, columns.2.y, columns.2.z))
    }

    static func translation(_ t: SIMD3<Float>) -> simd_float4x4 {
        var m = matrix_identity_float4x4
        m.columns.3 = SIMD4(t, 1)
        return m
    }

    static func rotationY(_ angle: Float) -> simd_float4x4 {
        simd_float4x4(simd_quatf(angle: angle, axis: SIMD3(0, 1, 0)))
    }

    static func scale(_ s: SIMD3<Float>) -> simd_float4x4 {
        simd_float4x4(diagonal: SIMD4(s, 1))
    }
}

extension simd_float3x3 {
    /// The most this matrix can stretch a vector (its largest singular
    /// value), found by power iteration.
    var largestStretch: Float {
        let square = transpose * self
        var v = SIMD3<Float>(0.577, 0.577, 0.577)
        for _ in 0..<12 {
            let next = square * v
            let length = simd_length(next)
            if length < 1e-30 { return 0 }
            v = next / length
        }
        return simd_length(self * v)
    }
}

/// Demo scenes built from one model.
enum DemoScene {
    /// `side` x `side` copies of a model on the ground plane, each turned and
    /// scaled a little differently. With `time` they spin, alternate ones in
    /// opposite directions. A single copy is neither turned at time 0 nor
    /// scaled, but spins like the rest.
    static func grid(side: Int, radius: Float, time: Float = 0) -> [SplatInstance] {
        let spacing = radius * 2.4
        var instances: [SplatInstance] = []
        for row in 0..<side {
            for column in 0..<side {
                let index = row * side + column
                let offset = SIMD3((Float(column) - Float(side - 1) / 2) * spacing, 0,
                                   (Float(row) - Float(side - 1) / 2) * spacing)
                let turn = Float(index) * 0.9 + time * ((row + column) % 2 == 0 ? 0.8 : -0.5)
                // Every third copy is squashed or stretched, to exercise non-uniform scale.
                let size: SIMD3<Float> = index % 3 == 1 ? SIMD3(1.15, 0.7, 1.15)
                                       : index % 3 == 2 ? SIMD3(0.8, 1.2, 0.8) : SIMD3(repeating: 1)
                instances.append(SplatInstance(model: 0, transform: .translation(offset) * .rotationY(turn) * .scale(size)))
            }
        }
        return instances
    }
}

/// What is on show: a model from a file, or a built-in generated model.
enum SceneContent {
    case cloud(SplatCloud, name: String)
    case bound(BoundModel, name: String)        // a mesh from a file, covered in splats
    case demo(DemoModel)

    /// A model file: a splat cloud (.ply, .splat, .spz) or a mesh (.glb).
    static func file(_ url: URL) throws -> SceneContent {
        let start = try FileHandle(forReadingFrom: url).read(upToCount: 4) ?? Data()
        if start == Data("glTF".utf8) || url.pathExtension.lowercased() == "glb" {
            return .bound(try BoundModel(glb: url), name: url.lastPathComponent)
        }
        return .cloud(try loadSplatCloud(url: url), name: url.lastPathComponent)
    }

    static let demos = DemoModel.names + ["opal", "galaxy"]

    static func demo(_ name: String) throws -> SceneContent {
        if name == "opal" { return .cloud(Opal.cloud(), name: "opal demo") }       // a cloud, for its spherical harmonics
        if name == "galaxy" { return .cloud(Galaxy.cloud(), name: "galaxy demo") }
        guard let model = DemoModel.named(name) else {
            throw LoadError("Unknown demo \(name). The demos are: \(demos.joined(separator: ", ")).")
        }
        return .demo(model)
    }

    var name: String {
        switch self {
        case .cloud(_, let name), .bound(_, let name): return name
        case .demo(let demo): return "\(demo.name) demo"
        }
    }

    /// Splats in one copy of the model.
    var splatCount: Int {
        switch self {
        case .cloud(let cloud, _): return cloud.count
        case .bound(let model, _): return model.splats.count
        case .demo(let demo): return demo.model.splats.count
        }
    }

    /// The model's size, for spacing a grid of copies.
    var radius: Float {
        switch self {
        case .cloud(let cloud, _): return cloud.bounds.radius
        case .bound(let model, _): return model.bounds.radius
        case .demo(let demo): return demo.model.bounds.radius
        }
    }

    /// Whether the model itself moves over time (as opposed to its instances).
    var isAnimated: Bool {
        if case .demo(let demo) = self { return demo.isAnimated }
        return false
    }

    /// Makes this the renderer's scene, as a grid of `side` x `side` copies.
    func install(in renderer: Renderer, side: Int, turned time: Float = 0) throws {
        let instances = DemoScene.grid(side: side, radius: radius, time: time)
        switch self {
        case .cloud, .bound:
            if case .cloud(let cloud, _) = self { try renderer.setScene(models: [cloud], instances: instances) }
            if case .bound(let model, _) = self { try renderer.setScene(models: [], bound: [model], instances: instances) }
            renderer.options.sky = nil
            renderer.options.horizon = nil
            renderer.options.sceneLamps = []
            renderer.options.effects.waterLevel = nil
        case .demo(let demo):
            try renderer.setScene(models: [], bound: [demo.model], instances: instances)
            renderer.options.sky = demo.sky
            renderer.options.horizon = demo.horizon
            renderer.options.sceneLamps = demo.lamps?(nil) ?? []
            renderer.options.effects.waterLevel = demo.water
        }
    }

    /// Poses an animated model for a moment in time; nil is its rest pose.
    func pose(in renderer: Renderer, time: Float?) {
        if case .demo(let demo) = self {
            let moment = time.map(renderer.options.effects.stepped)
            renderer.setPose(demo.pose(moment), ofBound: 0)
            if let lamps = demo.lamps { renderer.options.sceneLamps = lamps(moment) }
        }
        renderer.time = time ?? 0
    }
}
