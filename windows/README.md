# PrintPeek for Windows

Windows 10/11 için WPF tabanlı PrintPeek sürümü.

## Özellikler

- Tüm bilgisayarda ayrı ayrı STL veya 3MF arama
- Önce İndirilenler, ardından Masaüstü ve diğer sürücüler
- Uygulama içinde döndürülebilir ve yakınlaştırılabilir 3B önizleme
- Bambu Studio'nun dış nesne dosyalı 3MF paketlerini görüntüleme
- Çoklu seçim ve onaydan sonra Windows Geri Dönüşüm Kutusu'na taşıma
- İsim, konum veya dosya türüne göre filtreleme

## Windows'ta geliştirme

Visual Studio 2022 içinde `PrintPeek.Windows.csproj` dosyasını açın veya:

```powershell
dotnet run --project windows/PrintPeek.Windows/PrintPeek.Windows.csproj
```

Tek dosyalık x64 paket oluşturmak için:

```powershell
dotnet publish windows/PrintPeek.Windows/PrintPeek.Windows.csproj -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true
```

GitHub Actions her gönderimde Windows paketini otomatik olarak derler ve indirilebilir artifact olarak ekler.
