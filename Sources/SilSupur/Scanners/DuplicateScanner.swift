import CryptoKit
import Foundation

struct DupFile: Identifiable, Hashable {
    var id: String { url.path }
    let url: URL
    let modified: Date?
    var isSelected: Bool = false

    static let userFileExt: Set<String> = [
        "jpg", "jpeg", "png", "heic", "heif", "gif", "webp", "tiff", "tif", "bmp", "raw", "cr2", "nef", "arw", "dng", "psd", "svg",
        "mov", "mp4", "m4v", "mkv", "avi", "webm", "mp3", "m4a", "wav", "aiff", "flac", "aac", "ogg",
        "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "key", "pages", "numbers", "txt", "rtf", "md", "csv", "epub",
        "zip", "rar", "7z", "tar", "gz", "tgz", "dmg", "pkg", "iso", "xip", "apk", "ipa", "aab", "sketch", "fig", "ai",
    ]

    /// Silinecek kopyanın risk seviyesi.
    var risk: RiskLevel {
        // Fotoğraf/belge/video gibi kullanıcı dosyası değilse büyük ihtimalle bir uygulamanın/oyunun/projenin parçası.
        if !Self.userFileExt.contains(url.pathExtension.lowercased()) { return .risky }
        let n = url.deletingPathExtension().lastPathComponent.lowercased()
        let looksLikeCopy = n.hasSuffix(" copy") || n.contains(" kopya") || n.contains(" kopyası")
            || n.range(of: #" ?\(\d+\)$"#, options: .regularExpression) != nil
        if url.path.hasPrefix(homePath + "/Downloads/") || looksLikeCopy { return .safe }
        return .caution
    }
}

struct DuplicateGroup: Identifiable {
    let id: String
    let size: Int64
    var files: [DupFile]
    var wasted: Int64 { size * Int64(max(files.count - 1, 0)) }
    var name: String { files.first?.url.lastPathComponent ?? "" }
}

enum DuplicateStrategy: String, CaseIterable, Identifiable {
    case keepOldest = "En eskiyi tut"
    case keepNewest = "En yeniyi tut"
    case keepShortestPath = "En kısa yolu tut"
    case none = "Seçimi temizle"
    var id: String { rawValue }
}

enum DuplicateScanner {
    static func scan(roots: [String], minSize: Int64, r: ProgressReporter) -> [DuplicateGroup] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .fileSizeKey, .totalFileAllocatedSizeKey,
                                      .fileResourceIdentifierKey, .contentModificationDateKey, .isSymbolicLinkKey]
        var bySize: [Int64: [(URL, Date?)]] = [:]
        var seenPaths = Set<String>()
        var seenInodes = Set<String>()
        var n = 0

        // 1) Boyuta göre grupla
        for root in roots {
            guard let e = FileManager.default.enumerator(
                at: URL(fileURLWithPath: root), includingPropertiesForKeys: keys,
                options: [.skipsHiddenFiles, .skipsPackageDescendants], errorHandler: { _, _ in true }
            ) else { continue }
            while let u = e.nextObject() as? URL {
                n += 1
                if n % 500 == 0 {
                    if r.isCancelled { return [] }
                    r.report("1/3 Dosyalar listeleniyor… \(n)")
                }
                guard let v = try? u.resourceValues(forKeys: Set(keys)) else { continue }
                if v.isDirectory == true {
                    if u.lastPathComponent == "node_modules" || r.isExcluded(u.path) { e.skipDescendants() }
                    continue
                }
                if r.isExcluded(u.path) { continue }
                guard v.isRegularFile == true, v.isSymbolicLink != true, let size = v.fileSize.map(Int64.init),
                      size >= minSize else { continue }
                // iCloud'da duran (indirilmemiş) dosyaları okumayalım, yoksa indirmeye başlar.
                if (v.totalFileAllocatedSize ?? 1) == 0 { continue }
                guard seenPaths.insert(u.path).inserted else { continue }
                if let fid = v.fileResourceIdentifier { // hard link'ler gerçek kopya değildir
                    guard seenInodes.insert("\(fid)").inserted else { continue }
                }
                bySize[size, default: []].append((u, v.contentModificationDate))
            }
        }

        let candidates = bySize.filter { $0.value.count > 1 }
        let total = candidates.values.reduce(0) { $0 + $1.count }
        var done = 0
        var groups: [DuplicateGroup] = []

        // 2) İlk 64KB özeti, 3) tam SHA-256
        for (size, files) in candidates {
            if r.isCancelled { return [] }
            var byPartial: [String: [(URL, Date?)]] = [:]
            for f in files {
                done += 1
                r.report("2/3 Ön karşılaştırma \(done)/\(total)")
                if let h = hash(f.0, limit: 64 * 1024) { byPartial[h, default: []].append(f) }
            }
            for (_, same) in byPartial where same.count > 1 {
                var byFull: [String: [(URL, Date?)]] = [:]
                for f in same {
                    if r.isCancelled { return [] }
                    r.report("3/3 Tam karşılaştırma · \(f.0.lastPathComponent)")
                    let h = size <= 64 * 1024 ? hash(f.0, limit: 64 * 1024) : hash(f.0, limit: nil)
                    if let h { byFull[h, default: []].append(f) }
                }
                for (h, dup) in byFull where dup.count > 1 {
                    groups.append(DuplicateGroup(id: h, size: size,
                                                 files: dup.map { DupFile(url: $0.0, modified: $0.1) }))
                }
            }
        }
        groups.sort { $0.wasted > $1.wasted }
        return groups.map { apply(.keepOldest, to: $0) }
    }

    static func apply(_ s: DuplicateStrategy, to g: DuplicateGroup) -> DuplicateGroup {
        var g = g
        let keep: DupFile?
        switch s {
        case .keepOldest: keep = g.files.min { ($0.modified ?? .distantFuture) < ($1.modified ?? .distantFuture) }
        case .keepNewest: keep = g.files.max { ($0.modified ?? .distantPast) < ($1.modified ?? .distantPast) }
        case .keepShortestPath: keep = g.files.min { $0.url.path.count < $1.url.path.count }
        case .none: keep = nil
        }
        for i in g.files.indices {
            // Kırmızılar (uygulama/oyun verisi olabilir) asla otomatik seçilmez.
            g.files[i].isSelected = keep != nil && g.files[i].id != keep!.id && g.files[i].risk != .risky
        }
        return g
    }

    static func hash(_ url: URL, limit: Int?) -> String? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        var hasher = SHA256()
        var remaining = limit ?? Int.max
        while remaining > 0 {
            if Task.isCancelled { return nil }
            let chunk: Data? = autoreleasepool { try? h.read(upToCount: min(1 << 20, remaining)) }
            guard let c = chunk, !c.isEmpty else { break }
            hasher.update(data: c)
            remaining -= c.count
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
