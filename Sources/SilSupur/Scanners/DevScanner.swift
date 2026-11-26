import Foundation

/// Proje klasörlerindeki yeniden üretilebilir artıkları (node_modules, build, target, .venv…) bulur.
enum DevScanner {
    struct Artifact {
        let label: String
        let icon: String
        /// Üst klasörde bunlardan biri varsa eşleşir. Boş ise her zaman eşleşir.
        let markers: [String]
        /// Klasörün içinde bu dosya olmalı (ör. pyvenv.cfg)
        var inside: String? = nil
        /// Aktif projede bile riski sarı olsun mu (dist/build gibi).
        var alwaysCaution = false
        var hint: String
    }

    static let artifacts: [String: Artifact] = [
        "node_modules": Artifact(label: "node_modules", icon: "shippingbox", markers: ["package.json"],
                                 hint: "npm/yarn/pnpm install ile geri gelir"),
        ".next": Artifact(label: "Next.js derlemesi", icon: "n.square", markers: ["package.json"], hint: "next build ile oluşur"),
        ".nuxt": Artifact(label: "Nuxt derlemesi", icon: "n.square", markers: ["package.json"], hint: "yeniden derlenir"),
        ".svelte-kit": Artifact(label: "SvelteKit derlemesi", icon: "s.square", markers: ["package.json"], hint: "yeniden derlenir"),
        ".turbo": Artifact(label: "Turbo önbelleği", icon: "bolt", markers: [], hint: "yeniden oluşur"),
        ".parcel-cache": Artifact(label: "Parcel önbelleği", icon: "bolt", markers: [], hint: "yeniden oluşur"),
        ".angular": Artifact(label: "Angular önbelleği", icon: "a.square", markers: ["angular.json"], hint: "yeniden oluşur"),
        ".expo": Artifact(label: "Expo önbelleği", icon: "iphone", markers: ["package.json"], hint: "yeniden oluşur"),
        "dist": Artifact(label: "dist (derleme çıktısı)", icon: "square.stack.3d.up", markers: ["package.json", "pyproject.toml", "setup.py"],
                         alwaysCaution: true, hint: "yayınladığın çıktı olabilir"),
        "build": Artifact(label: "build (derleme çıktısı)", icon: "hammer",
                          markers: ["package.json", "build.gradle", "build.gradle.kts", "pubspec.yaml", "CMakeLists.txt", "setup.py"],
                          alwaysCaution: true, hint: "yeniden derlenir"),
        "target": Artifact(label: "Rust/Maven target", icon: "gearshape.2", markers: ["Cargo.toml", "pom.xml"],
                           hint: "cargo build / mvn ile geri gelir"),
        "Pods": Artifact(label: "CocoaPods", icon: "cube", markers: ["Podfile"], hint: "pod install ile geri gelir"),
        ".venv": Artifact(label: "Python sanal ortamı", icon: "p.square", markers: [], inside: "pyvenv.cfg",
                          hint: "pip install -r ile yeniden kurulur"),
        "venv": Artifact(label: "Python sanal ortamı", icon: "p.square", markers: [], inside: "pyvenv.cfg",
                         hint: "pip install -r ile yeniden kurulur"),
        "__pycache__": Artifact(label: "Python __pycache__", icon: "p.circle", markers: [], hint: "otomatik oluşur"),
        ".pytest_cache": Artifact(label: "pytest önbelleği", icon: "p.circle", markers: [], hint: "otomatik oluşur"),
        ".mypy_cache": Artifact(label: "mypy önbelleği", icon: "p.circle", markers: [], hint: "otomatik oluşur"),
        ".gradle": Artifact(label: "Gradle proje önbelleği", icon: "g.square", markers: [], hint: "yeniden oluşur"),
        ".dart_tool": Artifact(label: "Dart/Flutter araçları", icon: "f.square", markers: ["pubspec.yaml"], hint: "flutter pub get"),
        "DerivedData": Artifact(label: "Xcode DerivedData", icon: "hammer", markers: [], hint: "yeniden derlenir"),
        ".build": Artifact(label: "SwiftPM .build", icon: "swift", markers: ["Package.swift"], hint: "swift build ile geri gelir"),
        "vendor": Artifact(label: "vendor (Composer/Bundler)", icon: "shippingbox", markers: ["composer.json", "Gemfile"],
                           hint: "composer/bundle install"),
        ".terraform": Artifact(label: "Terraform eklentileri", icon: "t.square", markers: [], hint: "terraform init"),
    ]

