import AppKit
import SwiftUI

struct RiskDot: View {
    let risk: RiskLevel
    var body: some View {
        Circle().fill(risk.color.gradient).frame(width: 10, height: 10)
            .shadow(color: risk.color.opacity(0.6), radius: 3)
            .help("\(risk.title): \(risk.explanation)")
    }
}

struct RiskBadge: View {
    let risk: RiskLevel
    var impact: String = ""

    var body: some View {
        HStack(spacing: 4) {
            RiskDot(risk: risk)
            Text(risk.title).font(.caption.weight(.semibold))
            if !impact.isEmpty && risk != .safe {
                Image(systemName: "info.circle").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 3)
        .glassEffect(.regular.tint(risk.color.opacity(0.25)), in: .capsule)
        .hoverPopover {
            ImpactBubble(risk: risk, title: "Silersen ne olur?", text: impact.isEmpty ? risk.explanation : impact)
        }
    }
}

/// Risk baloncuğunun içeriği.
struct ImpactBubble: View {
    let risk: RiskLevel
    let title: String
    let text: String
    var rows: [(String, Int64, String)] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: risk.symbol).foregroundStyle(risk.color)
                Text(title).font(.headline)
            }
            if !text.isEmpty {
                Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            if !rows.isEmpty {
                Divider()
                ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(r.0).font(.callout.weight(.semibold)).lineLimit(1)
                            Spacer(minLength: 12)
                            Text(Fmt.bytes(r.1)).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        if !r.2.isEmpty {
                            Text(r.2).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 340, alignment: .leading)
    }
}

/// Fareyle bir süre üzerinde durunca açılan baloncuk (popover).
struct HoverPopover<P: View>: ViewModifier {
    @ViewBuilder let popover: () -> P
    @State private var shown = false
    @State private var pending: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .onHover { inside in
                pending?.cancel()
                if inside {
                    pending = Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(450))
                        if !Task.isCancelled { shown = true }
                    }
                } else {
                    shown = false
                }
            }
            .popover(isPresented: $shown, arrowEdge: .bottom) { popover() }
    }
}

extension View {
    func hoverPopover<P: View>(@ViewBuilder _ content: @escaping () -> P) -> some View {
        modifier(HoverPopover(popover: content))
    }
}

/// Üç durumlu onay kutusu.
struct CheckBox: View {
    enum Mark { case on, off, mixed }
    let state: Mark
    let action: () -> Void

    init(isOn: Bool, action: @escaping () -> Void) { state = isOn ? .on : .off; self.action = action }
    init(state: Mark, action: @escaping () -> Void) { self.state = state; self.action = action }

    var body: some View {
        Button(action: action) {
            Image(systemName: state == .on ? "checkmark.circle.fill" : state == .mixed ? "minus.circle.fill" : "circle")
                .font(.system(size: 17))
                .foregroundStyle(state == .off ? Color.secondary : Color.accentColor)
                .contentTransition(.symbolEffect(.replace))
                .animation(.snappy(duration: 0.2), value: state)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(state == .on ? "Seçildi" : "Seçilmedi")
    }
}

struct FileIcon: View {
    let url: URL
    var size: CGFloat = 20
    var body: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
            .resizable().interpolation(.high).frame(width: size, height: size)
    }
}

struct PageHeader<Trailing: View>: View {
    let title: String
    let subtitle: String
    let icon: String
    var busy: Bool = false
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.tint)
                .symbolEffect(.pulse, isActive: busy)
                .symbolEffect(.bounce, value: icon)
                .frame(width: 48, height: 48)
                .glassEffect(.regular.tint(Color.accentColor.opacity(0.18)), in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title2.bold())
                if !subtitle.isEmpty {
                    Text(subtitle).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer()
            trailing
        }
        .padding(.horizontal, 22).padding(.vertical, 14)
    }
}

