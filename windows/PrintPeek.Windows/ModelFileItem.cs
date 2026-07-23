using System.ComponentModel;
using System.IO;
using System.Runtime.CompilerServices;

namespace PrintPeek.Windows;

public sealed class ModelFileItem : INotifyPropertyChanged
{
    private bool _isMarked;

    public required string FullPath { get; init; }
    public string Name => Path.GetFileName(FullPath);
    public string Folder => Path.GetDirectoryName(FullPath) ?? string.Empty;
    public string Kind => Path.GetExtension(FullPath).TrimStart('.').ToUpperInvariant();
    public long ByteCount { get; init; }
    public DateTime? ModifiedAt { get; init; }

    public bool IsMarked
    {
        get => _isMarked;
        set
        {
            if (_isMarked == value) return;
            _isMarked = value;
            OnPropertyChanged();
        }
    }

    public event PropertyChangedEventHandler? PropertyChanged;

    private void OnPropertyChanged([CallerMemberName] string? propertyName = null) =>
        PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(propertyName));

    public static ModelFileItem? FromPath(string path)
    {
        try
        {
            var info = new FileInfo(path);
            if (!info.Exists) return null;
            return new ModelFileItem
            {
                FullPath = info.FullName,
                ByteCount = info.Length,
                ModifiedAt = info.LastWriteTime
            };
        }
        catch
        {
            return null;
        }
    }
}
