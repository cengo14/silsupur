import AppKit
import SwiftUI

enum SidebarSection: String, CaseIterable, Identifiable, Hashable {
    case dashboard, spaceLens, junk, dev, simulators, large, duplicates, photos, videos, audio, uninstaller, leftovers, startup, tools, history, settings
    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: return "Genel Bakış"
        case .spaceLens: return "Alan Haritası"
        case .junk: return "Sistem Önemsizleri"
        case .dev: return "Geliştirici Artıkları"
        case .simulators: return "Simülatörler"
        case .startup: return "Açılış Öğeleri"
        case .large: return "Büyük Dosyalar"
        case .duplicates: return "Kopya Dosyalar"
        case .photos: return MediaKind.photos.title
        case .videos: return MediaKind.videos.title
        case .audio: return MediaKind.audio.title
        case .uninstaller: return "Uygulama Kaldırıcı"
        case .leftovers: return "Sahipsiz Artıklar"
        case .tools: return "Komut Araçları"
        case .history: return "Geçmiş"
        case .settings: return "Ayarlar"
        }
    }

    var icon: String {
        switch self {
        case .dashboard: return "gauge.with.dots.needle.67percent"
        case .spaceLens: return "circle.hexagongrid"
        case .junk: return "sparkles"
        case .dev: return "chevron.left.forwardslash.chevron.right"
        case .simulators: return "iphone.gen3"
        case .startup: return "power.circle"
        case .large: return "doc.badge.ellipsis"
        case .duplicates: return "doc.on.doc"
        case .photos: return MediaKind.photos.icon
        case .videos: return MediaKind.videos.icon
        case .audio: return MediaKind.audio.icon
        case .uninstaller: return "trash.square"
        case .leftovers: return "puzzlepiece.extension"
        case .tools: return "terminal"
        case .history: return "clock.arrow.circlepath"
        case .settings: return "gearshape"
        }
    }
}

@MainActor
final class AppState: ObservableObject {
    @Published var section: SidebarSection? = .dashboard

    let junk = ScanModel { r in JunkScanner.scan(r) }
    let dev: ScanModel = {
        ScanModel {
            let roots = AppSettings.shared.devRoots
            let stale = AppSettings.shared.staleDays
            return { r in DevScanner.scan(roots: roots, staleDays: stale, r: r) }
        }
    }()
    let large: ScanModel = {
        ScanModel {
            let mb = AppSettings.shared.largeThresholdMB
            let lib = AppSettings.shared.largeIncludeLibrary
            return { r in LargeFileScanner.scan(thresholdMB: mb, includeLibrary: lib, r: r) }
        }
    }()
    let leftovers = ScanModel { r in AppScanner.orphans(r: r) }
    let photos = AppState.mediaModel(.photos)
    let videos = AppState.mediaModel(.videos)
    let audio = AppState.mediaModel(.audio)

    func media(_ k: MediaKind) -> ScanModel {
        switch k {
        case .photos: return photos
        case .videos: return videos
        case .audio: return audio
        }
    }

    static func mediaModel(_ k: MediaKind) -> ScanModel {
        ScanModel {
            let roots = AppSettings.shared.mediaRoots
            let kb = UserDefaults.standard.object(forKey: k.minKBKey) as? Int ?? k.defaultMinKB
            return { r in MediaScanner.scan(kind: k, roots: roots, minSize: Int64(kb) * 1024, r: r) }
        }
    }
    let duplicates = DuplicateModel()
    let simulators = SimulatorModel()
    let startup = StartupModel()
    /// Ana pencereyi açan eylem (SwiftUI openWindow); pencere kapalıyken bildirime tıklanınca kullanılır.
    var openMainWindow: (() -> Void)?
    private(set) var autoScanner: AutoScanner!

    init() {
        autoScanner = AutoScanner(state: self)
        Notifier.shared.setup()
        Notifier.shared.onOpen = { [weak self] raw in
            guard let self else { return }
            self.section = SidebarSection(rawValue: raw) ?? .dashboard
            NSApp.activate(ignoringOtherApps: true)
            if !NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeMain }) { self.openMainWindow?() }
        }
        autoScanner.start()
    }
    let uninstaller = UninstallerModel()
    let lens = SpaceLensModel()
}

// MARK: - Genel tarama modeli

@MainActor
final class ScanModel: ObservableObject {
    typealias Work = (ProgressReporter) -> [CleanItem]

