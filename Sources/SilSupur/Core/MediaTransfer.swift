import CryptoKit
import Foundation

enum TransferMode: String, CaseIterable, Identifiable {
    case copy, move
    var id: String { rawValue }
    var title: String { self == .copy ? "Kopyala" : "Taşı" }
    var icon: String { self == .copy ? "doc.on.doc" : "folder.badge.plus" }
}

enum TransferLayout: String, CaseIterable, Identifiable {
    case flat, keepStructure, byDate
    var id: String { rawValue }
    var title: String {
        switch self {
        case .flat: return "Hepsi tek klasöre"
        case .keepStructure: return "Klasör yapısını koru"
        case .byDate: return "Yıl / Ay klasörlerine ayır"
        }
    }
    var example: String {
        switch self {
        case .flat: return "Hedef/IMG_001.jpg"
        case .keepStructure: return "Hedef/Pictures/Tatil/IMG_001.jpg"
        case .byDate: return "Hedef/2025/05 Mayıs/IMG_001.jpg"
        }
    }
}

enum ConflictPolicy: String, CaseIterable, Identifiable {
    case rename, skip, replace
    var id: String { rawValue }
    var title: String {
        switch self {
        case .rename: return "Yeniden adlandır: “ad (1).jpg”"
        case .skip: return "Atla"
        case .replace: return "Üzerine yaz"
        }
    }
}

struct TransferResult {
    var done = 0
    var bytes: Int64 = 0
    var skipped = 0
    var movedIDs: Set<String> = []
    var failures: [(path: String, reason: String)] = []
    var cancelled = false
}

enum MediaTransfer {
    static let fm = FileManager.default

