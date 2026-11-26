import SwiftUI

/// Bir öğenin silinmesinin ne kadar riskli olduğunu gösterir.
enum RiskLevel: Int, CaseIterable, Comparable, Identifiable {
    case safe = 0, caution = 1, risky = 2

    var id: Int { rawValue }
    static func < (l: RiskLevel, r: RiskLevel) -> Bool { l.rawValue < r.rawValue }

    var color: Color {
        switch self {
        case .safe: return .green
        case .caution: return .yellow
        case .risky: return .red
        }
    }

    var title: String {
        switch self {
        case .safe: return "Güvenli"
        case .caution: return "Dikkat"
        case .risky: return "Riskli"
        }
    }

    var explanation: String {
        switch self {
        case .safe: return "Gönül rahatlığıyla silinebilir, gerekirse kendiliğinden yeniden oluşur."
        case .caution: return "Silinebilir ama yeniden indirme/derleme gerekebilir. Bir göz at."
        case .risky: return "Kişisel veri veya önemli dosya olabilir. Mutlaka incele."
        }
    }

    var symbol: String {
        switch self {
        case .safe: return "checkmark.shield.fill"
        case .caution: return "exclamationmark.triangle.fill"
        case .risky: return "xmark.octagon.fill"
        }
    }
}

/// Temizlenebilecek tek bir dosya/klasör.
struct CleanItem: Identifiable, Hashable {
    var id: String { url.path }
    let url: URL
    var size: Int64
    var risk: RiskLevel
    var category: String
    var categoryIcon: String = "folder"
    var note: String = ""
    var modified: Date? = nil
    var isSelected: Bool = false
    var displayName: String? = nil
    /// "Silersen ne olur?" — risk rozetinin üzerine gelince gösterilir.
    var impact: String = ""

    var name: String { displayName ?? url.lastPathComponent }
}

struct CleanResult {
    var freed: Int64 = 0
    var count: Int = 0
    var permanent: Bool = false
    var succeeded: Set<String> = []
    var failures: [(path: String, reason: String)] = []
    /// İzin hatası alınan, yönetici izniyle (Finder) tekrar denenecek öğeler.
    var needsAdmin: [CleanItem] = []

    mutating func merge(_ o: CleanResult) {
        freed += o.freed
        count += o.count
        succeeded.formUnion(o.succeeded)
        failures += o.failures
    }
}

// MARK: - Yardımcılar

let homePath: String = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path

extension String {
    var expandingTilde: String { (self as NSString).expandingTildeInPath }
    var abbreviatingHome: String {
        if self == homePath { return "~" }
        if hasPrefix(homePath + "/") { return "~" + dropFirst(homePath.count) }
        return self
    }
}

enum Fmt {
    static func bytes(_ b: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: b, countStyle: .file)
    }

    static let relativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.unitsStyle = .short
        return f
    }()

    static func ago(_ d: Date?) -> String {
        guard let d, d > plausibleDate else { return "" }
        let now = Date()
        if now.timeIntervalSince(d) < 5 { return "az önce" }
        return relativeFormatter.localizedString(for: min(d, now), relativeTo: now)
    }

    /// Bundan eski tarihler bozuk/varsayılan değerdir (ör. 1980 tarihli uygulama paketleri).
    static let plausibleDate = Date(timeIntervalSince1970: 946_684_800) // 2000-01-01

    static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "dd.MM.yyyy HH:mm"
        return f
    }()

    static func days(since d: Date?) -> Int? {
        guard let d else { return nil }
        return Calendar.current.dateComponents([.day], from: d, to: Date()).day
    }
}

/// Arka plan taramalarından ana iş parçacığına (kısıtlanmış) ilerleme bildirir.
final class ProgressReporter: @unchecked Sendable {
    private let handler: (String) -> Void
    private var last = Date.distantPast
    private let lock = NSLock()

    init(_ handler: @escaping (String) -> Void) { self.handler = handler }

    func report(_ s: String, force: Bool = false) {
        lock.lock()
        let now = Date()
        let ok = force || now.timeIntervalSince(last) > 0.08
        if ok { last = now }
        lock.unlock()
        guard ok else { return }
        let h = handler
        DispatchQueue.main.async { h(s) }
    }

    var isCancelled: Bool { Task.isCancelled }

    /// Tarama başlarken alınan "hariç tutulan yollar" kopyası. Tarayıcılar bu klasörlerin içine hiç girmez.
    var excluded: [String] = []

    func isExcluded(_ path: String) -> Bool {
        excluded.contains { path == $0 || path.hasPrefix($0 + "/") }
    }
}
