import Foundation

/// `SilSupur --report [junk|dev|large|leftovers|dup|apps]` — hiçbir şey silmeden terminale rapor basar.
enum CLIReport {
    static func run() {
        let args = CommandLine.arguments
        if args.contains("transfertest") { transferTest(); return }
        if args.contains("uninstallertest") {
            // Paragon düzenini taklit eder: <tmp>/Vendor Software/{com.vendor.ntfsd, com.vendor.ntfs.uninstall}
            let base = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("silsupur-ut-\(UUID().uuidString.prefix(6))/Vendor Software")
            try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
            let daemon = base.appendingPathComponent("com.vendor.ntfsd")
            let un = base.appendingPathComponent("com.vendor.ntfs.uninstall")
            FileManager.default.createFile(atPath: daemon.path, contents: Data("#!/bin/sh\n".utf8), attributes: [.posixPermissions: 0o755])
            FileManager.default.createFile(atPath: un.path, contents: Data("#!/bin/sh\n".utf8), attributes: [.posixPermissions: 0o755])
            let hit = OfficialUninstaller.find(name: "NTFS for Mac", bundleID: "com.vendor.ntfsd", appURL: nil, near: [daemon.path])
            print("bulunan: \(hit?.lastPathComponent ?? "YOK") → \(hit?.resolvingSymlinksInPath().path == un.resolvingSymlinksInPath().path ? "DOĞRU" : "YANLIŞ")")
            let miss = OfficialUninstaller.find(name: "Yok", bundleID: "com.yok.app", appURL: nil, near: ["/nonexistent/x"])
            print("olmayan için: \(miss == nil ? "DOĞRU (bulunamadı)" : "YANLIŞ: \(miss!.path)")")
            try? FileManager.default.removeItem(at: base.deletingLastPathComponent())
            return
        }
        // SilSupur --report app=Malwarebytes  → kalıntılar + resmi kaldırıcı (hiçbir şey silmez)
        if let q = args.first(where: { $0.hasPrefix("app=") })?.dropFirst(4) {
            let r = ProgressReporter { _ in }
            for app in AppScanner.installedApps() where app.name.localizedCaseInsensitiveContains(String(q)) {
                print(section("Kaldırma önizlemesi: \(app.name) (\(app.bundleID ?? "-"))", AppScanner.leftovers(for: app, r: r)))
                let u = OfficialUninstaller.find(name: app.name, bundleID: app.bundleID, appURL: app.url)
                print("   Resmi kaldırıcı: \(u?.path ?? "bulunamadı")")
            }
            return
        }
        let all = ["junk", "dev", "leftovers", "large", "dup", "apps", "photos", "videos", "audio"]
        var wanted = all.filter { args.contains($0) }
        if wanted.isEmpty { wanted = ["junk", "dev", "leftovers"] }
        let r = ProgressReporter { _ in }
        let s = AppSettings.shared
        r.excluded = s.excludedPaths

        for w in wanted {
            let t0 = Date()
            switch w {
            case "junk": print(section("Sistem Önemsizleri", JunkScanner.scan(r)))
            case "dev": print(section("Geliştirici Artıkları (\(s.devRoots.map(\.abbreviatingHome).joined(separator: ", ")))",
                                     DevScanner.scan(roots: s.devRoots, staleDays: s.staleDays, r: r)))
            case "leftovers": print(section("Sahipsiz Artıklar", AppScanner.orphans(r: r)))
            case "large": print(section("Büyük Dosyalar (≥\(s.largeThresholdMB) MB)",
                                       LargeFileScanner.scan(thresholdMB: s.largeThresholdMB, includeLibrary: false, r: r)))
            case "dup":
                let g = DuplicateScanner.scan(roots: s.duplicateRoots, minSize: Int64(max(s.duplicateMinMB, 1)) << 20, r: r)
                print("\n== Kopya Dosyalar: \(g.count) grup, boşa \(Fmt.bytes(g.reduce(0) { $0 + $1.wasted })) ==")
                for x in g.prefix(15) {
                    print("  \(Fmt.bytes(x.wasted).padding(toLength: 10, withPad: " ", startingAt: 0)) \(x.files.count)x \(x.name)")
                }
            case "photos", "videos", "audio":
                let k = MediaKind(rawValue: w)!
                let items = MediaScanner.scan(kind: k, roots: s.mediaRoots, minSize: Int64(k.defaultMinKB) * 1024, r: r)
                print(section("\(k.title) (\(s.mediaRoots.map(\.abbreviatingHome).joined(separator: ", ")))", items))
            case "apps":
                let apps = AppScanner.installedApps()
                print("\n== Uygulamalar: \(apps.count) ==")
                if let a = apps.first(where: { !$0.isApple && $0.bundleID != nil }) {
                    print(section("Örnek kaldırma: \(a.name)", AppScanner.leftovers(for: a, r: r)))
                }
            default: break
            }
            print(String(format: "  (%.1f sn)", Date().timeIntervalSince(t0)))
        }
    }

