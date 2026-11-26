import Charts
import SwiftUI

// MARK: - Komut araçları

struct ToolsView: View {
    @State private var available: Set<String>?
    @State private var running: String?
    @State private var output = ""
    @State private var confirm: ToolCommand?

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Komut Araçları",
                       subtitle: "Araçların kendi temizlik komutları. Çalıştırmadan önce onay istenir.",
                       icon: "terminal", busy: running != nil) {
                if available == nil { ProgressView().controlSize(.small) }
            }
            HSplitView {
                List(Tools.commands) { c in
                    let ok = available?.contains(c.binary) ?? false
                    HStack(alignment: .top, spacing: 10) {
                        RiskDot(risk: c.risk).padding(.top, 5)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(c.title).font(.headline)
                            Text(c.detail).font(.caption).foregroundStyle(.secondary)
                            Text(c.command).font(.caption.monospaced()).foregroundStyle(.tertiary).textSelection(.enabled)
                        }
                        Spacer()
                        if available != nil && !ok {
                            Text("Kurulu değil").font(.caption).foregroundStyle(.tertiary)
                        } else if running == c.command {
                            ProgressView().controlSize(.small)
                        } else {
                            Button("Çalıştır", systemImage: "play.fill") { confirm = c }
                                .buttonStyle(.glassProminent).tint(c.risk == .risky ? .red : .accentColor)
                                .disabled(running != nil || !ok)
                        }
                    }
                    .padding(.vertical, 4)
                    .opacity(available != nil && !ok ? 0.5 : 1)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .glassCard(22)
                .padding(.leading, 16).padding(.bottom, 16).padding(.trailing, 6)
                .frame(minWidth: 440)
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("Çıktı").font(.headline)
                        Spacer()
                        Button("Temizle", systemImage: "eraser") { withAnimation(.smooth) { output = "" } }.controlSize(.small)
                    }.padding(10)
                    ScrollView {
                        Text(output.isEmpty ? "Bir komut çalıştır…" : output)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(output.isEmpty ? .tertiary : .primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled).padding(10)
                    }
                    .defaultScrollAnchor(.bottom)
                }
                .glassCard(22)
                .padding(.trailing, 16).padding(.bottom, 16).padding(.leading, 6)
                .frame(minWidth: 300)
            }
        }
        .task {
            let bins = Set(Tools.commands.map(\.binary))
            let a = await Task.detached { Tools.available(bins) }.value
            available = a
        }
        .confirmationDialog("“\(confirm?.title ?? "")” çalıştırılsın mı?",
                            isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } })) {
            Button("Çalıştır", role: confirm?.risk == .risky ? .destructive : nil) {
                if let c = confirm { run(c) }
                confirm = nil
            }
        } message: {
            Text("\(confirm?.command ?? "")\n\n\(confirm?.detail ?? "")")
        }
    }

    private func run(_ c: ToolCommand) {
        running = c.command
        output += "$ \(c.command)\n"
        let before = DiskSnapshot.free()
        Task.detached {
            let r = Tools.shell(c.command)
            let after = DiskSnapshot.free()
            await MainActor.run {
                output += r.output
                let gained = after - before
                output += "\n→ çıkış kodu \(r.code)"
                if gained > 10_000_000 { output += " · \(Fmt.bytes(gained)) alan açıldı" }
                output += "\n\n"
                running = nil
                if r.code == 0 && gained > 0 {
                    HistoryLog.append([HistoryEntry(date: Date(), mode: "Komut", size: gained, path: c.command, category: c.title)])
                }
            }
        }
    }
}