    private static let monthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "MM LLLL"
        return f
    }()

    static func volumeID(_ url: URL) -> String? {
        (try? url.resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier.map { "\($0)" }
    }

    static func freeSpace(at url: URL) -> Int64 {
        let v = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        return v?.volumeAvailableCapacityForImportantUsage ?? Int64(v?.volumeAvailableCapacity ?? 0)
    }

    /// Bu işlem için hedefte gereken yer (aynı diskte taşıma yer kaplamaz).
    static func requiredSpace(_ items: [CleanItem], to dest: URL, mode: TransferMode) -> Int64 {
        let destVol = volumeID(dest)
        return items.reduce(0) { acc, i in
            if mode == .move, volumeID(i.url) == destVol { return acc }
            return acc + i.size
        }
    }

    static func target(for item: CleanItem, dest: URL, layout: TransferLayout, roots: [String]) -> URL {
        switch layout {
        case .flat:
            return dest.appendingPathComponent(item.url.lastPathComponent)
        case .byDate:
            let d = item.modified ?? Date()
            let year = String(Calendar.current.component(.year, from: d))
            return dest.appendingPathComponent(year)
                .appendingPathComponent(monthFormatter.string(from: d).capitalized)
                .appendingPathComponent(item.url.lastPathComponent)
        case .keepStructure:
            // Hangi taranan köke aitse, o kökün adından itibaren yapıyı koru: Pictures/Tatil/x.jpg
            let p = item.url.path
            let root = roots.filter { p.hasPrefix($0 + "/") }.max { $0.count < $1.count }
            let base = root.map { URL(fileURLWithPath: $0).deletingLastPathComponent().path } ?? homePath
            var rel = String(p.dropFirst(base.count))
            if rel.hasPrefix("/") { rel.removeFirst() }
            return dest.appendingPathComponent(rel)
        }
    }

    static func uniqueURL(_ url: URL) -> URL {
        guard fm.fileExists(atPath: url.path) else { return url }
        let ext = url.pathExtension
        let stem = url.deletingPathExtension().lastPathComponent
        let dir = url.deletingLastPathComponent()
        for i in 1...9999 {
            let name = ext.isEmpty ? "\(stem) (\(i))" : "\(stem) (\(i)).\(ext)"
            let u = dir.appendingPathComponent(name)
            if !fm.fileExists(atPath: u.path) { return u }
        }
        return url
    }

    /// Kopyanın kaynakla aynı olduğunu doğrular: boyut + baştaki/sondaki 1 MB'ın özeti.
    static func verify(_ a: URL, _ b: URL) -> Bool {
        let sa = (try? fm.attributesOfItem(atPath: a.path)[.size] as? NSNumber)?.int64Value
        let sb = (try? fm.attributesOfItem(atPath: b.path)[.size] as? NSNumber)?.int64Value
        guard let sa, sa == sb else { return false }
        func edges(_ u: URL) -> String? {
            guard let h = try? FileHandle(forReadingFrom: u) else { return nil }
            defer { try? h.close() }
            var d = (try? h.read(upToCount: 1 << 20)) ?? Data()
            if sa > 2 << 20 {
                try? h.seek(toOffset: UInt64(sa - (1 << 20)))
                d.append((try? h.read(upToCount: 1 << 20)) ?? Data())
            }
            return DuplicateScanner.hashData(d)
        }
        return edges(a) == edges(b)
    }

    static func run(_ items: [CleanItem], to dest: URL, mode: TransferMode, layout: TransferLayout,
                    conflict: ConflictPolicy, roots: [String], r: ProgressReporter,
                    progress: @escaping (Int) -> Void = { _ in }) -> TransferResult {
        var res = TransferResult()
        var log: [HistoryEntry] = []
        let destVol = volumeID(dest)
        let total = items.count

        for (i, item) in items.enumerated() {
            if r.isCancelled { res.cancelled = true; break }
            r.report("\(mode.title): \(i + 1)/\(total) · \(item.name)", force: true)
            DispatchQueue.main.async { progress(i + 1) }
            var to = target(for: item, dest: dest, layout: layout, roots: roots)
            if to.standardizedFileURL.path == item.url.standardizedFileURL.path { res.skipped += 1; continue }
            do {
                try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fm.fileExists(atPath: to.path) {
                    switch conflict {
                    case .skip: res.skipped += 1; continue
                    case .rename: to = uniqueURL(to)
                    case .replace: try fm.trashItem(at: to, resultingItemURL: nil) // üzerine yazılan dosya çöpe gider
                    }
                }
                let sameVolume = volumeID(item.url) == destVol
                if mode == .move && sameVolume {
                    // Aynı diskte taşıma: anlık ve atomik yeniden adlandırma.
                    try fm.moveItem(at: item.url, to: to)
                } else {
                    try fm.copyItem(at: item.url, to: to)
                    guard verify(item.url, to) else {
                        try? fm.removeItem(at: to)
                        res.failures.append((item.url.path, "Kopya doğrulanamadı, kaynak yerinde bırakıldı"))
                        continue
                    }
                    if mode == .move { try fm.removeItem(at: item.url) }
                }
                res.done += 1
                res.bytes += item.size
                if mode == .move { res.movedIDs.insert(item.id) }
                let freedHere = mode == .move && !sameVolume
                log.append(HistoryEntry(date: Date(), mode: mode == .copy ? "Kopyalandı" : (freedHere ? "Taşındı (başka disk)" : "Taşındı"),
                                        size: freedHere ? item.size : 0, path: item.url.path + " → " + to.path,
                                        category: "Medya"))
            } catch {
                res.failures.append((item.url.path, Cleaner.friendly(error)))
            }
        }
        HistoryLog.append(log)
        return res
    }
}

extension DuplicateScanner {
    static func hashData(_ d: Data) -> String {
        SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined()
    }

    /// Medya ekranları için: verilen dosyalar arasındaki birebir kopyaları bulur.
    /// Dönen sözlük: dosya yolu → kopya grubu kimliği (yalnızca 2+ üyeli gruplar).
    static func duplicateGroups(_ files: [(path: String, size: Int64)], r: ProgressReporter) -> [String: String] {
        var out: [String: String] = [:]
        let bySize = Dictionary(grouping: files, by: \.size).filter { $0.value.count > 1 }
        var done = 0
        let total = bySize.values.reduce(0) { $0 + $1.count }
        for (_, same) in bySize {
            if r.isCancelled { return out }
            var byPartial: [String: [String]] = [:]
            for f in same {
                done += 1
                r.report("Kopyalar kontrol ediliyor \(done)/\(total)")
                if let h = hash(URL(fileURLWithPath: f.path), limit: 64 * 1024) { byPartial[h, default: []].append(f.path) }
            }
            for (_, paths) in byPartial where paths.count > 1 {
                var byFull: [String: [String]] = [:]
                for p in paths {
                    if let h = hash(URL(fileURLWithPath: p), limit: nil) { byFull[h, default: []].append(p) }
                }
                for (h, ps) in byFull where ps.count > 1 { for p in ps { out[p] = h } }
            }
        }
        return out
    }
}
