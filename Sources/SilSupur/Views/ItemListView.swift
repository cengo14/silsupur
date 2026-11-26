import SwiftUI

/// Tüm tarama ekranlarının paylaştığı liste: risk filtreleri, kategori grupları, alt çubuk.
struct ItemListView<Extra: View>: View {
    @ObservedObject var model: ScanModel
    let title: String
    let subtitle: String
    let icon: String
    var emptyMessage = "Tarama başlatmak için butona bas."
    var reportName = "rapor"
    var showHeader = true
    var onCleaned: (() -> Void)? = nil
    @ViewBuilder var extra: Extra

    @EnvironmentObject private var settings: AppSettings
    @State private var filter: Set<RiskLevel> = Set(RiskLevel.allCases)
    @State private var search = ""
    @State private var collapsed: Set<String> = []
    @State private var confirming = false

    private struct Group: Identifiable {
        var id: String { name }
        let name: String
        let icon: String
        let items: [CleanItem]
        var size: Int64 { items.reduce(0) { $0 + $1.size } }
        var worstRisk: RiskLevel { items.map(\.risk).max() ?? .safe }
    }

    private var visible: [CleanItem] {
        model.items.filter { filter.contains($0.risk)
            && (search.isEmpty || $0.url.path.localizedCaseInsensitiveContains(search)) }
    }

    private var groups: [Group] {
        Dictionary(grouping: visible, by: \.category)
            .map { Group(name: $0.key, icon: $0.value.first?.categoryIcon ?? "folder", items: $0.value) }
            .sorted { $0.size > $1.size }
    }