    @Published var items: [CleanItem] = []
    @Published var isScanning = false
    @Published var isCleaning = false
    @Published var hasScanned = false
    @Published var status = ""
    @Published var lastResult: CleanResult?
    @Published var lastScanDate: Date?
    /// Medya ekranları: dosya yolu → kopya grubu (yalnızca birebir aynı dosyalar).
    @Published var dupGroups: [String: String] = [:]
    @Published var isCheckingDups = false
    @Published var dupsCheckedAt: Date?

    private let makeWork: @MainActor () -> Work
    private var task: Task<Void, Never>?

    init(makeWork: @escaping @MainActor () -> Work) { self.makeWork = makeWork }
    convenience init(_ work: @escaping Work) { self.init(makeWork: { work }) }

    var totalSize: Int64 { items.reduce(0) { $0 + $1.size } }
    var selectedItems: [CleanItem] { items.filter(\.isSelected) }
    var selectedSize: Int64 { selectedItems.reduce(0) { $0 + $1.size } }
    func size(of risk: RiskLevel) -> Int64 { items.filter { $0.risk == risk }.reduce(0) { $0 + $1.size } }

    func scan(onDone: (() -> Void)? = nil) {
        task?.cancel()
        isScanning = true
        lastResult = nil
        status = "Hazırlanıyor…"
        let work = makeWork()
        let reporter = ProgressReporter { [weak self] s in self?.status = s }
        reporter.excluded = AppSettings.shared.excludedPaths
        task = Task.detached(priority: .userInitiated) { [weak self] in
            let found = work(reporter)
            let cancelled = Task.isCancelled
            await MainActor.run {
                guard let self else { return }
                let settings = AppSettings.shared
                withAnimation(.smooth(duration: 0.4)) {
                    self.items = found.filter { !settings.isExcluded($0.url.path) }.sorted { $0.size > $1.size }
                    self.isScanning = false
                }
                self.hasScanned = true
                self.lastScanDate = Date()
                self.status = cancelled ? "Durduruldu" : ""
                onDone?()
            }
        }
    }

    func cancel() { task?.cancel() }

    func findDuplicates() {
        guard !isCheckingDups else { return }
        let files = items.map { (path: $0.url.path, size: $0.size) }
        isCheckingDups = true
        let reporter = ProgressReporter { _ in }
        Task.detached(priority: .utility) { [weak self] in
            let map = DuplicateScanner.duplicateGroups(files, r: reporter)
            await MainActor.run {
                guard let self else { return }
                withAnimation(.smooth) {
                    self.dupGroups = map
                    self.isCheckingDups = false
                    self.dupsCheckedAt = Date()
                }
            }
        }
    }

    func setSelected(_ id: String, _ on: Bool) {
        if let i = items.firstIndex(where: { $0.id == id }) { items[i].isSelected = on }
    }

    func setSelected(ids: Set<String>, _ on: Bool) {
        for i in items.indices where ids.contains(items[i].id) { items[i].isSelected = on }
    }

    func select(where pred: (CleanItem) -> Bool) {
        for i in items.indices { items[i].isSelected = pred(items[i]) }
    }

    func exclude(_ item: CleanItem) { exclude(path: item.url.path) }

    /// Yolu kalıcı olarak hariç tutar ve altında kalan tüm sonuçları listeden çıkarır.
    func exclude(path: String) {
        AppSettings.shared.exclude(path)
        withAnimation(.smooth) {
            items.removeAll { $0.url.path == path || $0.url.path.hasPrefix(path + "/") }
        }
    }

    func clean(onDone: (() -> Void)? = nil) {
        let targets = selectedItems
        guard !targets.isEmpty else { return }
        let permanent = AppSettings.shared.permanentDelete
        isCleaning = true
        let reporter = ProgressReporter { [weak self] s in self?.status = s }
        Task.detached(priority: .userInitiated) { [weak self] in
            var res = Cleaner.clean(targets, permanent: permanent, reporter: reporter)
            if !res.needsAdmin.isEmpty {
                reporter.report("Yönetici izni bekleniyor… (Finder şifre isteyecek)", force: true)
                res.merge(Cleaner.trashWithFinder(res.needsAdmin))
                res.needsAdmin = []
            }
            await MainActor.run {
                guard let self else { return }
                withAnimation(.smooth(duration: 0.45)) {
                    self.items.removeAll { res.succeeded.contains($0.id) }
                    self.lastResult = res
                }
                self.isCleaning = false
                self.status = ""
                onDone?()
            }
        }
    }
}

// MARK: - Kopya dosyalar