struct RiskSummaryChip: View {
    let risk: RiskLevel
    let size: Int64
    let count: Int
    let isOn: Bool
    /// Baloncukta gösterilecek: (kategori/uygulama, boyut, etki)
    var details: [(String, Int64, String)] = []
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: risk.symbol).foregroundStyle(risk.color)
                    .symbolEffect(.bounce, value: isOn)
                VStack(alignment: .leading, spacing: 0) {
                    Text(risk.title).font(.caption).foregroundStyle(.secondary)
                    AnimatedBytes(value: size, font: .headline)
                }
                Text("\(count)").font(.caption2.weight(.semibold)).monospacedDigit()
                    .contentTransition(.numericText(value: Double(count)))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.primary.opacity(0.08), in: Capsule())
            }
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 12).padding(.vertical, 7)
            .opacity(isOn ? 1 : 0.5)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(risk.color.opacity(isOn ? 0.28 : 0.04)).interactive(), in: .rect(cornerRadius: 14))
        .animation(.smooth(duration: 0.25), value: isOn)
        .hoverPopover {
            ImpactBubble(risk: risk, title: "\(risk.title): neler etkilenir?",
                         text: count == 0 ? "Bu seviyede öğe yok." : risk.explanation + " Tıklayarak filtreleyebilirsin.",
                         rows: details)
        }
    }
}

struct EmptyState: View {
    let icon: String
    let title: String
    let message: String
    var buttonTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 44, weight: .medium))
                .foregroundStyle(.tint)
                .symbolEffect(.breathe)
                .frame(width: 104, height: 104)
                .glassEffect(.regular.tint(Color.accentColor.opacity(0.15)), in: .circle)
                .appear()
            Text(title).font(.title3.weight(.semibold)).appear(delay: 0.05)
            Text(message).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 440)
                .appear(delay: 0.1)
            if let buttonTitle, let action {
                Button(action: action) {
                    Label(buttonTitle, systemImage: "magnifyingglass").padding(.horizontal, 8)
                }
                .buttonStyle(.glassProminent).controlSize(.large)
                .appear(delay: 0.15)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}

struct ResultBanner: View {
    let result: CleanResult
    var onDismiss: () -> Void
    @State private var showFailures = false
    @State private var trashEmptied = false

    var body: some View {
        let ok = result.failures.isEmpty
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(ok ? .green : .orange)
                    .symbolEffect(.bounce, options: .nonRepeating)
                Text(trashEmptied
                     ? "Çöp kutusu boşaltıldı · \(Fmt.bytes(result.freed)) alan açıldı"
                     : "\(result.count) öğe \(result.permanent ? "kalıcı olarak silindi" : "çöp kutusuna taşındı") · \(Fmt.bytes(result.freed))")
                    .font(.callout.weight(.semibold))
                    .contentTransition(.opacity)
                if !result.permanent && result.count > 0 && !trashEmptied {
                    Text("Alanı geri kazanmak için çöpü boşalt.").font(.caption).foregroundStyle(.secondary)
                    Button("Çöpü Boşalt") { TrashHelper.confirmAndEmpty() }.buttonStyle(.glass).controlSize(.small)
                }
                Spacer()
                if !ok {
                    Button("\(result.failures.count) hata") { withAnimation(.smooth) { showFailures.toggle() } }
                        .buttonStyle(.glass).controlSize(.small)
                }
                Button { withAnimation(.smooth) { onDismiss() } } label: { Image(systemName: "xmark") }
                    .buttonStyle(.glass).controlSize(.small)
            }
            if showFailures {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(result.failures.enumerated()), id: \.offset) { _, f in
                            Text("• \(f.path.abbreviatingHome) — \(f.reason)").font(.caption).textSelection(.enabled)
                        }
                    }
                }
                .frame(maxHeight: 100)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(12)
        .glassCard(18, tint: (ok ? Color.green : Color.orange).opacity(0.18))
        .padding(.horizontal, 16).padding(.bottom, 8)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        // Çöp nereden boşaltılırsa boşaltılsın (bu banner, Genel Bakış, menü çubuğu) uyarıyı güncelle ve kapat.
        .onReceive(NotificationCenter.default.publisher(for: .trashEmptied)) { _ in
            guard !result.permanent, !trashEmptied else { return }
            withAnimation(.smooth) { trashEmptied = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { withAnimation(.smooth) { onDismiss() } }
        }
    }
}

