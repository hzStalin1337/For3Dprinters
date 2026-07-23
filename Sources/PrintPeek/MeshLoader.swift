import Foundation
import simd

struct MeshData: Sendable {
    let vertices: [SIMD3<Float>]
    let triangles: [UInt32]

    var triangleCount: Int { triangles.count / 3 }
}

enum MeshLoadError: LocalizedError {
    case unreadable
    case invalidSTL
    case invalid3MF
    case emptyMesh
    case extractionFailed

    var errorDescription: String? {
        switch self {
        case .unreadable: return "Dosya okunamadı. Erişim iznini kontrol edin."
        case .invalidSTL: return "STL verisi geçerli görünmüyor."
        case .invalid3MF: return "3MF içindeki model verisi çözülemedi."
        case .emptyMesh: return "Dosyada görüntülenebilir üçgen yüzey bulunamadı."
        case .extractionFailed: return "3MF arşivi açılamadı."
        }
    }
}

enum MeshLoader {
    static func load(_ url: URL) async throws -> MeshData {
        try await Task.detached(priority: .userInitiated) {
            switch url.pathExtension.lowercased() {
            case "stl": return try STLParser.parse(url)
            case "3mf": return try ThreeMFParser.parse(url)
            default: throw MeshLoadError.unreadable
            }
        }.value
    }
}

private enum STLParser {
    static func parse(_ url: URL) throws -> MeshData {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
            throw MeshLoadError.unreadable
        }
        guard data.count >= 15 else { throw MeshLoadError.invalidSTL }

        if data.count >= 84 {
            let count = Int(readUInt32(data, 80))
            let expected = 84 + count * 50
            if count > 0, expected <= data.count {
                return try parseBinary(data, count: count)
            }
        }
        return try parseASCII(data)
    }

    private static func parseBinary(_ data: Data, count: Int) throws -> MeshData {
        var vertices: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        vertices.reserveCapacity(count * 3)
        indices.reserveCapacity(count * 3)

        for triangle in 0..<count {
            let base = 84 + triangle * 50 + 12
            for vertexIndex in 0..<3 {
                let offset = base + vertexIndex * 12
                let vertex = SIMD3<Float>(
                    readFloat(data, offset),
                    readFloat(data, offset + 4),
                    readFloat(data, offset + 8)
                )
                indices.append(UInt32(vertices.count))
                vertices.append(vertex)
            }
        }
        guard !indices.isEmpty else { throw MeshLoadError.emptyMesh }
        return MeshData(vertices: vertices, triangles: indices)
    }

    private static func parseASCII(_ data: Data) throws -> MeshData {
        guard let text = String(data: data, encoding: .utf8) else {
            throw MeshLoadError.invalidSTL
        }
        var vertices: [SIMD3<Float>] = []
        for line in text.split(whereSeparator: \Character.isNewline) {
            let fields = line.split(whereSeparator: \Character.isWhitespace)
            guard fields.count >= 4, fields[0].lowercased() == "vertex" else { continue }
            guard let x = Float(fields[1]), let y = Float(fields[2]), let z = Float(fields[3]) else { continue }
            vertices.append(SIMD3(x, y, z))
        }
        guard vertices.count >= 3 else { throw MeshLoadError.emptyMesh }
        let usableCount = vertices.count - (vertices.count % 3)
        let trimmed = Array(vertices.prefix(usableCount))
        return MeshData(vertices: trimmed, triangles: (0..<UInt32(trimmed.count)).map { $0 })
    }

    private static func readUInt32(_ data: Data, _ offset: Int) -> UInt32 {
        data.withUnsafeBytes {
            UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
        }
    }

    private static func readFloat(_ data: Data, _ offset: Int) -> Float {
        Float(bitPattern: readUInt32(data, offset))
    }
}

private struct ThreeMFObject {
    var vertices: [SIMD3<Float>] = []
    var triangles: [SIMD3<UInt32>] = []
    var components: [(id: String, transform: simd_float4x4)] = []
}

