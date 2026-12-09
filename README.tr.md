<p align="center">
  <img src="docs/icon.png" width="96" height="96" alt="AirTouch Uygulama İkonu" />
</p>

<h1 align="center">AirTouch</h1>

<p align="center">
  <strong>Yerel (native) macOS Multitouch Hareket Motoru ve 34 Yerleşimli Pencere Yöneticisi</strong><br />
  Swift 6, SwiftUI ve bellek ayırmayan (allocation-free) bir C multitouch köprüsü ile geliştirildi.<br />
  <strong>%100 çevrimdışı · Sıfır telemetri · Abonelik yok · 3,4 MB · GPLv3</strong>
</p>

<p align="center">
  <a href="https://github.com/anilatasever/AirTouch/releases/latest"><img src="https://img.shields.io/github/v/release/anilatasever/AirTouch?label=s%C3%BCr%C3%BCm&color=4f8cff" alt="Son Sürüm" /></a>
  <a href="https://github.com/anilatasever/AirTouch/actions/workflows/ci.yml"><img src="https://github.com/anilatasever/AirTouch/actions/workflows/ci.yml/badge.svg?branch=main" alt="CI: testler (ASan · UBSan · TSan) + sertleştirme kontrolleri" /></a>
  <img src="https://img.shields.io/badge/macOS-14.0%2B-111520?logo=apple&logoColor=white" alt="macOS 14.0+" />
  <img src="https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white" alt="Swift 6" />
  <img src="https://img.shields.io/badge/a%C4%9F%20eri%C5%9Fimi-0%20bayt%20(%C3%A7evrimd%C4%B1%C5%9F%C4%B1)-22c55e" alt="Sıfır Ağ" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/lisans-GPLv3-blue.svg" alt="GPLv3 Lisansı" /></a>
</p>

<p align="center">
  <a href="https://anilatasever.github.io/AirTouch/"><strong>Web Sitesi</strong></a> ·
  <a href="https://github.com/anilatasever/AirTouch/releases/latest"><strong>v2.0.2 Beta İndir</strong></a> ·
  <a href="SECURITY.md"><strong>Güvenlik Modeli</strong></a> ·
  <a href="README.md"><strong>English README</strong></a>
</p>

<p align="center">
  <img src="docs/screenshots/airtouch-demo.gif" width="840" alt="AirTouch canlı önizleme" />
</p>

---

## Neden AirTouch?

