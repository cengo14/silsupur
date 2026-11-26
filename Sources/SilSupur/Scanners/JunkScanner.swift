import AppKit

struct JunkRule {
    let category: String
    let icon: String
    let note: String
    let risk: RiskLevel
    let paths: [String]
    /// true: klasörün içindekileri tek tek listeler. false: klasörün kendisini listeler.
    var children: Bool = true
    var minAgeDays: Int? = nil
    var extensions: Set<String>? = nil
    var exclude: Set<String> = []
    /// Yolları tarama anında hesaplayan kurallar için (ör. tüm Electron uygulamalarını bulmak).
    var resolve: (() -> [String])? = nil
}

enum JunkScanner {
    static let rules: [JunkRule] = [
        // MARK: Yeşil
        JunkRule(category: "Uygulama Önbellekleri", icon: "archivebox",
                 note: "Uygulamalar ihtiyaç duydukça yeniden oluşturur. Açık uygulamayı yeniden başlatmak gerekebilir.",
                 risk: .safe, paths: ["~/Library/Caches"],
                 exclude: ["Homebrew", "pip", "Yarn", "CocoaPods", "ms-playwright", "go-build", "node-gyp",
                           "typescript", "pnpm", "com.local.silsupur", "SilSupur"]),
        JunkRule(category: "Günlük (Log) Dosyaları", icon: "doc.text",
                 note: "Uygulama ve çökme günlükleri. Hata ayıklamıyorsan gereksiz.",
                 risk: .safe, paths: ["~/Library/Logs"], exclude: ["SilSupur"]),
        JunkRule(category: "Xcode DerivedData", icon: "hammer",
                 note: "Derleme çıktıları. Bir sonraki derlemede yeniden oluşur.",
                 risk: .safe, paths: ["~/Library/Developer/Xcode/DerivedData"]),
        JunkRule(category: "Xcode & Simülatör Önbellekleri", icon: "iphone",
                 note: "SwiftUI önizleme ve simülatör önbellekleri.",
                 risk: .safe, paths: ["~/Library/Developer/Xcode/UserData/Previews",
                                      "~/Library/Developer/CoreSimulator/Caches",
                                      "~/Library/Developer/Xcode/Products"], children: false),
        JunkRule(category: "Electron / Tarayıcı Önbellekleri", icon: "globe",
                 note: "Claude, VS Code, Cursor, Slack, Discord, Chrome, Brave vb. Chromium tabanlı uygulamaların iç önbellekleri.",
                 risk: .safe, paths: [], children: false, resolve: { JunkScanner.electronCaches() }),
        JunkRule(category: "Eski Uygulama Sürümleri", icon: "clock.badge.xmark",
                 note: "Uygulamaların yanında tuttuğu, artık kullanılmayan eski sürüm klasörleri.",
                 risk: .safe, paths: [], children: false, resolve: { JunkScanner.oldVersions() }),
        JunkRule(category: "Paket Yöneticisi Önbellekleri", icon: "shippingbox",
                 note: "Homebrew, npm, Yarn, pnpm, pip, CocoaPods indirmeleri. Gerekirse yeniden indirilir.",
                 risk: .safe, paths: ["~/Library/Caches/Homebrew", "~/.npm/_cacache", "~/Library/Caches/Yarn",
                                      "~/Library/Caches/pnpm", "~/Library/pnpm/store", "~/.pnpm-store",
                                      "~/Library/Caches/pip", "~/Library/Caches/CocoaPods",
                                      "~/Library/Caches/go-build", "~/Library/Caches/node-gyp",
                                      "~/Library/Caches/typescript", "~/.bun/install/cache"], children: false),
        JunkRule(category: "Kurulum Dosyaları (.dmg .pkg)", icon: "opticaldisc",
                 note: "İndirilenlerdeki kurulum imajları. Uygulamayı kurduysan gereksiz.",
                 risk: .safe, paths: ["~/Downloads"], extensions: ["dmg", "pkg", "mpkg", "xip", "iso"]),
        JunkRule(category: "Mail İndirmeleri", icon: "envelope",
                 note: "Mail'de açtığın eklerin geçici kopyaları.",
                 risk: .safe, paths: ["~/Library/Containers/com.apple.mail/Data/Library/Mail Downloads"]),
        JunkRule(category: "iOS Yazılım Güncellemeleri", icon: "arrow.down.circle",
                 note: "Eski iPhone/iPad güncelleme dosyaları.",
                 risk: .safe, paths: ["~/Library/iTunes/iPhone Software Updates", "~/Library/iTunes/iPad Software Updates"]),

        // MARK: Sarı
        JunkRule(category: "Xcode Arşivleri", icon: "archivebox.fill",
                 note: "Yayınlanmış sürümlerin dSYM dosyalarını içerir; çökme raporları için gerekebilir.",
                 risk: .caution, paths: ["~/Library/Developer/Xcode/Archives"]),
        JunkRule(category: "Cihaz Destek Dosyaları", icon: "iphone.gen3",
                 note: "Her iOS sürümü için sembol dosyaları. Cihaz bağlanınca yeniden oluşturulur.",
                 risk: .caution, paths: ["~/Library/Developer/Xcode/iOS DeviceSupport",
                                         "~/Library/Developer/Xcode/watchOS DeviceSupport",
                                         "~/Library/Developer/Xcode/tvOS DeviceSupport",
                                         "~/Library/Developer/Xcode/visionOS DeviceSupport"]),
        JunkRule(category: "Geliştirici Paket Depoları", icon: "cube.box",
                 note: "Gradle, Cargo, Go modülleri, Playwright tarayıcıları. Yeniden indirmek zaman alır.",
                 risk: .caution, paths: ["~/.gradle/caches", "~/.cargo/registry", "~/go/pkg/mod",
                                         "~/Library/Caches/ms-playwright", "~/.cache/puppeteer",
                                         "~/.m2/repository", "~/.pub-cache", "~/.android/cache"], children: false),
        JunkRule(category: "Claude Sanal Makinesi", icon: "shippingbox.and.arrow.backward",
                 note: "Claude masaüstünün kod çalıştırma / ajan modu için indirdiği Linux sanal makinesi.",
                 risk: .caution, paths: ["~/Library/Application Support/Claude/vm_bundles/claudevm.bundle"], children: false),
        JunkRule(category: "Claude Code Eski Sohbetleri", icon: "bubble.left.and.text.bubble.right",
                 note: "30 günden uzun süredir dokunulmamış Claude Code sohbet kayıtları.",
                 risk: .caution, paths: [], children: false, resolve: { JunkScanner.oldClaudeTranscripts() }),
        JunkRule(category: "Android Sistem İmajları", icon: "cpu",
                 note: "Emülatör imajları. Kullanmadığın sürümleri sil.",
                 risk: .caution, paths: ["~/Library/Android/sdk/system-images"]),
        JunkRule(category: "Diğer Önbellekler (~/.cache)", icon: "tray.full",
                 note: "Komut satırı araçlarının önbellekleri (huggingface modelleri büyük olabilir!).",
                 risk: .caution, paths: ["~/.cache"]),
        JunkRule(category: "Eski İndirilenler (90+ gün)", icon: "clock.arrow.circlepath",
                 note: "90 günden uzun süredir dokunulmamış indirilenler.",
                 risk: .caution, paths: ["~/Downloads"], minAgeDays: 90),
        JunkRule(category: "Çöp Kutusu", icon: "trash",
                 note: "Kalıcı olarak silinir, geri alınamaz.",
                 risk: .caution, paths: ["~/.Trash"]),

        // MARK: Kırmızı
        JunkRule(category: "iPhone / iPad Yedekleri", icon: "externaldrive.badge.icloud",
                 note: "Cihaz yedeklerin! Başka yedeğin yoksa SİLME.",
                 risk: .risky, paths: ["~/Library/Application Support/MobileSync/Backup"]),
        JunkRule(category: "Docker Disk İmajı", icon: "shippingbox.circle",
                 note: "Tüm konteyner ve imajlar. Bunun yerine Araçlar > docker system prune kullan.",
                 risk: .risky, paths: ["~/Library/Containers/com.docker.docker/Data/vms"], children: false),
    ]