private final class ThreeMFDelegate: NSObject, XMLParserDelegate {
    var objects: [String: ThreeMFObject] = [:]
    var buildItems: [(id: String, transform: simd_float4x4)] = []
    var currentObjectID: String?

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let name = elementName.lowercased()
        switch name {
        case "object":
            if let id = attributeDict["id"] {
                currentObjectID = id
                objects[id] = ThreeMFObject()
            }
        case "vertex":
            guard let id = currentObjectID,
                  let x = Float(attributeDict["x"] ?? ""),
                  let y = Float(attributeDict["y"] ?? ""),
                  let z = Float(attributeDict["z"] ?? "") else { return }
            objects[id]?.vertices.append(SIMD3(x, y, z))
        case "triangle":
            guard let id = currentObjectID,
                  let v1 = UInt32(attributeDict["v1"] ?? ""),
                  let v2 = UInt32(attributeDict["v2"] ?? ""),
                  let v3 = UInt32(attributeDict["v3"] ?? "") else { return }
            objects[id]?.triangles.append(SIMD3(v1, v2, v3))
        case "component":
            guard let owner = currentObjectID, let objectID = attributeDict["objectid"] else { return }
            objects[owner]?.components.append((objectID, Self.matrix(attributeDict["transform"])))
        case "item":
            guard let objectID = attributeDict["objectid"] else { return }
            buildItems.append((objectID, Self.matrix(attributeDict["transform"])))
        default:
            break
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        if elementName.lowercased() == "object" { currentObjectID = nil }
    }

    private static func matrix(_ string: String?) -> simd_float4x4 {
        guard let string else { return matrix_identity_float4x4 }
        let v = string.split(whereSeparator: \Character.isWhitespace).compactMap { Float($0) }
        guard v.count == 12 else { return matrix_identity_float4x4 }
        return simd_float4x4(columns: (
            SIMD4(v[0], v[1], v[2], 0),
            SIMD4(v[3], v[4], v[5], 0),
            SIMD4(v[6], v[7], v[8], 0),
            SIMD4(v[9], v[10], v[11], 1)
        ))
    }
}

private enum ThreeMFParser {
    static func parse(_ url: URL) throws -> MeshData {
        let manager = FileManager.default
        let temp = manager.temporaryDirectory.appendingPathComponent("PrintPeek-\(UUID().uuidString)")
        try manager.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: temp) }

        let process = Process()
        let errors = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", url.path, temp.path]
        process.standardError = errors
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw MeshLoadError.extractionFailed }

        guard let enumerator = manager.enumerator(at: temp, includingPropertiesForKeys: nil) else {
            throw MeshLoadError.invalid3MF
        }

        let modelURLs = enumerator
            .compactMap { $0 as? URL }
            .filter { $0.pathExtension.lowercased() == "model" }
            .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        guard !modelURLs.isEmpty else { throw MeshLoadError.invalid3MF }

        var vertices: [SIMD3<Float>] = []
        var triangles: [UInt32] = []

        for modelURL in modelURLs {
            guard let parser = XMLParser(contentsOf: modelURL) else { continue }
            let delegate = ThreeMFDelegate()
            parser.shouldProcessNamespaces = true
            parser.delegate = delegate
            guard parser.parse() else { continue }

            let hasLocalBuildGeometry = delegate.buildItems.contains { item in
                delegate.objects[item.id] != nil
            }
            let roots = hasLocalBuildGeometry
                ? delegate.buildItems
                : delegate.objects.keys.map { ($0, matrix_identity_float4x4) }

            func appendObject(_ id: String, transform: simd_float4x4, ancestry: Set<String>) {
                guard !ancestry.contains(id), let object = delegate.objects[id] else { return }
                var nextAncestry = ancestry
                nextAncestry.insert(id)

                if !object.triangles.isEmpty {
                    let offset = UInt32(vertices.count)
                    vertices.append(contentsOf: object.vertices.map {
                        let point = transform * SIMD4($0.x, $0.y, $0.z, 1)
                        return SIMD3(point.x, point.y, point.z)
                    })
                    for triangle in object.triangles {
                        guard triangle.x < object.vertices.count,
                              triangle.y < object.vertices.count,
                              triangle.z < object.vertices.count else { continue }
                        triangles.append(contentsOf: [
                            offset + triangle.x,
                            offset + triangle.y,
                            offset + triangle.z
                        ])
                    }
                }

                for component in object.components {
                    appendObject(
                        component.id,
                        transform: transform * component.transform,
                        ancestry: nextAncestry
                    )
                }
            }

            for root in roots {
                appendObject(root.0, transform: root.1, ancestry: [])
            }
        }
        guard !triangles.isEmpty else { throw MeshLoadError.emptyMesh }
        return MeshData(vertices: vertices, triangles: triangles)
    }
}
