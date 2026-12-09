<p align="center">
  <img src="docs/icon.png" width="96" height="96" alt="AirTouch Uygulama İkonu" />
</p>

<h1 align="center">AirTouch</h1>

<p align="center">
  <strong>Yerli macOS Multitouch Hareket Motoru ve 34 Düzenli Pencere Yöneticisi</strong><br />
  Swift 6, SwiftUI ve sıfır bellek ayırmalı (zero-allocation) C multitouch köprüsü ile geliştirildi.<br />
  <strong>%100 çevrimdışı · Sıfır telemetri · Abonelik yok · 2,2 MB · GPLv3</strong>
</p>

<p align="center">
  <a href="https://github.com/anilatasever/AirTouch/releases/latest"><img src="https://img.shields.io/github/v/release/anilatasever/AirTouch?label=s%C3%BCr%C3%BCm&color=4f8cff" alt="Son Sürüm" /></a>
  <img src="https://img.shields.io/badge/testler-78%20ge%C3%A7ti%20(ASan%20%C2%B7%20TSan)-22c55e" alt="78 Test Geçti" />
  <a href="SECURITY.md"><img src="https://img.shields.io/badge/g%C3%BCvenlik-22%2F22%20do%C4%9Fruland%C4%B1-22c55e" alt="22 Güvenlik Kontrolü" /></a>
  <img src="https://img.shields.io/badge/macOS-14.0%2B-111520?logo=apple&logoColor=white" alt="macOS 14.0+" />
  <img src="https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white" alt="Swift 6" />
  <img src="https://img.shields.io/badge/a%C4%9F%20eri%C5%9Fimi-0%20bayt%20(%C3%A7evrimd%C4%B1%C5%9F%C4%B1)-22c55e" alt="Sıfır Ağ" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/lisans-GPLv3-blue.svg" alt="GPLv3 Lisansı" /></a>
</p>

<p align="center">
  <a href="https://anilatasever.github.io/AirTouch/"><strong>Web Sitesi</strong></a> ·
  <a href="https://github.com/anilatasever/AirTouch/releases/latest"><strong>v2.0.1 Beta İndir</strong></a> ·
  <a href="SECURITY.md"><strong>Güvenlik Denetimi</strong></a> ·
  <a href="README.md"><strong>English README</strong></a>
</p>

<p align="center">
  <img src="docs/screenshots/airtouch-demo.gif" width="840" alt="AirTouch canlı önizleme" />
</p>

---

## Neden AirTouch?

Mac kullanıcıları genellikle hem trackpad hareketleri hem pencere yönetimi için iki ayrı kapalı kaynak uygulama satın almak zorunda kalıyor. **AirTouch**, ikisini tek bir **2,2 MB**’lık yerli Swift 6 uygulamasında ve tamamen denetlenebilir açık kaynak (GPLv3) koduyla birleştirir:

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

Erişilebilirlik (Accessibility) izni isteyen macOS uygulamalarında kör güven yerine kanıtlanabilir güvenlik sunar. Her sürüm **78 test (ASan + UBSan + TSan)** ve **22 otomatik ikili/kaynak güvenlik kontrolünden** (`./scripts/security_checks.sh`) geçer:

- **Sıfır ağ erişimi:** Derlenen uygulamada `CFNetwork`, `Network.framework`, `WebKit` veya ağ soketi yoktur (`otool -L` ve `nm -u` ile doğrulanır).
- **Sıfır klavye dinleme (Keylogger yok):** Global `keyDown`/`keyUp`/`flagsChanged` event tap maskesi asla kaydedilmez.
- **Secure Event Input Koruması:** Parola alanları, parola yöneticileri ve `sudo` aktifken otomatik duraklatılır.
- **Sertleştirilmiş Derleme:** Hardened Runtime, boş entitlements, Clang Static Analyzer (0 bulgu), TOCTOU korumalı `0600` ayar dosyası.

Detaylar için [`SECURITY.md`](SECURITY.md) dosyasını inceleyin.

---

## Kurulum

### Seçenek 1: Hazır Beta Sürümünü İndir (Apple Silicon · macOS 14+)

1. [**GitHub Releases**](https://github.com/anilatasever/AirTouch/releases/latest) sayfasından `AirTouch-v2.0.1-macOS-arm64.zip` dosyasını indirin.
2. Zip’ten çıkarıp `AirTouch.app` uygulamasını `/Applications` klasörüne taşıyın.
3. **İlk Açılış (İmzasız Açık Kaynak Beta Notu):**
   Apple Developer Notarization ($99/yıl) desteği sağlanana kadar uygulama ad-hoc imzalıdır. İlk açılış için şu iki yoldan birini kullanın:
   - **Sistem Ayarları:** Uygulamayı açmayı deneyin → **Sistem Ayarları → Gizlilik ve Güvenlik → Yine de Aç**
   - **Terminal:**
     ```bash
     xattr -cr /Applications/AirTouch.app
     ```
4. Uygulama içindeki yönlendirmeden **Erişilebilirlik (Accessibility)** iznini verin.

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

## Lisans

AirTouch, **GNU General Public License v3.0 (GPL-3.0)** ile lisanslanmıştır — detaylar için [`LICENSE`](LICENSE) dosyasına bakın.
