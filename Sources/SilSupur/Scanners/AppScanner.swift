import AppKit

struct InstalledApp: Identifiable, Hashable {
    var id: String { url.path }
    let url: URL
    let name: String
    let bundleID: String?
    let version: String?
    var size: Int64? = nil
    var lastUsed: Date? = nil

    var isApple: Bool { bundleID?.hasPrefix("com.apple.") ?? false }

    static func == (a: InstalledApp, b: InstalledApp) -> Bool { a.id == b.id && a.size == b.size }
    func hash(into h: inout Hasher) { h.combine(id) }
}

enum AppScanner {
    static let fm = FileManager.default

    static var appDirs: [String] {
        ["/Applications", "/Applications/Utilities", homePath + "/Applications"]
    }

    static func installedApps() -> [InstalledApp] {
        var result: [InstalledApp] = []
        var seen = Set<String>()
        func add(_ u: URL) {
            guard u.pathExtension == "app", seen.insert(u.path).inserted else { return }
            let info = Bundle(url: u)?.infoDictionary
            let name = fm.displayName(atPath: u.path).replacingOccurrences(of: ".app", with: "")
            let used = (try? u.resourceValues(forKeys: [.contentAccessDateKey]))?.contentAccessDate
                .flatMap { $0 > Fmt.plausibleDate ? $0 : nil }
            result.append(InstalledApp(url: u, name: name, bundleID: info?["CFBundleIdentifier"] as? String,
                                       version: info?["CFBundleShortVersionString"] as? String, lastUsed: used))
        }
        for dir in appDirs {
            for u in FileSizer.children(of: URL(fileURLWithPath: dir)) {
                if u.pathExtension == "app" { add(u) }
                else if FileSizer.isDirectory(u) { // /Applications/Adobe X/... gibi alt klasörler
                    FileSizer.children(of: u).filter { $0.pathExtension == "app" }.forEach(add)
                }
            }
        }
        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Sistemde kurulu (ve çalışan) tüm uygulamaların bundle id'leri — artık taramasında "sahibi var mı" diye bakılır.
    static func knownBundleIDs() -> Set<String> {
        var ids = Set<String>()
        let dirs = appDirs + ["/System/Applications", "/System/Applications/Utilities", "/System/Library/CoreServices"]
        for dir in dirs {
            for u in FileSizer.children(of: URL(fileURLWithPath: dir)) {
                var apps = [u]
                if u.pathExtension != "app", FileSizer.isDirectory(u) {
                    apps = FileSizer.children(of: u).filter { $0.pathExtension == "app" }
                }
                for a in apps where a.pathExtension == "app" {
                    if let id = Bundle(url: a)?.bundleIdentifier { ids.insert(id.lowercased()) }
                    // Uygulamanın içindeki yardımcılar / eklentiler
                    for sub in ["Contents/Library/LoginItems", "Contents/PlugIns", "Contents/Helpers",
                                "Contents/Frameworks", "Contents/Library/LaunchServices", "Contents/XPCServices"] {
                        for h in FileSizer.children(of: a.appendingPathComponent(sub)) {
                            if let id = Bundle(url: h)?.bundleIdentifier { ids.insert(id.lowercased()) }
                        }
                    }
                }
            }
        }
        for app in NSWorkspace.shared.runningApplications {
            if let id = app.bundleIdentifier { ids.insert(id.lowercased()) }
        }
        return ids
    }

    struct LibraryLocation {
        let path: String
        let label: String
        let icon: String
        let risk: RiskLevel
    }

    static let userLocations: [LibraryLocation] = [
        .init(path: "~/Library/Application Support", label: "Uygulama Verileri", icon: "folder", risk: .caution),
        .init(path: "~/Library/Caches", label: "Önbellekler", icon: "archivebox", risk: .safe),
        .init(path: "~/Library/Preferences", label: "Tercihler", icon: "slider.horizontal.3", risk: .caution),
        .init(path: "~/Library/Preferences/ByHost", label: "Tercihler", icon: "slider.horizontal.3", risk: .caution),
        .init(path: "~/Library/Containers", label: "Kapsayıcılar (Sandbox)", icon: "shippingbox", risk: .caution),
        .init(path: "~/Library/Group Containers", label: "Grup Kapsayıcıları", icon: "shippingbox.fill", risk: .caution),
        .init(path: "~/Library/Saved Application State", label: "Kayıtlı Pencere Durumu", icon: "macwindow", risk: .safe),
        .init(path: "~/Library/Logs", label: "Günlükler", icon: "doc.text", risk: .safe),
        .init(path: "~/Library/HTTPStorages", label: "Web Depolama", icon: "network", risk: .safe),
        .init(path: "~/Library/WebKit", label: "Web Depolama", icon: "network", risk: .safe),
        .init(path: "~/Library/Cookies", label: "Çerezler", icon: "circle.grid.cross", risk: .caution),
        .init(path: "~/Library/LaunchAgents", label: "Başlangıç Ajanları", icon: "power", risk: .caution),
        .init(path: "~/Library/Application Scripts", label: "Uygulama Betikleri", icon: "applescript", risk: .caution),
        .init(path: "~/Library/PreferencePanes", label: "Ayar Panelleri", icon: "gearshape", risk: .caution),
        .init(path: "~/Library/Developer/Xcode/DerivedData", label: "Önbellekler", icon: "archivebox", risk: .safe),
    ]

    static let systemLocations: [LibraryLocation] = [
        .init(path: "/Library/Application Support", label: "Sistem Geneli Veriler (yönetici)", icon: "lock", risk: .risky),
        .init(path: "/Library/Caches", label: "Sistem Geneli Veriler (yönetici)", icon: "lock", risk: .risky),
        .init(path: "/Library/Preferences", label: "Sistem Geneli Veriler (yönetici)", icon: "lock", risk: .risky),
        .init(path: "/Library/LaunchAgents", label: "Sistem Başlangıç Servisleri (yönetici)", icon: "lock", risk: .risky),
        .init(path: "/Library/LaunchDaemons", label: "Sistem Başlangıç Servisleri (yönetici)", icon: "lock", risk: .risky),
        .init(path: "/Library/PrivilegedHelperTools", label: "Yönetici Yardımcıları (yönetici)", icon: "lock.shield", risk: .risky),
        .init(path: "/Library/Extensions", label: "Sürücüler (yönetici)", icon: "cpu", risk: .risky),
        .init(path: "/Library/Filesystems", label: "Dosya Sistemi Eklentileri (yönetici)", icon: "externaldrive", risk: .risky),
        .init(path: "/Library/PreferencePanes", label: "Ayar Panelleri (yönetici)", icon: "gearshape", risk: .risky),
    ]

    /// İçindeki kimliğe (Label / CFBundleIdentifier) bakılarak eşleştirilen klasörler.
    static let identifierMatchedDirs: Set<String> = [
        "/Library/LaunchAgents", "/Library/LaunchDaemons", "/Library/PrivilegedHelperTools", "/Library/Extensions",
        "/Library/Filesystems", "/Library/PreferencePanes", "~/Library/LaunchAgents", "~/Library/PreferencePanes",
    ]

    /// Bir uygulamanın kendisini ve geride bıraktığı dosyaları bulur.
    static func leftovers(for app: InstalledApp, r: ProgressReporter) -> [CleanItem] {
        var items: [CleanItem] = []
        // Firmanın Mac'teki tek uygulaması bu mu? (O zaman aynı firmanın sürücü/servisleri büyük ihtimalle bunundur.)
        let appVendor = app.bundleID.map { vendor($0.lowercased()) } ?? ""
        let vendorUnique = !appVendor.isEmpty && !appVendor.hasPrefix("com.apple")
            && installedApps().filter { ($0.bundleID.map { vendor($0.lowercased()) }) == appVendor }.count <= 1
        var vendorOnly = Set<String>()
        let appSize = app.size ?? FileSizer.size(of: app.url)
        items.append(CleanItem(url: app.url, size: appSize, risk: app.isApple ? .risky : .caution,
                               category: "Uygulama", categoryIcon: "app",
                               note: app.isApple ? "Apple uygulaması — App Store'dan tekrar indirilebilir" : "Uygulamanın kendisi",
                               modified: app.lastUsed, isSelected: true, displayName: app.name + ".app",
                               impact: "\(app.name) kaldırılır. Tekrar kullanmak için yeniden indirip kurman gerekir."))

        for loc in userLocations + systemLocations {
            if r.isCancelled { break }
            let dir = URL(fileURLWithPath: loc.path.expandingTilde)
            r.report("Aranıyor: \(loc.path)")
            var found = FileSizer.children(of: dir).filter { matches($0.lastPathComponent, app: app) }
            // Firma klasörü altındakiler: ~/Library/Application Support/Google/AndroidStudio2025.1, JetBrains/IntelliJIdea… gibi
            if let parts = app.bundleID?.split(separator: "."), parts.count >= 3 {
                let vendor = String(parts[1]).lowercased()
                let compact = app.name.lowercased().replacingOccurrences(of: " ", with: "")
                for v in FileSizer.children(of: dir) where v.lastPathComponent.lowercased() == vendor && compact.count >= 4 {
                    found += FileSizer.children(of: v).filter {
                        $0.lastPathComponent.lowercased().replacingOccurrences(of: " ", with: "").hasPrefix(compact)
                    }
                }
            }
            // Sürücü / servis / yardımcı: adı uygulamaya benzemese de içindeki kimlik aynı firmaya ait olabilir.
            if identifierMatchedDirs.contains(loc.path), let bid = app.bundleID?.lowercased() {
                let have = Set(found.map(\.path))
                for u in FileSizer.children(of: dir) where !have.contains(u.path) {
                    let id = OfficialUninstaller.identifier(of: u).lowercased()
                    if id == bid || id.hasPrefix(bid + ".") {
                        found.append(u)
                    } else if vendorUnique, id.split(separator: ".").count >= 3, vendor(id) == appVendor {
                        found.append(u)
                        vendorOnly.insert(u.path)
                    }
                }
            }
            for u in found {
                let size = FileSizer.size(of: u)
                let byVendor = vendorOnly.contains(u.path)
                items.append(CleanItem(url: u, size: size, risk: loc.risk, category: loc.label, categoryIcon: loc.icon,
                                       note: byVendor ? "Aynı firmaya ait (\(appVendor)) — kontrol et"
                                           : loc.path.hasPrefix("/Library") ? "Silmek için yönetici izni gerekebilir" : "",
                                       modified: FileSizer.modified(u), isSelected: loc.risk != .risky && !byVendor,
                                       impact: leftoverImpact(loc.label, app: app.name)
                                           + (byVendor ? " Adı değil kimliği bu uygulamanın firmasıyla eşleşti; firmanın başka bir ürününü kullanıyorsan silme." : "")))
            }
        }
        return JunkScanner.removeNested(items)
    }

    static func leftoverImpact(_ label: String, app: String) -> String {
        switch label {
        case "Önbellekler": return "\(app) önbelleği. Uygulama kalacaksa yeniden oluşur."
        case "Tercihler": return "\(app) ayarları sıfırlanır (pencere düzeni, tercihler, lisans bilgisi olabilir)."
        case "Uygulama Verileri", "Kapsayıcılar (Sandbox)", "Grup Kapsayıcıları":
            return "\(app) içinde kaydettiğin veriler silinir: projeler, indirilen modeller, oturumlar, veritabanları. Uygulamayı tekrar kurarsan sıfırdan başlar."
        case "Kayıtlı Pencere Durumu": return "\(app) açılınca son pencerelerini hatırlamaz. Başka etkisi yok."
        case "Günlükler": return "\(app) günlük kayıtları; etkisi yok."
        case "Web Depolama", "Çerezler": return "\(app) içindeki web oturumların kapanır, tekrar giriş yapman gerekebilir."
        case "Başlangıç Ajanları": return "\(app)'in arka planda çalışan yardımcısı (güncelleyici vb.) artık başlamaz."
        case "Sürücüler (yönetici)":
            return "\(app)'in çekirdek sürücüsü. Uygulama kaldırılıyorsa gereksiz; sildikten sonra Mac'i yeniden başlat. Yönetici izni gerekir."
        case "Dosya Sistemi Eklentileri (yönetici)":
            return "\(app)'in disk biçimi desteği (ör. NTFS yazma). Silersen bu biçimdeki diskler macOS'un kendi desteğiyle (çoğu zaman salt okunur) açılır."
        case "Yönetici Yardımcıları (yönetici)":
            return "\(app)'in yönetici yetkisiyle çalışan yardımcı programı. Uygulama kaldırılıyorsa gereksiz."
        case "Ayar Panelleri (yönetici)", "Ayar Panelleri":
            return "\(app)'in Sistem Ayarları'ndaki paneli. Uygulama kaldırılıyorsa gereksiz."
        case "Uygulama Betikleri": return "\(app) eklenti/betik izinleri; etkisi yok denecek kadar az."
        default: return "Sistem geneli dosya; silmek için yönetici izni gerekir. \(app) tamamen kaldırılıyorsa güvenli."
        }
    }

    static func matches(_ fileName: String, app: InstalledApp) -> Bool {
        let n = fileName.lowercased()
        let base = (n as NSString).deletingPathExtension
        if let bid = app.bundleID?.lowercased(), bid.count > 3 {
            if n == bid || base == bid || n.hasPrefix(bid + ".") || base.hasSuffix("." + bid) { return true }
        }
        let appName = app.name.lowercased()
        let compact = appName.replacingOccurrences(of: " ", with: "")
        // Yalnızca tam isim eşleşmesi: "Code" gibi kısa adlarda yanlış pozitif olmasın.
        if appName.count >= 4, n == appName || n == compact || base == appName { return true }
        return false
    }

    // MARK: - Sahipsiz artıklar

    private static let teamPrefix = try! NSRegularExpression(pattern: "^[A-Z0-9]{10}\\.")

    /// "com.firma.uygulama" biçimli ama artık kurulu bir uygulamaya ait olmayan Library öğeleri.
    static func orphans(r: ProgressReporter) -> [CleanItem] {
        r.report("Kurulu uygulamalar listeleniyor…", force: true)
        let known = knownBundleIDs()
        let knownVendors = Set(known.map { vendor($0) })
        var items: [CleanItem] = []

        for loc in userLocations where !loc.path.contains("DerivedData") {
            let dir = URL(fileURLWithPath: loc.path.expandingTilde)
            for u in FileSizer.children(of: dir) {
                if r.isCancelled { return items }
                guard let id = candidateID(u.lastPathComponent) else { continue }
                if id.hasPrefix("com.apple.") || id.hasPrefix("apple.") || id.hasPrefix("systemgroup.") { continue }
                if id.contains("silsupur") { continue }
                if known.contains(id) || known.contains(where: { id.hasPrefix($0 + ".") || $0.hasPrefix(id + ".") }) { continue }
                // Aynı firmanın başka bir uygulaması kuruluysa dokunma (ortak dosya olabilir).
                if knownVendors.contains(vendor(id)) { continue }
                r.report("\(loc.label) · \(u.lastPathComponent)")
                let size = FileSizer.size(of: u)
                guard size > 0 else { continue }
                let risk: RiskLevel = loc.risk == .safe ? .safe : .caution
                items.append(CleanItem(url: u, size: size, risk: risk, category: loc.label, categoryIcon: loc.icon,
                                       note: "Sahibi görünmüyor: \(id)", modified: FileSizer.modified(u),
                                       isSelected: false,
                                       impact: "“\(id)” adlı bir uygulamaya ait ama bu uygulama kurulu görünmüyor. Uygulamayı harici diskten ya da Homebrew ile çalıştırıyorsan silme; aksi halde güvenle kaldırabilirsin."))
            }
        }
        return items
    }

    static func vendor(_ id: String) -> String {
        id.split(separator: ".").prefix(2).joined(separator: ".")
    }

    static func candidateID(_ name: String) -> String? {
        var s = name
        for ext in [".plist", ".savedState", ".binarycookies", ".lockfile"] where s.hasSuffix(ext) {
            s = String(s.dropLast(ext.count))
        }
        if s.hasPrefix("group.") { s = String(s.dropFirst(6)) }
        let range = NSRange(s.startIndex..., in: s)
        if let m = teamPrefix.firstMatch(in: s, range: range), let r = Range(m.range, in: s) {
            s.removeSubrange(r)
        }
        s = s.lowercased()
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 3, parts.allSatisfy({ !$0.isEmpty }),
              ["com", "org", "net", "io", "de", "co", "app", "dev", "me", "ru", "cn", "jp", "us", "uk", "fr", "tr"]
                .contains(String(parts[0])) else { return nil }
        return s
    }
}
