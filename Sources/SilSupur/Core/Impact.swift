import AppKit

/// Klasör/dosya adlarından hangi uygulamaya ait olduğunu bulur (önbellekli).
enum AppResolver {
    private static var cache: [String: String?] = [:]
    private static let lock = NSLock()

    /// Bilinen klasör adları → okunur uygulama adı.
    static let known: [String: String] = [
        "Code": "VS Code", "Cursor": "Cursor", "Slack": "Slack", "discord": "Discord", "Claude": "Claude",
        "Google": "Google Chrome", "Chrome": "Google Chrome", "BraveSoftware": "Brave", "Microsoft Teams": "Teams",
        "Homebrew": "Homebrew", "pip": "pip (Python)", "Yarn": "Yarn", "pnpm": "pnpm", "CocoaPods": "CocoaPods",
        "JetBrains": "JetBrains IDE'leri", "Steam": "Steam", "Spotify": "Spotify", "Firefox": "Firefox",
        "huggingface": "Hugging Face (AI modelleri)", "ms-playwright": "Playwright", "go-build": "Go derleyicisi",
        "node-gyp": "node-gyp", "typescript": "TypeScript", "Huawei": "Huawei HiSuite", "Codex": "Codex",
    ]

    /// "com.google.antigravity" → "Antigravity", "Slack" → "Slack". Bulamazsa nil.
    static func appName(for folderName: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        if let c = cache[folderName] { return c }
        var result: String? = known[folderName]
        if result == nil, folderName.split(separator: ".").count >= 3 {
            let id = (folderName as NSString).deletingPathExtension
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                result = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
            }
        }
        if result == nil {
            for dir in ["/Applications", homePath + "/Applications"] {
                let p = "\(dir)/\(folderName).app"
                if FileManager.default.fileExists(atPath: p) { result = folderName; break }
            }
        }
        cache[folderName] = result
        return result
    }

    /// ".../Application Support/<X>/..." biçimli yollardan uygulama adı.
    static func appName(inPath path: String) -> String? {
        let parts = path.components(separatedBy: "/")
        for anchor in ["Application Support", "Caches", "Logs", "Containers"] {
            if let i = parts.firstIndex(of: anchor), i + 1 < parts.count, let n = appName(for: parts[i + 1]) { return n }
        }
        return nil
    }
}

/// Paket yöneticisi / geliştirici depoları için "silersen ne olur" metinleri (yol parçasına göre).
enum ImpactText {
    static let byPathFragment: [(String, String)] = [
        ("/Caches/Homebrew", "Homebrew bir sonraki `brew install/upgrade` sırasında paketleri yeniden indirir. Kurulu programların etkilenmez."),
        ("/.npm/_cacache", "npm, projelerde `npm install` çalıştırınca paketleri internetten yeniden indirir. Projelerin bozulmaz."),
        ("/Caches/Yarn", "Yarn paketleri bir sonraki kurulumda yeniden indirir."),
        ("pnpm", "pnpm paketleri bir sonraki kurulumda yeniden indirir; mevcut node_modules'lar çalışmaya devam eder."),
        ("/Caches/pip", "pip, Python paketlerini bir sonraki kurulumda yeniden indirir."),
        ("/Caches/CocoaPods", "CocoaPods, iOS projelerinde `pod install` sırasında pod'ları yeniden indirir."),
        ("/Caches/go-build", "Go projeleri bir sonraki derlemede baştan derlenir (biraz daha uzun sürer)."),
        ("/Caches/node-gyp", "Yerel Node modülleri gerektiğinde başlık dosyalarını yeniden indirir."),
        ("/Caches/typescript", "VS Code/TypeScript tip tanımlarını yeniden indirir."),
        ("/.bun/", "Bun paketleri yeniden indirir."),
        ("/.gradle/caches", "Android/Gradle projelerin bir sonraki derlemede tüm bağımlılıkları yeniden indirir (GB'larca, birkaç dakika)."),
        ("/.cargo/registry", "Rust projeleri crate'leri bir sonraki `cargo build` sırasında yeniden indirir."),
        ("/go/pkg/mod", "Go modülleri bir sonraki derlemede yeniden indirilir."),
        ("ms-playwright", "Playwright testleri tarayıcıları bulamaz; `npx playwright install` ile yeniden indirmen gerekir."),
        ("/.cache/puppeteer", "Puppeteer Chrome'u yeniden indirir."),
        ("/.m2/repository", "Maven projeleri bağımlılıkları yeniden indirir."),
        ("/.pub-cache", "Flutter/Dart projeleri `flutter pub get` ile paketleri yeniden indirir."),
        ("/.android/cache", "Android araçları gerekeni yeniden indirir."),
        ("/.cache/huggingface", "İndirilmiş yapay zeka modelleri silinir; kullanan araç modeli tekrar (çoğu zaman GB'larca) indirir."),
        ("/DerivedData", "Xcode bu projeyi bir sonraki açışta baştan derler (ilk derleme uzun sürer). Kaynak kodun etkilenmez."),
        ("/UserData/Previews", "SwiftUI önizlemeleri ilk açılışta yeniden hazırlanır."),
        ("/CoreSimulator/Caches", "Simülatörler ilk açılışta önbelleği yeniden oluşturur."),
        ("/Xcode/Products", "Xcode'un geçici ürün çıktıları; yeniden derlenir."),
    ]

    static func forPath(_ path: String) -> String? {
        byPathFragment.first { path.contains($0.0) }?.1
    }
}
