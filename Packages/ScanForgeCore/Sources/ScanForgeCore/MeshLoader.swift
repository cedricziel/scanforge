import Foundation
import ModelIO
import simd

public enum MeshLoaderError: Error, LocalizedError {
    case unsupportedFormat(String)
    case noGeometry(URL)

    public var errorDescription: String? {
        switch self {
        case .unsupportedFormat(let ext): "ModelIO cannot read .\(ext) files"
        case .noGeometry(let url): "\(url.lastPathComponent) contains no triangle geometry"
        }
    }
}

/// Flattens every triangle mesh in a USDZ/OBJ/… file into one mesh in world space.
public enum MeshLoader {
    public static func load(_ url: URL) throws -> TriangleMesh {
        let ext = url.pathExtension.lowercased()
        guard MDLAsset.canImportFileExtension(ext) else { throw MeshLoaderError.unsupportedFormat(ext) }
        let asset = MDLAsset(url: url, vertexDescriptor: nil, bufferAllocator: MDLMeshBufferDataAllocator())
        var result = TriangleMesh()
        for index in 0..<asset.count {
            collect(asset.object(at: index), into: &result)
        }
        guard result.triangleCount > 0 else { throw MeshLoaderError.noGeometry(url) }
        return result
    }

    private static func collect(_ object: MDLObject, into result: inout TriangleMesh) {
        if let mesh = object as? MDLMesh {
            result.append(TriangleMesh(mdlMesh: mesh, transform: MDLTransform.globalTransform(with: object, atTime: 0)))
        }
        for child in object.children.objects {
            collect(child, into: &result)
        }
    }
}

extension TriangleMesh {
    init(mdlMesh: MDLMesh, transform: simd_float4x4) {
        self.init()
        guard let positions = mdlMesh.vertexAttributeData(forAttributeNamed: MDLVertexAttributePosition, as: .float3)
        else { return }
        vertices.reserveCapacity(mdlMesh.vertexCount)
        for i in 0..<mdlMesh.vertexCount {
            let p = positions.dataStart.advanced(by: i * positions.stride).loadUnaligned(as: SIMD3<Float>.self)
            let world = transform * SIMD4(p, 1)
            vertices.append(SIMD3(world.x, world.y, world.z))
        }
        for case let submesh as MDLSubmesh in mdlMesh.submeshes ?? [] where submesh.geometryType == .triangles {
            let buffer = submesh.indexBuffer(asIndexType: .uInt32)
            let map = buffer.map()
            let pointer = map.bytes.bindMemory(to: UInt32.self, capacity: submesh.indexCount)
            indices += UnsafeBufferPointer(start: pointer, count: submesh.indexCount)
        }
    }
}
