import AppKit

/// Tüm silme işlemleri buradan geçer. Korunan yolları asla silmez.
enum Cleaner {
    static let fm = FileManager.default

    /// Bu yolların kendisi asla silinmez (içleri silinebilir).
    static let protectedPaths: Set<String> = {
        let h = homePath
        var s: Set<String> = ["/", "/Applications", "/Library", "/System", "/Users", "/usr", "/bin", "/sbin",
                              "/private", "/opt", "/Volumes", "/Users/Shared"]
        let homeSubs = ["", "/Library", "/Documents", "/Desktop", "/Downloads", "/Pictures", "/Movies", "/Music",
                        "/Applications", "/Public", "/Library/Caches", "/Library/Application Support",
                        "/Library/Preferences", "/Library/Containers", "/Library/Group Containers",
                        "/Library/Logs", "/Library/Developer", "/Library/Mobile Documents", "/Library/Mail",
                        "/Library/Keychains", "/Library/CloudStorage", "/.Trash", "/.ssh", "/.gnupg",
                        "/Library/LaunchAgents", "/Library/Saved Application State", "/Library/Cookies",
                        "/Library/HTTPStorages", "/Library/WebKit", "/Developer", "/Projects"]
        for sub in homeSubs { s.insert(h + sub) }
        for sub in ["/Library/Application Support", "/Library/Caches", "/Library/LaunchAgents",
                    "/Library/LaunchDaemons", "/Library/Preferences", "/Library/Logs", "/Library/PrivilegedHelperTools",
                    "/Library/Extensions", "/Library/Filesystems", "/Library/PreferencePanes"] { s.insert(sub) }
        return s
    }()

    /// Silmeye izin verilen kök dizinler.
    static let allowedRoots: [String] = [
        homePath + "/", "/Applications/", "/Library/Application Support/", "/Library/Caches/",
        "/Library/LaunchAgents/", "/Library/LaunchDaemons/", "/Library/Preferences/", "/Library/Logs/",
        "/Users/Shared/", "/Library/PrivilegedHelperTools/", "/Library/Extensions/", "/Library/Filesystems/",
        "/Library/PreferencePanes/",
    ]

    /// Silinemezse sebebini döndürür.
    static func validate(_ url: URL) -> String? {
        let p = url.standardizedFileURL.resolvingSymlinksInPath().path
        let raw = url.standardizedFileURL.path
        if protectedPaths.contains(p) || protectedPaths.contains(raw) { return "Korunan sistem/kullanıcı klasörü" }
        if !allowedRoots.contains(where: { raw.hasPrefix($0) }) { return "İzin verilen bölgelerin dışında" }
        if raw.hasPrefix(homePath + "/Library/Keychains") { return "Anahtar zinciri korunuyor" }
        if !fm.fileExists(atPath: raw) && (try? url.checkResourceIsReachable()) != true { return "Dosya artık yok" }
        return nil
    }

    static func clean(_ items: [CleanItem], permanent: Bool, reporter: ProgressReporter? = nil) -> CleanResult {
        var result = CleanResult(permanent: permanent)
        var log: [HistoryEntry] = []
        let trashPrefix = homePath + "/.Trash/"

        for (i, item) in items.enumerated() {
            reporter?.report("Siliniyor (\(i + 1)/\(items.count)): \(item.name)")
            if let reason = validate(item.url) {
                result.failures.append((item.url.path, reason))
                continue
            }
            // Zaten çöpte olanlar çöpe taşınamaz; kalıcı silinir.
            let hard = permanent || item.url.path.hasPrefix(trashPrefix)
            do {
                if hard {
                    try fm.removeItem(at: item.url)
                } else {
                    try fm.trashItem(at: item.url, resultingItemURL: nil)
                }
                result.freed += item.size
                result.count += 1
                result.succeeded.insert(item.id)
                log.append(HistoryEntry(date: Date(), mode: hard ? "Kalıcı" : "Çöp", size: item.size,
                                        path: item.url.path, category: item.category))
            } catch {
                if isPermissionError(error) {
                    // App Store / yönetici kurulumları (sahibi root). Finder'a yönetici izniyle sildirilecek.
                    result.needsAdmin.append(item)
                } else {
                    result.failures.append((item.url.path, friendly(error)))
                }
            }
        }
        HistoryLog.append(log)
        return result
    }