enum DiskSnapshot {
    static func free() -> Int64 {
        (try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage ?? 0
    }
}

// MARK: - Geçmiş

struct HistoryView: View {
    @State private var entries: [HistoryEntry] = []

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Geçmiş", subtitle: "SilSüpür ile bugüne kadar temizlediklerin.", icon: "clock.arrow.circlepath") {
                HStack {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("Toplam").font(.caption).foregroundStyle(.secondary)
                        AnimatedBytes(value: HistoryStats.freed(entries), font: .title3.bold())
                    }
                    Button("Dosyayı Göster", systemImage: "doc.text.magnifyingglass") { Cleaner.reveal(HistoryLog.url) }
                    Button { withAnimation(.smooth) { entries = HistoryLog.read() } } label: { Image(systemName: "arrow.clockwise") }
                }
            }
            if entries.isEmpty {
                EmptyState(icon: "clock", title: "Henüz bir şey silinmedi", message: "Yaptığın her temizlik burada kayıt altına alınır.")
            } else {
                HistoryChart(entries: entries)
                    .padding(.horizontal, 16).padding(.bottom, 10)
                    .appear()
                Table(entries) {
                    TableColumn("Tarih") { Text(Fmt.dateFormatter.string(from: $0.date)) }.width(min: 110, ideal: 120)
                    TableColumn("Tür") { Text($0.mode) }.width(60)
                    TableColumn("Kategori") { Text($0.category) }.width(min: 120, ideal: 160)
                    TableColumn("Boyut") { Text(Fmt.bytes($0.size)).monospacedDigit() }.width(80)
                    TableColumn("Yol") { Text($0.path.abbreviatingHome).lineLimit(1).truncationMode(.middle).textSelection(.enabled) }
                }
                .glassPanel()
                .appear()
            }
        }
        .onAppear { entries = HistoryLog.read() }
    }
}

// MARK: - Ayarlar

struct SettingsView: View {
    @EnvironmentObject var settings: AppSettings
    @State private var fda = Cleaner.hasFullDiskAccess

