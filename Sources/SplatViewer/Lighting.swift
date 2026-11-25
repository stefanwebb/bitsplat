import Foundation
import simd

/// A light in the scene besides the sun. Positions and sizes are in units of
/// the scene's radius, from its centre, so that the same lamp suits any model.
struct Lamp: Equatable {
    enum Kind: UInt32 { case point = 1, spot = 2, area = 3 }
    /// A pattern a spot lamp throws, as if shone through a cut-out.
    enum Cookie: String, CaseIterable { case none, bars, leaves, dots, window }

    var kind = Kind.point
    var position = SIMD3<Float>(1, 1, 1)
    var color = SIMD3<Float>(1, 0.85, 0.6)
    var range: Float = 2.5                      // where its light has faded out
    var target = SIMD3<Float>.zero              // what a spot or area lamp faces
    var angle: Float = 0.5                      // a spot's half-angle, radians
    var cookie = Cookie.none
    var size = SIMD2<Float>(0.5, 0.5)           // an area lamp's width and height

    /// Parses the numbers after --lamp, --spot or --area.
    static func parse(kind: Kind, _ text: String) throws -> Lamp {
        let parts = text.split(separator: ",").map(String.init)
        let numbers = parts.compactMap(Float.init)
        var lamp = Lamp(kind: kind)
        func vector(_ at: Int) -> SIMD3<Float> { SIMD3(numbers[at], numbers[at + 1], numbers[at + 2]) }
        switch kind {
        case .point:
            guard [3, 6, 7].contains(numbers.count), numbers.count == parts.count else { throw LoadError("--lamp expects X,Y,Z[,R,G,B[,RANGE]]") }
            lamp.position = vector(0)
            if numbers.count >= 6 { lamp.color = vector(3) }
            if numbers.count == 7 { lamp.range = numbers[6] }
        case .spot:
            let cookie = parts.count == 8 ? Cookie(rawValue: parts[7]) : Cookie.none
            guard numbers.count == 7, parts.count == 7 || parts.count == 8, let cookie else {
                throw LoadError("--spot expects X,Y,Z,TX,TY,TZ,ANGLE[,\(Cookie.allCases.map(\.rawValue).joined(separator: "|"))]")
            }
            lamp.position = vector(0)
            lamp.target = vector(3)
            lamp.angle = numbers[6] * .pi / 180
            lamp.cookie = cookie
            lamp.range = 4
        case .area:
            guard [5, 8].contains(numbers.count), numbers.count == parts.count else { throw LoadError("--area expects X,Y,Z,W,H[,R,G,B]") }
            lamp.position = vector(0)
            lamp.size = SIMD2(numbers[3], numbers[4])
            if numbers.count == 8 { lamp.color = SIMD3(numbers[5], numbers[6], numbers[7]) }
            lamp.range = 4
        }
        return lamp
    }

    /// The lamp as the cull pass reads it, in view space.
    func gpu(view: simd_float4x4, center: SIMD3<Float>, radius: Float) -> GPULamp {
        func point(_ p: SIMD3<Float>) -> SIMD3<Float> { (view * SIMD4(center + p * radius, 1)).xyz }
        func direction(_ d: SIMD3<Float>) -> SIMD3<Float> { simd_normalize((view * SIMD4(d, 0)).xyz) }
        let at = point(position)
        let toward = simd_length(target - position) > 1e-6 ? simd_normalize(target - position) : SIMD3(0, -1, 0)
        let side = simd_normalize(simd_cross(abs(toward.y) > 0.95 ? SIMD3(1, 0, 0) : SIMD3(0, 1, 0), toward))
        let up = simd_cross(toward, side)
        let halfWidth = kind == .area ? size.x * 0.5 * radius : 1, halfHeight = kind == .area ? size.y * 0.5 * radius : 1
        return GPULamp(position: SIMD4(at, Float(kind.rawValue)),
                       color: SIMD4(color, range * radius),
                       axis: SIMD4(direction(toward), cos(angle)),
                       across: SIMD4(direction(side) * halfWidth, Float(Cookie.allCases.firstIndex(of: cookie)!)),
                       up: SIMD4(direction(up) * halfHeight, tan(angle)))
    }
}

/// Must match `Lamp` in Shaders.metal.
struct GPULamp {
    var position: SIMD4<Float>      // view space; w: kind
    var color: SIMD4<Float>         // w: range
    var axis: SIMD4<Float>          // the way it faces; w: cosine of a spot's half-angle
    var across: SIMD4<Float>        // an area's half-width (a spot's side); w: cookie
    var up: SIMD4<Float>            // an area's half-height (a spot's up); w: tangent of a spot's half-angle
}
