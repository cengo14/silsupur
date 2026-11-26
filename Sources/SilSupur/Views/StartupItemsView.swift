import AppKit
import SwiftUI

// MARK: - Model

struct LaunchItem: Identifiable, Hashable {
    enum Scope: String { case user, systemAgent, systemDaemon }
    var id: String { url.path }
    let url: URL
    let label: String
    let program: String
    let scope: Scope
    var isLoaded: Bool
    var isDisabled: Bool
    let ownerName: String?
    let ownerURL: URL?
    let programExists: Bool
    let runAtLoad: Bool
    let keepAlive: Bool
    /// Servisin çalıştırdığı/yüklediği ama artık diskte olmayan dosyalar (sistem araçları hariç).
    var missingPaths: [String] = []
    /// Bu servisi kuran uygulama Mac'te bulunamadı (aynı firmanın hiçbir uygulaması yok).
    var appMissing = false
    /// Bulunan resmi kaldırıcı (betik veya .app).
    var uninstaller: URL? = nil

    var isOrphan: Bool { !programExists || !missingPaths.isEmpty }

    var risk: RiskLevel {
        if isOrphan { return .safe }
        if appMissing { return .caution }
        return scope == .systemDaemon ? .risky : .caution
    }

    var impact: String {
        let who = ownerName ?? label
        let tip = uninstaller != nil ? " Resmi kaldırıcısı bulundu: “Resmi Kaldırıcı” butonuyla her şeyi birlikte, doğru sırayla temizleyebilirsin." : ""
        if isOrphan {
            let gone = (missingPaths.first ?? program).abbreviatingHome
            return "Çalıştırdığı dosya artık yok (\(gone)). Muhtemelen silinmiş bir uygulamadan kaldı; her açılışta boşuna denenir, kaldırmak güvenli." + tip
        }
        if appMissing {
            return "\(who) servisini kuran uygulama Mac'inde görünmüyor (muhtemelen silinmiş), ama servis ve yardımcı dosyaları geride kalmış. Uygulamayı kullanmıyorsan kaldırabilirsin." + tip
        }
        switch scope {
        case .user:
            return "\(who) için arka planda çalışan yardımcı (genelde güncelleyici veya bildirim servisi). Kapatırsan \(who) otomatik güncellenmeyebilir ya da arka plan özellikleri çalışmaz; uygulamanın kendisi açılır."
        case .systemAgent:
            return "\(who) için tüm kullanıcılarda çalışan yardımcı. Kaldırırsan ilgili özellik (bildirim, güncelleme) çalışmaz. Yönetici izni gerekir."
        case .systemDaemon:
            return "\(who) için sistem servisi (sürücü, koruma, güncelleme). Kaldırırsan \(who) düzgün çalışmayabilir (ör. NTFS desteği, antivirüs koruması). Yönetici izni gerekir."
        }
    }
}

struct LoginApp: Identifiable, Hashable {
    var id: String { path }
    let name: String
    let path: String
}

@MainActor
final class StartupModel: ObservableObject {
    @Published var items: [LaunchItem] = []
    @Published var loginApps: [LoginApp] = []
    @Published var loginAppsError: String?
    @Published var isLoading = false
    @Published var hasLoaded = false
    @Published var message: String?

    nonisolated static var uid: String { String(getuid()) }

