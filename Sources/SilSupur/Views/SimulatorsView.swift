import SwiftUI

// MARK: - Model

struct SimDevice: Identifiable, Hashable {
    var id: String { udid }
    let udid: String
    let name: String
    let runtime: String
    let state: String
    let isAvailable: Bool
    let dataPath: String
    let size: Int64
    let lastUsed: Date?
    var isSelected = false

    var isBooted: Bool { state == "Booted" }

    var icon: String {
        let n = name.lowercased()
        if n.contains("ipad") { return "ipad" }
        if n.contains("watch") { return "applewatch" }
        if n.contains("tv") { return "appletv" }
        if n.contains("vision") { return "visionpro" }
        return "iphone"
    }

    var risk: RiskLevel {
        if !isAvailable { return .safe }
        if isBooted { return .risky }
        return .caution
    }

    var impact: String {
        if !isAvailable { return "Bu simülatörün iOS sürümü artık kurulu değil, zaten açılamıyor. Güvenle silinebilir." }
        if isBooted { return "Simülatör şu an açık. Silersen içindeki uygulamalar ve veriler gider; önce kapat." }
        return "Simülatöre kurduğun uygulamalar ve verileri silinir. Xcode'dan aynı cihazı birkaç saniyede yeniden oluşturabilirsin."
    }
}

struct SimRuntimeInfo: Identifiable, Hashable {
    var id: String { identifier }
    let identifier: String
    let name: String
    let runtimeID: String
    let size: Int64
    let deletable: Bool
    var deviceCount: Int = 0
}

@MainActor
final class SimulatorModel: ObservableObject {
    @Published var devices: [SimDevice] = []
    @Published var runtimes: [SimRuntimeInfo] = []
    @Published var isLoading = false
    @Published var hasLoaded = false
    @Published var xcodeMissing = false
    @Published var message: String?
    @Published var busy = false

    var selected: [SimDevice] { devices.filter(\.isSelected) }
    var devicesSize: Int64 { devices.reduce(0) { $0 + $1.size } }
    var runtimesSize: Int64 { runtimes.reduce(0) { $0 + $1.size } }

    nonisolated static func pretty(_ runtimeKey: String) -> String {
        let last = runtimeKey.components(separatedBy: ".").last ?? runtimeKey // iOS-27-0
        var parts = last.split(separator: "-").map(String.init)
        guard !parts.isEmpty else { return last }
        let os = parts.removeFirst()
        return parts.isEmpty ? os : "\(os) \(parts.joined(separator: "."))"
    }

    func load() {
        isLoading = true
        Task.detached(priority: .userInitiated) { [weak self] in
            let dev = Tools.exec("/usr/bin/xcrun", ["simctl", "list", "devices", "--json"])
            let rt = Tools.exec("/usr/bin/xcrun", ["simctl", "runtime", "list", "-j"])
            var devices: [SimDevice] = []
            var runtimes: [SimRuntimeInfo] = []
            let iso = ISO8601DateFormatter()
            if dev.code == 0, let json = try? JSONSerialization.jsonObject(with: Data(dev.out.utf8)) as? [String: Any],
               let map = json["devices"] as? [String: [[String: Any]]] {
                for (key, list) in map {
                    for d in list {
                        let path = d["dataPath"] as? String ?? ""
                        var size = (d["dataPathSize"] as? NSNumber)?.int64Value ?? 0
                        if size == 0, !path.isEmpty { size = FileSizer.size(of: URL(fileURLWithPath: path)) }
                        devices.append(SimDevice(
                            udid: d["udid"] as? String ?? UUID().uuidString, name: d["name"] as? String ?? "?",
                            runtime: SimulatorModel.pretty(key), state: d["state"] as? String ?? "",
                            isAvailable: d["isAvailable"] as? Bool ?? true, dataPath: path, size: size,
                            lastUsed: (d["lastUsedAt"] as? String).flatMap { iso.date(from: $0) }))
                    }
                }
            }
            if rt.code == 0, let json = try? JSONSerialization.jsonObject(with: Data(rt.out.utf8)) as? [String: [String: Any]] {
                for (_, r) in json {
                    let rid = r["runtimeIdentifier"] as? String ?? ""
                    let platform = (r["platformIdentifier"] as? String ?? "").contains("watch") ? "watchOS"
                        : (r["platformIdentifier"] as? String ?? "").contains("appletv") ? "tvOS"
                        : (r["platformIdentifier"] as? String ?? "").contains("xr") ? "visionOS" : "iOS"
                    runtimes.append(SimRuntimeInfo(
                        identifier: r["identifier"] as? String ?? UUID().uuidString,
                        name: "\(platform) \(r["version"] as? String ?? "") (\(r["build"] as? String ?? ""))",
                        runtimeID: rid, size: (r["sizeBytes"] as? NSNumber)?.int64Value ?? 0,
                        deletable: r["deletable"] as? Bool ?? false))
                }
            }
            for i in runtimes.indices {
                let pretty = SimulatorModel.pretty(runtimes[i].runtimeID)
                runtimes[i].deviceCount = devices.filter { $0.runtime == pretty }.count
            }
            let missing = dev.code != 0
            await MainActor.run {
                guard let self else { return }
                withAnimation(.smooth) {
                    self.devices = devices.sorted { $0.size > $1.size }
                    self.runtimes = runtimes.sorted { $0.size > $1.size }
                    self.xcodeMissing = missing
                    self.isLoading = false
                    self.hasLoaded = true
                }
            }
        }
    }

