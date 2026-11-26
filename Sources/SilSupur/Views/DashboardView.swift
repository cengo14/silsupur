import SwiftUI

struct DashboardView: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var disk: DiskInfoModel
    @ObservedObject var junk: ScanModel
    @ObservedObject var dev: ScanModel
    @State private var trashSize: Int64?
    @State private var fda = Cleaner.hasFullDiskAccess
    @State private var ring: Double = 0

    private let modules: [SidebarSection] = [.junk, .dev, .simulators, .large, .duplicates, .photos, .videos, .audio,
                                             .uninstaller, .leftovers, .startup, .spaceLens, .tools]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header.appear()
                if !fda { fdaBanner.appear(delay: 0.03) }
                HStack(alignment: .top, spacing: 18) {
                    diskCard.appear(delay: 0.06)
                    smartScanCard.appear(delay: 0.12)
                }
                Text("Modüller").font(.title3.bold()).padding(.top, 4).appear(delay: 0.16)
                GlassEffectContainer(spacing: 14) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 14)], spacing: 14) {
                        ForEach(Array(modules.enumerated()), id: \.element) { i, s in
                            moduleCard(s).appear(delay: 0.18 + Double(i) * 0.04)
                        }
                    }
                }
                legend.appear(delay: 0.5)
            }
            .padding(24)
        }
        .scrollContentBackground(.hidden)
        .onAppear {
            refresh()
            ring = 0
            withAnimation(.spring(response: 1.2, dampingFraction: 0.8).delay(0.15)) { ring = disk.usedFraction }
        }
        .onChange(of: disk.usedFraction) { _, v in withAnimation(.smooth(duration: 0.8)) { ring = v } }
        .onReceive(NotificationCenter.default.publisher(for: .trashEmptied)) { _ in refresh() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(greeting).font(.largeTitle.bold())
            Text("Diskine bir göz atalım.").foregroundStyle(.secondary)
        }
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: return "Günaydın"
        case 12..<18: return "İyi günler"
        case 18..<23: return "İyi akşamlar"
        default: return "İyi geceler"
        }
    }

    private func refresh() {
        disk.refresh()
        fda = Cleaner.hasFullDiskAccess
        Task.detached {
            let s = Cleaner.trashSize()
            await MainActor.run { withAnimation(.smooth) { trashSize = s } }
        }
    }

    private var fdaBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.shield.fill").font(.title2).foregroundStyle(.orange)
                .symbolEffect(.pulse)
            VStack(alignment: .leading, spacing: 2) {
                Text("Tam Disk Erişimi verilmemiş").font(.headline)
                Text("Mail, Safari, Çöp Kutusu ve bazı Container klasörleri taranamaz. Sistem Ayarları › Gizlilik ve Güvenlik › Tam Disk Erişimi'nden SilSüpür'ü ekle.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Ayarları Aç") { Cleaner.openFullDiskAccessSettings() }.buttonStyle(.glassProminent).tint(.orange)
            Button("Tekrar Kontrol Et") { withAnimation(.smooth) { fda = Cleaner.hasFullDiskAccess } }.buttonStyle(.glass)
        }
        .padding(14)
        .glassCard(20, tint: .orange.opacity(0.15))
    }

    private var diskCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Macintosh HD", systemImage: "internaldrive.fill").font(.headline)
            HStack(spacing: 22) {
                ZStack {
                    Circle().stroke(.primary.opacity(0.08), lineWidth: 16)
                    Circle().trim(from: 0, to: ring)
                        .stroke(AngularGradient(colors: [.green, .mint, disk.level.color, disk.level.color], center: .center),
                                style: StrokeStyle(lineWidth: 16, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .shadow(color: disk.level.color.opacity(0.45), radius: 8)
                    VStack(spacing: 0) {
                        Text("\(Int(ring * 100))%")
                            .font(.system(size: 30, weight: .bold, design: .rounded).monospacedDigit())
                            .contentTransition(.numericText(value: ring))
                        Text("dolu").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 132, height: 132)
                VStack(alignment: .leading, spacing: 9) {
                    stat("Boş alan", disk.availableImportant, disk.level.color)
                    stat("Kullanılan", disk.used, nil)
                    stat("Toplam", disk.total, nil)
                    if disk.purgeable > 500_000_000 {
                        stat("Temizlenebilir (macOS)", disk.purgeable, nil)
                    }
                }
            }
            HStack(spacing: 10) {
                Image(systemName: "trash.fill").foregroundStyle(.secondary)
                Text("Çöp Kutusu")
                if let t = trashSize { AnimatedBytes(value: t, font: .callout.bold()) } else { Text("—").bold() }
                Spacer()
                Button("Boşalt", systemImage: "trash") { TrashHelper.confirmAndEmpty() }
                    .buttonStyle(.glass)
                    .disabled((trashSize ?? 1) == 0)
            }
            .font(.callout)
            .padding(10)
            .glassCard(14)
        }
        .padding(18)
        .frame(minWidth: 340, maxWidth: .infinity, alignment: .leading)
        .glassCard(24)
    }

    private func stat(_ t: String, _ v: Int64, _ c: Color?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(t).font(.caption).foregroundStyle(.secondary)
            AnimatedBytes(value: v, font: .title3.weight(.semibold))
                .foregroundStyle(c ?? .primary)
        }
    }

    private var smartScanCard: some View {
        let busy = junk.isScanning || dev.isScanning
        let all = junk.items + dev.items
        let scanned = junk.hasScanned || dev.hasScanned
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Akıllı Tarama", systemImage: "wand.and.sparkles").font(.headline)
                    .symbolEffect(.wiggle, options: .repeat(.continuous), isActive: busy)
                Spacer()
                if busy { ProgressView().controlSize(.small).transition(.scale.combined(with: .opacity)) }
            }
            if scanned {
                AnimatedBytes(value: all.reduce(0) { $0 + $1.size }, font: .system(size: 36, weight: .bold, design: .rounded))
                Text("temizlenebilir alan bulundu").font(.caption).foregroundStyle(.secondary)
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        ForEach(RiskLevel.allCases) { r in
                            let s = all.filter { $0.risk == r }.reduce(0) { $0 + $1.size }
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 5) { RiskDot(risk: r); Text(r.title).font(.caption) }
                                AnimatedBytes(value: s, font: .callout.weight(.semibold))
                            }
                            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                            .glassCard(14, tint: r.color.opacity(0.22))
                        }
                    }
                }
                HStack {
                    Button("Önemsizleri İncele") { state.section = .junk }.buttonStyle(.glass)
                    Button("Geliştirici Artıkları") { state.section = .dev }.buttonStyle(.glass)
                }
                .transition(.opacity)
            } else {
                Text("Önbellekler, loglar ve proje artıkları tek tıkla taransın. Senden onay almadan hiçbir şey silinmez.")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            Button {
                junk.scan(); dev.scan()
            } label: {
                Label(busy ? (junk.status.isEmpty ? dev.status : junk.status) : (scanned ? "Yeniden Tara" : "Taramayı Başlat"),
                      systemImage: "magnifyingglass")
                    .lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent).controlSize(.extraLarge).disabled(busy)
        }
        .padding(18)
        .frame(minWidth: 340, maxWidth: .infinity, minHeight: 250, alignment: .topLeading)
        .glassCard(24)
        .animation(.smooth(duration: 0.4), value: scanned)
        .animation(.smooth(duration: 0.3), value: busy)
    }

    private func moduleCard(_ s: SidebarSection) -> some View {
        Button { state.section = s } label: {
            HStack(spacing: 12) {
                Image(systemName: s.icon).font(.title2).foregroundStyle(.tint)
                    .frame(width: 40, height: 40)
                    .glassEffect(.regular.tint(Color.accentColor.opacity(0.15)), in: .circle)
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.title).font(.headline)
                    Text(moduleSubtitle(s)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        .contentTransition(.opacity)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 66, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 18))
        .hoverLift()
    }

    private func moduleSubtitle(_ s: SidebarSection) -> String {
        switch s {
        case .junk: return junk.hasScanned ? "\(Fmt.bytes(junk.totalSize)) bulundu" : "Önbellek, log, paket önbellekleri"
        case .dev: return dev.hasScanned ? "\(Fmt.bytes(dev.totalSize)) bulundu" : "node_modules, build, .venv…"
        case .large: return state.large.hasScanned ? "\(state.large.items.count) büyük dosya" : "Yer kaplayan devler"
        case .duplicates: return state.duplicates.hasScanned ? "\(Fmt.bytes(state.duplicates.wasted)) boşa" : "Birebir aynı dosyalar"
        case .uninstaller: return "Uygulama + geride kalanlar"
        case .leftovers: return state.leftovers.hasScanned ? "\(Fmt.bytes(state.leftovers.totalSize)) bulundu" : "Silinmiş uygulamaların izleri"
        case .photos, .videos, .audio:
            let m = state.media(s == .photos ? .photos : s == .videos ? .videos : .audio)
            return m.hasScanned ? "\(m.items.count) dosya · \(Fmt.bytes(m.totalSize))" : "Önizleyerek seç, sil"
        case .simulators:
            let m = state.simulators
            return m.hasLoaded ? "\(m.devices.count) cihaz · \(Fmt.bytes(m.devicesSize + m.runtimesSize))" : "Xcode simülatörleri ve iOS sürümleri"
        case .startup:
            let m = state.startup
            return m.hasLoaded ? "\(m.items.count + m.loginApps.count) öğe · \(m.items.filter(\.isOrphan).count) sahipsiz" : "Açılışta başlayanlar, arka plan servisleri"
        case .spaceLens: return "Ne nerede yer kaplıyor?"
        case .tools: return "brew, npm, docker, simülatör…"
        default: return ""
        }
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Renkler ne anlama geliyor?").font(.headline)
            ForEach(RiskLevel.allCases) { r in
                HStack(spacing: 10) { RiskBadge(risk: r).frame(width: 90, alignment: .leading); Text(r.explanation).font(.callout).foregroundStyle(.secondary) }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(20)
    }
}
