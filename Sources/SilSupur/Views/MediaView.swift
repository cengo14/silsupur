import QuickLook
import SwiftUI

/// Fotoğraf / video / ses tarayıcısı: önizlemeli ızgara (sesler için çalınabilir liste).
struct MediaView: View {
    let kind: MediaKind
    @ObservedObject var model: ScanModel
    @EnvironmentObject private var settings: AppSettings

    @AppStorage private var minKB: Int
    @AppStorage("media.grouping") private var grouping = "folder"
    @AppStorage("media.sort") private var sort = "size"
    @AppStorage("media.thumbSize") private var thumbSize: Double = 150

    @StateObject private var player = AudioPreviewPlayer()
    @State private var filter: Set<RiskLevel> = Set(RiskLevel.allCases)
    @State private var search = ""
    @State private var previewURL: URL?
    @State private var hoveredURL: URL?
    @State private var collapsed: Set<String> = []
    @State private var confirming = false
    @State private var onlyDups = false
    @State private var transferMode: TransferMode?

    init(kind: MediaKind, model: ScanModel) {
        self.kind = kind
        self.model = model
        _minKB = AppStorage(wrappedValue: kind.defaultMinKB, kind.minKBKey)
    }

    // MARK: Veri

    private struct Group: Identifiable {
        let id: String
        let title: String
        let icon: String
        let folder: String?
        let items: [CleanItem]
        let size: Int64
        let sortDate: Date
    }

    /// Şu an listede olan ve en az bir eşi daha listede olan dosyalar: yol → grup kimliği.
    private var activeDups: [String: String] {
        let present = model.items.compactMap { i in model.dupGroups[i.id].map { (i.id, $0) } }
        let counts = Dictionary(grouping: present, by: \.1).mapValues(\.count)
        return Dictionary(uniqueKeysWithValues: present.filter { (counts[$0.1] ?? 0) > 1 })
    }

    private var dupCounts: [String: Int] {
        let a = activeDups
        let counts = Dictionary(grouping: a.values, by: { $0 }).mapValues(\.count)
        return a.mapValues { counts[$0] ?? 0 }
    }

    /// Kopyalardan silinebilecek fazlalık (her gruptan biri kalırsa).
    private var dupWaste: Int64 {
        let a = activeDups
        let byGroup = Dictionary(grouping: model.items.filter { a[$0.id] != nil }, by: { a[$0.id]! })
        return byGroup.values.reduce(0) { $0 + ($1.first?.size ?? 0) * Int64($1.count - 1) }
    }

    private var visible: [CleanItem] {
        let dups = onlyDups ? activeDups : [:]
        return model.items.filter { filter.contains($0.risk)
            && (!onlyDups || dups[$0.id] != nil)
            && (search.isEmpty || $0.url.path.localizedCaseInsensitiveContains(search)) }
    }