    func toggle(_ id: String) {
        if let i = devices.firstIndex(where: { $0.id == id }) { devices[i].isSelected.toggle() }
    }

    func selectAll(where pred: (SimDevice) -> Bool) {
        for i in devices.indices { devices[i].isSelected = pred(devices[i]) }
    }

    private func run(_ args: [String], log: [HistoryEntry], success: String) {
        busy = true
        Task.detached { [weak self] in
            let r = Tools.exec("/usr/bin/xcrun", ["simctl"] + args)
            if r.code == 0 { HistoryLog.append(log) }
            await MainActor.run {
                guard let self else { return }
                self.busy = false
                self.message = r.code == 0 ? success : "Hata: " + (r.err.isEmpty ? r.out : r.err).trimmingCharacters(in: .whitespacesAndNewlines)
                self.load()
            }
        }
    }

    func delete(_ ds: [SimDevice]) {
        guard !ds.isEmpty else { return }
        let size = ds.reduce(0) { $0 + $1.size }
        run(["delete"] + ds.map(\.udid),
            log: ds.map { HistoryEntry(date: Date(), mode: "Kalıcı", size: $0.size, path: "\($0.name) · \($0.runtime)", category: "Simülatör") },
            success: "\(ds.count) simülatör silindi · \(Fmt.bytes(size)) açıldı")
    }

    func erase(_ d: SimDevice) {
        run(["erase", d.udid],
            log: [HistoryEntry(date: Date(), mode: "Kalıcı", size: d.size, path: "\(d.name) sıfırlandı", category: "Simülatör")],
            success: "\(d.name) sıfırlandı (fabrika ayarları)")
    }

    func deleteUnavailable() {
        let ds = devices.filter { !$0.isAvailable }
        run(["delete", "unavailable"],
            log: ds.map { HistoryEntry(date: Date(), mode: "Kalıcı", size: $0.size, path: "\($0.name) · \($0.runtime)", category: "Simülatör") },
            success: ds.isEmpty ? "Kullanılamayan simülatör yoktu" : "\(ds.count) kullanılamayan simülatör silindi")
    }

    func deleteRuntime(_ r: SimRuntimeInfo) {
        run(["runtime", "delete", r.identifier],
            log: [HistoryEntry(date: Date(), mode: "Kalıcı", size: r.size, path: r.name, category: "Simülatör sürümü")],
            success: "\(r.name) silindi · \(Fmt.bytes(r.size)) açıldı")
    }
}

// MARK: - Görünüm

