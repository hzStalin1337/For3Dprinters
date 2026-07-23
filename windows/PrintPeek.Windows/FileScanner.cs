using System.Collections.Concurrent;
using System.IO;

namespace PrintPeek.Windows;

public sealed record ScanUpdate(string Stage, IReadOnlyList<ModelFileItem> Files);

public static class FileScanner
{
    public static Task<IReadOnlyList<ModelFileItem>> ScanComputerAsync(
        string extension,
        IProgress<ScanUpdate> progress,
        CancellationToken cancellationToken) =>
        Task.Run<IReadOnlyList<ModelFileItem>>(() =>
        {
            extension = extension.TrimStart('.').ToLowerInvariant();
            var found = new ConcurrentDictionary<string, ModelFileItem>(StringComparer.OrdinalIgnoreCase);
            var home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
            var downloads = Path.Combine(home, "Downloads");
            var desktop = Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory);

            ScanFolder(downloads, extension, found, cancellationToken);
            progress.Report(new ScanUpdate(
                $"1/3 • İndirilenler tarandı — {found.Count} dosya",
                Sort(found.Values, downloads, desktop)));

            ScanFolder(desktop, extension, found, cancellationToken);
            progress.Report(new ScanUpdate(
                $"2/3 • Masaüstü tarandı — {found.Count} dosya",
                Sort(found.Values, downloads, desktop)));

            var drives = DriveInfo.GetDrives()
                .Where(drive => drive.IsReady &&
                    (drive.DriveType == DriveType.Fixed || drive.DriveType == DriveType.Removable))
                .ToArray();

            foreach (var drive in drives)
            {
                cancellationToken.ThrowIfCancellationRequested();
                progress.Report(new ScanUpdate(
                    $"3/3 • {drive.Name} sürücüsü taranıyor — {found.Count} dosya",
                    Sort(found.Values, downloads, desktop)));
                ScanFolder(drive.RootDirectory.FullName, extension, found, cancellationToken);
            }

            var result = Sort(found.Values, downloads, desktop);
            progress.Report(new ScanUpdate($"{result.Count} adet {extension.ToUpperInvariant()} bulundu", result));
            return result;
        }, cancellationToken);

    public static Task<IReadOnlyList<ModelFileItem>> ScanFolderAsync(
        string folder,
        IProgress<ScanUpdate> progress,
        CancellationToken cancellationToken) =>
        Task.Run<IReadOnlyList<ModelFileItem>>(() =>
        {
            var found = new ConcurrentDictionary<string, ModelFileItem>(StringComparer.OrdinalIgnoreCase);
            ScanFolder(folder, null, found, cancellationToken);
            var result = found.Values
                .OrderBy(item => item.Name, StringComparer.CurrentCultureIgnoreCase)
                .ToArray();
            progress.Report(new ScanUpdate($"{result.Length} model bulundu", result));
            return result;
        }, cancellationToken);

    private static void ScanFolder(
        string root,
        string? extension,
        ConcurrentDictionary<string, ModelFileItem> found,
        CancellationToken cancellationToken)
    {
        if (!Directory.Exists(root)) return;

        var pending = new Stack<string>();
        pending.Push(root);

        while (pending.Count > 0)
        {
            cancellationToken.ThrowIfCancellationRequested();
            var folder = pending.Pop();

            try
            {
                foreach (var file in Directory.EnumerateFiles(folder))
                {
                    cancellationToken.ThrowIfCancellationRequested();
                    var ext = Path.GetExtension(file).TrimStart('.');
                    var matches = extension is null
                        ? ext.Equals("stl", StringComparison.OrdinalIgnoreCase) ||
                          ext.Equals("3mf", StringComparison.OrdinalIgnoreCase)
                        : ext.Equals(extension, StringComparison.OrdinalIgnoreCase);
                    if (!matches) continue;
                    var item = ModelFileItem.FromPath(file);
                    if (item is not null) found.TryAdd(item.FullPath, item);
                }

                foreach (var child in Directory.EnumerateDirectories(folder))
                {
                    try
                    {
                        var name = Path.GetFileName(child);
                        if (name.Equals("$Recycle.Bin", StringComparison.OrdinalIgnoreCase) ||
                            name.Equals("System Volume Information", StringComparison.OrdinalIgnoreCase))
                            continue;
                        var attributes = File.GetAttributes(child);
                        if ((attributes & FileAttributes.ReparsePoint) == 0) pending.Push(child);
                    }
                    catch
                    {
                        // Korunan veya tarama sırasında kaldırılan klasörleri atla.
                    }
                }
            }
            catch
            {
                // Windows'un erişime kapalı klasörlerini sessizce atla.
            }
        }
    }

    private static IReadOnlyList<ModelFileItem> Sort(
        IEnumerable<ModelFileItem> files,
        string downloads,
        string desktop)
    {
        static bool IsInside(string path, string folder) =>
            path.Equals(folder, StringComparison.OrdinalIgnoreCase) ||
            path.StartsWith(folder.TrimEnd(Path.DirectorySeparatorChar) + Path.DirectorySeparatorChar,
                StringComparison.OrdinalIgnoreCase);

        int Rank(ModelFileItem item) => IsInside(item.FullPath, downloads)
            ? 0
            : IsInside(item.FullPath, desktop) ? 1 : 2;

        return files
            .OrderBy(Rank)
            .ThenBy(item => item.Name, StringComparer.CurrentCultureIgnoreCase)
            .ToArray();
    }
}
