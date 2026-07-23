import AppKit
import Foundation

@MainActor
final class LibraryViewModel: ObservableObject {
    @Published private(set) var files: [ModelFile] = []
    @Published var selection: ModelFile.ID?
    @Published var markedForDeletion: Set<ModelFile.ID> = []
    @Published var searchText = ""
    @Published private(set) var isScanning = false
    @Published private(set) var isDeleting = false
    @Published private(set) var statusText = "Taramaya hazır"
    @Published var errorMessage: String?

    var filteredFiles: [ModelFile] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return files }
        return files.filter {
            $0.name.localizedCaseInsensitiveContains(query) ||
            $0.folderPath.localizedCaseInsensitiveContains(query) ||
            $0.kind.rawValue.localizedCaseInsensitiveContains(query)
        }
    }

    var selectedFile: ModelFile? {
        guard let selection else { return nil }
        return files.first { $0.id == selection }
    }

    var markedCount: Int { markedForDeletion.count }

    func scanAll(_ kind: ModelFile.Kind) {
        guard !isScanning else { return }
        isScanning = true
        files = []
        selection = nil
        markedForDeletion = []
        errorMessage = nil

        Task {
            let home = FileManager.default.homeDirectoryForCurrentUser
            let downloads = home.appendingPathComponent("Downloads", isDirectory: true)
            let desktop = home.appendingPathComponent("Desktop", isDirectory: true)

            statusText = "1/3 • İndirilenler içindeki \(kind.rawValue) dosyaları taranıyor…"
            let downloadedFiles = await FileScanner.scan(folder: downloads, kind: kind)
            files = prioritized(downloadedFiles)
            selection = files.first?.id

            statusText = "2/3 • Masaüstü içindeki \(kind.rawValue) dosyaları taranıyor…"
            let desktopFiles = await FileScanner.scan(folder: desktop, kind: kind)
            files = prioritized(files + desktopFiles)
            selection = selection ?? files.first?.id

            statusText = "3/3 • Bilgisayarın geri kalanındaki \(kind.rawValue) dosyaları aranıyor…"
            do {
                let computerFiles = try await FileScanner.scanMac(kind: kind)
                files = prioritized(files + computerFiles)
                selection = selection ?? files.first?.id
                statusText = files.isEmpty
                    ? "Hiç \(kind.rawValue) dosyası bulunamadı"
                    : "\(files.count) adet \(kind.rawValue) dosyası bulundu"
            } catch {
                statusText = files.isEmpty
                    ? "Tarama tamamlanamadı"
                    : "\(files.count) dosya bulundu; genel tarama tamamlanamadı"
                errorMessage = error.localizedDescription
            }
            isScanning = false
        }
    }

    func chooseFolderAndScan() {
        let panel = NSOpenPanel()
        panel.title = "Taranacak klasörü seç"
        panel.prompt = "Bu Klasörü Tara"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false

        guard panel.runModal() == .OK, let folder = panel.url else { return }
        runScan(label: "\(folder.lastPathComponent) taranıyor…") {
            await FileScanner.scan(folder: folder)
        }
    }

    func reveal(_ file: ModelFile) {
        NSWorkspace.shared.activateFileViewerSelecting([file.url])
    }

    func isMarked(_ file: ModelFile) -> Bool {
        markedForDeletion.contains(file.id)
    }

    func setMarked(_ file: ModelFile, marked: Bool) {
        if marked {
            markedForDeletion.insert(file.id)
        } else {
            markedForDeletion.remove(file.id)
        }
    }

    func toggleAllVisible() {
        let visibleIDs = Set(filteredFiles.map(\.id))
        if !visibleIDs.isEmpty, visibleIDs.isSubset(of: markedForDeletion) {
            markedForDeletion.subtract(visibleIDs)
        } else {
            markedForDeletion.formUnion(visibleIDs)
        }
    }

    func moveMarkedFilesToTrash() {
        guard !isDeleting else { return }
        let targets = files.filter { markedForDeletion.contains($0.id) }.map(\.url)
        guard !targets.isEmpty else { return }

        isDeleting = true
        statusText = "\(targets.count) dosya Çöp Sepeti'ne taşınıyor…"

        Task {
            let result = await Task.detached(priority: .userInitiated) {
                var moved: [URL] = []
                var failures: [String] = []
                let manager = FileManager.default

                for url in targets {
                    do {
                        var resultingURL: NSURL?
                        try manager.trashItem(at: url, resultingItemURL: &resultingURL)
                        moved.append(url)
                    } catch {
                        failures.append("\(url.lastPathComponent): \(error.localizedDescription)")
                    }
                }
                return (moved, failures)
            }.value

            let movedIDs = Set(result.0)
            files.removeAll { movedIDs.contains($0.id) }
            markedForDeletion.subtract(movedIDs)
            if let selection, movedIDs.contains(selection) {
                self.selection = files.first?.id
            }
            isDeleting = false

            if result.1.isEmpty {
                statusText = "\(result.0.count) dosya Çöp Sepeti'ne taşındı"
            } else {
                statusText = "\(result.0.count) dosya silindi, \(result.1.count) dosya silinemedi"
                errorMessage = result.1.prefix(3).joined(separator: "\n")
            }
        }
    }

    private func prioritized(_ input: [ModelFile]) -> [ModelFile] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let downloads = home.appendingPathComponent("Downloads", isDirectory: true).standardizedFileURL.path
        let desktop = home.appendingPathComponent("Desktop", isDirectory: true).standardizedFileURL.path

        func rank(_ file: ModelFile) -> Int {
            let path = file.url.standardizedFileURL.path
            if path == downloads || path.hasPrefix(downloads + "/") { return 0 }
            if path == desktop || path.hasPrefix(desktop + "/") { return 1 }
            return 2
        }

        return Array(Dictionary(grouping: input, by: \.url).compactMap { $0.value.first })
            .sorted {
                let leftRank = rank($0)
                let rightRank = rank($1)
                if leftRank != rightRank { return leftRank < rightRank }
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
    }

    private func runScan(
        label: String,
        operation: @escaping @Sendable () async throws -> [ModelFile]
    ) {
        guard !isScanning else { return }
        isScanning = true
        statusText = label
        errorMessage = nil

        Task {
            do {
                let result = try await operation()
                files = result
                selection = result.first?.id
                markedForDeletion = []
                statusText = result.isEmpty
                    ? "STL veya 3MF dosyası bulunamadı"
                    : "\(result.count) model bulundu"
            } catch {
                statusText = "Tarama başarısız"
                errorMessage = error.localizedDescription
            }
            isScanning = false
        }
    }
}