    /// Yönetici izni gereken öğeleri Finder ile çöpe taşır. Finder macOS'un kendi şifre penceresini açar.
    /// `osascript` ayrı süreçte çalıştığı için uygulama şifre beklerken donmaz.
    static func trashWithFinder(_ items: [CleanItem]) -> CleanResult {
        var result = CleanResult(permanent: false)
        var log: [HistoryEntry] = []
        for item in items {
            let path = item.url.path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            let script = "tell application \"Finder\" to delete (POSIX file \"\(path)\" as alias)"
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", script]
            let err = Pipe()
            p.standardError = err
            p.standardOutput = Pipe()
            do { try p.run() } catch {
                result.failures.append((item.url.path, error.localizedDescription)); continue
            }
            p.waitUntilExit()
            let msg = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            if p.terminationStatus == 0 && !fm.fileExists(atPath: item.url.path) {
                result.freed += item.size
                result.count += 1
                result.succeeded.insert(item.id)
                log.append(HistoryEntry(date: Date(), mode: "Çöp (yönetici)", size: item.size,
                                        path: item.url.path, category: item.category))
            } else if msg.contains("-128") {
                result.failures.append((item.url.path, "Şifre penceresi iptal edildi"))
            } else if msg.contains("-1743") {
                result.failures.append((item.url.path,
                    "Finder'ı kontrol etme izni yok: Sistem Ayarları › Gizlilik ve Güvenlik › Otomasyon › SilSüpür › Finder'ı aç"))
            } else {
                result.failures.append((item.url.path, "Finder silemedi: " + msg.trimmingCharacters(in: .whitespacesAndNewlines)))
            }
        }
        HistoryLog.append(log)
        return result
    }

    static func isPermissionError(_ error: Error) -> Bool {
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain, [NSFileWriteNoPermissionError, NSFileReadNoPermissionError].contains(ns.code) { return true }
        if let u = ns.userInfo[NSUnderlyingErrorKey] as? NSError, u.domain == NSPOSIXErrorDomain,
           [Int(EPERM), Int(EACCES)].contains(u.code) { return true }
        return false
    }

    /// Silmek için yönetici izni gerekecek mi (ör. App Store uygulamaları root'a aittir).
    static func needsAdmin(_ url: URL) -> Bool {
        !fm.isDeletableFile(atPath: url.path)
    }

    static func friendly(_ error: Error) -> String {
        if isPermissionError(error) { return "İzin yok (Tam Disk Erişimi ya da yönetici izni gerekebilir)" }
        return (error as NSError).localizedDescription
    }

    // MARK: Çöp kutusu

    static var trashURL: URL { URL(fileURLWithPath: homePath + "/.Trash") }

    static func trashSize() -> Int64? {
        guard (try? fm.contentsOfDirectory(atPath: trashURL.path)) != nil else { return nil }
        return FileSizer.size(of: trashURL)
    }

    /// Önce doğrudan siler; izin yoksa Finder'a boşalttırır.
    @MainActor
    static func emptyTrash() -> String? {
        if let items = try? fm.contentsOfDirectory(at: trashURL, includingPropertiesForKeys: nil) {
            var size: Int64 = 0
            for u in items {
                let s = FileSizer.size(of: u)
                if (try? fm.removeItem(at: u)) != nil { size += s }
            }
            HistoryLog.append([HistoryEntry(date: Date(), mode: "Kalıcı", size: size, path: trashURL.path,
                                            category: "Çöp Kutusu boşaltıldı")])
            return nil
        }
        var err: NSDictionary?
        NSAppleScript(source: "tell application \"Finder\" to empty trash")?.executeAndReturnError(&err)
        if let err { return (err[NSAppleScript.errorMessage] as? String) ?? "Çöp boşaltılamadı" }
        return nil
    }

    // MARK: İzinler

    static var hasFullDiskAccess: Bool {
        let probes = ["/Library/Application Support/com.apple.TCC", homePath + "/Library/Safari"]
        for p in probes where fm.fileExists(atPath: p) {
            return (try? fm.contentsOfDirectory(atPath: p)) != nil
        }
        return false
    }

    static func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    static func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}

// MARK: - Geçmiş

struct HistoryEntry: Identifiable {
    let id = UUID()
    let date: Date
    let mode: String
    let size: Int64
    let path: String
    let category: String
}

enum HistoryLog {
    static var url: URL {
        URL(fileURLWithPath: homePath + "/Library/Logs/SilSupur/history.tsv")
    }

    static func append(_ entries: [HistoryEntry]) {
        guard !entries.isEmpty else { return }
        let fm = FileManager.default
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let lines = entries.map {
            [ISO8601DateFormatter().string(from: $0.date), $0.mode, String($0.size), $0.category, $0.path]
                .map { $0.replacingOccurrences(of: "\t", with: " ") }
                .joined(separator: "\t")
        }.joined(separator: "\n") + "\n"
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile()
            h.write(Data(lines.utf8))
            try? h.close()
        } else {
            try? Data(lines.utf8).write(to: url)
        }
    }

    static func read() -> [HistoryEntry] {
        guard let s = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        let iso = ISO8601DateFormatter()
        return s.split(separator: "\n").compactMap { line in
            let c = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard c.count >= 5, let d = iso.date(from: c[0]) else { return nil }
            return HistoryEntry(date: d, mode: c[1], size: Int64(c[2]) ?? 0, path: c[4], category: c[3])
        }.reversed()
    }
}
