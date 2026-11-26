import SwiftUI
import UniformTypeIdentifiers

struct UninstallerView: View {
    @ObservedObject var model: UninstallerModel
    @State private var dropTargeted = false

    var body: some View {
        HSplitView {
            appList.frame(minWidth: 270, idealWidth: 310, maxWidth: 390)
                .glassCard(22)
                .padding(.leading, 14).padding(.vertical, 14).padding(.trailing, 6)
            detail.frame(minWidth: 480, maxWidth: .infinity)
                .animation(.smooth(duration: 0.35), value: model.selectedID)
        }
        .onAppear { if model.apps.isEmpty { model.load() } }
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            for p in providers {
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    guard let url, url.pathExtension == "app" else { return }
                    Task { @MainActor in model.select(url: url) }
                }
            }
            return true
        }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 22).stroke(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [10]))
                    .padding(8)
                    .transition(.opacity)
            }
        }
    }

    private var appList: some View {
        VStack(spacing: 0) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Uygulama ara…", text: $model.search).textFieldStyle(.plain)
                }
                .padding(.horizontal, 12).padding(.vertical, 7)
                .glassEffect(.regular, in: .capsule)
                Menu {
                    Picker("Sırala", selection: $model.sortBySize) {
                        Text("Ada göre").tag(false)
                        Text("Boyuta göre").tag(true)
                    }
                    Button("Listeyi Yenile") { model.load() }
                } label: { Image(systemName: "arrow.up.arrow.down") }
                    .menuStyle(.borderlessButton).fixedSize()
            }
            .padding(10)
            List(selection: Binding(get: { model.selectedID }, set: { model.select($0) })) {
                ForEach(model.visibleApps) { app in
                    HStack(spacing: 8) {
                        FileIcon(url: app.url, size: 26)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(app.name).lineLimit(1)
                            if let used = app.lastUsed {
                                Text("Son kullanım \(Fmt.ago(used))").font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if let s = app.size {
                            Text(Fmt.bytes(s)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                .transition(.opacity)
                        } else {
                            ProgressView().controlSize(.mini)
                        }
                    }
                    .tag(app.id)
                }
            }
            .scrollContentBackground(.hidden)
            .overlay { if model.isLoading { ProgressView() } }
            Text("\(model.apps.count) uygulama · .app dosyasını buraya sürükleyebilirsin")
                .font(.caption2).foregroundStyle(.secondary).padding(6)
        }
    }

    @ViewBuilder private var detail: some View {
        if let app = model.selectedApp, let lo = model.leftovers {
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    FileIcon(url: app.url, size: 64)
                        .shadow(color: .black.opacity(0.25), radius: 8, y: 4)
                        .transition(.scale.combined(with: .opacity))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(app.name).font(.title2.bold())
                        Text([app.version.map { "Sürüm \($0)" }, app.bundleID].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                        if Cleaner.needsAdmin(app.url) {
                            Label("Yönetici izniyle silinir (App Store / sistem kurulumu) — Finder şifre isteyecek",
                                  systemImage: "lock.fill")
                                .font(.caption).foregroundStyle(.orange)
                        }
                        if app.isApple {
                            Label("Apple uygulaması — dikkatli ol", systemImage: "apple.logo").font(.caption).foregroundStyle(.orange)
                        }
                    }
                    Spacer()
                    if let u = model.officialUninstaller {
                        VStack(alignment: .trailing, spacing: 4) {
                            Button("Resmi Kaldırıcı", systemImage: "wand.and.rays") { model.runOfficialUninstaller() }
                                .buttonStyle(.glassProminent).tint(.orange)
                            Text("Sürücü/servis kurduysa önce bunu kullan").font(.caption2).foregroundStyle(.secondary)
                        }
                        .help(u.path)
                    }
                    if model.isRunning(app) {
                        VStack(alignment: .trailing, spacing: 4) {
                            Label("Uygulama şu an açık", systemImage: "exclamationmark.triangle.fill")
                                .font(.caption.weight(.semibold)).foregroundStyle(.orange)
                            Button("Uygulamayı Kapat", systemImage: "xmark.circle") { model.quit(app) }
                                .buttonStyle(.glassProminent).tint(.orange).controlSize(.small)
                        }
                    }
                }
                .padding(16)
                .glassCard(22)
                .padding(.horizontal, 16).padding(.top, 14)
                .appear()
                ItemListView(model: lo, title: app.name, subtitle: "", icon: "app",
                             reportName: "kaldir-\(app.name)", showHeader: false,
                             onCleaned: { model.afterClean() })
            }
            .id(app.id)
        } else {
            EmptyState(icon: "trash.square", title: "Bir uygulama seç",
                       message: "Soldan bir uygulama seç ya da .app dosyasını buraya sürükle. Uygulamanın kendisi ve Library'de bıraktığı tüm dosyalar (önbellek, tercihler, kapsayıcılar, başlangıç ajanları…) listelenir.")
        }
    }
}
