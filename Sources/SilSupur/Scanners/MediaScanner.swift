import Foundation

enum MediaKind: String, CaseIterable, Identifiable {
    case photos, videos, audio
    var id: String { rawValue }

    var title: String {
        switch self {
        case .photos: return "Fotoğraflar"
        case .videos: return "Videolar"
        case .audio: return "Sesler"
        }
    }

    var icon: String {
        switch self {
        case .photos: return "photo.on.rectangle.angled"
        case .videos: return "film.stack"
        case .audio: return "waveform"
        }
    }

    var extensions: Set<String> {
        switch self {
        case .photos:
            return ["jpg", "jpeg", "png", "heic", "heif", "gif", "webp", "avif", "tiff", "tif", "bmp",
                    "raw", "dng", "cr2", "cr3", "nef", "arw", "raf", "orf", "rw2", "psd"]
        case .videos:
            return ["mov", "mp4", "m4v", "mkv", "avi", "webm", "3gp", "mts", "m2ts", "wmv", "flv", "mpg", "mpeg"]
        case .audio:
            return ["mp3", "m4a", "wav", "aiff", "aif", "flac", "aac", "ogg", "opus", "wma", "caf", "amr", "m4b"]
        }
    }

    /// Varsayılan en küçük boyut (KB). Fotoğraflarda simge/küçük görselleri elemek için.
    var defaultMinKB: Int {
        switch self {
        case .photos: return 200
        case .videos: return 0
        case .audio: return 100
        }
    }

    var minKBOptions: [Int] {
        switch self {
        case .photos: return [0, 100, 200, 500, 1024, 5120]
        case .videos: return [0, 1024, 10240, 102_400, 512_000]
        case .audio: return [0, 100, 1024, 5120]
        }
    }

    var minKBKey: String { "media.\(rawValue).minKB" }

    var singular: String {
        switch self {
        case .photos: return "fotoğraf"
        case .videos: return "video"
        case .audio: return "ses kaydı"
        }
    }
}

enum MediaScanner {
    /// Bu klasörlerin içine girilmez: uygulama/proje/sistem dosyaları, kullanıcı medyası değil.
    static let skipDirs: Set<String> = ["node_modules", "Library", "DerivedData", "Pods", ".build", "build", "dist",
                                        "target", "venv", "vendor", "Applications", "bower_components", "site-packages"]

    static func isScreenCapture(_ name: String) -> Bool {
        let n = name.lowercased()
        return ["ekran resmi", "ekran görüntüsü", "screenshot", "screen shot", "ekran kaydı", "screen recording",
                "simulator screen", "cleanshot", "ekran kaydi"].contains { n.contains($0) }
    }

    static func scan(kind: MediaKind, roots: [String], minSize: Int64, r: ProgressReporter) -> [CleanItem] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .totalFileAllocatedSizeKey, .fileSizeKey,
                                      .contentModificationDateKey, .creationDateKey]
        let exts = kind.extensions
        let downloads = homePath + "/Downloads/"
        var items: [CleanItem] = []
        var seen = Set<String>()
        var n = 0

        for root in roots {
            guard let e = FileManager.default.enumerator(
                at: URL(fileURLWithPath: root), includingPropertiesForKeys: keys,
                options: [.skipsHiddenFiles, .skipsPackageDescendants], errorHandler: { _, _ in true }
            ) else { continue }

            while let u = e.nextObject() as? URL {
                n += 1
                if n % 400 == 0 {
                    if r.isCancelled { return items }
                    r.report("\(n) dosya tarandı · \(items.count) \(kind.title.lowercased()) · \(u.deletingLastPathComponent().path.abbreviatingHome)")
                }
                guard exts.contains(u.pathExtension.lowercased()) || (try? u.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
                else { continue }
                guard let v = try? u.resourceValues(forKeys: Set(keys)) else { continue }
                if v.isDirectory == true {
                    if skipDirs.contains(u.lastPathComponent) || r.isExcluded(u.path) { e.skipDescendants() }
                    continue
                }
                if r.isExcluded(u.path) { continue }
                guard v.isRegularFile == true, seen.insert(u.path).inserted else { continue }
                let allocated = Int64(v.totalFileAllocatedSize ?? 0)
                let logical = Int64(v.fileSize ?? 0)
                // iCloud'da duran (indirilmemiş) dosyalar: önizleme indirmeyi tetikler, atla.
                guard allocated > 0, logical >= minSize else { continue }

                let name = u.lastPathComponent
                let capture = isScreenCapture(name)
                let inDownloads = u.path.hasPrefix(downloads)
                let risk: RiskLevel = (capture || inDownloads) ? .caution : .risky
                let date = [v.creationDate, v.contentModificationDate].compactMap { $0 }.min()
                items.append(CleanItem(
                    url: u, size: allocated, risk: risk,
                    category: u.deletingLastPathComponent().path.abbreviatingHome,
                    categoryIcon: kind.icon,
                    note: capture ? "Ekran görüntüsü / kaydı" : (inDownloads ? "İndirilenler" : ""),
                    modified: date, isSelected: false,
                    impact: capture ? "Ekran görüntüsü/kaydı. Genelde geçicidir ama içinde saklamak istediğin bir bilgi olabilir."
                        : inDownloads ? "İndirilenler klasöründe. Tekrar indirilebilir olabilir; yine de kişisel bir dosya olup olmadığına bak."
                        : "Kişisel \(kind.singular). Başka bir yerde yedeği yoksa geri getirilemez (çöpten geri alınabilir)."
                ))
            }
        }
        r.report("\(n) dosya tarandı", force: true)
        return items
    }
}