struct SimulatorsView: View {
    @ObservedObject var model: SimulatorModel
    @State private var confirmDelete = false
    @State private var runtimeToDelete: SimRuntimeInfo?
    @State private var deviceToErase: SimDevice?

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Simülatörler", subtitle: "Xcode simülatörleri ve indirilen iOS sürümleri. Silme işini Xcode'un kendi aracı (simctl) yapar.",
                       icon: "iphone.gen3", busy: model.isLoading || model.busy) {
                HStack {
                    if model.isLoading || model.busy { ProgressView().controlSize(.small) }
                    Button("Yenile", systemImage: "arrow.clockwise") { model.load() }.buttonStyle(.glassProminent)
                }
            }
            if model.hasLoaded && !model.xcodeMissing { summary }
            if let m = model.message {
                HStack {
                    Image(systemName: m.hasPrefix("Hata") ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(m.hasPrefix("Hata") ? .orange : .green)
                    Text(m).font(.callout).textSelection(.enabled)
                    Spacer()
                    Button { withAnimation { model.message = nil } } label: { Image(systemName: "xmark") }.buttonStyle(.glass)
                }
                .padding(12).glassCard(16).padding(.horizontal, 16).padding(.bottom, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
            content
            if model.hasLoaded && !model.devices.isEmpty { bottomBar }
        }
        .onAppear { if !model.hasLoaded { model.load() } }
        .animation(.smooth, value: model.message)
        .confirmationDialog("\(model.selected.count) simülatör silinsin mi?", isPresented: $confirmDelete) {
            Button("Sil", role: .destructive) { model.delete(model.selected) }
        } message: {
            Text("İçlerindeki uygulamalar ve veriler kalıcı olarak silinir. Simülatörü Xcode'dan yeniden oluşturabilirsin.")
        }
        .confirmationDialog("\(runtimeToDelete?.name ?? "") silinsin mi?",
                            isPresented: Binding(get: { runtimeToDelete != nil }, set: { if !$0 { runtimeToDelete = nil } })) {
            Button("Sil (\(Fmt.bytes(runtimeToDelete?.size ?? 0)))", role: .destructive) {
                if let r = runtimeToDelete { model.deleteRuntime(r) }
            }
        } message: {
            Text("Bu iOS sürümünü kullanan simülatörler açılmaz. Gerekirse Xcode › Ayarlar › Components'tan yeniden indirebilirsin.")
        }
        .confirmationDialog("\(deviceToErase?.name ?? "") sıfırlansın mı?",
                            isPresented: Binding(get: { deviceToErase != nil }, set: { if !$0 { deviceToErase = nil } })) {
            Button("Sıfırla", role: .destructive) { if let d = deviceToErase { model.erase(d) } }
        } message: {
            Text("Simülatör silinmez, fabrika ayarlarına döner: içindeki uygulamalar ve veriler gider.")
        }
    }

    private var summary: some View {
        HStack(spacing: 10) {
            stat("Simülatör cihazları", model.devicesSize, "\(model.devices.count) cihaz", "iphone")
            stat("iOS sürümleri", model.runtimesSize, "\(model.runtimes.count) sürüm", "square.stack.3d.up")
            let unavailable = model.devices.filter { !$0.isAvailable }
            if !unavailable.isEmpty {
                stat("Kullanılamayan", unavailable.reduce(0) { $0 + $1.size }, "\(unavailable.count) cihaz", "exclamationmark.triangle")
            }
            Spacer()
        }
        .padding(.horizontal, 20).padding(.bottom, 10)
    }

    private func stat(_ title: String, _ size: Int64, _ sub: String, _ icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 4) {
                    AnimatedBytes(value: size, font: .headline)
                    Text(sub).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .glassCard(14)
    }

    @ViewBuilder private var content: some View {
        if model.xcodeMissing {
            EmptyState(icon: "hammer", title: "Xcode bulunamadı", message: "Simülatörleri yönetmek için Xcode ve komut satırı araçları gerekli.")
        } else if !model.hasLoaded {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.devices.isEmpty && model.runtimes.isEmpty {
            EmptyState(icon: "sparkles", title: "Simülatör yok", message: "Bu Mac'te kurulu simülatör ya da iOS sürümü bulunamadı.")
        } else {
            List {
                Section {
                    ForEach(model.devices) { d in deviceRow(d) }
                } header: { header("Simülatör Cihazları", "iphone", model.devicesSize) }
                Section {
                    ForEach(model.runtimes) { r in runtimeRow(r) }
                } header: { header("iOS / watchOS Sürümleri (Runtime)", "square.stack.3d.up.fill", model.runtimesSize) }
            }
            .listStyle(.plain)
            .glassPanel()
        }
    }

    private func header(_ t: String, _ icon: String, _ size: Int64) -> some View {
        HStack {
            Image(systemName: icon).foregroundStyle(.tint)
            Text(t).font(.headline)
            Spacer()
            AnimatedBytes(value: size, font: .headline)
        }
        .padding(.vertical, 6)
    }

    private func deviceRow(_ d: SimDevice) -> some View {
        HStack(spacing: 12) {
            CheckBox(isOn: d.isSelected) { model.toggle(d.id) }
            Image(systemName: d.icon).font(.title2).foregroundStyle(d.isAvailable ? Color.accentColor : .secondary)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(d.name).lineLimit(1)
                    stateBadge(d)
                }
                Text(d.runtime).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(d.lastUsed.map { "Son kullanım \(Fmt.ago($0))" } ?? "Hiç açılmamış").font(.caption).foregroundStyle(.secondary)
            RiskBadge(risk: d.risk, impact: d.impact).frame(width: 96, alignment: .leading)
            Text(Fmt.bytes(d.size)).monospacedDigit().frame(width: 80, alignment: .trailing)
            Menu {
                Button("Sıfırla (verileri sil)") { deviceToErase = d }.disabled(d.isBooted || !d.isAvailable)
                Button("Sil") { model.selectAll { $0.id == d.id }; confirmDelete = true }
                Divider()
                Button("Finder'da Göster") { Cleaner.reveal(URL(fileURLWithPath: d.dataPath).deletingLastPathComponent()) }
            } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.button).buttonStyle(.plain).fixedSize()
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture { model.toggle(d.id) }
    }

    @ViewBuilder private func stateBadge(_ d: SimDevice) -> some View {
        let (text, color): (String, Color) = !d.isAvailable ? ("Kullanılamaz", .orange) : d.isBooted ? ("Açık", .green) : ("Kapalı", .secondary)
        Text(text).font(.caption2.weight(.semibold))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .glassEffect(.regular.tint(color.opacity(0.25)), in: .capsule)
    }

    private func runtimeRow(_ r: SimRuntimeInfo) -> some View {
        let risk: RiskLevel = r.deviceCount == 0 ? .safe : .caution
        let impact = r.deviceCount == 0
            ? "Hiçbir simülatör bu sürümü kullanmıyor. Silersen \(Fmt.bytes(r.size)) açılır; lazım olursa Xcode'dan yeniden indirilir."
            : "\(r.deviceCount) simülatör bu sürümü kullanıyor; silersen açılmazlar. Xcode › Ayarlar › Components'tan yeniden indirebilirsin (birkaç GB)."
        return HStack(spacing: 12) {
            Image(systemName: "square.stack.3d.up.fill").font(.title3).foregroundStyle(.tint).frame(width: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(r.name)
                Text(r.deviceCount == 0 ? "Kullanan simülatör yok" : "\(r.deviceCount) simülatör kullanıyor")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            RiskBadge(risk: risk, impact: impact).frame(width: 96, alignment: .leading)
            Text(Fmt.bytes(r.size)).monospacedDigit().frame(width: 80, alignment: .trailing)
            Button("Sil", systemImage: "trash") { runtimeToDelete = r }
                .buttonStyle(.glass).controlSize(.small).disabled(!r.deletable || model.busy)
        }
        .padding(.vertical, 4)
    }

    private var bottomBar: some View {
        let sel = model.selected
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text("\(sel.count) simülatör seçili").font(.caption).foregroundStyle(.secondary)
                AnimatedBytes(value: sel.reduce(0) { $0 + $1.size }, font: .title3.bold())
            }
            Spacer()
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Menu {
                        Button("Kullanılamayanlar") { model.selectAll { !$0.isAvailable } }
                        Button("60+ gündür açılmayanlar") {
                            let limit = Date().addingTimeInterval(-60 * 86400)
                            model.selectAll { !$0.isBooted && ($0.lastUsed ?? .distantPast) < limit }
                        }
                        Divider()
                        Button("Seçimi temizle") { model.selectAll { _ in false } }
                    } label: { Label("Seç", systemImage: "checklist") }
                        .menuStyle(.button).buttonStyle(.glass).fixedSize()
                    Button("Kullanılamayanları Sil", systemImage: "wand.and.stars") { model.deleteUnavailable() }
                        .buttonStyle(.glass).disabled(model.busy || !model.devices.contains { !$0.isAvailable })
                    Button(role: .destructive) { confirmDelete = true } label: {
                        Label("Seçilenleri Sil", systemImage: "trash")
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(sel.isEmpty || model.busy || sel.contains(where: \.isBooted))
                }
            }
        }
        .controlSize(.large)
        .padding(.horizontal, 16).padding(.vertical, 10)
        .glassCard(24)
        .padding(.horizontal, 16).padding(.bottom, 14)
    }
}