    private func sorted(_ xs: [CleanItem]) -> [CleanItem] {
        switch sort {
        case "date": return xs.sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }
        case "name": return xs.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        default: return xs.sorted { $0.size > $1.size }
        }
    }

    private static let monthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "LLLL yyyy"
        return f
    }()

    private var groups: [Group] {
        let xs = visible
        func make(_ key: String, _ title: String, _ icon: String, _ folder: String?, _ items: [CleanItem]) -> Group {
            Group(id: key, title: title, icon: icon, folder: folder, items: sorted(items),
                  size: items.reduce(0) { $0 + $1.size },
                  sortDate: items.compactMap(\.modified).max() ?? .distantPast)
        }
        if onlyDups {
            let a = activeDups
            return Dictionary(grouping: xs) { a[$0.id] ?? "" }
                .map { key, items in
                    let s = sorted(items)
                    return make(key, "\(s.first?.name ?? "") · \(items.count) kopya", "doc.on.doc.fill", nil,
                                items.sorted { ($0.modified ?? .distantPast) < ($1.modified ?? .distantPast) })
                }
                .sorted { $0.size > $1.size }
        }
        switch grouping {
        case "month":
            let cal = Calendar.current
            return Dictionary(grouping: xs) { i -> Date in
                let d = i.modified ?? .distantPast
                return cal.date(from: cal.dateComponents([.year, .month], from: d)) ?? d
            }
            .map { make("\($0.key.timeIntervalSince1970)", Self.monthFormatter.string(from: $0.key).capitalized,
                        "calendar", nil, $0.value) }
            .sorted { $0.id > $1.id }
        case "none":
            return xs.isEmpty ? [] : [make("all", "Tümü", kind.icon, nil, xs)]
        default:
            return Dictionary(grouping: xs, by: \.category)
                .map { make($0.key, $0.key, "folder.fill", $0.key, $0.value) }
                .sorted { $0.size > $1.size }
        }
    }

    private var hasResults: Bool { model.hasScanned && !model.items.isEmpty }

    // MARK: Görünüm

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: kind.title, subtitle: subtitle, icon: kind.icon, busy: model.isScanning) { scanControls }
            optionsBar
            if hasResults { riskBar.transition(.move(edge: .top).combined(with: .opacity)) }
            content
            if let r = model.lastResult { ResultBanner(result: r) { model.lastResult = nil } }
            if hasResults { bottomBar.transition(.move(edge: .bottom).combined(with: .opacity)) }
        }
        .animation(.smooth(duration: 0.35), value: hasResults)
        .animation(.smooth(duration: 0.35), value: model.isScanning)
        .animation(.smooth(duration: 0.35), value: model.lastResult?.count)
        .quickLookPreview($previewURL, in: visible.map(\.url))
        .onDisappear { player.stop() }
        .onChange(of: model.lastScanDate) { _, _ in model.findDuplicates() }
        .onAppear { if model.hasScanned && model.dupsCheckedAt == nil { model.findDuplicates() } }
        .sheet(item: $transferMode) { mode in
            TransferSheet(mode: mode, items: model.selectedItems, roots: settings.mediaRoots) { res in
                if !res.movedIDs.isEmpty {
                    withAnimation(.smooth) { model.items.removeAll { res.movedIDs.contains($0.id) } }
                }
            }
        }
    }

    private var subtitle: String {
        switch kind {
        case .photos: return "Diskteki fotoğraflar. Fotoğraflar uygulamasının kütüphanesine dokunulmaz."
        case .videos: return "Diskteki videolar, ekran kayıtları ve indirilen klipler."
        case .audio: return "Ses kayıtları, müzikler, podcast'ler. Satırdaki ▶︎ ile dinleyebilirsin."
        }
    }

    @ViewBuilder private var scanControls: some View {
        if model.isScanning || model.isCleaning {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(model.status).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    .truncationMode(.middle).frame(maxWidth: 300, alignment: .trailing)
                if model.isScanning { Button("Durdur", systemImage: "stop.fill") { model.cancel() }.buttonStyle(.glass) }
            }
        } else {
            Button { model.scan() } label: {
                Label(model.hasScanned ? "Yeniden Tara" : "Tara", systemImage: "magnifyingglass")
            }
            .buttonStyle(.glassProminent)
            .keyboardShortcut("r", modifiers: .command)
        }
    }

    private var optionsBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            FolderChips(title: "Taranan klasörler:", paths: $settings.mediaRoots)
            HStack(spacing: 14) {
                Picker("En küçük:", selection: $minKB) {
                    ForEach(kind.minKBOptions, id: \.self) { kb in
                        Text(kb == 0 ? "Hepsi" : kb >= 1024 ? "\(kb / 1024) MB" : "\(kb) KB").tag(kb)
                    }
                }
                .fixedSize()
                Picker("Grupla:", selection: $grouping) {
                    Text("Klasör").tag("folder")
                    Text("Ay").tag("month")
                    Text("Yok").tag("none")
                }
                .pickerStyle(.segmented).fixedSize()
                Picker("Sırala:", selection: $sort) {
                    Text("Boyut").tag("size")
                    Text("Tarih").tag("date")
                    Text("Ad").tag("name")
                }
                .fixedSize()
                if kind != .audio {
                    HStack(spacing: 6) {
                        Image(systemName: "square.grid.3x3").font(.caption)
                        Slider(value: $thumbSize, in: 100...260).frame(width: 110)
                        Image(systemName: "square.grid.2x2").font(.caption)
                    }
                    .foregroundStyle(.secondary)
                }
                Spacer()
            }
        }
        .controlSize(.small)
        .padding(.horizontal, 22).padding(.bottom, 10)
    }

    private var riskBar: some View {
        HStack(spacing: 10) {
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    ForEach([RiskLevel.caution, .risky]) { r in
                        RiskSummaryChip(risk: r, size: model.size(of: r), count: model.items.filter { $0.risk == r }.count,
                                        isOn: filter.contains(r)) {
                            withAnimation(.smooth) { if filter.contains(r) { filter.remove(r) } else { filter.insert(r) } }
                        }
                        .help(r == .caution ? "Ekran görüntüleri/kayıtları ve İndirilenler" : "Diğer kişisel medya")
                    }
                }
            }
            .fixedSize()
            dupChip
            Text("\(model.items.count) dosya").font(.callout).foregroundStyle(.secondary)
            Spacer(minLength: 10)
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Ara…", text: $search).textFieldStyle(.plain)
            }
            .padding(.horizontal, 12).padding(.vertical, 7)
            .frame(width: 200)
            .glassEffect(.regular, in: .capsule)
        }
        .padding(.horizontal, 20).padding(.bottom, 10)
    }

    @ViewBuilder private var dupChip: some View {
        let count = activeDups.count
        if model.isCheckingDups {
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text("Kopyalar aranıyor…").font(.caption)
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .glassEffect(.regular, in: .rect(cornerRadius: 14))
            .transition(.opacity)
        } else if count > 0 {
            Button {
                withAnimation(.smooth) { onlyDups.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "doc.on.doc.fill").foregroundStyle(.purple)
                        .symbolEffect(.bounce, value: onlyDups)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(onlyDups ? "Sadece kopyalar" : "Kopyalar").font(.caption).foregroundStyle(.secondary)
                        HStack(spacing: 4) {
                            AnimatedBytes(value: dupWaste, font: .headline)
                            Text("boşa").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Text("\(count)").font(.caption2.weight(.semibold)).monospacedDigit()
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.primary.opacity(0.08), in: Capsule())
                }
                .padding(.horizontal, 12).padding(.vertical, 7)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.tint(.purple.opacity(onlyDups ? 0.3 : 0.08)).interactive(), in: .rect(cornerRadius: 14))
            .help("Birebir aynı içeriğe sahip dosyalar. Tıklayınca sadece kopyaları gösterir.")
            .fixedSize()
            .transition(.scale.combined(with: .opacity))
        }
    }

    @ViewBuilder private var content: some View {
        if model.isScanning && model.items.isEmpty {
            VStack(spacing: 14) {
                Image(systemName: kind.icon)
                    .font(.system(size: 38, weight: .semibold)).foregroundStyle(.tint)
                    .symbolEffect(.wiggle.byLayer, options: .repeat(.continuous))
                    .frame(width: 96, height: 96)
                    .glassEffect(.regular.tint(Color.accentColor.opacity(0.15)), in: .circle)
                Text("Aranıyor…").font(.headline)
                Text(model.status).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: 460)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if !model.hasScanned {
            EmptyState(icon: kind.icon, title: kind.title,
                       message: "Seçtiğin klasörlerdeki tüm \(kind.title.lowercased()) bulunur ve önizlemeleriyle listelenir. Silmek istediklerini seç; hepsi çöp kutusuna gider.",
                       buttonTitle: "Taramayı Başlat") { model.scan() }
        } else if model.items.isEmpty {
            EmptyState(icon: "sparkles", title: "Bulunamadı", message: "Seçilen klasörlerde bu boyut sınırına uyan dosya yok.")
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12, pinnedViews: [.sectionHeaders]) {
                    ForEach(groups) { g in
                        Section {
                            if !collapsed.contains(g.id) {
                                if kind == .audio { audioList(g) } else { grid(g) }
                            }
                        } header: { groupHeader(g) }
                    }
                }
                .padding(12)
            }
            .glassPanel()
            .transition(.opacity.combined(with: .scale(scale: 0.98)))
            .focusable()
            .focusEffectDisabled()
            .onKeyPress(.space) {
                guard let u = hoveredURL else { return .ignored }
                previewURL = u
                return .handled
            }
        }
    }

    private func groupHeader(_ g: Group) -> some View {
        let selected = g.items.filter(\.isSelected).count
        let state: CheckBox.Mark = selected == 0 ? .off : selected == g.items.count ? .on : .mixed
        let isCollapsed = collapsed.contains(g.id)
        return HStack(spacing: 10) {
            CheckBox(state: state) { model.setSelected(ids: Set(g.items.map(\.id)), state != .on) }
            Button {
                withAnimation(.smooth(duration: 0.3)) {
                    if isCollapsed { collapsed.remove(g.id) } else { collapsed.insert(g.id) }
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right").font(.caption.weight(.bold))
                        .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                    Image(systemName: g.icon).foregroundStyle(.tint)
                    Text(g.title).font(.headline).lineLimit(1).truncationMode(.middle)
                    Text("\(g.items.count)").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(.primary.opacity(0.07), in: Capsule())
                    Spacer()
                    AnimatedBytes(value: g.size, font: .headline)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let folder = g.folder {
                Menu {
                    Button("Finder'da Göster") { NSWorkspace.shared.open(URL(fileURLWithPath: folder.expandingTilde)) }
                    Button("Bu Klasörü Hep Hariç Tut") { model.exclude(path: folder.expandingTilde) }
                    let parents = ExcludeMenu.ancestors(of: folder.expandingTilde + "/x")
                    if parents.count > 1 {
                        Menu("Üst Klasörü Hariç Tut") {
                            ForEach(parents.dropLast(), id: \.self) { p in
                                Button(p.abbreviatingHome) { model.exclude(path: p) }
                            }
                        }
                    }
                } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.button).buttonStyle(.plain).fixedSize()
                    .help("Oyun/uygulama görselleri gibi istemediğin klasörleri hariç tut")
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .glassEffect(.regular, in: .capsule)
    }

    // MARK: Izgara (foto / video)

    private func grid(_ g: Group) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: thumbSize, maximum: thumbSize * 1.35), spacing: 12)], spacing: 14) {
            ForEach(g.items) { item in
                MediaCell(item: item, side: thumbSize, isVideo: kind == .videos, dupCount: dupCounts[item.id] ?? 0,
                          toggle: { model.setSelected(item.id, !item.isSelected) },
                          preview: { previewURL = item.url })
                    .onHover { if $0 { hoveredURL = item.url } }
                    .contextMenu { itemMenu(item) }
            }
        }
        .padding(.horizontal, 4)
    }

    // MARK: Liste (ses)

    private func audioList(_ g: Group) -> some View {
        LazyVStack(spacing: 4) {
            ForEach(g.items) { item in
                AudioRow(item: item, player: player, dupCount: dupCounts[item.id] ?? 0,
                         toggle: { model.setSelected(item.id, !item.isSelected) })
                    .onHover { if $0 { hoveredURL = item.url } }
                    .contextMenu { itemMenu(item) }
            }
        }
    }

    @ViewBuilder private func itemMenu(_ item: CleanItem) -> some View {
        Button("Önizle (Boşluk)") { previewURL = item.url }
        Button("Aç") { NSWorkspace.shared.open(item.url) }
        Button("Finder'da Göster") { Cleaner.reveal(item.url) }
        Divider()
        ExcludeMenu(path: item.url.path) { model.exclude(path: $0) }
    }

    // MARK: Alt çubuk

    private var bottomBar: some View {
        let sel = model.selectedItems
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text("\(sel.count) dosya seçili").font(.caption).foregroundStyle(.secondary)
                AnimatedBytes(value: model.selectedSize, font: .title3.bold())
            }
            Spacer()
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Menu {
                        Button("Ekran görüntüleri / kayıtları") {
                            model.select { MediaScanner.isScreenCapture($0.url.lastPathComponent) }
                        }
                        Button("1 yıldan eskiler") {
                            let limit = Date().addingTimeInterval(-365 * 86400)
                            model.select { ($0.modified ?? .distantFuture) < limit }
                        }
                        if !activeDups.isEmpty {
                            Button("Kopyaların fazlaları (en eskisi kalır)") {
                                let a = activeDups
                                let groups = Dictionary(grouping: model.items.filter { a[$0.id] != nil }, by: { a[$0.id]! })
                                var extra = Set<String>()
                                for (_, g) in groups {
                                    let keep = g.min { ($0.modified ?? .distantFuture) < ($1.modified ?? .distantFuture) }
                                    for i in g where i.id != keep?.id { extra.insert(i.id) }
                                }
                                model.select { extra.contains($0.id) }
                            }
                        }
                        Button("İndirilenler klasöründekiler") { model.select { $0.url.path.hasPrefix(homePath + "/Downloads/") } }
                        Button("Görünenlerin hepsi") { let ids = Set(visible.map(\.id)); model.select { ids.contains($0.id) } }
                        Divider()
                        Button("Seçimi temizle") { model.select { _ in false } }
                    } label: { Label("Seç", systemImage: "checklist") }
                        .menuStyle(.button).buttonStyle(.glass).fixedSize()
                    Button { transferMode = .copy } label: { Label("Kopyala…", systemImage: "doc.on.doc") }
                        .buttonStyle(.glass).disabled(sel.isEmpty)
                        .help("Seçilenleri başka bir klasöre / diske kopyala")
                    Button { player.stop(); transferMode = .move } label: { Label("Taşı…", systemImage: "folder.badge.plus") }
                        .buttonStyle(.glass).disabled(sel.isEmpty)
                        .help("Seçilenleri başka bir klasöre / diske taşı")
                    Button { ReportExporter.export(model.items, name: kind.rawValue) } label: {
                        Label("Rapor (CSV)", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.glass)
                    Button(role: .destructive) { confirming = true } label: {
                        Label(settings.permanentDelete ? "Kalıcı Sil" : "Çöpe Taşı", systemImage: "trash").frame(minWidth: 90)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(sel.isEmpty || model.isCleaning)
                    .keyboardShortcut(.delete, modifiers: .command)
                }
            }
        }
        .controlSize(.large)
        .padding(.horizontal, 16).padding(.vertical, 10)
        .glassCard(24)
        .padding(.horizontal, 16).padding(.bottom, 14)
        .confirmationDialog("\(sel.count) dosya (\(Fmt.bytes(model.selectedSize))) \(settings.permanentDelete ? "kalıcı olarak silinsin mi?" : "çöpe taşınsın mı?")",
                            isPresented: $confirming) {
            Button(settings.permanentDelete ? "Kalıcı Olarak Sil" : "Çöpe Taşı", role: .destructive) {
                player.stop()
                model.clean()
            }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text(settings.permanentDelete ? "Bu işlem GERİ ALINAMAZ." : "Çöp kutusundan geri alabilirsin.")
        }
    }
}