    static func scan(_ r: ProgressReporter) -> [CleanItem] {
        let fm = FileManager.default
        var items: [CleanItem] = []
        var seen = Set<String>()
        let keys: [URLResourceKey] = [.contentModificationDateKey, .addedToDirectoryDateKey]

        for rule in rules {
            for raw in rule.resolve?() ?? rule.paths {
                if r.isCancelled { return items }
                let base = URL(fileURLWithPath: raw.expandingTilde)
                guard fm.fileExists(atPath: base.path) else { continue }

                var targets: [URL]
                if rule.children {
                    targets = FileSizer.children(of: base, keys: keys).filter { u in
                        let n = u.lastPathComponent
                        if n == ".DS_Store" || n == ".localized" || rule.exclude.contains(n) { return false }
                        if let ex = rule.extensions, !ex.contains(u.pathExtension.lowercased()) { return false }
                        if let minAge = rule.minAgeDays {
                            let v = try? u.resourceValues(forKeys: Set(keys))
                            let d = [v?.contentModificationDate, v?.addedToDirectoryDate].compactMap { $0 }.max()
                            guard let days = Fmt.days(since: d), days >= minAge else { return false }
                        }
                        return true
                    }
                } else {
                    targets = [base]
                }

                for t in targets {
                    if r.isCancelled { return items }
                    let path = t.standardizedFileURL.path
                    if seen.contains(path) { continue }
                    r.report("\(rule.category) · \(t.lastPathComponent)")
                    let size = FileSizer.size(of: t)
                    guard size > 0 else { continue }
                    seen.insert(path)
                    var risk = rule.risk
                    if rule.category == "Claude Sanal Makinesi" && claudeRunning { risk = .risky }
                    items.append(CleanItem(
                        url: t, size: size, risk: risk, category: rule.category,
                        categoryIcon: rule.icon, note: rule.note, modified: FileSizer.modified(t),
                        isSelected: risk == .safe, displayName: displayName(for: t, rule: rule),
                        impact: impact(for: t, rule: rule)
                    ))
                }
            }
        }
        return removeNested(items)
    }

