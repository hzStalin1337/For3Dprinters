import SwiftUI

struct ContentView: View {
    @StateObject private var model = LibraryViewModel()
    @State private var showDeleteConfirmation = false

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            detail
        }
        .searchable(text: $model.searchText, placement: .sidebar, prompt: "Dosya veya konum ara")
        .toolbar {
            ToolbarItem {
                Button(action: model.chooseFolderAndScan) {
                    Label("Klasör Tara", systemImage: "folder.badge.gearshape")
                }
                .disabled(model.isScanning)
            }
        }
        .alert("Bir sorun oluştu", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("Tamam", role: .cancel) { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
        .confirmationDialog(
            "\(model.markedCount) dosya bilgisayardan silinsin mi?",
            isPresented: $showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Çöp Sepeti'ne Taşı", role: .destructive) {
                model.moveMarkedFilesToTrash()
            }
            Button("Vazgeç", role: .cancel) { }
        } message: {
            Text("Seçilen dosyalar PrintPeek listesinden kaldırılır ve Mac'in Çöp Sepeti'ne taşınır.")
        }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Bilgisayarda model ara")
                    .font(.headline)

                HStack(spacing: 10) {
                    Button { model.scanAll(.threeMF) } label: {
                        Label("Tüm 3MF'leri Bul", systemImage: "cube.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)

                    Button { model.scanAll(.stl) } label: {
                        Label("Tüm STL'leri Bul", systemImage: "cube.transparent.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.blue)
                }
                .controlSize(.large)
                .disabled(model.isScanning)

                Button(action: model.chooseFolderAndScan) {
                    Label("Sadece seçtiğim klasörü tara", systemImage: "folder.badge.gearshape")
                        .frame(maxWidth: .infinity)
                }
                .disabled(model.isScanning)
            }
            .padding(12)
            .background(.bar)

            Divider()

            if model.isScanning {
                ProgressView()
                    .controlSize(.small)
                    .padding(.vertical, 8)
            }

            HStack(spacing: 10) {
                Button(model.markedCount == model.filteredFiles.count && !model.filteredFiles.isEmpty
                       ? "Seçimi Kaldır"
                       : "Görünenleri Seç") {
                    model.toggleAllVisible()
                }
                .disabled(model.filteredFiles.isEmpty || model.isScanning || model.isDeleting)

                Spacer()

                if model.markedCount > 0 {
                    Text("\(model.markedCount) seçildi")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Button(role: .destructive) {
                        showDeleteConfirmation = true
                    } label: {
                        Label("Seçilenleri Sil", systemImage: "trash")
                    }
                    .disabled(model.isDeleting)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)

            List(model.filteredFiles, selection: $model.selection) { file in
                ModelRow(
                    file: file,
                    isMarked: Binding(
                        get: { model.isMarked(file) },
                        set: { model.setMarked(file, marked: $0) }
                    )
                )
                    .tag(file.id)
                    .contextMenu {
                        Button("Finder'da Göster") { model.reveal(file) }
                    }
            }
            .overlay {
                if model.files.isEmpty && !model.isScanning {
                    ContentUnavailableView(
                        "Henüz model yok",
                        systemImage: "cube.transparent",
                        description: Text("Tüm 3MF'leri Bul veya Tüm STL'leri Bul düğmesine basın.")
                    )
                }
            }

            HStack {
                Image(systemName: model.isScanning ? "magnifyingglass" : "checkmark.circle")
                Text(model.statusText)
                    .lineLimit(1)
                Spacer()
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(10)
            .background(.bar)
        }
        .navigationSplitViewColumnWidth(min: 310, ideal: 370, max: 480)
    }

    @ViewBuilder
    private var detail: some View {
        if let file = model.selectedFile {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(file.name)
                            .font(.title2.weight(.semibold))
                            .textSelection(.enabled)
                        Text(file.folderPath)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .textSelection(.enabled)
                    }
                    Spacer()
                    TypeBadge(kind: file.kind)
                    Button("Finder'da Göster") { model.reveal(file) }
                }

                ModelPreview(file: file)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                HStack(spacing: 18) {
                    Label(ByteCountFormatter.string(fromByteCount: file.byteCount, countStyle: .file), systemImage: "externaldrive")
                    if let date = file.modifiedAt {
                        Label(date.formatted(date: .abbreviated, time: .shortened), systemImage: "clock")
                    }
                    Spacer()
                    Label("Sürükleyerek döndür • Kaydırarak yakınlaştır", systemImage: "move.3d")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(18)
        } else {
            ContentUnavailableView(
                "Bir model seçin",
                systemImage: "view.3d",
                description: Text("STL ve 3MF tasarımlarını burada döndürerek inceleyebilirsiniz.")
            )
        }
    }
}

private struct ModelRow: View {
    let file: ModelFile
    @Binding var isMarked: Bool

    var body: some View {
        HStack(spacing: 10) {
            Toggle("Silmek için seç", isOn: $isMarked)
                .labelsHidden()
                .toggleStyle(.checkbox)

            Image(systemName: "cube.fill")
                .font(.title3)
                .foregroundStyle(file.kind == .stl ? .blue : .orange)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(file.name)
                    .fontWeight(.medium)
                    .lineLimit(1)
                Text(file.folderPath)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            TypeBadge(kind: file.kind)
        }
        .padding(.vertical, 4)
    }
}

private struct TypeBadge: View {
    let kind: ModelFile.Kind

    var body: some View {
        Text(kind.rawValue)
            .font(.caption2.bold())
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .foregroundStyle(kind == .stl ? Color.blue : Color.orange)
            .background((kind == .stl ? Color.blue : Color.orange).opacity(0.12))
            .clipShape(Capsule())
    }
}
