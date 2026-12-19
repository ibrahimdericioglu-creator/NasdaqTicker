# NasdaqTicker — macOS Canlı NASDAQ-100 Hisse Bandı

macOS (13+) masaüstünün üstünde veya altında sürekli kayan, **Finnhub** üzerinden canlı fiyat gösteren şeffaf, kenarlıksız (tıklama geçiren) menü çubuğu uygulaması.

## Özellikler

- **Her Zaman Üstte & Tıklama Geçirir (`NSPanel`):** Tüm Space'lerin ve tam ekran uygulamaların üstünde durur. Varsayılan olarak bir hisseye veya `NDX 100` rozetine tıklayınca Google Chrome'da açılır; menü çubuğundan veya Ayarlar'dan kapatıldığında tıklama geçirme (`ignoresMouseEvents = true`) moduna döner. Menüden **"Konumu Düzenle"** açılarak sürüklenip bırakılabilir.
- **Tıklayınca Chrome'da Açma & Üzerinde Duraklatma:** Fare bandın üzerindeyken kaydırma otomatik duraklar; tıklanan hisse (veya `NDX 100` endeksi) Google Chrome'da açılır (Chrome yüklü değilse varsayılan tarayıcı kullanılır). Site seçimi Ayarlar'dan yapılabilir (Yahoo Finance varsayılan; Google Finance, TradingView, Finviz, Bloomberg).
- **Bloomberg Esinli Görünüm & Pürüzsüz Kaydırma:** Koyu obsidyen zemin, kehribar `NDX 100` başlık bloğu, üst/alt yayın çizgileri, `TimelineView` + `SF Mono` yazı tipiyle akıcı yatay kaydırma, fiyat değişiminde kısa yeşil/kırmızı yanıp sönme (flash) efekti ve kenarlarda yumuşak geçiş maskesi.
- **Nasdaq Endeks Simgesi:** Finder ve uygulama paketi için Nasdaq şerit sembollü özel uygulama ikonu (`AppIcon.icns`) ile açık/koyu temaya uyumlu özel menü çubuğu simgesi.
- **Finnhub Ücretsiz Planına Uygun Hibrit Veri:**
  - En yüksek ağırlıklı **ilk 50 sembol** WebSocket (`wss://ws.finnhub.io`) ile anlık takip edilir.
  - Kalan semboller `RateLimiter` aktörü üzerinden **en fazla 55 istek/dk** (5 istek güvenlik payı) ve **en fazla 5 istek/sn** sınırıyla REST `/api/v1/quote` üzerinden sırayla güncellenir.
  - Önceki kapanış (`pc`) değerleri New York (`America/New_York`) işlem gününe göre önbelleklenir ve gün değiştiğinde yenilenir.
  - Son fiyatlar diske önbelleğe alınır; uygulama açılır açılmaz bant dolu görünür.
- **Piyasa Saatleri & Ağ Yönetimi:** `/stock/market-status?exchange=US` ile tatil ve seans takibi (seans dışı `KAPALI` etiketi ve 5 dakikalık REST güncellemesi), `NWPathMonitor` ile çevrimdışı duraklatma, Mac uyanınca WebSocket yenileme ve HTTP 429 için 60 saniye bekleme.
- **Güvenli Saklama:** API anahtarı macOS **Anahtar Zinciri (Keychain)** içinde saklanır; koda, diske veya loglara yazılmaz.

---

## Finnhub Ücretsiz API Anahtarı Nasıl Alınır?