    func load() {
        isLoading = true
        Task.detached(priority: .userInitiated) { [weak self] in
            let loaded = Set(Tools.exec("/bin/launchctl", ["list"]).out.split(separator: "\n").compactMap {
                $0.split(separator: "\t").last.map(String.init)
            })
            func disabledSet(_ domain: String) -> Set<String> {
                var s = Set<String>()
                for line in Tools.exec("/bin/launchctl", ["print-disabled", domain]).out.split(separator: "\n") {
                    let t = line.trimmingCharacters(in: .whitespaces)
                    guard t.hasPrefix("\""), t.hasSuffix("disabled") || t.hasSuffix("true") else { continue }
                    if let end = t.dropFirst().firstIndex(of: "\"") { s.insert(String(t[t.index(after: t.startIndex)..<end])) }
                }
                return s
            }
            let userDisabled = disabledSet("gui/\(StartupModel.uid)")
            let sysDisabled = disabledSet("system")
            let apps = AppScanner.installedApps()

            var items: [LaunchItem] = []
            let dirs: [(String, LaunchItem.Scope)] = [(homePath + "/Library/LaunchAgents", .user),
                                                      ("/Library/LaunchAgents", .systemAgent),
                                                      ("/Library/LaunchDaemons", .systemDaemon)]
            for (dir, scope) in dirs {
                for u in FileSizer.children(of: URL(fileURLWithPath: dir)) where u.pathExtension == "plist" {
                    guard let data = try? Data(contentsOf: u),
                          let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
                    else { continue }
                    let label = plist["Label"] as? String ?? u.deletingPathExtension().lastPathComponent
                    if label.hasPrefix("com.apple.") { continue }
                    let args = [plist["Program"] as? String].compactMap { $0 } + ((plist["ProgramArguments"] as? [String]) ?? [])
                    let program = args.first ?? ""
                    let exists = program.isEmpty || FileManager.default.fileExists(atPath: program)
                    // /sbin/kextload /Library/Extensions/x.kext gibi: asıl iş, sistem aracına verilen dosyada.
                    let systemPrefixes = ["/bin/", "/sbin/", "/usr/bin/", "/usr/sbin/", "/usr/libexec/", "/System/"]
                    let referenced = args.filter { a in a.hasPrefix("/") && !systemPrefixes.contains { a.hasPrefix($0) } }
                    let missing = referenced.filter { !FileManager.default.fileExists(atPath: $0) }
                    // Sahibi: program yolu bir .app içindeyse o uygulama; değilse bundle id / firma eşleşmesi.
                    var ownerURL: URL?
                    if let r = program.range(of: ".app/") {
                        ownerURL = URL(fileURLWithPath: String(program[..<r.lowerBound]) + ".app")
                    }
                    var ownerName = ownerURL.map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") }
                    // Bilinen servisler (Google Güncelleyici gibi) firma adı aynı olan başka bir uygulamaya bağlanmasın.
                    if ownerName == nil { ownerName = AppResolver.knownVendor(label) }
                    if ownerName == nil {
                        // Sadece etiket, uygulamanın bundle id'siyle başlıyorsa: com.docker.helper → com.docker.docker değil, tam önek.
                        let l = label.lowercased()
                        if let app = apps.first(where: { a in
                            guard let id = a.bundleID?.lowercased() else { return false }
                            return l == id || l.hasPrefix(id + ".")
                        }) {
                            ownerName = app.name
                            ownerURL = app.url
                        }
                    }
                    let vendor = AppScanner.vendor(label.lowercased())
                    let ownerExists = ownerURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
                    let vendorHasApp = apps.contains { ($0.bundleID.map { AppScanner.vendor($0.lowercased()) }) == vendor }
                    // Homebrew / /usr/local / ~/.local altından çalışan komut satırı araçlarının bir .app'i olmaz (ör. watchman).
                    let cliTool = ["/opt/", "/usr/local/", homePath + "/.local/", homePath + "/.cargo/", homePath + "/go/"]
                        .contains { program.hasPrefix($0) } || program.contains("/homebrew/")
                    let appMissing = !ownerExists && !vendorHasApp && !cliTool && label.split(separator: ".").count >= 3
                    let uninstaller = OfficialUninstaller.find(name: ownerName, bundleID: label,
                                                               appURL: ownerExists ? ownerURL : nil, near: referenced)
                    let keepAlive = (plist["KeepAlive"] as? Bool) ?? (plist["KeepAlive"] != nil)
                    let disabled = (plist["Disabled"] as? Bool ?? false)
                        || (scope == .user ? userDisabled : sysDisabled).contains(label)
                    items.append(LaunchItem(url: u, label: label, program: program, scope: scope,
                                            isLoaded: loaded.contains(label), isDisabled: disabled,
                                            ownerName: ownerName, ownerURL: ownerURL, programExists: exists,
                                            runAtLoad: plist["RunAtLoad"] as? Bool ?? false, keepAlive: keepAlive,
                                            missingPaths: missing, appMissing: appMissing, uninstaller: uninstaller))
                }
            }

            // Girişte açılan uygulamalar (Sistem Ayarları > Genel > Giriş Öğeleri'ndeki "Girişte Aç" listesi)
            let la = Tools.exec("/usr/bin/osascript", ["-e", "tell application \"System Events\" to get the path of every login item"])
            var loginApps: [LoginApp] = []
            var loginErr: String?
            if la.code == 0 {
                loginApps = la.out.trimmingCharacters(in: .whitespacesAndNewlines)
                    .components(separatedBy: ", ").filter { !$0.isEmpty }
                    .map { LoginApp(name: URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent, path: $0) }
            } else if la.err.contains("-1743") {
                loginErr = "Girişte açılan uygulamaları görmek için izin gerekli: Sistem Ayarları › Gizlilik ve Güvenlik › Otomasyon › SilSüpür › System Events'i aç."
            }
            let finalItems = items
            await MainActor.run {
                guard let self else { return }
                withAnimation(.smooth) {
                    self.items = finalItems.sorted { ($0.scope.rawValue, $0.label) < ($1.scope.rawValue, $1.label) }
                    self.loginApps = loginApps
                    self.loginAppsError = loginErr
                    self.isLoading = false
                    self.hasLoaded = true
                }
            }
        }
    }