    static let skipNames: Set<String> = [".git", ".svn", ".hg", "Library", ".Trash", "Applications",
                                         "Pictures", "Music", "Movies", ".idea", ".vscode"]

    static func scan(roots: [String], staleDays: Int, r: ProgressReporter) -> [CleanItem] {
        var items: [CleanItem] = []
        var visited = Set<String>()
        for root in roots {
            walk(URL(fileURLWithPath: root), depth: 0, staleDays: staleDays, items: &items, visited: &visited, r: r)
            if r.isCancelled { break }
        }
        return JunkScanner.removeNested(items)
    }

    private static let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey, .contentModificationDateKey]

    private static func walk(_ dir: URL, depth: Int, staleDays: Int, items: inout [CleanItem],
                             visited: inout Set<String>, r: ProgressReporter) {
        guard depth <= 8, !r.isCancelled else { return }
        let path = dir.standardizedFileURL.path
        guard !r.isExcluded(path), visited.insert(path).inserted else { return }
        r.report("Taranıyor: \(path.abbreviatingHome)")

        let kids = FileSizer.children(of: dir, keys: keys)
        let names = Set(kids.map(\.lastPathComponent))

        for kid in kids {
            guard let v = try? kid.resourceValues(forKeys: Set(keys)),
                  v.isDirectory == true, v.isSymbolicLink != true else { continue }
            let name = kid.lastPathComponent

            if let a = artifacts[name], matches(a, kid: kid, siblings: names) {
                let size = FileSizer.size(of: kid)
                guard size > 512 * 1024 else { continue }
                let activity = lastActivity(of: dir, siblings: names)
                let days = Fmt.days(since: activity) ?? 0
                let stale = days >= staleDays
                let risk: RiskLevel = (a.alwaysCaution || !stale) ? .caution : .safe
                let project = dir.lastPathComponent
                items.append(CleanItem(
                    url: kid, size: size, risk: risk, category: a.label, categoryIcon: a.icon,
                    note: "Proje: \(project) · son etkinlik \(Fmt.ago(activity)) · \(a.hint)",
                    modified: activity, isSelected: risk == .safe,
                    displayName: "\(project)/\(name)",
                    impact: "“\(project)” projesi: \(a.hint). Kaynak kodun etkilenmez."
                        + (stale ? "" : " Proje son \(staleDays) gün içinde kullanılmış; tekrar çalıştırırken bekleme olur.")
                        + (a.alwaysCaution ? " Bu klasör yayınladığın bir çıktı da olabilir, içine bak." : "")
                ))
                continue
            }

            if v.isPackage == true || skipNames.contains(name) { continue }
            if name.hasPrefix(".") { continue }
            walk(kid, depth: depth + 1, staleDays: staleDays, items: &items, visited: &visited, r: r)
        }
    }

    private static func matches(_ a: Artifact, kid: URL, siblings: Set<String>) -> Bool {
        if let inside = a.inside {
            return FileManager.default.fileExists(atPath: kid.appendingPathComponent(inside).path)
        }
        if a.markers.isEmpty { return true }
        return a.markers.contains(where: siblings.contains)
    }

    /// Projede en son ne zaman değişiklik yapıldı (kaynak dosyalarına bakarak, artıklara bakmadan).
    private static func lastActivity(of dir: URL, siblings: Set<String>) -> Date? {
        var dates: [Date] = []
        if let d = FileSizer.modified(dir) { dates.append(d) }
        let probes = ["package.json", "package-lock.json", "yarn.lock", "pnpm-lock.yaml", "Cargo.toml", "Podfile",
                      "Podfile.lock", "pyproject.toml", "requirements.txt", "build.gradle", "pubspec.yaml",
                      "Package.swift", "src", "app", "lib", ".git"]
        for p in probes where siblings.contains(p) {
            if let d = FileSizer.modified(dir.appendingPathComponent(p)) { dates.append(d) }
        }
        let gitHead = dir.appendingPathComponent(".git/index")
        if let d = FileSizer.modified(gitHead) { dates.append(d) }
        return dates.max()
    }
}