    static let ruleImpact: [String: String] = [
        "Kurulum Dosyaları (.dmg .pkg)": "Uygulamayı zaten kurduysan gereksiz. Yeniden kurmak istersen tekrar indirmen gerekir.",
        "Mail İndirmeleri": "Mail'deki e-postalar ve ekler silinmez; sadece açtığın eklerin geçici kopyaları gider.",
        "iOS Yazılım Güncellemeleri": "Eski iOS güncelleme dosyaları. Cihazların ve yedeklerin etkilenmez.",
        "Xcode Arşivleri": "Yayınladığın sürümlerin çökme raporlarını çözmek (symbolicate) ve aynı sürümü yeniden yüklemek için gerekir. Yayında olan uygulamaların arşivini sakla.",
        "Cihaz Destek Dosyaları": "iPhone'unu Xcode'a bağladığında yeniden hazırlanır (birkaç dakika sürer). Cihazın etkilenmez.",
        "Android Sistem İmajları": "Bu Android sürümüyle oluşturduğun emülatörler açılmaz; Android Studio > SDK Manager'dan yeniden indirebilirsin.",
        "Eski İndirilenler (90+ gün)": "90 günden uzun süredir dokunulmamış indirilen dosya. Kişisel olabilir, içeriğine bakmadan silme.",
        "Çöp Kutusu": "Zaten çöpte olan dosya; kalıcı olarak silinir ve geri alınamaz.",
        "iPhone / iPad Yedekleri": "iPhone/iPad yedeğin! Silersen cihazı bu yedekten geri yükleyemezsin. iCloud yedeğin yoksa SİLME.",
        "Docker Disk İmajı": "Tüm Docker imajları, konteynerleri ve volume'lardaki veriler (veritabanları dahil) silinir. Komut Araçları'ndaki prune daha güvenli.",
    ]

