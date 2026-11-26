import SwiftUI

struct DuplicatesView: View {
    @ObservedObject var model: DuplicateModel
    @EnvironmentObject var settings: AppSettings
    @State private var confirming = false
    @State private var search = ""

    private var visible: [DuplicateGroup] {
        search.isEmpty ? model.groups : model.groups.filter { g in
            g.files.contains { $0.url.path.localizedCaseInsensitiveContains(search) }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Kopya Dosyalar",
                       subtitle: "İçeriği birebir aynı dosyalar (SHA-256). Her gruptan en az biri her zaman korunur.",
                       icon: "doc.on.doc", busy: model.isScanning) { controls }
            VStack(alignment: .leading, spacing: 6) {
                FolderChips(title: "Taranan klasörler:", paths: $settings.duplicateRoots)
                HStack {
                    Picker("En küçük dosya:", selection: $settings.duplicateMinMB) {
                        ForEach([0, 1, 5, 10, 50, 100], id: \.self) { Text($0 == 0 ? "Hepsi" : "\($0) MB").tag($0) }
                    }.fixedSize()
                    Spacer()
                    if model.hasScanned && !model.groups.isEmpty {
                        TextField("Ara…", text: $search).textFieldStyle(.plain)
                            .padding(.horizontal, 12).padding(.vertical, 6).frame(width: 200)
                            .glassEffect(.regular, in: .capsule)
                    }
                }
            }
            .controlSize(.small)
            .padding(.horizontal, 22).padding(.bottom, 10)
            content
            if let r = model.lastResult { ResultBanner(result: r) { model.lastResult = nil } }
            if !model.groups.isEmpty { bottomBar.transition(.move(edge: .bottom).combined(with: .opacity)) }
        }
        .animation(.smooth(duration: 0.35), value: model.groups.isEmpty)
        .animation(.smooth(duration: 0.35), value: model.isScanning)
    }

    @ViewBuilder private var controls: some View {
        if model.isScanning || model.isCleaning {
            HStack {
                ProgressView().controlSize(.small)
                Text(model.status).font(.caption).foregroundStyle(.secondary).lineLimit(1).frame(maxWidth: 300, alignment: .trailing)
                if model.isScanning { Button("Durdur", systemImage: "stop.fill") { model.cancel() } }
            }
        } else {
            Button { model.scan() } label: {
                Label(model.hasScanned ? "Yeniden Tara" : "Tara", systemImage: "magnifyingglass")
            }.buttonStyle(.glassProminent)
        }
    }

    @ViewBuilder private var content: some View {
        if model.isScanning {
            VStack(spacing: 14) {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 38, weight: .semibold)).foregroundStyle(.tint)
                    .symbolEffect(.wiggle.byLayer, options: .repeat(.continuous))
                    .frame(width: 96, height: 96)
                    .glassEffect(.regular.tint(Color.accentColor.opacity(0.15)), in: .circle)
                Text("Karşılaştırılıyor…").font(.headline)
                Text(model.status).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).frame(maxWidth: 420)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if !model.hasScanned {
            EmptyState(icon: "doc.on.doc", title: "Kopya Dosya Bul",
                       message: "Önce boyuta, sonra ilk 64 KB'ye, en son tüm içeriğe bakılarak gerçek kopyalar bulunur. iCloud'da bekleyen dosyalar indirilmez.",
                       buttonTitle: "Taramayı Başlat") { model.scan() }
        } else if model.groups.isEmpty {
            EmptyState(icon: "sparkles", title: "Kopya yok!", message: "Seçilen klasörlerde aynı dosyadan iki tane bulunamadı.")
        } else {
            List {
                ForEach(visible) { g in
                    Section {
                        ForEach(g.files) { f in fileRow(g, f) }
                    } header: {
                        HStack(spacing: 8) {
                            FileIcon(url: g.files[0].url, size: 18)
                            Text(g.name).font(.headline).lineLimit(1)
                            Text("\(g.files.count) kopya · her biri \(Fmt.bytes(g.size))").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Text("boşa: \(Fmt.bytes(g.wasted))").font(.callout.weight(.semibold).monospacedDigit())
                        }.padding(.vertical, 3)
                    }
                }
            }
            .listStyle(.plain)
            .glassPanel()
            .transition(.opacity.combined(with: .scale(scale: 0.98)))
        }
    }

    private func fileRow(_ g: DuplicateGroup, _ f: DupFile) -> some View {
        HStack(spacing: 10) {
            CheckBox(isOn: f.isSelected) { withAnimation(.snappy) { model.toggle(group: g.id, file: f.id) } }
            VStack(alignment: .leading, spacing: 1) {
                Text(f.url.lastPathComponent).lineLimit(1)
                Text(f.url.deletingLastPathComponent().path.abbreviatingHome).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            Text(f.modified.map { Fmt.dateFormatter.string(from: $0) } ?? "").font(.caption).foregroundStyle(.secondary)
            if f.isSelected {
                RiskBadge(risk: f.risk).frame(width: 84, alignment: .leading)
                    .transition(.scale.combined(with: .opacity))
            } else {
                Label("Korunur", systemImage: "lock.fill").font(.caption.weight(.semibold)).foregroundStyle(.blue)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .glassEffect(.regular.tint(.blue.opacity(0.2)), in: .capsule)
                    .frame(width: 84, alignment: .leading)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { Cleaner.reveal(f.url) }
        .contextMenu {
            Button("Finder'da Göster") { Cleaner.reveal(f.url) }
            Button("Aç") { NSWorkspace.shared.open(f.url) }
            Divider()
            ExcludeMenu(path: f.url.path) { model.exclude($0) }
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text("\(model.selectedFiles.count) kopya seçili · toplam boşa \(Fmt.bytes(model.wasted))")
                    .font(.caption).foregroundStyle(.secondary)
                AnimatedBytes(value: model.selectedSize, font: .title3.bold())
            }
            Spacer()
            Menu {
                ForEach(DuplicateStrategy.allCases) { s in Button(s.rawValue) { withAnimation(.snappy) { model.apply(s) } } }
            } label: { Label("Otomatik Seç", systemImage: "wand.and.stars") }
                .menuStyle(.button).buttonStyle(.glass).fixedSize()
            Button(role: .destructive) { confirming = true } label: {
                Label(settings.permanentDelete ? "Kalıcı Sil" : "Çöpe Taşı", systemImage: "trash")
            }
            .buttonStyle(.glassProminent)
            .disabled(model.selectedFiles.isEmpty || model.isCleaning)
        }
        .controlSize(.large)
        .padding(.horizontal, 16).padding(.vertical, 10)
        .glassCard(24)
        .padding(.horizontal, 16).padding(.bottom, 14)
        .confirmationDialog("\(model.selectedFiles.count) kopya (\(Fmt.bytes(model.selectedSize))) silinsin mi?",
                            isPresented: $confirming) {
            Button(settings.permanentDelete ? "Kalıcı Olarak Sil" : "Çöpe Taşı", role: .destructive) { model.clean() }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text("Her gruptan işaretlenmemiş (Korunur) dosya yerinde kalır.")
        }
    }
}
