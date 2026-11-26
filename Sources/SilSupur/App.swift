import SwiftUI

@main
struct SilSupurApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var state = AppState()
    @StateObject private var settings = AppSettings.shared
    @StateObject private var disk = DiskInfoModel()

    init() {
        if CommandLine.arguments.contains("--report") { CLIReport.run(); exit(0) }
    }

    var body: some Scene {
        Window("SilSüpür", id: "main") {
            ContentView()
                .environmentObject(state)
                .environmentObject(settings)
                .environmentObject(disk)
                .frame(minWidth: 1020, minHeight: 660)
        }
        .defaultSize(width: 1200, height: 780)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }

        // Dikkat: MenuBarExtra bu binding'e aynı değeri tekrar tekrar yazar. Doğrudan $settings.showMenuBar
        // verilirse her yazma @Published'ı tetikler → uygulama yeniden kurulur → yine yazar: sonsuz döngü (donma).
        MenuBarExtra(isInserted: Binding(
            get: { settings.showMenuBar },
            set: { if $0 != settings.showMenuBar { settings.showMenuBar = $0 } }
        )) {
            MenuBarContent().environmentObject(disk).environmentObject(state)
        } label: {
            MenuBarLabel().environmentObject(disk).environmentObject(state)
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        (AppearanceMode(rawValue: AppSettings.shared.appearance) ?? .system).apply()
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !AppSettings.shared.showMenuBar
    }
}

/// Menü çubuğu simgesi: disk eşiği aşılınca renkli uyarı simgesine döner.
struct MenuBarLabel: View {
    @EnvironmentObject var disk: DiskInfoModel
    @EnvironmentObject var state: AppState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Group {
            switch disk.level {
            case .safe: Image(systemName: "internaldrive")
            case .caution: Image(nsImage: Self.tinted("externaldrive.badge.exclamationmark", .systemOrange))
            case .risky: Image(nsImage: Self.tinted("exclamationmark.triangle.fill", .systemRed))
            }
            Text(disk.freeShort)
        }
        .onAppear { state.openMainWindow = { openWindow(id: "main") } }
    }

    static func tinted(_ name: String, _ color: NSColor) -> NSImage {
        let cfg = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold).applying(.init(paletteColors: [color]))
        let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(cfg) ?? NSImage()
        img.isTemplate = false
        return img
    }
}

