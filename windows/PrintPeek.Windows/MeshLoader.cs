using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Windows.Media.Media3D;
using System.Xml;

namespace PrintPeek.Windows;

public sealed record MeshData(List<Point3D> Vertices, List<int> TriangleIndices)
{
    public int TriangleCount => TriangleIndices.Count / 3;
}

public static class MeshLoader
{
    private const int PreviewTriangleLimit = 500_000;

    public static Task<MeshData> LoadAsync(string path, CancellationToken cancellationToken) =>
        Task.Run(() =>
        {
            var extension = Path.GetExtension(path).ToLowerInvariant();
            var mesh = extension switch
            {
                ".stl" => LoadStl(path, cancellationToken),
                ".3mf" => LoadThreeMf(path, cancellationToken),
                _ => throw new InvalidDataException("Desteklenmeyen dosya türü.")
            };
            if (mesh.TriangleCount == 0) throw new InvalidDataException("Görüntülenebilir yüzey bulunamadı.");
            return LimitTriangles(mesh);
        }, cancellationToken);

    private static MeshData LoadStl(string path, CancellationToken cancellationToken)
    {
        using var stream = File.Open(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite);
        if (stream.Length >= 84)
        {
            using var reader = new BinaryReader(stream, System.Text.Encoding.UTF8, leaveOpen: true);
            stream.Position = 80;
            var triangleCount = reader.ReadUInt32();
            if (triangleCount > 0 && 84L + triangleCount * 50L <= stream.Length)
            {
                stream.Position = 84;
                var vertices = new List<Point3D>(checked((int)Math.Min(triangleCount * 3L, int.MaxValue)));
                var indices = new List<int>(vertices.Capacity);
                for (uint triangle = 0; triangle < triangleCount; triangle++)
                {
                    cancellationToken.ThrowIfCancellationRequested();
                    stream.Position += 12; // normal
                    for (var vertex = 0; vertex < 3; vertex++)
                    {
                        vertices.Add(new Point3D(reader.ReadSingle(), reader.ReadSingle(), reader.ReadSingle()));
                        indices.Add(vertices.Count - 1);
                    }
                    stream.Position += 2; // attribute byte count
                }
                return new MeshData(vertices, indices);
            }
        }

        stream.Position = 0;
        using var text = new StreamReader(stream);
        var asciiVertices = new List<Point3D>();
        while (text.ReadLine() is { } line)
        {
            cancellationToken.ThrowIfCancellationRequested();
            var parts = line.Trim().Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries);
            if (parts.Length < 4 || !parts[0].Equals("vertex", StringComparison.OrdinalIgnoreCase)) continue;
            if (TryNumber(parts[1], out var x) && TryNumber(parts[2], out var y) && TryNumber(parts[3], out var z))
                asciiVertices.Add(new Point3D(x, y, z));
        }
        var usable = asciiVertices.Count - asciiVertices.Count % 3;
        asciiVertices.RemoveRange(usable, asciiVertices.Count - usable);
        return new MeshData(asciiVertices, Enumerable.Range(0, usable).ToList());
    }

    private static MeshData LoadThreeMf(string path, CancellationToken cancellationToken)
    {
        var vertices = new List<Point3D>();
        var indices = new List<int>();
        using var archive = ZipFile.OpenRead(path);
        var modelEntries = archive.Entries
            .Where(entry => entry.FullName.EndsWith(".model", StringComparison.OrdinalIgnoreCase))
            .OrderBy(entry => entry.FullName, StringComparer.OrdinalIgnoreCase)
            .ToArray();
        if (modelEntries.Length == 0) throw new InvalidDataException("3MF model dosyası bulunamadı.");

        foreach (var entry in modelEntries)
        {
            cancellationToken.ThrowIfCancellationRequested();
            using var entryStream = entry.Open();
            using var xml = XmlReader.Create(entryStream, new XmlReaderSettings
            {
                IgnoreComments = true,
                IgnoreWhitespace = true,
                DtdProcessing = DtdProcessing.Prohibit
            });
            var objectOffset = vertices.Count;
            while (xml.Read())
            {
                cancellationToken.ThrowIfCancellationRequested();
                if (xml.NodeType != XmlNodeType.Element) continue;
                switch (xml.LocalName.ToLowerInvariant())
                {
                    case "object":
                        objectOffset = vertices.Count;
                        break;
                    case "vertex":
                        if (TryNumber(xml.GetAttribute("x"), out var x) &&
                            TryNumber(xml.GetAttribute("y"), out var y) &&
                            TryNumber(xml.GetAttribute("z"), out var z))
                            vertices.Add(new Point3D(x, y, z));
                        break;
                    case "triangle":
                        if (int.TryParse(xml.GetAttribute("v1"), out var v1) &&
                            int.TryParse(xml.GetAttribute("v2"), out var v2) &&
                            int.TryParse(xml.GetAttribute("v3"), out var v3))
                            indices.AddRange(new[] { objectOffset + v1, objectOffset + v2, objectOffset + v3 });
                        break;
                }
            }
        }
        return new MeshData(vertices, indices);
    }

    private static MeshData LimitTriangles(MeshData mesh)
    {
        if (mesh.TriangleCount <= PreviewTriangleLimit) return mesh;
        var sampled = new List<int>(PreviewTriangleLimit * 3);
        var stride = (double)mesh.TriangleCount / PreviewTriangleLimit;
        for (var index = 0; index < PreviewTriangleLimit; index++)
        {
            var sourceTriangle = Math.Min((int)(index * stride), mesh.TriangleCount - 1);
            var source = sourceTriangle * 3;
            sampled.Add(mesh.TriangleIndices[source]);
            sampled.Add(mesh.TriangleIndices[source + 1]);
            sampled.Add(mesh.TriangleIndices[source + 2]);
        }
        return new MeshData(mesh.Vertices, sampled);
    }

    private static bool TryNumber(string? value, out double number) =>
        double.TryParse(value, NumberStyles.Float, CultureInfo.InvariantCulture, out number);
}