Mac kullanıcıları genellikle trackpad hareketleri ve pencere yönetimi için iki ayrı uygulama kullanıyor. **AirTouch**, ikisini tek bir **3,4 MB**’lık, tamamen çevrimdışı ve açık kaynak (GPLv3) yerel Swift 6 uygulamasında birleştirir. (Sadece klavyeyle pencere yerleştirme istiyorsanız ücretsiz ve açık kaynak [Rectangle](https://github.com/rxhanson/Rectangle) da harika bir seçenek; AirTouch hareketler ile pencere yönetimini bir arada isteyenler için.)

- **Trackpad Hareketleri (2–5 Parmak):** Dokunma (Tap), fiziksel tık, Tip-Tap (`1+1`, `2+1`, `3+1`), kaydırma, kıstırma/açma, döndürme, bas-tut ve 4 etkileşimli köşe bölgesi.
- **Magic Mouse ve Standart Fare:** Orta dokunma/tık, çok parmak hareketleri, Tip-Tap, yan fare tuşları (`B3–B5`) ve değiştirici tıklamalar (`fn`, `⌃`, `⌥`, `⌘`).
- **34 Pencere Yerleşimi:** Yarılar, çeyrekler, üçte birler, altıda birler, ekranlar arası taşıma, **Drag-to-Snap** yarı saydam cam önizleme, tekrarlı boyut döngüsü, 20 adımlı geri alma ve global Carbon kısayolları.
- **Tek Tık İş Akışı Ön Ayarları (Workflow Presets):** *Tarayıcı Uzmanı*, *Pencere Yönetimi Pro*, *Geliştirici ve Üretkenlik*, *Medya ve Masaüstü* — macOS varsayılan hareketleriyle sıfır çakışmalı hazır paketler.
- **Görsel Kural Stüdyosu ve Touch Studio:** 60fps canlı hareket animasyonları, gerçek zamanlı parmak/avuç içi görselleştirici, dokunsal geri bildirim, HUD, uygulama bazlı kurallar ve sistem çakışma dedektörü.
- **Tam Türkçe ve İngilizce Arayüz.**

---

## Ekran Görüntüleri

| Trackpad Kuralları | Görsel Kural Stüdyosu (Canlı Animasyonlar) |
| :---: | :---: |
| <img src="docs/screenshots/trackpad-rules.png" alt="Trackpad kuralları" /> | <img src="docs/screenshots/rule-studio.png" alt="Görsel Kural Stüdyosu" /> |
| **Pencere Yönetimi (34 Yerleşim)** | **Canlı Touch Studio ve Avuç İçi Reddi** |
| <img src="docs/screenshots/window-manager.png" alt="Pencere yönetimi" /> | <img src="docs/screenshots/touch-visualizer.png" alt="Touch Studio" /> |

---

## Doğrulanabilir Güvenlik ve Gizlilik

Erişilebilirlik (Accessibility) izni isteyen macOS uygulamalarında kör güven yerine kanıtlanabilir güvenlik sunar. Her push’ta [GitHub Actions](https://github.com/anilatasever/AirTouch/actions/workflows/ci.yml) üzerinde **82 test (ASan + UBSan + TSan)** ve **22 otomatik ikili/kaynak sertleştirme kontrolü** (`./scripts/security_checks.sh`) çalışır; sürüm zip’leri etiketlenmiş kaynaktan CI tarafından derlenir.

> Bunlar projenin kendi otomatik kontrolleridir — bağımsız bir güvenlik **denetimi değildir**. Bağımsız incelemelere açığız; bkz. [`SECURITY.md`](SECURITY.md).

- **Sıfır ağ erişimi:** Derlenen uygulamada `CFNetwork`, `Network.framework`, `WebKit` veya ağ soketi yoktur (`otool -L` ve `nm -u` ile doğrulanır).
- **Sıfır klavye dinleme (Keylogger yok):** Global `keyDown`/`keyUp`/`flagsChanged` event tap maskesi asla kaydedilmez.
- **Secure Event Input Koruması:** Parola alanları, parola yöneticileri ve `sudo` aktifken otomatik duraklatılır.
- **Sertleştirilmiş Derleme:** Hardened Runtime, boş entitlements, Clang Static Analyzer (0 bulgu), TOCTOU korumalı `0600` ayar dosyası.

Detaylar için [`SECURITY.md`](SECURITY.md) dosyasını inceleyin.

---

## Bilinen Sınırlamalar

- **Özel Apple framework’ü:** Ham dokunma verisi Apple’ın belgelenmemiş `MultitouchSupport.framework`’ünden gelir (tüm üçüncü parti multitouch araçları bu yöntemi kullanır). Gelecekteki bir macOS güncellemesi hareket girdisini AirTouch güncellenene kadar bozabilir. Pencere yönetimi yalnızca herkese açık Accessibility API’lerini kullanır.
- **Desteklenen sürümler:** macOS 14 Sonoma ve sonrası. Bir macOS güncellemesinden sonra hareketler çalışmazsa lütfen macOS sürümünüzle birlikte [issue açın](https://github.com/anilatasever/AirTouch/issues/new/choose).
- **İmzasız beta:** Developer ID notarization desteklenene kadar ilk açılışta Gatekeeper uyarısı görünür (aşağıya bakın).
- **Güncelleme kontrolü yok:** AirTouch asla internete bağlanmaz, bu yüzden yeni sürümleri kendisi bildiremez. Güncel kalmak için repodaki *Releases* bildirimlerini açın (GitHub → Watch → Custom → Releases).
- **v2.0.1 veya öncesinden yükseltenler:** Uygulama kimliği (bundle ID) değiştiği için macOS Erişilebilirlik iznini bir kez daha ister. Ayarlarınız korunur.
- **Intel Mac:** v2.0.2 ve sonrasındaki hazır paketler **universal**’dır (Apple Silicon + Intel) ve etiketlenmiş kaynaktan GitHub Actions tarafından derlenip doğrulanır.

---

## Kurulum

### Seçenek 1: Hazır Beta Sürümünü İndir (Apple Silicon + Intel · macOS 14+)

1. [**GitHub Releases**](https://github.com/anilatasever/AirTouch/releases/latest) sayfasından `AirTouch-v2.0.2-macOS-universal.zip` dosyasını indirin.
2. **Önerilir — indirdiğiniz dosyayı doğrulayın** (sürüm sayfasındaki `.sha256` dosyasını da indirin):
   ```bash
   shasum -a 256 -c AirTouch-v2.0.2-macOS-universal.zip.sha256
   # v2.0.2 sonrasındaki sürümlerde imzalı GitHub derleme kaynağı (provenance) kaydı da bulunur:
   gh attestation verify AirTouch-*-macOS-universal.zip --repo anilatasever/AirTouch
   ```
   Bu kayıt, zip dosyasının birinin bilgisayarında değil, bu reponun herkese açık GitHub Actions iş akışında etiketlenmiş kaynaktan derlendiğini kanıtlar.
3. Zip’ten çıkarıp `AirTouch.app` uygulamasını `/Applications` klasörüne taşıyın.
4. **İlk Açılış (İmzasız Açık Kaynak Beta Notu):**
   Apple Developer Notarization ($99/yıl) desteği sağlanana kadar uygulama ad-hoc imzalıdır. İlk açılış için şu iki yoldan birini kullanın:
   - **Sistem Ayarları:** Uygulamayı açmayı deneyin → **Sistem Ayarları → Gizlilik ve Güvenlik → Yine de Aç**
   - **Terminal:**
     ```bash
     xattr -dr com.apple.quarantine /Applications/AirTouch.app
     ```
5. Uygulama içindeki yönlendirmeden **Erişilebilirlik (Accessibility)** iznini verin.

### Seçenek 2: Kaynak Koddan Derle

```bash
git clone https://github.com/anilatasever/AirTouch.git
cd AirTouch
./scripts/bundle.sh
./scripts/security_checks.sh
cp -R build/AirTouch.app /Applications/
open /Applications/AirTouch.app
```

---

## Projeyi Destekleyin

- Bu repoya **yıldız verin**, böylece daha fazla Mac kullanıcısı çevrimdışı ve açık kaynak bir alternatif bulabilir.
- Notarization masrafına katkı için **[sponsor olun](https://github.com/sponsors/anilatasever)**.
- Hata, öneri ve hareket fikirlerinizi [Issues](https://github.com/anilatasever/AirTouch/issues) veya [Discussions](https://github.com/anilatasever/AirTouch/discussions) üzerinden paylaşın.

---

## Lisans

AirTouch, **GNU General Public License v3.0 (GPL-3.0)** ile lisanslanmıştır — detaylar için [`LICENSE`](LICENSE) dosyasına bakın.
