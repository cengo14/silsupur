# SilSüpür 🧹

**macOS için açık kaynak, ücretsiz disk temizleyici.** Önbellekleri, geliştirici artıklarını, kopya dosyaları, büyük dosyaları ve silinmiş uygulamaların geride bıraktıklarını bulur. Her öğeyi **yeşil / sarı / kırmızı** risk seviyesiyle işaretler ve fareyle üzerine gelince **"silersen ne olur?"** sorusunu cevaplar.

SwiftUI ile yazıldı, macOS 26'nın **Liquid Glass** tasarımını kullanıyor. Koyu, açık ve sistem teması var. Verilerini hiçbir yere göndermez, internete bağlanmaz.

> 512 GB'lık bir MacBook'ta projeler, önbellekler ve Xcode/Android/npm artıkları yüzünden diskin sürekli dolması üzerine kendi kullanımımız için yaptık.

[English below ↓](#english)

---

## Özellikler

| Bölüm | Ne yapar |
|---|---|
| **Genel Bakış** | Disk doluluğu, çöp kutusu, tek tıkla akıllı tarama |
| **Alan Haritası** | Klasörlerin içine girerek neyin ne kadar yer kapladığını gösterir |
| **Sistem Önemsizleri** | Uygulama önbellekleri, loglar, Xcode DerivedData, Homebrew/npm/pip/Yarn/pnpm önbellekleri, Electron (VS Code, Slack, Discord…) önbellekleri, eski indirilenler, `.dmg` dosyaları |
| **Geliştirici Artıkları** | Proje klasörlerindeki `node_modules`, `build`, `dist`, `target`, `.venv`, `Pods`, `.next`, `.gradle`… Uzun süredir dokunulmayan projelerinkiler yeşil |
| **Simülatörler** | Xcode simülatörlerini ve iOS sürümlerini boyutlarıyla listeler; silme ve sıfırlama işini `simctl` yapar |
| **Büyük Dosyalar** | Belirlenen boyuttan büyük dosyalar, türlerine göre |
| **Kopya Dosyalar** | SHA-256 ile birebir kopyalar; her gruptan en az biri hep korunur |
| **Fotoğraflar / Videolar / Sesler** | Önizlemeli ızgara, Quick Look (boşluk tuşu), ses çalma, kopya tespiti, **başka klasöre/diske kopyalama ve taşıma** (yıl/ay klasörlerine ayırma dahil) |
| **Uygulama Kaldırıcı** | Uygulamayı Library'de bıraktığı her şeyle birlikte kaldırır; App Store uygulamalarını Finder üzerinden yönetici izniyle siler |
| **Sahipsiz Artıklar** | Daha önce silinmiş uygulamalardan kalan dosyalar |
| **Açılış Öğeleri** | Girişte açılan uygulamalar ve arka plan servisleri (LaunchAgents/Daemons). Servisi silmeden kapatıp açabilir, sahipsiz olanları görebilirsin |
| **Komut Araçları** | `brew cleanup`, `npm cache clean`, `docker system prune`, Time Machine yerel anlık görüntüleri… (onay ister) |
| **Geçmiş** | Silinen her şeyin kaydı ve aylık "kazanılan alan" grafiği |
| **Otomatik** | Haftalık arka plan taraması ve bildirim, disk %85'i geçince menü çubuğunda uyarı, girişte başlatma |

### Renkler

- 🟢 **Güvenli** — kendiliğinden yeniden oluşur. Varsayılan olarak seçili gelir.
- 🟡 **Dikkat** — silinebilir ama yeniden indirme veya derleme gerekir. Sen seçersin.
- 🔴 **Riskli** — kişisel veri ya da önemli dosya olabilir. **Asla** otomatik seçilmez.

### Güvenlik

- Varsayılan olarak her şey **çöp kutusuna taşınır**, yani geri alınabilir. Kalıcı silme ayarlardan açılır.
- `~`, `~/Library`, `~/Documents`, `/System` gibi korunan klasörlerin kendisi ve izin verilen bölgelerin dışı **asla** silinmez (`Cleaner.swift`).
- Silmeden önce her zaman onay ister; seçimde kırmızı öğe varsa ayrıca uyarır.
- Otomatik tarama sadece **bildirir**, kendi başına hiçbir şey silmez.
- Sağ tık › **Hep Hariç Tut** ile bir dosyayı ya da üst klasörünü bütün taramalardan çıkarabilirsin.
- Fotoğraflar uygulamasının kütüphanesine ve iCloud'da duran (indirilmemiş) dosyalara dokunmaz.

## Kurulum

**Gereksinimler:** macOS 26 veya üstü, Xcode 26 veya üstü (ya da Swift 6.2 komut satırı araçları).

```bash
git clone https://github.com/cengo14/silsupur.git
cd silsupur
./scripts/build.sh install
```

Bu komut uygulamayı derler, `~/Applications/SilSupur.app` olarak kurar ve açar. Sadece derlemek için `./scripts/build.sh` yeterli; çıktı `build/SilSupur.app` olur.

### Tam Disk Erişimi

Mail, Safari, Çöp Kutusu ve bazı uygulama klasörlerinin taranabilmesi için:
**Sistem Ayarları › Gizlilik ve Güvenlik › Tam Disk Erişimi** › `+` › `SilSupur.app`

`build.sh`, Mac'inde bir **Apple Development** sertifikası varsa uygulamayı onunla imzalar. Böylece bu izin güncellemelerde sıfırlanmaz. Sertifika yoksa geçici (ad-hoc) imza kullanır; o zaman her yeni derlemeden sonra izni kaldırıp yeniden eklemen gerekebilir.

### Terminalden rapor

Hiçbir şey silmeden tarama sonuçlarını görmek için:

```bash
~/Applications/SilSupur.app/Contents/MacOS/SilSupur --report junk dev leftovers large dup photos videos audio
```

## Proje yapısı

```
Sources/SilSupur/
├── Core/        Silme (Cleaner), boyut hesaplama, ayarlar, medya taşıma, bildirim/otomasyon
├── Scanners/    Önemsiz, geliştirici, büyük dosya, kopya, medya ve uygulama tarayıcıları
├── Models/      Ekranların durum modelleri
└── Views/       SwiftUI ekranları ve Liquid Glass bileşenleri
scripts/build.sh     Derleme, ikon, imzalama, kurulum
```

## Katkı

Hata bildirimleri, öneriler ve pull request'ler memnuniyetle karşılanır. Yeni bir temizlik kuralı eklerken ona doğru risk seviyesini ve kullanıcıya gösterilecek "silersen ne olur?" açıklamasını da vermeyi unutma (`JunkScanner.swift`, `Impact.swift`).

## Sorumluluk reddi

SilSüpür dosya silen bir araçtır. Korunan yollar, çöp kutusu varsayılanı ve onay pencereleri gibi önlemler alınmış olsa da **kırmızı (riskli) öğeleri silmeden önce mutlaka kontrol et** ve önemli verilerinin yedeğini tut. Yazılım "olduğu gibi" sunulur (bkz. [LICENSE](LICENSE)).

---

## English

**SilSüpür** ("wipe & sweep") is a free, open-source disk cleaner for macOS 26+, built with SwiftUI and Liquid Glass. It finds caches, developer artifacts (`node_modules`, DerivedData, Gradle/npm/pip caches, simulators), duplicates, large files, media, and leftovers of uninstalled apps. Every item is tagged **green / yellow / red** by risk, and hovering a badge explains *what happens if you delete it*. Items go to the Trash by default, protected paths are never touched, and nothing is deleted without confirmation. The UI is in Turkish.

```bash
git clone https://github.com/cengo14/silsupur.git && cd silsupur && ./scripts/build.sh install
```

License: MIT