@MainActor
final class DuplicateModel: ObservableObject {
    @Published var groups: [DuplicateGroup] = []
    @Published var isScanning = false
    @Published var isCleaning = false
    @Published var hasScanned = false
    @Published var status = ""
    @Published var lastResult: CleanResult?
    private var task: Task<Void, Never>?

    var wasted: Int64 { groups.reduce(0) { $0 + $1.wasted } }
    var selectedFiles: [DupFile] { groups.flatMap { $0.files.filter(\.isSelected) } }
    var selectedSize: Int64 {
        groups.reduce(0) { acc, g in acc + g.size * Int64(g.files.filter(\.isSelected).count) }
    }

    func scan() {
        task?.cancel()
        let roots = AppSettings.shared.duplicateRoots
        let minSize = Int64(AppSettings.shared.duplicateMinMB) * 1024 * 1024
        isScanning = true
        lastResult = nil
        let reporter = ProgressReporter { [weak self] s in self?.status = s }
        reporter.excluded = AppSettings.shared.excludedPaths
        task = Task.detached(priority: .userInitiated) { [weak self] in
            let found = DuplicateScanner.scan(roots: roots, minSize: max(minSize, 1), r: reporter)
            await MainActor.run {
                guard let self else { return }
                withAnimation(.smooth(duration: 0.4)) {
                    self.groups = found
                    self.isScanning = false
                }
                self.hasScanned = true
                self.status = ""
            }
        }
    }

    func cancel() { task?.cancel() }

    /// Bir klasörü kalıcı olarak hariç tutar ve mevcut sonuçlardan da çıkarır.
    func exclude(_ path: String) {
        AppSettings.shared.exclude(path)
        let s = AppSettings.shared
        withAnimation(.smooth) {
            groups = groups.compactMap { g in
                var g = g
                g.files.removeAll { s.isExcluded($0.url.path) }
                guard g.files.count > 1 else { return nil }
                // Kalanların hepsi seçili kaldıysa en az biri korunmalı.
                if g.files.allSatisfy(\.isSelected) { g.files[0].isSelected = false }
                return g
            }
        }
    }

    func apply(_ s: DuplicateStrategy) {
        groups = groups.map { DuplicateScanner.apply(s, to: $0) }
    }

    /// Bir gruptaki TÜM kopyaların seçilmesine izin verilmez — en az biri kalmalı.
    func toggle(group gid: String, file fid: String) {
        guard let gi = groups.firstIndex(where: { $0.id == gid }),
              let fi = groups[gi].files.firstIndex(where: { $0.id == fid }) else { return }
        let newValue = !groups[gi].files[fi].isSelected
        if newValue {
            let selectedCount = groups[gi].files.filter(\.isSelected).count
            if selectedCount + 1 >= groups[gi].files.count { NSSound.beep(); return }
        }
        groups[gi].files[fi].isSelected = newValue
    }

    func clean() {
        var targets: [CleanItem] = []
        for g in groups {
            let sel = g.files.filter(\.isSelected)
            guard sel.count < g.files.count else { continue } // emniyet
            for f in sel {
                targets.append(CleanItem(url: f.url, size: g.size, risk: f.risk, category: "Kopya Dosya"))
            }
        }
        guard !targets.isEmpty else { return }
        let permanent = AppSettings.shared.permanentDelete
        isCleaning = true
        Task.detached(priority: .userInitiated) { [weak self] in
            var res = Cleaner.clean(targets, permanent: permanent)
            if !res.needsAdmin.isEmpty { res.merge(Cleaner.trashWithFinder(res.needsAdmin)); res.needsAdmin = [] }
            await MainActor.run {
                guard let self else { return }
                withAnimation(.smooth(duration: 0.45)) { self.groups = self.groups.compactMap { g in
                    var g = g
                    g.files.removeAll { res.succeeded.contains($0.id) }
                    return g.files.count > 1 ? g : nil
                } }
                self.lastResult = res
                self.isCleaning = false
            }
        }
    }
}

// MARK: - Uygulama kaldırıcı

@MainActor
final class UninstallerModel: ObservableObject {
    @Published var apps: [InstalledApp] = []
    @Published var isLoading = false
    @Published var selectedID: String?
    @Published var search = ""
    @Published var sortBySize = false
    @Published var leftovers: ScanModel?
    @Published var officialUninstaller: URL?
    private var sizeTask: Task<Void, Never>?

    var selectedApp: InstalledApp? { apps.first { $0.id == selectedID } }