    /// Kullanıcı servisini kapat/aç. Kapatmak silmez; launchd'ye "başlatma" denir ve şu an çalışıyorsa durdurulur.
    func setEnabled(_ item: LaunchItem, _ on: Bool) {
        guard item.scope == .user else { return }
        let domain = "gui/\(Self.uid)"
        Task.detached { [weak self] in
            if on {
                _ = Tools.exec("/bin/launchctl", ["enable", "\(domain)/\(item.label)"])
                _ = Tools.exec("/bin/launchctl", ["bootstrap", domain, item.url.path])
            } else {
                _ = Tools.exec("/bin/launchctl", ["bootout", domain, item.url.path])
                _ = Tools.exec("/bin/launchctl", ["disable", "\(domain)/\(item.label)"])
            }
            await MainActor.run {
                self?.message = "\(item.ownerName ?? item.label) \(on ? "açıldı" : "kapatıldı")"
                self?.load()
            }
        }
    }

    func remove(_ item: LaunchItem) {
        Task.detached { [weak self] in
            if item.scope == .user {
                _ = Tools.exec("/bin/launchctl", ["bootout", "gui/\(StartupModel.uid)", item.url.path])
            }
            var res = Cleaner.clean([CleanItem(url: item.url, size: 4096, risk: item.risk, category: "Açılış Öğesi")], permanent: false)
            if !res.needsAdmin.isEmpty { res.merge(Cleaner.trashWithFinder(res.needsAdmin)) }
            await MainActor.run {
                self?.message = res.count > 0 ? "\(item.ownerName ?? item.label) servisi kaldırıldı (çöp kutusunda)"
                    : "Kaldırılamadı: \(res.failures.first?.reason ?? "bilinmeyen hata")"
                self?.load()
            }
        }
    }

    func runUninstaller(_ item: LaunchItem) {
        guard let u = item.uninstaller, OfficialUninstaller.confirm(u, for: item.ownerName ?? item.label) else { return }
        Task {
            let r = await OfficialUninstaller.run(u)
            if r.ok {
                HistoryLog.append([HistoryEntry(date: Date(), mode: "Kaldırıcı", size: 0, path: u.path,
                                                category: "Resmi kaldırıcı: \(item.ownerName ?? item.label)")])
            }
            message = r.ok ? "\(item.ownerName ?? item.label) resmi kaldırıcısı çalıştı" + (u.pathExtension == "app" ? " (açıldı)" : "")
                : "Kaldırılamadı: \(r.output)"
            load()
        }
    }

    func removeLoginApp(_ app: LoginApp) {
        let name = app.name.replacingOccurrences(of: "\"", with: "\\\"")
        Task.detached { [weak self] in
            let r = Tools.exec("/usr/bin/osascript", ["-e", "tell application \"System Events\" to delete login item \"\(name)\""])
            await MainActor.run {
                self?.message = r.code == 0 ? "\(app.name) artık girişte açılmayacak" : "Kaldırılamadı: \(r.err)"
                self?.load()
            }
        }
    }

    static func openLoginItemsSettings() {
        if let u = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") { NSWorkspace.shared.open(u) }
    }
}

