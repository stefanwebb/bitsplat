import simd

/// Orbit camera: right-handed, +y up, looking down -z in view space.
struct Camera {
    var target = SIMD3<Float>.zero
    var distance: Float = 3
    var yaw: Float = 0.6
    var pitch: Float = 0.35
    var fovY: Float = 0.7            // radians
    var flipped = false              // turn the model upside down (for odd files)

    mutating func frame(center: SIMD3<Float>, radius: Float) {
        target = flipped ? SIMD3(center.x, -center.y, -center.z) : center
        distance = radius / tan(fovY / 2) * 1.1
    }

    var eye: SIMD3<Float> {
        let direction = SIMD3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
        return target + direction * distance
    }

    /// World (model) -> view matrix.
    var viewMatrix: simd_float4x4 {
        let eye = self.eye
        let z = simd_normalize(eye - target)                 // camera backward
        let x = simd_normalize(simd_cross(SIMD3(0, 1, 0), z))
        let y = simd_cross(z, x)
        let view = simd_float4x4(
            SIMD4(x.x, y.x, z.x, 0),
            SIMD4(x.y, y.y, z.y, 0),
            SIMD4(x.z, y.z, z.z, 0),
            SIMD4(-simd_dot(x, eye), -simd_dot(y, eye), -simd_dot(z, eye), 1))
        let model = flipped ? simd_float4x4(diagonal: SIMD4(1, -1, -1, 1)) : matrix_identity_float4x4
        return view * model
    }

    /// The view as command-line options that bring it back: its direction,
    /// its distance as a multiple of the distance `frame` would choose, and
    /// what it looks at, if that is not the centre it was framed on.
    func arguments(framedOn center: SIMD3<Float>, radius: Float) -> String {
        var framed = self
        framed.frame(center: center, radius: radius)
        var text = String(format: "--yaw %.3f --pitch %.3f --zoom %.3f", yaw, pitch, distance / framed.distance)
        if simd_distance(target, framed.target) > 1e-3 * max(radius, 1e-6) {
            text += String(format: " --target %.3f,%.3f,%.3f", target.x, target.y, target.z)
        }
        return text
    }

    mutating func orbit(dx: Float, dy: Float) {
        yaw -= dx * 0.008
        pitch = min(max(pitch + dy * 0.008, -1.55), 1.55)
    }

    mutating func pan(dx: Float, dy: Float, viewHeight: Float) {
        let unitsPerPoint = 2 * distance * tan(fovY / 2) / max(viewHeight, 1)
        let z = simd_normalize(eye - target)
        let x = simd_normalize(simd_cross(SIMD3(0, 1, 0), z))
        let y = simd_cross(z, x)
        target -= (x * dx + y * dy) * unitsPerPoint
    }

    mutating func zoom(factor: Float) {
        distance = max(distance * factor, 1e-4)
    }
}