// MARK: - Hücreler

struct MediaCell: View {
    let item: CleanItem
    let side: CGFloat
    let isVideo: Bool
    var dupCount: Int = 0
    let toggle: () -> Void
    let preview: () -> Void
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ThumbnailView(url: item.url, side: side)
                .overlay(alignment: .topLeading) {
                    if item.isSelected || hovering {
                        Image(systemName: item.isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(item.isSelected ? Color.white : Color.white.opacity(0.9), Color.accentColor)
                            .symbolRenderingMode(.palette)
                            .shadow(color: .black.opacity(0.4), radius: 3)
                            .padding(7)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .overlay(alignment: .topTrailing) {
                    RiskDot(risk: item.risk).padding(9)
                }
                .overlay(alignment: .bottomTrailing) {
                    if isVideo { DurationText(url: item.url, badge: true).padding(6) }
                }
                .overlay(alignment: .bottomLeading) {
                    if dupCount > 1 {
                        Label("\(dupCount)×", systemImage: "doc.on.doc.fill")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .glassEffect(.regular.tint(.purple.opacity(0.45)), in: .capsule)
                            .padding(6)
                            .help("Bu dosyanın \(dupCount - 1) birebir kopyası daha var")
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .overlay {
                    if hovering {
                        Button(action: preview) {
                            Image(systemName: isVideo ? "play.fill" : "eye.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .frame(width: 38, height: 38)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: .circle)
                        .help("Önizle (Boşluk)")
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                    }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(Color.accentColor, lineWidth: item.isSelected ? 3 : 0)
                }
                .scaleEffect(item.isSelected ? 0.93 : (hovering ? 1.03 : 1))
                .shadow(color: .black.opacity(hovering ? 0.25 : 0.1), radius: hovering ? 10 : 4, y: hovering ? 5 : 2)

            Text(item.name).font(.caption.weight(.medium)).lineLimit(1).truncationMode(.middle)
            Text("\(Fmt.bytes(item.size)) · \(item.modified.map { Fmt.dateFormatter.string(from: $0).prefix(10) } ?? "")")
                .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(width: side)
        .padding(6)
        .background(item.isSelected ? Color.accentColor.opacity(0.14) : .clear, in: .rect(cornerRadius: 16))
        .contentShape(Rectangle())
        .onTapGesture(perform: toggle)
        .onHover { h in withAnimation(.spring(response: 0.28, dampingFraction: 0.75)) { hovering = h } }
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: item.isSelected)
        .transition(.scale(scale: 0.8).combined(with: .opacity))
        .help(item.url.path.abbreviatingHome)
    }
}

struct AudioRow: View {
    let item: CleanItem
    @ObservedObject var player: AudioPreviewPlayer
    var dupCount: Int = 0
    let toggle: () -> Void
    @State private var hovering = false

    private var isCurrent: Bool { player.current == item.url }

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 12) {
                CheckBox(isOn: item.isSelected, action: toggle)
                ThumbnailView(url: item.url, side: 40, corner: 8)
                Button { player.toggle(item.url) } label: {
                    Image(systemName: isCurrent && player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 13, weight: .bold))
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.tint(isCurrent ? Color.accentColor.opacity(0.35) : nil).interactive(), in: .circle)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(item.name).lineLimit(1)
                        if dupCount > 1 {
                            Label("\(dupCount)×", systemImage: "doc.on.doc.fill").font(.caption2.weight(.bold))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .glassEffect(.regular.tint(.purple.opacity(0.4)), in: .capsule)
                        }
                        if isCurrent && player.isPlaying {
                            Image(systemName: "waveform").foregroundStyle(.tint)
                                .symbolEffect(.variableColor.iterative, options: .repeat(.continuous))
                        }
                    }
                    Text(item.url.deletingLastPathComponent().path.abbreviatingHome).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                DurationText(url: item.url)
                Text(Fmt.ago(item.modified)).font(.caption).foregroundStyle(.secondary).frame(width: 90, alignment: .trailing)
                RiskBadge(risk: item.risk, impact: item.impact).frame(width: 96, alignment: .leading)
                Text(Fmt.bytes(item.size)).monospacedDigit().frame(width: 80, alignment: .trailing)
            }
            if isCurrent {
                ProgressView(value: player.progress).progressViewStyle(.linear).tint(.accentColor)
                    .padding(.leading, 104)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(item.isSelected ? Color.accentColor.opacity(0.14) : (hovering ? Color.primary.opacity(0.05) : .clear),
                    in: .rect(cornerRadius: 12))
        .contentShape(Rectangle())
        .onTapGesture(perform: toggle)
        .onHover { hovering = $0 }
        .animation(.smooth(duration: 0.25), value: isCurrent)
        .transition(.move(edge: .leading).combined(with: .opacity))
    }
}