enum TrashHelper {
    @MainActor
    static func confirmAndEmpty() {
        let a = NSAlert()
        a.messageText = "Çöp kutusu boşaltılsın mı?"
        a.informativeText = "Çöp kutusundaki her şey kalıcı olarak silinir. Bu işlem geri alınamaz."
        a.alertStyle = .warning
        a.addButton(withTitle: "Boşalt")
        a.addButton(withTitle: "Vazgeç")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        if let err = Cleaner.emptyTrash() {
            let e = NSAlert()
            e.messageText = "Çöp boşaltılamadı"
            e.informativeText = err
            e.runModal()
            return
        }
        NotificationCenter.default.post(name: .trashEmptied, object: nil)
    }
}

extension Notification.Name {
    static let trashEmptied = Notification.Name("SilSupurTrashEmptied")
}

@MainActor
func pickFolders(multiple: Bool = true) -> [URL] {
    let p = NSOpenPanel()
    p.canChooseDirectories = true
    p.canChooseFiles = false
    p.allowsMultipleSelection = multiple
    p.directoryURL = URL(fileURLWithPath: homePath)
    p.prompt = "Seç"
    return p.runModal() == .OK ? p.urls : []
}

/// Klasör kökleri için küçük düzenlenebilir cam etiketler.
struct FolderChips: View {
    let title: String
    @Binding var paths: [String]

    var body: some View {
        HStack(spacing: 8) {
            if !title.isEmpty { Text(title).font(.caption).foregroundStyle(.secondary) }
            ScrollView(.horizontal, showsIndicators: false) {
                GlassEffectContainer(spacing: 6) {
                    HStack(spacing: 6) {
                        ForEach(paths, id: \.self) { p in
                            HStack(spacing: 5) {
                                Image(systemName: "folder.fill").font(.caption2).foregroundStyle(.tint)
                                Text(p.abbreviatingHome).font(.caption)
                                Button {
                                    withAnimation(.smooth) { paths.removeAll { $0 == p } }
                                } label: {
                                    Image(systemName: "xmark.circle.fill").font(.caption2)
                                }
                                .buttonStyle(.plain).foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .glassEffect(.regular, in: .capsule)
                            .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .padding(2)
                }
            }
            Button {
                let new = pickFolders().map(\.path).filter { !paths.contains($0) }
                withAnimation(.smooth) { paths.append(contentsOf: new) }
            } label: { Label("Klasör Ekle", systemImage: "plus") }
                .buttonStyle(.glass).controlSize(.small)
        }
    }
}

/// Sağ tık menüsü: dosyanın kendisini ya da üst klasörlerinden birini kalıcı olarak hariç tut.
/// Üst klasörler yukarıdan aşağı sıralanır; böylece derin bir oyun dosyasından oyunun ana klasörüne kolayca ulaşılır.
struct ExcludeMenu: View {
    let path: String
    let onExclude: (String) -> Void

    var body: some View {
        Menu("Hep Hariç Tut") {
            Button("Sadece bu: \(URL(fileURLWithPath: path).lastPathComponent)") { onExclude(path) }
            let parents = Self.ancestors(of: path)
            if !parents.isEmpty {
                Section("Klasörün tamamını") {
                    ForEach(parents, id: \.self) { p in
                        Button(p.abbreviatingHome) { onExclude(p) }
                    }
                }
            }
        }
    }

    static func ancestors(of path: String) -> [String] {
        var out: [String] = []
        var u = URL(fileURLWithPath: path).deletingLastPathComponent()
        while true {
            let p = u.path
            if p == homePath || p == "/" || p.count <= 1 || Cleaner.protectedPaths.contains(p) { break }
            out.append(p)
            u = u.deletingLastPathComponent()
        }
        return Array(out.reversed().prefix(8))
    }
}
