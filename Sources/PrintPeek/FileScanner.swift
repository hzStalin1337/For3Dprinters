import Foundation

enum ScanError: LocalizedError {
    case spotlightFailed(String)

    var errorDescription: String? {
        switch self {
        case .spotlightFailed(let message):
            return "Spotlight taraması tamamlanamadı: \(message)"
        }
    }
}

enum FileScanner {
    static func scanMac(kind: ModelFile.Kind) async throws -> [ModelFile] {
        try await Task.detached(priority: .userInitiated) {
            let process = Process()
            let output = Pipe()
            let errors = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
            let fileExtension = kind == .stl ? "stl" : "3mf"
            process.arguments = ["kMDItemFSName == '*.\(fileExtension)'cd"]
            process.standardOutput = output
            process.standardError = errors

            try process.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()

            guard process.terminationStatus == 0 else {
                let errorData = errors.fileHandleForReading.readDataToEndOfFile()
                let message = String(data: errorData, encoding: .utf8) ?? "Bilinmeyen hata"
                throw ScanError.spotlightFailed(message.trimmingCharacters(in: .whitespacesAndNewlines))
            }

            let paths = String(data: data, encoding: .utf8)?
                .split(whereSeparator: \Character.isNewline)
                .map(String.init) ?? []

            return models(from: paths.map { URL(fileURLWithPath: $0) }, kind: kind)
        }.value
    }

    static func scan(folder: URL, kind: ModelFile.Kind? = nil) async -> [ModelFile] {
        await Task.detached(priority: .userInitiated) {
            scanFolderSynchronously(folder, kind: kind)
        }.value
    }

    private static func scanFolderSynchronously(_ folder: URL, kind: ModelFile.Kind?) -> [ModelFile] {
        let keys: [URLResourceKey] = [
            .isRegularFileKey,
            .isDirectoryKey,
            .isPackageKey,
            .fileSizeKey,
            .contentModificationDateKey
        ]
        let manager = FileManager.default
        guard let enumerator = manager.enumerator(
            at: folder,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles],
            errorHandler: { _, _ in true }
        ) else { return [] }

        var urls: [URL] = []
        for case let url as URL in enumerator {
            if Task.isCancelled { break }
            let ext = url.pathExtension.lowercased()
            let matches = switch kind {
            case .stl: ext == "stl"
            case .threeMF: ext == "3mf"
            case nil: ext == "stl" || ext == "3mf"
            }
            if matches {
                urls.append(url)
            }
        }
        return models(from: urls, kind: kind)
    }

    private static func models(from urls: [URL], kind: ModelFile.Kind?) -> [ModelFile] {
        Array(Set(urls))
            .compactMap(ModelFile.make)
            .filter { kind == nil || $0.kind == kind }
            .sorted {
                $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
    }
}