    var visibleApps: [InstalledApp] {
        var list = apps
        if !search.isEmpty {
            list = list.filter { $0.name.localizedCaseInsensitiveContains(search)
                || ($0.bundleID ?? "").localizedCaseInsensitiveContains(search) }
        }
        if sortBySize { list.sort { ($0.size ?? 0) > ($1.size ?? 0) } }
        return list
    }

    func load() {
        isLoading = true
        sizeTask?.cancel()
        sizeTask = Task.detached(priority: .utility) { [weak self] in
            let list = AppScanner.installedApps()
            await MainActor.run {
                self?.apps = list
                self?.isLoading = false
            }
            for app in list {
                if Task.isCancelled { return }
                let s = FileSizer.size(of: app.url)
                await MainActor.run {
                    guard let self, let i = self.apps.firstIndex(where: { $0.id == app.id }) else { return }
                    self.apps[i].size = s
                }
            }
        }
    }

    func select(_ id: String?) {
        selectedID = id
        guard let app = selectedApp else { leftovers = nil; officialUninstaller = nil; return }
        officialUninstaller = OfficialUninstaller.find(name: app.name, bundleID: app.bundleID, appURL: app.url)
        let m = ScanModel { r in AppScanner.leftovers(for: app, r: r) }
        leftovers = m
        m.scan()
    }

    func select(url: URL) {
        if !apps.contains(where: { $0.id == url.path }) {
            let info = Bundle(url: url)?.infoDictionary
            apps.append(InstalledApp(url: url, name: url.deletingPathExtension().lastPathComponent,
                                     bundleID: info?["CFBundleIdentifier"] as? String,
                                     version: info?["CFBundleShortVersionString"] as? String))
        }
        select(url.path)
    }

    func runOfficialUninstaller() {
        guard let app = selectedApp, let u = officialUninstaller,
              OfficialUninstaller.confirm(u, for: app.name) else { return }
        Task {
            let r = await OfficialUninstaller.run(u)
            if r.ok {
                HistoryLog.append([HistoryEntry(date: Date(), mode: "Kaldırıcı", size: 0, path: u.path,
                                                category: "Resmi kaldırıcı: \(app.name)")])
            }
            if !r.ok {
                let a = NSAlert()
                a.messageText = "Resmi kaldırıcı çalışmadı"
                a.informativeText = r.output
                a.runModal()
            }
            // Kaldırıcı bitince ne kaldığını görmek için yeniden tara.
            if u.pathExtension != "app" { load(); leftovers?.scan() }
        }
    }

    func isRunning(_ app: InstalledApp) -> Bool {
        guard let id = app.bundleID else { return false }
        return !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty
    }

    func quit(_ app: InstalledApp) {
        guard let id = app.bundleID else { return }
        NSRunningApplication.runningApplications(withBundleIdentifier: id).forEach { $0.terminate() }
        objectWillChange.send()
    }

    /// Silme bittikten sonra: uygulama silindiyse listeden çıkar ve seçimi temizle.
    func afterClean() {
        guard let app = selectedApp, let res = leftovers?.lastResult else { return }
        if res.succeeded.contains(app.id) {
            withAnimation(.smooth) {
                apps.removeAll { $0.id == app.id }
            }
        }
    }
}

// MARK: - Alan haritası

@MainActor
final class SpaceLensModel: ObservableObject {
    struct Entry: Identifiable {
        var id: String { url.path }
        let url: URL
        let isDir: Bool
        var size: Int64?
    }

    @Published var stack: [URL] = [URL(fileURLWithPath: homePath)]
    @Published var entries: [Entry] = []
    @Published var isLoading = false
    private var cache: [String: Int64] = [:]
    private var generation = 0
    private let genBox = GenerationBox()

    var current: URL { stack.last! }
    var total: Int64 { entries.compactMap(\.size).reduce(0, +) }
    var maxSize: Int64 { entries.compactMap(\.size).max() ?? 1 }

    func open(_ url: URL) { stack.append(url); load() }
    func up() { if stack.count > 1 { stack.removeLast(); load() } }
    func jump(to i: Int) { stack = Array(stack.prefix(i + 1)); load() }
    func setRoot(_ url: URL) { stack = [url]; load() }
    func refresh() { cache.removeAll(); load() }