extension AppResolver {
    static func knownVendor(_ label: String) -> String? {
        let map = ["com.google.keystone": "Google Güncelleyici", "com.google.GoogleUpdater": "Google Güncelleyici",
                   "com.logi.ghub": "Logitech G HUB", "com.malwarebytes": "Malwarebytes",
                   "com.paragon-software.ntfs": "Paragon NTFS", "com.valvesoftware.steam": "Steam",
                   "com.github.facebook.watchman": "Watchman (React Native)", "com.microsoft": "Microsoft",
                   "us.zoom": "Zoom", "com.adobe": "Adobe", "com.docker": "Docker", "com.dropbox": "Dropbox"]
        return map.first { label.hasPrefix($0.key) }?.value
    }
}

// MARK: - Görünüm

struct StartupItemsView: View {
    @ObservedObject var model: StartupModel
    @State private var toRemove: LaunchItem?
    @State private var loginToRemove: LoginApp?

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Açılış Öğeleri", subtitle: "Mac açılırken başlayan uygulamalar ve arka planda çalışan servisler.",
                       icon: "power.circle", busy: model.isLoading) {
                HStack {
                    Button("Giriş Öğeleri Ayarları", systemImage: "gearshape") { StartupModel.openLoginItemsSettings() }
                        .buttonStyle(.glass)
                    Button("Yenile", systemImage: "arrow.clockwise") { model.load() }.buttonStyle(.glassProminent)
                }
            }
            if let m = model.message {
                HStack {
                    Image(systemName: m.hasPrefix("Kaldırılamadı") ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(m.hasPrefix("Kaldırılamadı") ? .orange : .green)
                    Text(m).font(.callout)
                    Spacer()
                    Button { withAnimation { model.message = nil } } label: { Image(systemName: "xmark") }.buttonStyle(.glass)
                }
                .padding(12).glassCard(16).padding(.horizontal, 16).padding(.bottom, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
            if !model.hasLoaded {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    Section {
                        if let err = model.loginAppsError {
                            Label(err, systemImage: "lock").font(.callout).foregroundStyle(.secondary)
                        } else if model.loginApps.isEmpty {
                            Text("Girişte açılan uygulama yok.").foregroundStyle(.secondary)
                        }
                        ForEach(model.loginApps) { app in loginRow(app) }
                    } header: { header("Girişte Açılan Uygulamalar", "macwindow.badge.plus", model.loginApps.count) }

                    let groups: [(String, String, LaunchItem.Scope)] = [
                        ("Arka Plan Servisleri (senin kullanıcın)", "person.crop.circle", .user),
                        ("Sistem Geneli Yardımcılar (yönetici)", "person.2.circle", .systemAgent),
                        ("Sistem Servisleri (yönetici)", "gearshape.2", .systemDaemon),
                    ]
                    ForEach(groups, id: \.0) { g in
                        let xs = model.items.filter { $0.scope == g.2 }
                        if !xs.isEmpty {
                            Section {
                                ForEach(xs) { item in row(item) }
                            } header: { header(g.0, g.1, xs.count) }
                        }
                    }
                    Section {
                        Text("Bazı uygulamaların modern arka plan öğeleri (ör. menü çubuğu yardımcıları) sadece Sistem Ayarları › Genel › Giriş Öğeleri'nde görünür. Yukarıdaki “Giriş Öğeleri Ayarları” butonuyla açabilirsin.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .listStyle(.plain)
                .glassPanel()
            }
        }
        .onAppear { if !model.hasLoaded { model.load() } }
        .animation(.smooth, value: model.message)
        .confirmationDialog("“\(toRemove?.ownerName ?? toRemove?.label ?? "")” servisi kaldırılsın mı?",
                            isPresented: Binding(get: { toRemove != nil }, set: { if !$0 { toRemove = nil } })) {
            Button("Kaldır (çöpe taşı)", role: .destructive) { if let i = toRemove { model.remove(i) } }
        } message: {
            Text((toRemove?.impact ?? "") + (toRemove?.scope == .user ? "" : "\n\nFinder yönetici şifresi isteyecek."))
        }
        .confirmationDialog("\(loginToRemove?.name ?? "") girişte açılmasın mı?",
                            isPresented: Binding(get: { loginToRemove != nil }, set: { if !$0 { loginToRemove = nil } })) {
            Button("Listeden Çıkar") { if let a = loginToRemove { model.removeLoginApp(a) } }
        } message: {
            Text("Uygulama silinmez; sadece Mac açılırken kendiliğinden başlamaz.")
        }
    }

    private func header(_ t: String, _ icon: String, _ count: Int) -> some View {
        HStack {
            Image(systemName: icon).foregroundStyle(.tint)
            Text(t).font(.headline)
            Text("\(count)").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                .padding(.horizontal, 6).padding(.vertical, 1)
                .background(.primary.opacity(0.07), in: Capsule())
            Spacer()
        }
        .padding(.vertical, 6)
    }

    private func loginRow(_ app: LoginApp) -> some View {
        HStack(spacing: 12) {
            FileIcon(url: URL(fileURLWithPath: app.path), size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(app.name)
                Text(app.path.abbreviatingHome).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            RiskBadge(risk: .safe, impact: "\(app.name) Mac açılınca kendiliğinden başlar. Listeden çıkarırsan uygulama silinmez, sadece sen açınca açılır.")
                .frame(width: 96, alignment: .leading)
            Button("Çıkar", systemImage: "minus.circle") { loginToRemove = app }.buttonStyle(.glass).controlSize(.small)
        }
        .padding(.vertical, 4)
    }

    private func row(_ item: LaunchItem) -> some View {
        HStack(spacing: 12) {
            Group {
                if let u = item.ownerURL, FileManager.default.fileExists(atPath: u.path) {
                    FileIcon(url: u, size: 28)
                } else {
                    Image(systemName: item.isOrphan ? "questionmark.app.dashed" : "gearshape.fill")
                        .font(.title2).foregroundStyle(item.isOrphan ? .orange : .secondary)
                        .frame(width: 28, height: 28)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.ownerName ?? item.label).lineLimit(1)
                    status(item)
                    if item.isOrphan {
                        Text("Sahipsiz").font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .glassEffect(.regular.tint(.orange.opacity(0.3)), in: .capsule)
                    } else if item.appMissing {
                        Text("Uygulaması yok").font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .glassEffect(.regular.tint(.yellow.opacity(0.3)), in: .capsule)
                    }
                }
                Text(item.label).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1)
                Text([item.runAtLoad ? "Açılışta başlar" : nil, item.keepAlive ? "Sürekli çalışır" : nil]
                        .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption2).foregroundStyle(.tertiary)
            }
            Spacer()
            if item.uninstaller != nil && (item.isOrphan || item.appMissing) {
                Button("Resmi Kaldırıcı", systemImage: "wand.and.rays") { model.runUninstaller(item) }
                    .buttonStyle(.glassProminent).tint(.orange).controlSize(.small)
                    .help(item.uninstaller?.path ?? "")
            }
            RiskBadge(risk: item.risk, impact: item.impact).frame(width: 96, alignment: .leading)
            if item.scope == .user {
                Toggle("", isOn: Binding(get: { !item.isDisabled }, set: { model.setEnabled(item, $0) }))
                    .toggleStyle(.switch).labelsHidden().controlSize(.small)
                    .help(item.isDisabled ? "Kapalı — açmak için tıkla" : "Açık — kapatmak için tıkla (silinmez)")
            }
            Menu {
                Button("Finder'da Göster") { Cleaner.reveal(item.url) }
                if !item.program.isEmpty && item.programExists {
                    Button("Programı Finder'da Göster") { Cleaner.reveal(URL(fileURLWithPath: item.program)) }
                }
                if let u = item.uninstaller {
                    Button("Resmi Kaldırıcıyı Çalıştır…") { model.runUninstaller(item) }
                    Button("Resmi Kaldırıcıyı Finder'da Göster") { Cleaner.reveal(u) }
                }
                Divider()
                Button("Kaldır…", role: .destructive) { toRemove = item }
            } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.button).buttonStyle(.plain).fixedSize()
        }
        .padding(.vertical, 4)
        .opacity(item.isDisabled ? 0.6 : 1)
    }

    @ViewBuilder private func status(_ item: LaunchItem) -> some View {
        let (t, c): (String, Color) = item.isDisabled ? ("Kapalı", .secondary)
            : item.scope != .user ? ("Sistem", .blue)
            : item.isLoaded ? ("Çalışıyor", .green) : ("Beklemede", .secondary)
        HStack(spacing: 4) {
            Circle().fill(c).frame(width: 6, height: 6)
            Text(t).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
        }
    }
}
