import SwiftUI

struct SpaceLensView: View {
    @ObservedObject var model: SpaceLensModel
    @State private var toDelete: SpaceLensModel.Entry?

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Alan Haritası", subtitle: "Klasörlerin içine dalarak neyin yer kapladığını gör.",
                       icon: "circle.hexagongrid", busy: model.isLoading) {
                HStack {
                    if model.isLoading { ProgressView().controlSize(.small) }
                    Button { withAnimation(.smooth) { model.up() } } label: { Image(systemName: "arrow.up") }
                        .disabled(model.stack.count < 2)
                    Button { model.refresh() } label: { Image(systemName: "arrow.clockwise") }
                    Menu {
                        Button("Ev Klasörü") { model.setRoot(URL(fileURLWithPath: homePath)) }
                        Button("Library") { model.setRoot(URL(fileURLWithPath: homePath + "/Library")) }
                        Button("Uygulamalar") { model.setRoot(URL(fileURLWithPath: "/Applications")) }
                        Divider()
                        Button("Klasör Seç…") { if let u = pickFolders(multiple: false).first { model.setRoot(u) } }
                    } label: { Label("Konum", systemImage: "folder") }
                        .menuStyle(.button).buttonStyle(.glass).fixedSize()
                }
            }
            breadcrumb
            List {
                ForEach(model.entries) { e in row(e) }
            }
            .listStyle(.plain)
            .glassPanel()
            .id(model.current)
            .transition(.opacity.combined(with: .scale(scale: 0.98)))
            .animation(.smooth(duration: 0.3), value: model.current)
            HStack {
                Text("\(model.entries.count) öğe").foregroundStyle(.secondary)
                Spacer()
                Text("Toplam:")
                AnimatedBytes(value: model.total, font: .callout.bold())
            }
            .font(.callout).padding(.horizontal, 18).padding(.vertical, 10)
            .glassCard(18)
            .padding(.horizontal, 16).padding(.bottom, 14)
        }
        .onAppear { if model.entries.isEmpty { model.load() } }
        .confirmationDialog("“\(toDelete?.url.lastPathComponent ?? "")” silinsin mi?",
                            isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } })) {
            Button(AppSettings.shared.permanentDelete ? "Kalıcı Olarak Sil" : "Çöpe Taşı", role: .destructive) {
                if let e = toDelete { model.remove(e) }
                toDelete = nil
            }
        } message: {
            Text("\(Fmt.bytes(toDelete?.size ?? 0)) · Bu öğeyi neyin içerdiğinden eminsen sil.")
        }
    }

    private var breadcrumb: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(Array(model.stack.enumerated()), id: \.offset) { i, u in
                    if i > 0 { Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary) }
                    Button(i == 0 ? u.path.abbreviatingHome : u.lastPathComponent) { withAnimation(.smooth) { model.jump(to: i) } }
                        .buttonStyle(.glass)
                        .tint(i == model.stack.count - 1 ? .accentColor : nil)
                        .controlSize(.small)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 22).padding(.bottom, 10)
            .animation(.smooth, value: model.stack.count)
        }
    }

    private func row(_ e: SpaceLensModel.Entry) -> some View {
        let frac = Double(e.size ?? 0) / Double(max(model.maxSize, 1))
        let share = model.total > 0 ? Double(e.size ?? 0) / Double(model.total) : 0
        return HStack(spacing: 10) {
            FileIcon(url: e.url, size: 22)
            Text(e.url.lastPathComponent).lineLimit(1).frame(minWidth: 160, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary.opacity(0.5))
                    Capsule().fill(barColor(share).gradient).frame(width: max(geo.size.width * frac, 2))
                        .shadow(color: barColor(share).opacity(0.5), radius: 3)
                        .animation(.spring(response: 0.6, dampingFraction: 0.8), value: frac)
                }
            }
            .frame(height: 8)
            Text(share > 0.005 ? String(format: "%%%.0f", share * 100) : "").font(.caption).foregroundStyle(.secondary)
                .frame(width: 40, alignment: .trailing)
            Group {
                if let s = e.size { Text(Fmt.bytes(s)) } else { ProgressView().controlSize(.mini) }
            }
            .monospacedDigit().frame(width: 80, alignment: .trailing)
            Image(systemName: "chevron.right").foregroundStyle(.secondary).opacity(e.isDir ? 1 : 0)
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { if e.isDir { withAnimation(.smooth) { model.open(e.url) } } else { Cleaner.reveal(e.url) } }
        .onTapGesture { if e.isDir { withAnimation(.smooth) { model.open(e.url) } } }
        .contextMenu {
            if e.isDir { Button("İçine Gir") { model.open(e.url) } }
            Button("Finder'da Göster") { Cleaner.reveal(e.url) }
            Divider()
            Button("Sil…", role: .destructive) { toDelete = e }
        }
    }

    private func barColor(_ share: Double) -> Color {
        share > 0.3 ? .red : share > 0.1 ? .orange : .accentColor
    }
}
