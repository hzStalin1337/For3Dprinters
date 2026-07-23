using Microsoft.VisualBasic.FileIO;
using Microsoft.Win32;
using System.Collections.ObjectModel;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Data;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Media3D;
using MessageBox = System.Windows.MessageBox;

namespace PrintPeek.Windows;

public partial class MainWindow : Window
{
    private readonly ObservableCollection<ModelFileItem> _items = new();
    private readonly ICollectionView _view;
    private CancellationTokenSource? _scanCancellation;
    private CancellationTokenSource? _previewCancellation;
    private System.Windows.Point? _lastMouse;
    private readonly AxisAngleRotation3D _rotationX = new(new Vector3D(1, 0, 0), 0);
    private readonly AxisAngleRotation3D _rotationY = new(new Vector3D(0, 1, 0), 0);

    public MainWindow()
    {
        InitializeComponent();
        FileList.DataContext = _items;
        _view = CollectionViewSource.GetDefaultView(_items);
        _view.Filter = FilterFile;
    }

    private async void Scan3Mf_Click(object sender, RoutedEventArgs e) => await ScanComputerAsync("3mf");
    private async void ScanStl_Click(object sender, RoutedEventArgs e) => await ScanComputerAsync("stl");

    private async void Folder_Click(object sender, RoutedEventArgs e)
    {
        using var dialog = new System.Windows.Forms.FolderBrowserDialog
        {
            Description = "STL ve 3MF dosyalarının aranacağı klasörü seçin",
            UseDescriptionForTitle = true,
            ShowNewFolderButton = false
        };
        if (dialog.ShowDialog() != System.Windows.Forms.DialogResult.OK) return;
        await RunScanAsync(token => FileScanner.ScanFolderAsync(dialog.SelectedPath, CreateProgress(), token));
    }

    private async Task ScanComputerAsync(string extension) =>
        await RunScanAsync(token => FileScanner.ScanComputerAsync(extension, CreateProgress(), token));

    private async Task RunScanAsync(Func<CancellationToken, Task<IReadOnlyList<ModelFileItem>>> operation)
    {
        _scanCancellation?.Cancel();
        _scanCancellation = new CancellationTokenSource();
        SetScanning(true);
        _items.Clear();
        UpdateSelectionControls();

        try
        {
            await operation(_scanCancellation.Token);
        }
        catch (OperationCanceledException)
        {
            StatusText.Text = "Tarama iptal edildi";
        }
        catch (Exception error)
        {
            StatusText.Text = "Tarama tamamlanamadı";
            MessageBox.Show(this, error.Message, "Tarama hatası", MessageBoxButton.OK, MessageBoxImage.Error);
        }
        finally
        {
            SetScanning(false);
        }
    }

    private IProgress<ScanUpdate> CreateProgress() => new Progress<ScanUpdate>(update =>
    {
        var selectedPath = (FileList.SelectedItem as ModelFileItem)?.FullPath;
        _items.Clear();
        foreach (var file in update.Files) _items.Add(file);
        StatusText.Text = update.Stage;
        _view.Refresh();
        if (selectedPath is not null)
            FileList.SelectedItem = _items.FirstOrDefault(item => item.FullPath == selectedPath);
        UpdateSelectionControls();
    });

    private void SetScanning(bool active)
    {
        ScanProgress.Visibility = active ? Visibility.Visible : Visibility.Collapsed;
        Scan3MfButton.IsEnabled = !active;
        ScanStlButton.IsEnabled = !active;
        FolderButton.IsEnabled = !active;
    }

    private bool FilterFile(object value)
    {
        if (value is not ModelFileItem file) return false;
        var query = SearchBox.Text.Trim();
        return query.Length == 0 ||
               file.Name.Contains(query, StringComparison.CurrentCultureIgnoreCase) ||
               file.Folder.Contains(query, StringComparison.CurrentCultureIgnoreCase) ||
               file.Kind.Contains(query, StringComparison.OrdinalIgnoreCase);
    }

    private void SearchBox_TextChanged(object sender, TextChangedEventArgs e)
    {
        _view?.Refresh();
        UpdateSelectionControls();
    }

    private void MarkedChanged(object sender, RoutedEventArgs e) => UpdateSelectionControls();

    private void SelectAll_Click(object sender, RoutedEventArgs e)
    {
        var visible = _view.Cast<ModelFileItem>().ToArray();
        var shouldSelect = visible.Any(item => !item.IsMarked);
        foreach (var item in visible) item.IsMarked = shouldSelect;
        UpdateSelectionControls();
    }

    private void UpdateSelectionControls()
    {
        var marked = _items.Count(item => item.IsMarked);
        var visible = _view?.Cast<ModelFileItem>().ToArray() ?? Array.Empty<ModelFileItem>();
        SelectedCountText.Text = marked == 0 ? string.Empty : $"{marked} seçildi";
        DeleteButton.Visibility = marked == 0 ? Visibility.Collapsed : Visibility.Visible;
        SelectAllButton.Content = visible.Length > 0 && visible.All(item => item.IsMarked)
            ? "Seçimi Kaldır"
            : "Görünenleri Seç";
    }