    static func impact(for t: URL, rule: JunkRule) -> String {
        let p = t.path
        if let s = ImpactText.forPath(p) { return s }
        let name = t.lastPathComponent
        switch rule.category {
        case "Claude Sanal Makinesi":
            return (claudeRunning ? "⚠️ Claude şu an açık — silmeden önce Claude'u tamamen kapat (⌘Q). " : "")
                + "Claude'un kod çalıştırma ve ajan (Cowork) özellikleri için kullandığı Linux sanal makinesi. "
                + "Hafızan, sohbetlerin, ayarların ve Claude Code hafızası (~/.claude) SİLİNMEZ — onlar başka yerde. "
                + "Tek risk: sanal makine içinde oluşturulup Mac'ine indirmediğin dosyalar gidebilir. "
                + "Claude bu özellikleri bir sonraki kullanışında sanal makineyi yeniden indirir (~1,5 GB) ve kurar."
        case "Claude Code Eski Sohbetleri":
            return "Bu eski Claude Code sohbetine `claude --resume` ile geri dönemezsin. Projendeki kod ve Claude'un hafızası (memory) etkilenmez."
        case "Eski Uygulama Sürümleri":
            let app = AppResolver.appName(inPath: p) ?? "Uygulama"
            return "\(app)'un kullanılmayan eski sürüm dosyaları (\(name)). Güncel sürüm yerinde kalır."
        case "Uygulama Önbellekleri":
            if let app = AppResolver.appName(for: name) {
                return "\(app) önbelleği. \(app) bir sonraki açılışta yeniden oluşturur; ilk açılış biraz yavaş olabilir. Verilerin ve ayarların silinmez."
            }
            return "Bir uygulamanın önbelleği (\(name)). İhtiyaç duyulunca yeniden oluşur; veriler ve ayarlar silinmez."
        case "Günlük (Log) Dosyaları":
            let app = AppResolver.appName(for: name) ?? name
            return "\(app) günlük (log) kayıtları. Sadece hata ayıklamak için tutulur; hiçbir uygulama etkilenmez."
        case "Electron / Tarayıcı Önbellekleri":
            let app = AppResolver.appName(inPath: p) ?? "Uygulama"
            return "\(app) önbelleği. Oturumun, eklentilerin ve ayarların kalır; \(app) bir sonraki açılışta yeniden oluşturur."
        case "Diğer Önbellekler (~/.cache)":
            let tool = AppResolver.appName(for: name) ?? name
            return "\(tool) aracının önbelleği. Araç gerekirse yeniden indirir/oluşturur."
        default:
            return ruleImpact[rule.category] ?? rule.note
        }
    }

    /// Okunaklı ad: "Claude · Code Cache", "android/mosque-finder · 12 Eki sohbeti".
    static func displayName(for t: URL, rule: JunkRule) -> String? {
        switch rule.category {
        case "Electron / Tarayıcı Önbellekleri", "Eski Uygulama Sürümleri":
            let app = AppResolver.appName(inPath: t.path) ?? t.deletingLastPathComponent().lastPathComponent
            let leaf = t.path.hasSuffix("/CacheStorage") || t.path.hasSuffix("/ScriptCache")
                ? "Service Worker " + t.lastPathComponent : t.lastPathComponent
            return "\(app) · \(leaf)"
        case "Claude Sanal Makinesi":
            return "Claude sanal makinesi (claudevm.bundle)"
        case "Claude Code Eski Sohbetleri":
            // Klasör adı proje yolunun "/" yerine "-" yazılmış hali: -Users-ad-Documents-x-y
            var proj = t.deletingLastPathComponent().lastPathComponent
            let enc = homePath.replacingOccurrences(of: "/", with: "-")
            if proj.hasPrefix(enc) { proj = String(proj.dropFirst(enc.count)) }
            if let r = proj.range(of: "--claude-worktrees-") { proj = String(proj[..<r.lowerBound]) + " (worktree)" }
            let parts = proj.split(separator: "-").suffix(2).joined(separator: "/")
            let date = FileSizer.modified(t).map { Fmt.dateFormatter.string(from: $0).prefix(10) } ?? ""
            return "\(parts) · \(date) sohbeti"
        default:
            return nil
        }
    }

