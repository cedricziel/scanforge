import Foundation
import simd

/// Binary STL. Units are whatever the mesh carries; slicers assume millimetres.
public enum STLWriter {
    public static func data(for mesh: TriangleMesh) -> Data {
        var data = Data(count: 80)
        data.append(littleEndian: UInt32(mesh.triangleCount))
        data.reserveCapacity(84 + mesh.triangleCount * 50)
        for t in 0..<mesh.triangleCount {
            let a = mesh.vertices[Int(mesh.indices[t * 3])]
            let b = mesh.vertices[Int(mesh.indices[t * 3 + 1])]
            let c = mesh.vertices[Int(mesh.indices[t * 3 + 2])]
            let n = simd_normalize(simd_cross(b - a, c - a))
            for v in [n.x.isNaN ? SIMD3<Float>.zero : n, a, b, c] {
                data.append(littleEndian: v.x.bitPattern)
                data.append(littleEndian: v.y.bitPattern)
                data.append(littleEndian: v.z.bitPattern)
            }
            data.append(littleEndian: UInt16(0))
        }
        return data
    }
}

/// Minimal 3MF package (core spec): one object, millimetres.
public enum ThreeMFWriter {
    public static func data(for mesh: TriangleMesh, name: String = "Scan") -> Data {
        var model = """
            <?xml version="1.0" encoding="UTF-8"?>
            <model unit="millimeter" xml:lang="en-US" xmlns="http://schemas.microsoft.com/3dmanufacturing/core/2015/02">
            <resources><object id="1" type="model" name="\(name.xmlEscaped)"><mesh><vertices>

            """
        model.reserveCapacity(mesh.vertices.count * 48 + mesh.triangleCount * 40)
        for v in mesh.vertices {
            model += "<vertex x=\"\(v.x)\" y=\"\(v.y)\" z=\"\(v.z)\"/>\n"
        }
        model += "</vertices><triangles>\n"
        for t in 0..<mesh.triangleCount {
            model += "<triangle v1=\"\(mesh.indices[t * 3])\" v2=\"\(mesh.indices[t * 3 + 1])\" v3=\"\(mesh.indices[t * 3 + 2])\"/>\n"
        }
        model += "</triangles></mesh></object></resources><build><item objectid=\"1\"/></build></model>\n"

        let contentTypes = """
            <?xml version="1.0" encoding="UTF-8"?>
            <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
            <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
            <Default Extension="model" ContentType="application/vnd.ms-package.3dmanufacturing-3dmodel+xml"/>
            </Types>
            """
        let rels = """
            <?xml version="1.0" encoding="UTF-8"?>
            <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
            <Relationship Target="/3D/3dmodel.model" Id="rel0" Type="http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel"/>
            </Relationships>
            """
        var zip = ZipWriter()
        zip.add("[Content_Types].xml", Data(contentTypes.utf8))
        zip.add("_rels/.rels", Data(rels.utf8))
        zip.add("3D/3dmodel.model", Data(model.utf8))
        return zip.finish()
    }
}

public enum PrintFormat: String, CaseIterable, Sendable {
    case stl, threeMF = "3mf"

    public func data(for mesh: TriangleMesh, name: String) -> Data {
        switch self {
        case .stl: STLWriter.data(for: mesh)
        case .threeMF: ThreeMFWriter.data(for: mesh, name: name)
        }
    }
}

extension String {
    var xmlEscaped: String {
        replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
}

extension Data {
    mutating func append<T: FixedWidthInteger>(littleEndian value: T) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}
