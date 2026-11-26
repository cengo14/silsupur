import AppKit
import ServiceManagement
import UserNotifications

/// Bildirimler. Bildirime tıklanınca ilgili ekran açılır.
final class Notifier: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = Notifier()
    /// Bildirime tıklanınca çağrılır (SidebarSection rawValue).
    @MainActor var onOpen: ((String) -> Void)?

    func setup() { UNUserNotificationCenter.current().delegate = self }

    func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    func isAuthorized() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .authorized
    }

    func post(id: String, title: String, body: String, section: String) {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.sound = .default
        c.userInfo = ["section": section]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: c, trigger: nil))
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions { [.banner, .sound] }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let s = response.notification.request.content.userInfo["section"] as? String ?? "dashboard"
        await MainActor.run { onOpen?(s) }
    }
}

/// Girişte otomatik başlatma (Sistem Ayarları › Giriş Öğeleri'nde görünür).
enum LoginLaunch {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    @discardableResult
    static func set(_ on: Bool) -> String? {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}

/// Belirli aralıklarla arka planda tarar; temizlenebilir alan eşiği geçerse bildirir. Asla kendi başına silmez.
@MainActor
final class AutoScanner {
    private weak var state: AppState?
    private var timer: Timer?
    private static let lastKey = "autoScan.last"

    init(state: AppState) { self.state = state }

    static var lastRun: Date? { UserDefaults.standard.object(forKey: lastKey) as? Date }

    static var nextRun: Date? {
        let days = AppSettings.shared.autoScanDays
        guard days > 0 else { return nil }
        return (lastRun ?? Date()).addingTimeInterval(Double(days) * 86400)
    }

    func start() {
        timer?.invalidate()
        // Açılıştan 2 dk sonra ilk kontrol, sonra her 30 dk'da bir.
        DispatchQueue.main.asyncAfter(deadline: .now() + 120) { [weak self] in self?.check() }
        timer = Timer.scheduledTimer(withTimeInterval: 1800, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.check() }
        }
    }

    func check(force: Bool = false) {
        let days = AppSettings.shared.autoScanDays
        guard force || days > 0, let state else { return }
        if !force, let last = Self.lastRun, Date().timeIntervalSince(last) < Double(days) * 86400 - 600 { return }
        if Self.lastRun == nil && !force {
            // İlk kurulumda hemen bildirim yağdırmayalım; sayaç bugünden başlasın.
            UserDefaults.standard.set(Date(), forKey: Self.lastKey)
            return
        }
        guard !state.junk.isScanning, !state.dev.isScanning else { return }
        UserDefaults.standard.set(Date(), forKey: Self.lastKey)

        var pending = 2
        let finish: () -> Void = {
            pending -= 1
            guard pending == 0 else { return }
            let items = state.junk.items + state.dev.items
            let total = items.reduce(0) { $0 + $1.size }
            let safe = items.filter { $0.risk == .safe }.reduce(0) { $0 + $1.size }
            let minBytes = Int64(AppSettings.shared.autoScanMinGB) * 1_000_000_000
            guard force || total >= minBytes else { return }
            Notifier.shared.post(id: "autoscan", title: "SilSüpür: \(Fmt.bytes(total)) temizlenebilir alan",
                                 body: "\(Fmt.bytes(safe)) güvenle silinebilir (yeşil). İncelemek için tıkla — onayın olmadan hiçbir şey silinmez.",
                                 section: SidebarSection.junk.rawValue)
        }
        state.junk.scan(onDone: finish)
        state.dev.scan(onDone: finish)
    }
}

/// Disk doluluk eşiği aşılınca bir kez bildirir (seviye yükseldikçe tekrar).
enum DiskWarning {
    private static let key = "diskWarn.lastLevel"

    @MainActor
    static func evaluate(_ disk: DiskInfoModel) {
        guard AppSettings.shared.diskWarnEnabled, disk.total > 0 else { return }
        let level = disk.level.rawValue
        let last = UserDefaults.standard.integer(forKey: key)
        if level > last, level > 0 {
            let pct = Int(disk.usedFraction * 100)
            Notifier.shared.post(id: "diskwarn",
                                 title: level == 2 ? "Disk neredeyse dolu: %\(pct)" : "Disk dolmaya başladı: %\(pct)",
                                 body: "\(Fmt.bytes(disk.availableImportant)) boş kaldı. Hızlı bir tarama yapalım mı?",
                                 section: SidebarSection.dashboard.rawValue)
        }
        if level != last { UserDefaults.standard.set(level, forKey: key) }
    }
}
