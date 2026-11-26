import AppKit

/// Uygulamaların kendi kaldırıcılarını bulur ve çalıştırır (ör. Paragon, Adobe, Malwarebytes).
/// Resmi kaldırıcı, sürücü/servis gibi yönetici dosyalarını en doğru sırayla temizleyen yoldur.
enum OfficialUninstaller {
    static let fm = FileManager.default

    /// Bir bundle (.app/.kext/.fs/.prefPane) veya launchd plist'inin kimliği; yoksa dosya adı.
    static func identifier(of url: URL) -> String {
        if url.pathExtension == "plist",
           let d = try? Data(contentsOf: url),
           let p = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any],
           let label = p["Label"] as? String {
            return label
        }
        if ["app", "kext", "fs", "prefPane", "systemextension", "bundle", "plugin"].contains(url.pathExtension),
           let id = Bundle(url: url)?.bundleIdentifier {
            return id
        }
        return url.deletingPathExtension().lastPathComponent
    }

    private static func looksLikeUninstaller(_ u: URL) -> Bool {
        let n = u.lastPathComponent.lowercased()
        return n.contains("uninstall") || n.contains("kaldır") || n.contains("remover")
    }

    private static func isRunnable(_ u: URL) -> Bool {
        if u.pathExtension == "app" { return true }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: u.path, isDirectory: &isDir), !isDir.boolValue else { return false }
        return fm.isExecutableFile(atPath: u.path) || ["sh", "command", "tool"].contains(u.pathExtension)
    }

    /// Aday yerlerde resmi kaldırıcıyı arar.
    /// - name: uygulama/ürün adı ("NTFS for Mac"), vendorID: "com.paragon-software", near: servisin programının yolu
    static func find(name: String?, bundleID: String?, appURL: URL?, near paths: [String] = []) -> URL? {
        var dirs: [URL] = []
        if let appURL {
            for sub in ["Contents/Resources", "Contents/MacOS", "Contents/Library", "Contents/SharedSupport"] {
                dirs.append(appURL.appendingPathComponent(sub))
            }
        }
        for p in paths where p.hasPrefix("/") {
            var u = URL(fileURLWithPath: p).deletingLastPathComponent()
            // programın klasöründen /Library/Application Support/<Firma> düzeyine kadar yukarı çık
            for _ in 0..<4 {
                dirs.append(u)
                if u.deletingLastPathComponent().path == "/Library/Application Support" || u.path.count <= 1 { break }
                u = u.deletingLastPathComponent()
            }
        }
        // /Library/Application Support/<Firma adı> klasörleri (ör. "Paragon Software")
        let vendorWord = bundleID.map { AppScanner.vendor($0.lowercased()).split(separator: ".").last.map(String.init) ?? "" }?
            .replacingOccurrences(of: "-software", with: "") ?? ""
        if vendorWord.count >= 4 {
            for base in ["/Library/Application Support", homePath + "/Library/Application Support"] {
                for d in FileSizer.children(of: URL(fileURLWithPath: base))
                where d.lastPathComponent.lowercased().replacingOccurrences(of: " ", with: "").contains(vendorWord) {
                    dirs.append(d)
                    dirs += FileSizer.children(of: d).filter { FileSizer.isDirectory($0) && $0.pathExtension != "app" }
                }
            }
        }
        var seen = Set<String>()
        for d in dirs where seen.insert(d.path).inserted {
            if let hit = FileSizer.children(of: d).first(where: { looksLikeUninstaller($0) && isRunnable($0) }) { return hit }
        }
        // /Applications altında "<Ad> Uninstaller.app" gibi ayrı kaldırıcı uygulamalar
        if let name, name.count >= 3 {
            let key = name.lowercased()
            for d in ["/Applications", "/Applications/Utilities"] {
                if let hit = FileSizer.children(of: URL(fileURLWithPath: d)).first(where: {
                    $0.pathExtension == "app" && looksLikeUninstaller($0) && $0.lastPathComponent.lowercased().contains(key)
                }) { return hit }
            }
        }
        return nil
    }

    /// .app ise açar; betik ise macOS'un yönetici şifresi penceresiyle çalıştırır. Dönen: (başarılı mı, çıktı)
    static func run(_ url: URL) async -> (ok: Bool, output: String) {
        if url.pathExtension == "app" {
            let ok = await MainActor.run { NSWorkspace.shared.open(url) }
            return (ok, ok ? "Kaldırıcı açıldı; adımlarını takip et." : "Kaldırıcı açılamadı.")
        }
        let path = url.path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let script = "do shell script quoted form of \"\(path)\" with administrator privileges"
        let r = await Task.detached { Tools.exec("/usr/bin/osascript", ["-e", script]) }.value
        if r.code == 0 { return (true, r.out) }
        if r.err.contains("-128") { return (false, "Şifre penceresi iptal edildi.") }
        return (false, (r.err.isEmpty ? r.out : r.err).trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Onay penceresi: ne çalıştırılacağını gösterir, istenirse önce içeriği açar.
    @MainActor
    static func confirm(_ url: URL, for product: String) -> Bool {
        let a = NSAlert()
        a.messageText = "\(product) resmi kaldırıcısı çalıştırılsın mı?"
        a.informativeText = url.pathExtension == "app"
            ? "Kaldırıcı uygulaması açılacak:\n\(url.path)"
            : "Bu betik yönetici olarak çalışacak ve macOS şifreni isteyecek:\n\(url.path)\n\nÇalıştırmadan önce içeriğine bakmak için “İçeriği Göster”e bas."
        a.alertStyle = .warning
        a.addButton(withTitle: "Çalıştır")
        a.addButton(withTitle: "Vazgeç")
        if url.pathExtension != "app" { a.addButton(withTitle: "İçeriği Göster") }
        switch a.runModal() {
        case .alertFirstButtonReturn: return true
        case .alertThirdButtonReturn:
            NSWorkspace.shared.open([url], withApplicationAt: URL(fileURLWithPath: "/System/Applications/TextEdit.app"),
                                    configuration: NSWorkspace.OpenConfiguration())
            return false
        default: return false
        }
    }
}
