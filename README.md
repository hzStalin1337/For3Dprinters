# PrintPeek — macOS ve Windows

Bilgisayardaki STL ve 3MF dosyalarını bulan ve Bambu Studio'yu açmadan 3B önizleme sunan açık kaynak masaüstü uygulaması.

- `Sources/PrintPeek`: Yerel SwiftUI macOS sürümü
- `windows/PrintPeek.Windows`: Yerel WPF Windows 10/11 sürümü
- `.github/workflows/build.yml`: Her iki platform için otomatik GitHub derlemesi

## Çalıştırma

1. Terminal'de bu klasöre gelin.
2. `./build-app.sh` komutunu çalıştırın.
3. `Build/PrintPeek.app` dosyasını açın.

Alternatif olarak `Package.swift` dosyasını Xcode ile açıp Run düğmesine basabilirsiniz.

Windows kurulum ve derleme bilgileri için [windows/README.md](windows/README.md) dosyasına bakın.

## Tarama seçenekleri

- **Tüm 3MF'leri Bul:** Önce İndirilenler'i, sonra Masaüstü'nü, ardından bilgisayarın geri kalanını tarar.
- **Tüm STL'leri Bul:** Aynı öncelik sırasıyla bilgisayardaki STL dosyalarını bulur.
- **Klasör Tara:** Seçilen klasörü ve alt klasörlerini doğrudan tarar. Spotlight'ta görünmeyen harici diskler için kullanışlıdır.

macOS bazı korumalı klasörleri gizlilik nedeniyle göstermeyebilir. Gerekiyorsa Sistem Ayarları > Gizlilik ve Güvenlik > Tam Disk Erişimi bölümünden PrintPeek'e izin verin.

## Dosya silme

Listedeki seçim kutularıyla birden fazla dosya işaretlenebilir. **Seçilenleri Sil** onaylandığında dosyalar hem listeden kaldırılır hem de Mac'in Çöp Sepeti'ne taşınır; yanlışlıkla silinen dosyalar Finder üzerinden geri alınabilir.
