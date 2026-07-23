import Foundation

struct ModelFile: Identifiable, Hashable, Sendable {
    enum Kind: String, Sendable {
        case stl = "STL"
        case threeMF = "3MF"

        var tintName: String {
            switch self {
            case .stl: return "blue"
            case .threeMF: return "orange"
            }
        }
    }

    let url: URL
    let kind: Kind
    let byteCount: Int64
    let modifiedAt: Date?

    var id: URL { url }
    var name: String { url.lastPathComponent }
    var folderPath: String { url.deletingLastPathComponent().path }

    static func make(from url: URL) -> ModelFile? {
        let ext = url.pathExtension.lowercased()
        let kind: Kind
        switch ext {
        case "stl": kind = .stl
        case "3mf": kind = .threeMF
        default: return nil
        }

        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        return ModelFile(
            url: url,
            kind: kind,
            byteCount: Int64(values?.fileSize ?? 0),
            modifiedAt: values?.contentModificationDate
        )
    }
}
