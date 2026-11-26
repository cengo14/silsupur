import SwiftUI

/// Seçili medyayı başka bir klasöre / diske kopyalama veya taşıma penceresi.
struct TransferSheet: View {
    let mode: TransferMode
    let items: [CleanItem]
    let roots: [String]
    let onFinished: (TransferResult) -> Void

    @Environment(\.dismiss) private var dismiss
    @AppStorage("transfer.layout") private var layoutRaw = TransferLayout.byDate.rawValue
    @AppStorage("transfer.conflict") private var conflictRaw = ConflictPolicy.rename.rawValue
    @AppStorage("transfer.lastDest") private var lastDest = ""
    @State private var dest: URL?
    @State private var running = false
    @State private var done = 0
    @State private var status = ""
    @State private var result: TransferResult?
    @State private var task: Task<Void, Never>?

    private var layout: TransferLayout { TransferLayout(rawValue: layoutRaw) ?? .byDate }
    private var conflict: ConflictPolicy { ConflictPolicy(rawValue: conflictRaw) ?? .rename }
    private var totalSize: Int64 { items.reduce(0) { $0 + $1.size } }

    private var required: Int64 { dest.map { MediaTransfer.requiredSpace(items, to: $0, mode: mode) } ?? 0 }
    private var free: Int64 { dest.map(MediaTransfer.freeSpace) ?? 0 }
    private var enoughSpace: Bool { dest == nil || free > required + 200_000_000 }
    private var volumeName: String {
        (try? dest?.resourceValues(forKeys: [.volumeLocalizedNameKey]))??.volumeLocalizedName ?? ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            if let result { resultView(result) } else { form }
            Spacer(minLength: 0)
            footer
        }
        .padding(24)
        .frame(width: 540)
        .frame(minHeight: 460)
        .onAppear {
            if !lastDest.isEmpty, FileManager.default.fileExists(atPath: lastDest) { dest = URL(fileURLWithPath: lastDest) }
        }
        .animation(.smooth, value: running)
        .animation(.smooth, value: result != nil)
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: mode.icon).font(.title2).foregroundStyle(.tint)
                .frame(width: 48, height: 48)
                .glassEffect(.regular.tint(Color.accentColor.opacity(0.2)), in: .circle)
                .symbolEffect(.bounce, value: running)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(items.count) dosyayı \(mode == .copy ? "kopyala" : "taşı")").font(.title2.bold())
                Text("Toplam \(Fmt.bytes(totalSize))").foregroundStyle(.secondary)
            }
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Hedef").font(.headline)
                HStack {
                    Image(systemName: "externaldrive.fill").foregroundStyle(.secondary)
                    if let dest {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(dest.path.abbreviatingHome).lineLimit(1).truncationMode(.middle)
                            Text("\(volumeName) · \(Fmt.bytes(free)) boş").font(.caption).foregroundStyle(.secondary)
                        }
                    } else {
                        Text("Henüz seçilmedi").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Klasör Seç…", systemImage: "folder") { chooseDest() }.buttonStyle(.glass)
                }
                .padding(10)
                .glassCard(14)
                if !enoughSpace {
                    Label("Hedefte yeterli yer yok: \(Fmt.bytes(required)) gerekiyor, \(Fmt.bytes(free)) boş.",
                          systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).font(.callout)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Düzen").font(.headline)
                Picker("", selection: $layoutRaw) {
                    ForEach(TransferLayout.allCases) { l in Text(l.title).tag(l.rawValue) }
                }
                .pickerStyle(.radioGroup).labelsHidden()
                Text("Örnek: \(layout.example)").font(.caption.monospaced()).foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Aynı isimde dosya varsa").font(.headline)
                Picker("", selection: $conflictRaw) {
                    ForEach(ConflictPolicy.allCases) { c in Text(c.title).tag(c.rawValue) }
                }
                .pickerStyle(.radioGroup).labelsHidden()
            }

            if mode == .move {
                Label("Aynı diskte anında yer değiştirir. Başka diske taşırken önce kopyalar, kopyayı doğrular, sonra orijinali kaldırır — yarıda kesilirse dosya kaybolmaz.",
                      systemImage: "checkmark.shield").font(.caption).foregroundStyle(.secondary)
            }

            if running {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: Double(done), total: Double(max(items.count, 1)))
                    Text(status).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                .transition(.opacity)
            }
        }
    }

    private func resultView(_ r: TransferResult) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(r.cancelled ? "Durduruldu" : "Tamamlandı",
                  systemImage: r.failures.isEmpty ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.title3.bold())
                .foregroundStyle(r.failures.isEmpty ? .green : .orange)
                .symbolEffect(.bounce, options: .nonRepeating)
            Text("\(r.done) dosya \(mode == .copy ? "kopyalandı" : "taşındı") · \(Fmt.bytes(r.bytes))")
            if r.skipped > 0 { Text("\(r.skipped) dosya atlandı (hedefte zaten vardı)").foregroundStyle(.secondary) }
            if !r.failures.isEmpty {
                Text("\(r.failures.count) dosya işlenemedi:").foregroundStyle(.orange)
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(r.failures.enumerated()), id: \.offset) { _, f in
                            Text("• \(URL(fileURLWithPath: f.path).lastPathComponent) — \(f.reason)").font(.caption)
                        }
                    }
                }
                .frame(maxHeight: 120)
            }
            if let dest {
                Button("Hedefi Finder'da Aç", systemImage: "folder") { NSWorkspace.shared.open(dest) }.buttonStyle(.glass)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(16)
    }

    private var footer: some View {
        HStack {
            if running {
                Button("Durdur", systemImage: "stop.fill") { task?.cancel() }.buttonStyle(.glass)
            }
            Spacer()
            if result != nil {
                Button("Kapat") { dismiss() }.buttonStyle(.glassProminent).keyboardShortcut(.defaultAction)
            } else {
                Button("Vazgeç") { dismiss() }.buttonStyle(.glass).disabled(running).keyboardShortcut(.cancelAction)
                Button(mode.title, systemImage: mode.icon) { start() }
                    .buttonStyle(.glassProminent)
                    .disabled(dest == nil || !enoughSpace || running)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .controlSize(.large)
    }

    private func chooseDest() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.canCreateDirectories = true
        p.prompt = "Buraya \(mode == .copy ? "Kopyala" : "Taşı")"
        p.directoryURL = dest ?? URL(fileURLWithPath: "/Volumes")
        if p.runModal() == .OK, let u = p.url {
            dest = u
            lastDest = u.path
        }
    }

    private func start() {
        guard let dest else { return }
        running = true
        done = 0
        let items = items, mode = mode, layout = layout, conflict = conflict, roots = roots
        let reporter = ProgressReporter { s in status = s }
        task = Task.detached(priority: .userInitiated) {
            let r = MediaTransfer.run(items, to: dest, mode: mode, layout: layout, conflict: conflict,
                                      roots: roots, r: reporter) { n in done = n }
            await MainActor.run {
                running = false
                result = r
                onFinished(r)
            }
        }
    }
}