    static var claudeRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: "com.anthropic.claudefordesktop").isEmpty
    }

    /// Application Support altındaki tüm Chromium/Electron profillerinin önbellek klasörleri.
    /// Profil olduğu "Local Storage"/"Session Storage"/"IndexedDB"/"Preferences" varlığından anlaşılır.
    static func electronCaches() -> [String] {
        let fm = FileManager.default
        let base = URL(fileURLWithPath: homePath + "/Library/Application Support")
        let cacheNames = ["Cache", "Code Cache", "GPUCache", "DawnCache", "DawnGraphiteCache", "DawnWebGPUCache",
                          "GraphiteDawnCache", "ShaderCache", "GrShaderCache", "CachedData", "CachedExtensionVSIXs",
                          "Service Worker/CacheStorage", "Service Worker/ScriptCache", "component_crx_cache"]
        let markers = ["Local Storage", "Session Storage", "IndexedDB", "Preferences"]
        var out: [String] = []
        var seen = Set<String>()
        func probe(_ dir: URL) {
            guard seen.insert(dir.path).inserted,
                  markers.contains(where: { fm.fileExists(atPath: dir.appendingPathComponent($0).path) }) else { return }
            for n in cacheNames {
                let u = dir.appendingPathComponent(n)
                if fm.fileExists(atPath: u.path) { out.append(u.path) }
            }
        }
        for app in FileSizer.children(of: base) where FileSizer.isDirectory(app) {
            if app.lastPathComponent == "MobileSync" { continue }
            probe(app)
            // Google/Chrome/Default, BraveSoftware/Brave-Browser/Default, Microsoft Edge/Default gibi profiller
            for sub in FileSizer.children(of: app) where FileSizer.isDirectory(sub) {
                probe(sub)
                probe(sub.appendingPathComponent("Default"))
            }
        }
        return out
    }

    /// Sürüm klasörü tutan uygulamalarda en yenisi dışındaki sürümler.
    static func oldVersions() -> [String] {
        let dirs = [homePath + "/Library/Application Support/Claude/claude-code",
                    homePath + "/Library/Application Support/Claude/claude-code-vm",
                    homePath + "/.local/share/claude/versions"]
        var out: [String] = []
        for d in dirs {
            let kids = FileSizer.children(of: URL(fileURLWithPath: d), keys: [.contentModificationDateKey])
                .filter { $0.lastPathComponent.first?.isNumber == true }
            guard kids.count > 1 else { continue }
            let newest = kids.max { $0.lastPathComponent.compare($1.lastPathComponent, options: .numeric) == .orderedAscending }
            out += kids.filter { $0 != newest }.map(\.path)
        }
        return out
    }

    /// ~/.claude/projects altındaki 30+ gün eski sohbet kayıtları (hafıza klasörlerine dokunulmaz).
    static func oldClaudeTranscripts() -> [String] {
        let root = URL(fileURLWithPath: homePath + "/.claude/projects")
        let limit = Date().addingTimeInterval(-30 * 86400)
        var out: [String] = []
        for proj in FileSizer.children(of: root) where FileSizer.isDirectory(proj) {
            for f in FileSizer.children(of: proj, keys: [.contentModificationDateKey]) where f.pathExtension == "jsonl" {
                if let d = FileSizer.modified(f), d < limit { out.append(f.path) }
            }
        }
        return out
    }

    /// Başka bir öğenin içinde kalan öğeleri çıkarır (çift sayımı önler).
    static func removeNested(_ items: [CleanItem]) -> [CleanItem] {
        let sorted = items.sorted { $0.url.path.count < $1.url.path.count }
        var kept: [CleanItem] = []
        var roots: [String] = []
        for i in sorted {
            let p = i.url.path
            if roots.contains(where: { p.hasPrefix($0 + "/") }) { continue }
            roots.append(p)
            kept.append(i)
        }
        return kept
    }
}