struct ContentView: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var disk: DiskInfoModel
    @EnvironmentObject var settings: AppSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationSplitView {
            List(selection: $state.section) {
                Section("Genel") { item(.dashboard); item(.spaceLens) }
                Section("Temizlik") { item(.junk); item(.dev); item(.simulators); item(.large); item(.duplicates) }
                Section("Medya") { item(.photos); item(.videos); item(.audio) }
                Section("Uygulamalar") { item(.uninstaller); item(.leftovers); item(.startup) }
                Section("Diğer") { item(.tools); item(.history); item(.settings) }
            }
            .navigationSplitViewColumnWidth(min: 210, ideal: 230)
            .safeAreaInset(edge: .bottom) { sidebarDisk }
        } detail: {
            ZStack {
                detail
                    .id(state.section)
                    .transition(reduceMotion ? .opacity : .asymmetric(
                        insertion: .opacity.combined(with: .offset(y: 14)).combined(with: .scale(scale: 0.985)),
                        removal: .opacity))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.spring(response: 0.45, dampingFraction: 0.86), value: state.section)
            .background {
                AnimatedBackground().backgroundExtensionEffect()
            }
            .navigationTitle(state.section?.title ?? "SilSüpür")
            .toolbar {
                ToolbarItem(placement: .primaryAction) { appearanceMenu }
            }
        }
        .buttonStyle(.glass)
        .onChange(of: settings.appearance) { _, v in
            withAnimation(.smooth) { (AppearanceMode(rawValue: v) ?? .system).apply() }
        }
    }

    private var appearanceMenu: some View {
        let current = AppearanceMode(rawValue: settings.appearance) ?? .system
        return Menu {
            Picker("Görünüm", selection: $settings.appearance) {
                ForEach(AppearanceMode.allCases) { m in Label(m.title, systemImage: m.icon).tag(m.rawValue) }
            }
            .pickerStyle(.inline)
            Toggle("Hareketli Arka Plan", isOn: $settings.animatedBackground)
        } label: {
            Label("Görünüm", systemImage: current.icon)
                .contentTransition(.symbolEffect(.replace))
        }
        .help("Koyu / Açık / Sistem")
    }

    private func item(_ s: SidebarSection) -> some View {
        Label {
            Text(s.title)
        } icon: {
            Image(systemName: s.icon).symbolEffect(.bounce, value: state.section == s)
        }
        .tag(s)
    }

    private var sidebarDisk: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "internaldrive.fill").foregroundStyle(disk.level.color)
                Text("\(disk.freeShort) boş").font(.caption.weight(.semibold))
                    .contentTransition(.numericText())
                Spacer()
                Text("\(Int(disk.usedFraction * 100))%").font(.caption).foregroundStyle(.secondary)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.primary.opacity(0.08))
                    Capsule().fill(LinearGradient(colors: [.green, disk.level.color], startPoint: .leading, endPoint: .trailing))
                        .frame(width: g.size.width * disk.usedFraction)
                        .animation(.smooth(duration: 1), value: disk.usedFraction)
                }
            }
            .frame(height: 6)
        }
        .padding(12)
        .glassCard(16)
        .padding(10)
    }

    @ViewBuilder private var detail: some View {
        switch state.section ?? .dashboard {
        case .dashboard: DashboardView(junk: state.junk, dev: state.dev)
        case .spaceLens: SpaceLensView(model: state.lens)
        case .junk: JunkView(model: state.junk)
        case .dev: DevView(model: state.dev)
        case .large: LargeFilesView(model: state.large)
        case .duplicates: DuplicatesView(model: state.duplicates)
        case .photos: MediaView(kind: .photos, model: state.photos)
        case .videos: MediaView(kind: .videos, model: state.videos)
        case .audio: MediaView(kind: .audio, model: state.audio)
        case .uninstaller: UninstallerView(model: state.uninstaller)
        case .leftovers: LeftoversView(model: state.leftovers)
        case .simulators: SimulatorsView(model: state.simulators)
        case .startup: StartupItemsView(model: state.startup)
        case .tools: ToolsView()
        case .history: HistoryView()
        case .settings: SettingsView()
        }
    }
}

struct MenuBarContent: View {
    @EnvironmentObject var disk: DiskInfoModel
    @EnvironmentObject var state: AppState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "internaldrive.fill").foregroundStyle(disk.level.color)
                Text("Macintosh HD").font(.headline)
                Spacer()
                Text("\(Int(disk.usedFraction * 100))% dolu").font(.caption).foregroundStyle(.secondary)
            }
            ProgressView(value: disk.usedFraction).tint(disk.level.color)
            Text("\(Fmt.bytes(disk.availableImportant)) boş / \(Fmt.bytes(disk.total))").font(.callout)
            GlassEffectContainer(spacing: 6) {
                VStack(spacing: 6) {
                    row("SilSüpür'ü Aç", "macwindow") { open(.dashboard) }
                    row("Hızlı Tarama", "sparkles") { open(.junk); state.junk.scan() }
                    row("Çöpü Boşalt", "trash") { TrashHelper.confirmAndEmpty(); disk.refresh() }
                    row("Çık", "power") { NSApp.terminate(nil) }
                }
            }
        }
        .padding(14)
        .frame(width: 270)
        .onAppear { disk.refresh() }
    }

    private func row(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.glass)
    }

    private func open(_ s: SidebarSection) {
        state.section = s
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
}