1. [https://finnhub.io/register](https://finnhub.io/register) adresine gidin ve ücretsiz hesap oluşturun (kredi kartı gerekmez).
2. Giriş yaptıktan sonra **Dashboard** ekranındaki **API Key** değerini kopyalayın.
3. Uygulama ilk açıldığında ayar penceresi otomatik açılacaktır. Anahtarı **Finnhub API Anahtarı** alanına yapıştırıp **"Kaydet ve Bağlan"** butonuna basın.

### Finnhub Ücretsiz Plan Limitleri ve Lisans Notu

- **Kullanım Koşulu:** Finnhub ücretsiz planı **yalnızca kişisel (ticari olmayan) kullanım** içindir.
- **REST Limiti:** Dakikada **60 istek** ve tüm planlarda saniyede **30 istek** sınırı vardır. Bu uygulama limit aşımını önlemek için REST hızını **55 istek/dk** ve **5 istek/sn** ile sınırlar.
- **WebSocket Limiti:** Ücretsiz planda aynı anda en fazla **50 sembol** ve **1 aktif WebSocket bağlantısı** desteklenir. Uygulama kodda `maxWebSocketSymbols = 50` sınırını sabit olarak zorunlu kılar.

---

## Gereksinimler

- **macOS 13.0 (Ventura)** veya üzeri
- **Xcode** veya **Xcode Command Line Tools** (`swift` derleyicisi ve `codesign` için)

Command Line Tools kurulu değilse Terminal'de çalıştırın:

```bash
xcode-select --install
```

---

## Derleme ve Çalıştırma

Proje klasörüne girip derleme scriptini çalıştırın:

```bash
cd /path/to/NasdaqTicker
swift build
./build_app.sh
open NasdaqTicker.app
```

> Not: `./build_app.sh` release derlemesi alır, `NasdaqTicker.app` paketini `Info.plist` (`LSUIElement = YES`, `com.local.nasdaqticker`, `CFBundleIconFile = AppIcon`) ve `nasdaq100.json` ile oluşturur, `Resources/AppIcon.png` dosyasından macOS yerleşik `sips`/`iconutil` araçlarıyla `AppIcon.icns` üretir ve ardından ad-hoc imzalar (`codesign --force --deep -s -`).

---

## Applications Klasörüne Taşıma

Uygulamayı kalıcı olarak kullanmak için `Applications` klasörüne taşıyabilirsiniz:

```bash
cp -R NasdaqTicker.app /Applications/
open /Applications/NasdaqTicker.app
```

**"Mac açılışında otomatik başlat"** seçeneğini (Ayarlar → Genel) açtığınızda `SMAppService.mainApp` sorunsuz çalışması için uygulamanın `/Applications` klasöründe bulunması önerilir.

---

## Ayarlar ve Hisse Listesi

- **Menü Çubuğu Simgesi:** Duraklat/Devam Et, Konumu Düzenle, Hisseye Tıklayınca Chrome'da Aç, Üst/Alt konum seçimi, Ayarlar ve Çıkış işlemlerine buradan ulaşabilirsiniz.
- **Ayarlar → Genel:** Finnhub API anahtarı kaydetme, test etme, Keychain'den silme, girişte başlatma ve canlı bağlantı/kota özeti.
- **Ayarlar → Görünüm:** Konum (Üst / Alt / Özel), monitör seçimi, kaydırma hızı (px/sn), bant yüksekliği, arka plan opaklığı, yazı boyutu, tıklayınca Chrome'da açma ve açılacak site (Yahoo Finance, Google Finance, TradingView, Finviz, Bloomberg), sıralama (endeks ağırlığı, alfabetik, en çok yükselen/düşen) ve bandın başında `QQQ` ETF'si gösterimi.
- **Ayarlar → Hisseler:** Sembol ekleme/çıkarma ve hangi sembollerin `WS` (ilk 50) hangilerinin `REST` üzerinden güncellendiğini görme.

### JSON Dosyasını Elle Düzenleme

İlk açılışta gömülü NASDAQ-100 listesi şu konuma kopyalanır:

```text
~/Library/Application Support/NasdaqTicker/nasdaq100.json
```

Bu JSON dosyasını doğrudan düzenleyip **Ayarlar → Hisseler → JSON'dan Yenile** butonuna basarak endeks değişikliklerini kolayca yansıtabilirsiniz. `GOOG` ve `GOOGL` ayrı semboller olarak yer alır.

---

## Alınan Kararlar

1. **Ortam Notu (Linux Build VM):** Proje dosyaları Linux ortamında hazırlandığı için `swift build`, `./build_app.sh` (`codesign`) ve `open NasdaqTicker.app` komutları burada fiziksel olarak çalıştırılamaz; derleme ve başlatma adımlarının Mac üzerinde çalıştırılması gerekir.
2. **SwiftPM Kaynak Paketi Yerine Bundle Kopyası:** Ad-hoc imzalı `.app` paketlerinde `Bundle.module` yol çözümleme çökmesi yaşanabildiği için `Package.swift` içine SPM `resources` eklenmedi; `Resources/nasdaq100.json` doğrudan `build_app.sh` ile `Contents/Resources/` içine kopyalanır ve ek güvenlik ağı olarak `DefaultNasdaq100.swift` içinde gömülü yedek liste tutulur.
3. **Keychain Uyumluluğu:** `kSecUseDataProtectionKeychain` ad-hoc imzalı macOS uygulamalarında `-34018` yetki hatası verebildiği için standart macOS giriş Anahtar Zinciri (`kSecClassGenericPassword`) kullanıldı.
4. **Ayarlar Penceresi (`WindowCoordinator`):** `LSUIElement = YES` ve `MenuBarExtra` kullanan uygulamalarda macOS 13'te SwiftUI `Settings` sahnesini programatik açmak güvenilir olmadığı için API anahtarı ilk açılışta veya 401/403 hatasında özel bir `NSWindow` üzerinden açılır ve `NSApp.activate(ignoringOtherApps: true)` ile öne getirilir.
5. **REST Kimlik Doğrulama:** REST çağrılarında API anahtarı URL sorgusu yerine `X-Finnhub-Token` HTTP başlığında gönderilir; böylece anahtarın URL/log sızıntısı riski azaltılır. (Finnhub WebSocket API'si ise `wss://ws.finnhub.io?token=...` sorgu parametresini zorunlu kıldığı için yalnızca bağlantı anında kullanılır ve loglanmaz.)
6. **Hız Limiti Güvenlik Payı:** Finnhub ücretsiz planının 60 istek/dk ve 30 istek/sn sınırına yaklaşmamak için `RateLimiter` aktörü tavanı 55 istek/dk ve 5 istek/sn olarak sınırlar; HTTP 429 gelirse sembol atlanmaz, 60 sn beklenip aynı sembol yeniden denenir ve tavan dinamik olarak düşürülür.
7. **NASDAQ-100 Bileşen Listesi (Aralık 2026):** Varsayılan `nasdaq100.json` listesi 18 Aralık 2026 itibarıyla güncel endeks ağırlık sırasına göre (101 sembol, `GOOGL` ve `GOOG` ayrı) hazırlanmıştır.
8. **Bloomberg Esinli Tema ve Uygulama İkonu Üretimi:** Bloomberg terminal estetiği (koyu obsidyen zemin, kehribar `NDX 100` bloğu, keskin durum ve değişim rozetleri, üst/alt yayın çizgileri) uygulanırken `SEMBOL  fiyat  ▲ +1.23%` formatı ve `AÇIK`/`KAPALI` etiketleri korundu. Depoyu hafif ve Apple araçlarıyla uyumlu tutmak için `Resources/AppIcon.png` (1024×1024 RGBA) depoda tutulur; `AppIcon.icns` dosyası derleme sırasında `build_app.sh` tarafından macOS yerleşik `sips` ve `iconutil` araçlarıyla üretilir.
9. **Tıklayınca Chrome'da Açma Varsayılanları:** Kullanıcının talebi üzerine `openStockOnClick` varsayılan olarak açık (`true`) başlar; böylece güncellemenin hemen ardından tıklama çalışır (istendiğinde menü çubuğundan veya Ayarlar'dan kapatılıp tıklama geçirme moduna dönülebilir). Kayan hissede yanlış tıklamayı önlemek için fare bandın üzerindeyken kaydırma otomatik duraklar (`NSTrackingArea` `.activeAlways`). Varsayılan site olarak ödeme duvarı olmayan ve ETF/tüm sembollerde çalışan **Yahoo Finance** seçildi (`BRK.B` gibi semboller `BRK-B`'ye çevrilir); Chrome (`com.google.Chrome`, Beta, Canary) bulunamazsa veya açılamazsa varsayılan tarayıcıya düşülür.
