import Foundation

enum LargeFileScanner {
    static let archiveExt: Set<String> = ["dmg", "pkg", "iso", "zip", "xip", "rar", "7z", "tar", "gz", "tgz", "bz2", "xz", "ipa", "apk", "aab"]
    static let videoExt: Set<String> = ["mov", "mp4", "mkv", "avi", "m4v", "webm", "prores", "mxf"]
    static let vmExt: Set<String> = ["vmdk", "qcow2", "vdi", "img", "raw", "utm", "hdd", "pvm", "sparseimage", "sparsebundle"]
    static let modelExt: Set<String> = ["gguf", "safetensors", "bin", "pt", "ckpt", "onnx", "mlmodel"]

    static func scan(thresholdMB: Int, includeLibrary: Bool, r: ProgressReporter) -> [CleanItem] {
        let threshold = Int64(thresholdMB) * 1024 * 1024
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .isPackageKey, .totalFileAllocatedSizeKey,
                                      .fileAllocatedSizeKey, .contentAccessDateKey, .contentModificationDateKey]
        let home = URL(fileURLWithPath: homePath)
        guard let e = FileManager.default.enumerator(at: home, includingPropertiesForKeys: keys,
                                                     options: [.skipsHiddenFiles], errorHandler: { _, _ in true })
        else { return [] }

        var items: [CleanItem] = []
        var n = 0
        let libPath = homePath + "/Library"
        while let u = e.nextObject() as? URL {
            n += 1
            if n % 500 == 0 {
                if r.isCancelled { break }
                r.report("\(n) dosya tarandı · \(u.deletingLastPathComponent().path.abbreviatingHome)")
            }
            guard let v = try? u.resourceValues(forKeys: Set(keys)) else { continue }
            if v.isDirectory == true, r.isExcluded(u.path) {
                e.skipDescendants()
                continue
            }
            if v.isDirectory == true {
                let name = u.lastPathComponent
                if v.isPackage == true || name == "node_modules" || name == "DerivedData"
                    || (!includeLibrary && u.path == libPath) || u.path.hasPrefix(libPath + "/Mobile Documents") {
                    e.skipDescendants()
                }
                continue
            }
            guard v.isRegularFile == true else { continue }
            let size = Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
            guard size >= threshold else { continue }

            let ext = u.pathExtension.lowercased()
            let (cat, icon, risk): (String, String, RiskLevel) = {
                if archiveExt.contains(ext) { return ("Arşiv & Disk İmajları", "doc.zipper", .caution) }
                if videoExt.contains(ext) { return ("Videolar", "film", .risky) }
                if vmExt.contains(ext) { return ("Sanal Makine & Disk İmajları", "desktopcomputer", .risky) }
                if modelExt.contains(ext) { return ("Yapay Zeka Modelleri", "brain", .caution) }
                return ("Diğer Büyük Dosyalar", "doc", .risky)
            }()
            let accessed = v.contentAccessDate ?? v.contentModificationDate
            var note = "Son açılma: \(Fmt.ago(accessed))"
            if let d = Fmt.days(since: accessed), d > 365 { note += " · 1 yıldan uzun süredir kullanılmıyor" }
            let impact: String = {
                switch cat {
                case "Arşiv & Disk İmajları": return "Arşiv/kurulum dosyası. İçindekiler başka bir yerde yoksa (ör. açılmamışsa) kaybolur."
                case "Videolar": return "Kişisel video olabilir. Başka bir yerde yedeği yoksa geri getirilemez (çöpten geri alınabilir)."
                case "Sanal Makine & Disk İmajları": return "Sanal makine diski: içindeki işletim sistemi ve tüm dosyalar silinir. Kullanan uygulama (UTM, Parallels, Docker…) açılmaz."
                case "Yapay Zeka Modelleri": return "İndirilmiş yapay zeka modeli. Kullanan uygulama modeli yeniden indirmek zorunda kalır."
                default: return "Kişisel ya da bir uygulamaya ait dosya olabilir. Ne olduğundan emin değilsen silme."
                }
            }()
            items.append(CleanItem(url: u, size: size, risk: risk, category: cat, categoryIcon: icon, note: note,
                                   modified: v.contentModificationDate, isSelected: false, impact: impact))
        }
        r.report("\(n) dosya tarandı", force: true)
        return items
    }
}