    func load() {
        generation += 1
        let gen = generation
        genBox.set(gen)
        let box = genBox
        let dir = current
        let kids = FileSizer.children(of: dir, keys: [.isDirectoryKey, .isSymbolicLinkKey])
            .filter { $0.lastPathComponent != ".DS_Store" }
        entries = kids.map { u in
            let v = try? u.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey])
            let isDir = v?.isDirectory == true && v?.isSymbolicLink != true && v?.isPackage != true
            return Entry(url: u, isDir: isDir, size: cache[u.path])
        }
        let pending = entries.filter { $0.size == nil }.map(\.url)
        guard !pending.isEmpty else { sort(); return }
        isLoading = true
        Task.detached(priority: .userInitiated) { [weak self] in
            DispatchQueue.concurrentPerform(iterations: pending.count) { i in
                let u = pending[i]
                guard box.get() == gen else { return }
                let s = FileSizer.size(of: u, isCancelled: { box.get() != gen })
                DispatchQueue.main.async {
                    guard let self, self.generation == gen else { return }
                    self.cache[u.path] = s
                    if let idx = self.entries.firstIndex(where: { $0.id == u.path }) { self.entries[idx].size = s }
                    if self.entries.allSatisfy({ $0.size != nil }) { self.isLoading = false; self.sort() }
                }
            }
        }
    }

    private func sort() { entries.sort { ($0.size ?? 0) > ($1.size ?? 0) } }

    func remove(_ e: Entry) {
        let item = CleanItem(url: e.url, size: e.size ?? 0, risk: .risky, category: "Alan Haritası")
        var res = Cleaner.clean([item], permanent: AppSettings.shared.permanentDelete)
        if !res.needsAdmin.isEmpty { res.merge(Cleaner.trashWithFinder(res.needsAdmin)) }
        if !res.succeeded.isEmpty {
            entries.removeAll { $0.id == e.id }
            cache = cache.filter { !$0.key.hasPrefix(e.url.path) }
            // üst klasörlerin önbelleğini geçersiz kıl
            for u in stack { cache[u.path] = nil }
        } else if let f = res.failures.first {
            let a = NSAlert()
            a.messageText = "Silinemedi"
            a.informativeText = f.reason
            a.runModal()
        }
    }
}

final class GenerationBox: @unchecked Sendable {
    private var value = 0
    private let lock = NSLock()
    func set(_ v: Int) { lock.lock(); value = v; lock.unlock() }
    func get() -> Int { lock.lock(); defer { lock.unlock() }; return value }
}

// MARK: - Disk bilgisi

@MainActor
final class DiskInfoModel: ObservableObject {
    @Published var total: Int64 = 0
    @Published var available: Int64 = 0
    @Published var availableImportant: Int64 = 0
    private var timer: Timer?

    init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    var used: Int64 { max(total - availableImportant, 0) }
    var usedFraction: Double { total > 0 ? Double(used) / Double(total) : 0 }
    var purgeable: Int64 { max(availableImportant - available, 0) }

    var freeShort: String {
        let gb = Double(availableImportant) / 1_000_000_000
        return gb >= 100 ? String(format: "%.0f GB", gb) : String(format: "%.1f GB", gb)
    }

    /// Ayarlardaki eşik (varsayılan %85) sarı, %95 kırmızı.
    var level: RiskLevel {
        let warn = Double(AppSettings.shared.diskWarnPercent) / 100
        if usedFraction >= max(warn + 0.07, 0.95) { return .risky }
        if usedFraction >= warn { return .caution }
        return .safe
    }

    func refresh() {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityKey,
                                         .volumeAvailableCapacityForImportantUsageKey]
        guard let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys) else { return }
        // Yalnızca değiştiyse yaz: her atama tüm uygulamayı (ve menü çubuğunu) yeniden çizdirir.
        let t = Int64(v.volumeTotalCapacity ?? 0)
        let a = Int64(v.volumeAvailableCapacity ?? 0)
        let ai = v.volumeAvailableCapacityForImportantUsage ?? a
        if t != total { total = t }
        if a != available { available = a }
        if ai != availableImportant { availableImportant = ai }
        DiskWarning.evaluate(self)
    }
}

// MARK: - Rapor

enum ReportExporter {
    @MainActor
    static func export(_ items: [CleanItem], name: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "SilSupur-\(name)-\(Date().formatted(.iso8601.year().month().day())).csv"
        panel.allowedContentTypes = [.commaSeparatedText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        func q(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        var csv = "Risk,Kategori,Ad,Boyut,Bayt,Son Değişiklik,Yol,Not\n"
        for i in items {
            csv += [i.risk.title, i.category, i.name, Fmt.bytes(i.size), String(i.size),
                    i.modified.map { Fmt.dateFormatter.string(from: $0) } ?? "", i.url.path, i.note]
                .map(q).joined(separator: ",") + "\n"
        }
        try? Data(("\u{FEFF}" + csv).utf8).write(to: url)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}
