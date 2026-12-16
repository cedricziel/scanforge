import Foundation
import simd

public struct TriangleMesh: Sendable {
    public var vertices: [SIMD3<Float>]
    public var indices: [UInt32]

    public init(vertices: [SIMD3<Float>] = [], indices: [UInt32] = []) {
        self.vertices = vertices
        self.indices = indices
    }

    public var triangleCount: Int { indices.count / 3 }

    public var bounds: Bounds {
        guard var lo = vertices.first else { return Bounds(min: .zero, max: .zero) }
        var hi = lo
        for v in vertices {
            lo = simd_min(lo, v)
            hi = simd_max(hi, v)
        }
        return Bounds(min: lo, max: hi)
    }

    public mutating func append(_ other: TriangleMesh) {
        let offset = UInt32(vertices.count)
        vertices += other.vertices
        indices += other.indices.map { $0 + offset }
    }

    /// Object Capture writes metres with Y up; slicers such as Bambu Studio expect
    /// millimetres with Z up. Converts, applies `scale`, centres on the origin in XY and
    /// rests the lowest point on z = 0.
    public func preparedForPrinting(scale: Float = 1) -> TriangleMesh {
        let factor = 1000 * scale
        var out = self
        out.vertices = vertices.map { SIMD3($0.x, -$0.z, $0.y) * factor }
        let b = out.bounds
        let shift = SIMD3(-b.center.x, -b.center.y, -b.min.z)
        out.vertices = out.vertices.map { $0 + shift }
        return out
    }

    /// The `scale` for `preparedForPrinting` that makes the longest side `millimetres` long.
    public func scale(toLongestSide millimetres: Float) -> Float {
        let size = preparedForPrinting().bounds.size
        let longest = Swift.max(size.x, size.y, size.z)
        return longest > 0 ? millimetres / longest : 1
    }

    public struct Bounds: Sendable, Equatable {
        public var min: SIMD3<Float>
        public var max: SIMD3<Float>
        public var size: SIMD3<Float> { max - min }
        public var center: SIMD3<Float> { (min + max) / 2 }
    }
}