    /// Geçici klasörde kopyala/taşı motorunu dener (kullanıcı dosyalarına dokunmaz).
    static func transferTest() {
        let fm = FileManager.default
        let base = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("silsupur-transfertest-\(UUID().uuidString.prefix(6))")
        let src = base.appendingPathComponent("Pictures/Tatil")
        let dst = base.appendingPathComponent("Hedef")
        try? fm.createDirectory(at: src, withIntermediateDirectories: true)
        try? fm.createDirectory(at: dst, withIntermediateDirectories: true)
        var items: [CleanItem] = []
        for (i, d) in [Date(timeIntervalSince1970: 1_715_000_000), Date(timeIntervalSince1970: 1_730_000_000)].enumerated() {
            let u = src.appendingPathComponent("IMG_\(i).jpg")
            try? Data(repeating: UInt8(i), count: 3 << 20).write(to: u)
            items.append(CleanItem(url: u, size: 3 << 20, risk: .risky, category: "t", modified: d))
        }
        let r = ProgressReporter { _ in }
        let roots = [base.appendingPathComponent("Pictures").path]
        let c1 = MediaTransfer.run(items, to: dst, mode: .copy, layout: .byDate, conflict: .rename, roots: roots, r: r)
        let c2 = MediaTransfer.run(items, to: dst, mode: .copy, layout: .byDate, conflict: .rename, roots: roots, r: r)
        let c3 = MediaTransfer.run(items, to: dst, mode: .copy, layout: .byDate, conflict: .skip, roots: roots, r: r)
        let m = MediaTransfer.run(items, to: dst, mode: .move, layout: .keepStructure, conflict: .rename, roots: roots, r: r)
        print("kopya#1 done=\(c1.done) | kopya#2 (yeniden adlandır) done=\(c2.done) | kopya#3 (atla) skipped=\(c3.skipped) | taşı done=\(m.done) moved=\(m.movedIDs.count) fail=\(m.failures.count)")
        print("kaynakta kalan:", (try? fm.contentsOfDirectory(atPath: src.path)) ?? [])
        if let e = fm.enumerator(atPath: dst.path) { for case let f as String in e where f.hasSuffix(".jpg") { print("  hedef/" + f) } }
        try? fm.removeItem(at: base)
    }

    static func section(_ title: String, _ items: [CleanItem]) -> String {
        var out = "\n== \(title): \(items.count) öğe, \(Fmt.bytes(items.reduce(0) { $0 + $1.size })) =="
        for risk in RiskLevel.allCases {
            let xs = items.filter { $0.risk == risk }
            out += "\n  [\(risk.title)] \(xs.count) öğe · \(Fmt.bytes(xs.reduce(0) { $0 + $1.size }))"
        }
        let byCat = Dictionary(grouping: items, by: \.category).sorted {
            $0.value.reduce(0) { $0 + $1.size } > $1.value.reduce(0) { $0 + $1.size }
        }
        for (cat, xs) in byCat {
            out += "\n   • \(cat): \(Fmt.bytes(xs.reduce(0) { $0 + $1.size }))"
            for i in xs.sorted(by: { $0.size > $1.size }).prefix(3) {
                out += "\n       \(Fmt.bytes(i.size).padding(toLength: 10, withPad: " ", startingAt: 0)) \(i.url.path.abbreviatingHome)"
            }
        }
        return out
    }
}