    private var hasResults: Bool { model.hasScanned && !model.items.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            if showHeader {
                PageHeader(title: title, subtitle: subtitle, icon: icon, busy: model.isScanning) { scanControls }
            } else {
                HStack { Spacer(); scanControls }.padding(.horizontal, 16).padding(.vertical, 8)
            }
            extra
            if hasResults { riskBar.transition(.move(edge: .top).combined(with: .opacity)) }
            content
            if let r = model.lastResult { ResultBanner(result: r) { model.lastResult = nil } }
            if hasResults { bottomBar.transition(.move(edge: .bottom).combined(with: .opacity)) }
        }
        .animation(.smooth(duration: 0.35), value: hasResults)
        .animation(.smooth(duration: 0.35), value: model.isScanning)
        .animation(.smooth(duration: 0.35), value: model.lastResult?.count)
    }

    @ViewBuilder private var scanControls: some View {
        if model.isScanning || model.isCleaning {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(model.status).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    .truncationMode(.middle).frame(maxWidth: 300, alignment: .trailing)
                    .contentTransition(.opacity)
                if model.isScanning {
                    Button("Durdur", systemImage: "stop.fill") { model.cancel() }.buttonStyle(.glass)
                }
            }
            .transition(.opacity)
        } else {
            HStack(spacing: 10) {
                if let d = model.lastScanDate {
                    Text("Son tarama \(Fmt.ago(d))").font(.caption).foregroundStyle(.tertiary)
                }
                Button { model.scan() } label: {
                    Label(model.hasScanned ? "Yeniden Tara" : "Tara", systemImage: "magnifyingglass")
                }
                .buttonStyle(.glassProminent)
                .keyboardShortcut("r", modifiers: .command)
            }
            .transition(.opacity)
        }
    }

    /// Geniş alanda çipler + arama yan yana; dar alanda (ör. Uygulama Kaldırıcı) arama alt satıra iner,
    /// daha da darsa çipler yatay kaydırılır. Çipler hiçbir zaman sıkıştırılmaz.
    private var riskBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                riskChips
                Spacer(minLength: 10)
                searchField.frame(width: 200)
            }
            VStack(alignment: .leading, spacing: 8) {
                riskChips
                searchField.frame(maxWidth: .infinity)
            }
            VStack(alignment: .leading, spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) { riskChips.padding(.vertical, 2) }
                searchField.frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 20).padding(.bottom, 10)
    }

    private var riskChips: some View {
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    ForEach(RiskLevel.allCases) { r in
                        RiskSummaryChip(risk: r, size: model.size(of: r), count: model.items.filter { $0.risk == r }.count,
                                        isOn: filter.contains(r), details: details(for: r)) {
                            withAnimation(.smooth) {
                                if filter.contains(r) { filter.remove(r) } else { filter.insert(r) }
                            }
                        }
                    }
                }
            }
            .fixedSize()
    }

    /// Baloncuk için: bu risk seviyesindeki en büyük kategoriler ve ne olacağı.
    private func details(for r: RiskLevel) -> [(String, Int64, String)] {
        let xs = model.items.filter { $0.risk == r }
        return Dictionary(grouping: xs, by: \.category)
            .map { cat, items -> (String, Int64, String) in
                let size = items.reduce(0) { $0 + $1.size }
                let top = items.max { $0.size < $1.size }
                let label = items.count == 1 ? "\(cat) · \(top?.name ?? "")" : "\(cat) (\(items.count))"
                return (label, size, top?.impact ?? "")
            }
            .sorted { $0.1 > $1.1 }
            .prefix(5)
            .map { $0 }
    }

    private var searchField: some View {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Ara…", text: $search).textFieldStyle(.plain)
                if !search.isEmpty {
                    Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 7)
            .glassEffect(.regular, in: .capsule)
    }

    @ViewBuilder private var content: some View {
        if model.isScanning && model.items.isEmpty {
            VStack(spacing: 14) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 38, weight: .semibold)).foregroundStyle(.tint)
                    .symbolEffect(.wiggle.byLayer, options: .repeat(.continuous))
                    .frame(width: 96, height: 96)
                    .glassEffect(.regular.tint(Color.accentColor.opacity(0.15)), in: .circle)
                Text("Taranıyor…").font(.headline)
                Text(model.status).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: 420)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).padding()
            .transition(.opacity)
        } else if !model.hasScanned {
            EmptyState(icon: icon, title: title, message: emptyMessage, buttonTitle: "Taramayı Başlat") { model.scan() }
        } else if model.items.isEmpty {
            EmptyState(icon: "sparkles", title: "Tertemiz!", message: "Burada temizlenecek bir şey bulunamadı.")
        } else {
            List {
                ForEach(groups) { g in
                    Section {
                        if !collapsed.contains(g.name) {
                            ForEach(g.items) { item in row(item) }
                        }
                    } header: { groupHeader(g) }
                }
            }
            .listStyle(.plain)
            .glassPanel()
            .transition(.opacity.combined(with: .scale(scale: 0.98)))
        }
    }

    private func groupHeader(_ g: Group) -> some View {
        let selected = g.items.filter(\.isSelected).count
        let state: CheckBox.Mark = selected == 0 ? .off : selected == g.items.count ? .on : .mixed
        let isCollapsed = collapsed.contains(g.name)
        return HStack(spacing: 10) {
            CheckBox(state: state) {
                model.setSelected(ids: Set(g.items.map(\.id)), state != .on)
            }
            Button {
                withAnimation(.smooth(duration: 0.3)) {
                    if isCollapsed { collapsed.remove(g.name) } else { collapsed.insert(g.name) }
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold)).frame(width: 10)
                        .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                    Image(systemName: g.icon).foregroundStyle(.tint)
                    Text(g.name).font(.headline)
                    Text("\(g.items.count)").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(.primary.opacity(0.07), in: Capsule())
                    Spacer()
                    RiskDot(risk: g.worstRisk)
                    AnimatedBytes(value: g.size, font: .headline)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 6)
    }

    private func row(_ item: CleanItem) -> some View {
        HStack(spacing: 10) {
            CheckBox(isOn: item.isSelected) { model.setSelected(item.id, !item.isSelected) }
            FileIcon(url: item.url, size: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.name).lineLimit(1)
                Text(item.url.path.abbreviatingHome).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
                if !item.note.isEmpty, item.note != item.url.deletingLastPathComponent().path {
                    Text(item.note).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
                }
            }
            Spacer(minLength: 12)
            if let d = item.modified {
                Text(Fmt.ago(d)).font(.caption).foregroundStyle(.secondary).frame(width: 90, alignment: .trailing)
            }
            RiskBadge(risk: item.risk, impact: item.impact).frame(width: 96, alignment: .leading)
            Text(Fmt.bytes(item.size)).monospacedDigit().frame(width: 80, alignment: .trailing)
        }
        .padding(.vertical, 3)
        .padding(.leading, 6)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { Cleaner.reveal(item.url) }
        .transition(.asymmetric(insertion: .opacity, removal: .move(edge: .leading).combined(with: .opacity)))
        .contextMenu {
            Button("Finder'da Göster") { Cleaner.reveal(item.url) }
            Button("Yolu Kopyala") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.url.path, forType: .string)
            }
            Divider()
            ExcludeMenu(path: item.url.path) { model.exclude(path: $0) }
        }
    }

    private var bottomBar: some View {
        let sel = model.selectedItems
        let risky = sel.filter { $0.risk == .risky }.count
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text("\(sel.count) öğe seçili").font(.caption).foregroundStyle(.secondary)
                    .contentTransition(.numericText(value: Double(sel.count)))
                AnimatedBytes(value: model.selectedSize, font: .title3.bold())
            }
            if risky > 0 {
                Label("\(risky) riskli öğe seçili", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.semibold)).foregroundStyle(.red)
                    .symbolEffect(.pulse)
                    .transition(.scale.combined(with: .opacity))
            }
            Spacer()
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Menu {
                        Button("Sadece güvenliler") { model.select { $0.risk == .safe } }
                        Button("Güvenli + Dikkat") { model.select { $0.risk <= .caution } }
                        Button("Görünenlerin hepsi") {
                            let ids = Set(visible.map(\.id)); model.select { ids.contains($0.id) }
                        }
                        Divider()
                        Button("Seçimi temizle") { model.select { _ in false } }
                    } label: { Label("Seç", systemImage: "checklist") }
                        .menuStyle(.button).buttonStyle(.glass).fixedSize()
                    Button { ReportExporter.export(model.items, name: reportName) } label: {
                        Label("Rapor (CSV)", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.glass)
                    Button(role: .destructive) { confirming = true } label: {
                        Label(settings.permanentDelete ? "Kalıcı Sil" : "Çöpe Taşı", systemImage: "trash")
                            .frame(minWidth: 90)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(risky > 0 ? .red : .accentColor)
                    .disabled(sel.isEmpty || model.isCleaning)
                    .keyboardShortcut(.delete, modifiers: .command)
                }
            }
        }
        .controlSize(.large)
        .padding(.horizontal, 16).padding(.vertical, 10)
        .glassCard(24)
        .padding(.horizontal, 16).padding(.bottom, 14)
        .animation(.smooth, value: risky > 0)
        .confirmationDialog(confirmTitle(sel), isPresented: $confirming) {
            Button(settings.permanentDelete ? "Kalıcı Olarak Sil" : "Çöpe Taşı", role: .destructive) {
                model.clean(onDone: onCleaned)
            }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text(confirmMessage(sel))
        }
    }

    private func confirmTitle(_ sel: [CleanItem]) -> String {
        "\(sel.count) öğe (\(Fmt.bytes(model.selectedSize))) \(settings.permanentDelete ? "kalıcı olarak silinsin mi?" : "çöpe taşınsın mı?")"
    }

    private func confirmMessage(_ sel: [CleanItem]) -> String {
        var parts: [String] = []
        for r in RiskLevel.allCases {
            let n = sel.filter { $0.risk == r }.count
            if n > 0 { parts.append("\(r.title): \(n)") }
        }
        var msg = parts.joined(separator: " · ")
        if sel.contains(where: { $0.risk == .risky }) {
            msg += "\n\n⚠️ Kırmızı (riskli) öğeler seçili. Bunlar kişisel veri olabilir!"
        }
        msg += settings.permanentDelete ? "\n\nBu işlem GERİ ALINAMAZ." : "\n\nÇöp kutusundan geri alabilirsin."
        return msg
    }
}

extension ItemListView where Extra == EmptyView {
    init(model: ScanModel, title: String, subtitle: String, icon: String, emptyMessage: String = "Tarama başlatmak için butona bas.",
         reportName: String = "rapor", showHeader: Bool = true, onCleaned: (() -> Void)? = nil) {
        self.init(model: model, title: title, subtitle: subtitle, icon: icon, emptyMessage: emptyMessage,
                  reportName: reportName, showHeader: showHeader, onCleaned: onCleaned) { EmptyView() }
    }
}