    var body: some View {
        Form {
            Section("Silme") {
                Picker("Silme yöntemi", selection: $settings.permanentDelete) {
                    Text("Çöp kutusuna taşı (önerilen, geri alınabilir)").tag(false)
                    Text("Kalıcı olarak sil (alan hemen açılır)").tag(true)
                }
                .pickerStyle(.radioGroup)
                if settings.permanentDelete {
                    Label("Kalıcı silme geri alınamaz.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                }
            }
            AutomationSettings()
            Section("İzinler") {
                HStack {
                    Image(systemName: fda ? "checkmark.seal.fill" : "xmark.seal.fill").foregroundStyle(fda ? .green : .orange)
                    Text(fda ? "Tam Disk Erişimi verilmiş" : "Tam Disk Erişimi yok — bazı klasörler taranamaz")
                    Spacer()
                    Button("Sistem Ayarlarını Aç") { Cleaner.openFullDiskAccessSettings() }
                    Button("Kontrol Et") { fda = Cleaner.hasFullDiskAccess }
                }
                Text("Not: Uygulamayı yeniden derlediğinde macOS izni sıfırlayabilir; o zaman listeden kaldırıp tekrar ekle.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Görünüm") {
                Picker("Tema", selection: $settings.appearance) {
                    ForEach(AppearanceMode.allCases) { m in Label(m.title, systemImage: m.icon).tag(m.rawValue) }
                }
                .pickerStyle(.segmented)
                Toggle("Hareketli arka plan", isOn: $settings.animatedBackground)
                Text("Pencere arka plandayken ve “Hareketi azalt” açıkken animasyon kendiliğinden durur.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Menü çubuğunda boş alanı göster", isOn: $settings.showMenuBar)
            }
            Section("Hariç tutulan yollar") {
                if settings.excludedPaths.isEmpty {
                    Text("Listede bir öğeye sağ tıklayıp “Bu Yolu Hep Hariç Tut” diyerek ekleyebilirsin.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach(settings.excludedPaths, id: \.self) { p in
                    HStack {
                        Text(p.abbreviatingHome).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button { settings.excludedPaths.removeAll { $0 == p } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.plain)
                    }
                }
                Button("Klasör Ekle…") {
                    for u in pickFolders() { settings.exclude(u.path) }
                }
            }
            Section("Proje klasörleri (Geliştirici Artıkları)") {
                FolderChips(title: "", paths: $settings.devRoots)
            }
            Section("Medya tarama klasörleri (Fotoğraf / Video / Ses)") {
                FolderChips(title: "", paths: $settings.mediaRoots)
            }
            Section("Kopya tarama klasörleri") {
                FolderChips(title: "", paths: $settings.duplicateRoots)
            }
            Section("Hakkında") {
                Text("SilSüpür — kendi kullanımın için yapılmış, verilerini hiçbir yere göndermeyen disk temizleyici.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Silme geçmişi: \(HistoryLog.url.path.abbreviatingHome)").font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .navigationTitle("Ayarlar")
    }
}

// MARK: - Otomatik işler ayarları

struct AutomationSettings: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var state: AppState
    @State private var launchAtLogin = LoginLaunch.isEnabled
    @State private var notifAuthorized: Bool?
    @State private var loginError: String?

    var body: some View {
        Section("Otomatik") {
            Picker("Arka planda tara", selection: $settings.autoScanDays) {
                Text("Kapalı").tag(0)
                Text("Her gün").tag(1)
                Text("Her hafta").tag(7)
                Text("Her ay").tag(30)
            }
            .onChange(of: settings.autoScanDays) { _, v in if v > 0 { askNotif() } }
            if settings.autoScanDays > 0 {
                Stepper("Şu kadar yer bulursa haber ver: \(settings.autoScanMinGB) GB", value: $settings.autoScanMinGB, in: 1...50)
                HStack {
                    Text(nextText).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Şimdi Dene", systemImage: "bell.badge") { askNotif(); state.autoScanner.check(force: true) }
                        .controlSize(.small)
                }
            }
            Toggle("Disk dolunca uyar", isOn: $settings.diskWarnEnabled)
            if settings.diskWarnEnabled {
                Picker("Uyarı eşiği", selection: $settings.diskWarnPercent) {
                    ForEach([75, 80, 85, 90], id: \.self) { Text("%\($0) dolu").tag($0) }
                }
                Text("Eşiği geçince menü çubuğu simgesi turuncu, %95'te kırmızı olur ve bir kez bildirim gelir.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Toggle("Mac açılınca başlat (menü çubuğunda)", isOn: Binding(get: { launchAtLogin }, set: { v in
                loginError = LoginLaunch.set(v)
                launchAtLogin = LoginLaunch.isEnabled
            }))
            if let loginError { Text(loginError).font(.caption).foregroundStyle(.red) }
            Text("Zamanlı tarama ve disk uyarısı için SilSüpür'ün çalışıyor olması gerekir; menü çubuğu simgesi açıkken pencereyi kapatsan da çalışmaya devam eder. Hiçbir şey sen onaylamadan silinmez.")
                .font(.caption).foregroundStyle(.secondary)
            if notifAuthorized == false {
                Label("Bildirim izni kapalı: Sistem Ayarları › Bildirimler › SilSüpür", systemImage: "bell.slash")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
        .task { notifAuthorized = await Notifier.shared.isAuthorized() }
    }

    private var nextText: String {
        let last = AutoScanner.lastRun.map { "Son: \(Fmt.ago($0))" } ?? "Henüz çalışmadı"
        let next = AutoScanner.nextRun.map { " · Sonraki: \(Fmt.dateFormatter.string(from: $0))" } ?? ""
        return last + next
    }

    private func askNotif() {
        Task {
            _ = await Notifier.shared.requestAuthorization()
            notifAuthorized = await Notifier.shared.isAuthorized()
        }
    }
}


// MARK: - İstatistik

enum HistoryStats {
    /// Çöpe taşınan öğeler zaten tek tek kaydedildiği için "Çöp Kutusu boşaltıldı" satırı
    /// sayılmaz (aynı alan iki kez sayılmasın). Kopyalama da yer açmaz.
    static func counts(_ e: HistoryEntry) -> Bool {
        e.category != "Çöp Kutusu boşaltıldı" && e.mode != "Kopyalandı" && e.size > 0
    }

    static func freed(_ entries: [HistoryEntry]) -> Int64 {
        entries.filter(counts).reduce(0) { $0 + $1.size }
    }
}

struct HistoryChart: View {
    let entries: [HistoryEntry]
    @State private var selected: Date?

    private struct Month: Identifiable {
        var id: Date { date }
        let date: Date
        let bytes: Int64
        let count: Int
    }

    private var months: [Month] {
        let cal = Calendar.current
        let start = cal.date(from: cal.dateComponents([.year, .month], from: Date()))!
        let valid = entries.filter(HistoryStats.counts)
        return (0..<12).reversed().map { back in
            let m = cal.date(byAdding: .month, value: -back, to: start)!
            let xs = valid.filter { cal.isDate($0.date, equalTo: m, toGranularity: .month) }
            return Month(date: m, bytes: xs.reduce(0) { $0 + $1.size }, count: xs.count)
        }
    }

    private var thisMonth: Int64 { months.last?.bytes ?? 0 }
    private var topCategory: (String, Int64)? {
        Dictionary(grouping: entries.filter(HistoryStats.counts), by: \.category)
            .map { ($0.key, $0.value.reduce(0) { $0 + $1.size }) }
            .max { $0.1 < $1.1 }
    }

    private static let monthFmt: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "tr_TR"); f.dateFormat = "LLLL yyyy"; return f
    }()

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 14) {
                tile("Toplam kazanılan", HistoryStats.freed(entries), "\(entries.filter(HistoryStats.counts).count) işlem")
                tile("Bu ay", thisMonth, Self.monthFmt.string(from: Date()).capitalized)
                if let top = topCategory {
                    tile("En çok kazandıran", top.1, top.0)
                }
            }
            .frame(width: 190, alignment: .leading)

            VStack(alignment: .leading, spacing: 6) {
                Text("Aylara göre kazanılan alan").font(.headline)
                Text("Son 12 ay · çubukların üzerine gel").font(.caption).foregroundStyle(.secondary)
                Chart {
                    ForEach(months) { m in
                        BarMark(x: .value("Ay", m.date, unit: .month),
                                y: .value("GB", Double(m.bytes) / 1_000_000_000),
                                width: .ratio(0.62))
                            .foregroundStyle(Color.accentColor.opacity(selected == nil || isSel(m) ? 1 : 0.35).gradient)
                            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4))
                    }
                    if let sel = selected, let m = months.first(where: { isSel($0, sel) }) {
                        RuleMark(x: .value("Ay", m.date, unit: .month))
                            .foregroundStyle(.secondary.opacity(0.25))
                            .lineStyle(StrokeStyle(lineWidth: 1))
                            .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(Self.monthFmt.string(from: m.date).capitalized).font(.caption.weight(.semibold))
                                    Text(Fmt.bytes(m.bytes)).font(.headline.monospacedDigit())
                                    Text("\(m.count) işlem").font(.caption2).foregroundStyle(.secondary)
                                }
                                .padding(8)
                                .glassEffect(.regular, in: .rect(cornerRadius: 10))
                            }
                    }
                }
                .chartXSelection(value: $selected)
                .chartXAxis {
                    AxisMarks(values: .stride(by: .month)) { _ in
                        AxisValueLabel(format: .dateTime.month(.abbreviated), centered: true)
                            .foregroundStyle(Color.secondary)
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
                        AxisGridLine().foregroundStyle(.primary.opacity(0.08))
                        AxisValueLabel {
                            if let d = v.as(Double.self) {
                                Text(d == 0 ? "0" : d < 1 ? String(format: "%.1f GB", d) : String(format: "%.0f GB", d))
                                    .foregroundStyle(Color.secondary)
                            }
                        }
                    }
                }
                .frame(height: 170)
                .animation(.smooth, value: selected)
            }
        }
        .padding(16)
        .glassCard(22)
    }

    private func isSel(_ m: Month) -> Bool { selected.map { isSel(m, $0) } ?? false }
    private func isSel(_ m: Month, _ d: Date) -> Bool { Calendar.current.isDate(m.date, equalTo: d, toGranularity: .month) }

    private func tile(_ title: String, _ bytes: Int64, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            AnimatedBytes(value: bytes, font: .title2.bold())
            Text(sub).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}