    private async void Delete_Click(object sender, RoutedEventArgs e)
    {
        var marked = _items.Where(item => item.IsMarked).ToArray();
        if (marked.Length == 0) return;
        var answer = MessageBox.Show(
            this,
            $"{marked.Length} dosya bilgisayardan silinip Geri Dönüşüm Kutusu'na taşınacak. Devam edilsin mi?",
            "Seçilen dosyaları sil",
            MessageBoxButton.YesNo,
            MessageBoxImage.Warning,
            MessageBoxResult.No);
        if (answer != MessageBoxResult.Yes) return;

        DeleteButton.IsEnabled = false;
        StatusText.Text = $"{marked.Length} dosya Geri Dönüşüm Kutusu'na taşınıyor…";
        var result = await Task.Run(() =>
        {
            var moved = new List<ModelFileItem>();
            var failures = new List<string>();
            foreach (var item in marked)
            {
                try
                {
                    FileSystem.DeleteFile(item.FullPath, UIOption.OnlyErrorDialogs, RecycleOption.SendToRecycleBin);
                    moved.Add(item);
                }
                catch (Exception error)
                {
                    failures.Add($"{item.Name}: {error.Message}");
                }
            }
            return (moved, failures);
        });

        foreach (var item in result.moved) _items.Remove(item);
        DeleteButton.IsEnabled = true;
        UpdateSelectionControls();
        StatusText.Text = $"{result.moved.Count} dosya Geri Dönüşüm Kutusu'na taşındı";
        if (result.failures.Count > 0)
            MessageBox.Show(this, string.Join(Environment.NewLine, result.failures.Take(5)),
                "Bazı dosyalar silinemedi", MessageBoxButton.OK, MessageBoxImage.Warning);
    }

    private async void FileList_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (FileList.SelectedItem is not ModelFileItem file) return;
        ModelNameText.Text = file.Name;
        ModelPathText.Text = file.Folder;
        PreviewMessage.Text = "3B model hazırlanıyor…";
        PreviewMessage.Visibility = Visibility.Visible;
        MeshModel.Content = null;

        _previewCancellation?.Cancel();
        _previewCancellation = new CancellationTokenSource();
        try
        {
            var mesh = await MeshLoader.LoadAsync(file.FullPath, _previewCancellation.Token);
            ShowMesh(mesh);
            PreviewMessage.Visibility = Visibility.Collapsed;
        }
        catch (OperationCanceledException)
        {
        }
        catch (Exception error)
        {
            PreviewMessage.Text = $"Önizleme açılamadı\n{error.Message}";
        }
    }

    private void ShowMesh(MeshData data)
    {
        var geometry = new MeshGeometry3D
        {
            Positions = new Point3DCollection(data.Vertices),
            TriangleIndices = new Int32Collection(data.TriangleIndices)
        };
        geometry.Freeze();
        var material = new DiffuseMaterial(new SolidColorBrush(System.Windows.Media.Color.FromRgb(20, 184, 166)));
        material.Freeze();
        var model = new GeometryModel3D(geometry, material) { BackMaterial = material };

        var bounds = model.Bounds;
        var largest = Math.Max(bounds.SizeX, Math.Max(bounds.SizeY, bounds.SizeZ));
        var scale = largest > 0 ? 1.8 / largest : 1;
        var transforms = new Transform3DGroup();
        transforms.Children.Add(new TranslateTransform3D(
            -(bounds.X + bounds.SizeX / 2),
            -(bounds.Y + bounds.SizeY / 2),
            -(bounds.Z + bounds.SizeZ / 2)));
        transforms.Children.Add(new ScaleTransform3D(scale, scale, scale));
        transforms.Children.Add(new RotateTransform3D(_rotationX));
        transforms.Children.Add(new RotateTransform3D(_rotationY));
        model.Transform = transforms;
        MeshModel.Content = model;
        _rotationX.Angle = -15;
        _rotationY.Angle = 25;
    }

    private void Preview_MouseLeftButtonDown(object sender, MouseButtonEventArgs e)
    {
        _lastMouse = e.GetPosition(PreviewViewport);
        PreviewViewport.CaptureMouse();
    }

    private void Preview_MouseLeftButtonUp(object sender, MouseButtonEventArgs e)
    {
        _lastMouse = null;
        PreviewViewport.ReleaseMouseCapture();
    }

    private void Preview_MouseMove(object sender, System.Windows.Input.MouseEventArgs e)
    {
        if (_lastMouse is not { } previous || e.LeftButton != MouseButtonState.Pressed) return;
        var current = e.GetPosition(PreviewViewport);
        _rotationY.Angle += current.X - previous.X;
        _rotationX.Angle += current.Y - previous.Y;
        _lastMouse = current;
    }

    private void Preview_MouseWheel(object sender, MouseWheelEventArgs e)
    {
        var factor = e.Delta > 0 ? 0.88 : 1.14;
        PreviewCamera.Position = new Point3D(
            PreviewCamera.Position.X * factor,
            PreviewCamera.Position.Y * factor,
            PreviewCamera.Position.Z * factor);
        PreviewCamera.LookDirection = new Vector3D(
            -PreviewCamera.Position.X,
            -PreviewCamera.Position.Y,
            -PreviewCamera.Position.Z);
    }

    private void OpenInExplorer(ModelFileItem file)
    {
        Process.Start(new ProcessStartInfo("explorer.exe", $"/select,\"{file.FullPath}\"")
        {
            UseShellExecute = true
        });
    }
}
