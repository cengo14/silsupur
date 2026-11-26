import Foundation

final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let d = UserDefaults.standard

    @Published var permanentDelete: Bool { didSet { d.set(permanentDelete, forKey: "permanentDelete") } }
    @Published var showMenuBar: Bool { didSet { d.set(showMenuBar, forKey: "showMenuBar") } }
    @Published var excludedPaths: [String] { didSet { d.set(excludedPaths, forKey: "excludedPaths") } }
    @Published var devRoots: [String] { didSet { d.set(devRoots, forKey: "devRoots") } }
    @Published var duplicateRoots: [String] { didSet { d.set(duplicateRoots, forKey: "duplicateRoots") } }
    @Published var staleDays: Int { didSet { d.set(staleDays, forKey: "staleDays") } }
    @Published var largeThresholdMB: Int { didSet { d.set(largeThresholdMB, forKey: "largeThresholdMB") } }
    @Published var largeIncludeLibrary: Bool { didSet { d.set(largeIncludeLibrary, forKey: "largeIncludeLibrary") } }
    @Published var duplicateMinMB: Int { didSet { d.set(duplicateMinMB, forKey: "duplicateMinMB") } }
    @Published var mediaRoots: [String] { didSet { d.set(mediaRoots, forKey: "mediaRoots") } }
    @Published var autoScanDays: Int { didSet { d.set(autoScanDays, forKey: "autoScanDays") } }
    @Published var autoScanMinGB: Int { didSet { d.set(autoScanMinGB, forKey: "autoScanMinGB") } }
    @Published var diskWarnEnabled: Bool { didSet { d.set(diskWarnEnabled, forKey: "diskWarnEnabled") } }
    @Published var diskWarnPercent: Int { didSet { d.set(diskWarnPercent, forKey: "diskWarnPercent") } }
    @Published var appearance: String { didSet { d.set(appearance, forKey: "appearance") } }
    @Published var animatedBackground: Bool { didSet { d.set(animatedBackground, forKey: "animatedBackground") } }

    private init() {
        let fm = FileManager.default
        func existing(_ names: [String]) -> [String] {
            names.map { homePath + "/" + $0 }.filter { fm.fileExists(atPath: $0) }
        }
        permanentDelete = d.bool(forKey: "permanentDelete")
        showMenuBar = d.object(forKey: "showMenuBar") as? Bool ?? true
        excludedPaths = d.stringArray(forKey: "excludedPaths") ?? []
        devRoots = d.stringArray(forKey: "devRoots")
            ?? existing(["Documents", "Developer", "Projects", "projects", "Code", "code", "dev", "src",
                         "repos", "workspace", "Sites", "Desktop", "GitHub"])
        duplicateRoots = d.stringArray(forKey: "duplicateRoots")
            ?? existing(["Downloads", "Desktop", "Documents", "Pictures", "Movies", "Music"])
        staleDays = d.object(forKey: "staleDays") as? Int ?? 30
        largeThresholdMB = d.object(forKey: "largeThresholdMB") as? Int ?? 200
        largeIncludeLibrary = d.bool(forKey: "largeIncludeLibrary")
        duplicateMinMB = d.object(forKey: "duplicateMinMB") as? Int ?? 1
        mediaRoots = d.stringArray(forKey: "mediaRoots")
            ?? existing(["Desktop", "Downloads", "Documents", "Pictures", "Movies", "Music"])
        autoScanDays = d.object(forKey: "autoScanDays") as? Int ?? 7
        autoScanMinGB = d.object(forKey: "autoScanMinGB") as? Int ?? 2
        diskWarnEnabled = d.object(forKey: "diskWarnEnabled") as? Bool ?? true
        diskWarnPercent = d.object(forKey: "diskWarnPercent") as? Int ?? 85
        appearance = d.string(forKey: "appearance") ?? "system"
        animatedBackground = d.object(forKey: "animatedBackground") as? Bool ?? true
    }

    func isExcluded(_ path: String) -> Bool {
        excludedPaths.contains { path == $0 || path.hasPrefix($0 + "/") }
    }

    func exclude(_ path: String) {
        if !excludedPaths.contains(path) { excludedPaths.append(path) }
    }
}
