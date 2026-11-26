import Foundation

enum FileSizer {
    static let sizeKeys: Set<URLResourceKey> = [
        .isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey,
        .totalFileAllocatedSizeKey, .fileAllocatedSizeKey,
    ]

    /// Diskte kapladığı gerçek alan (klasörler için özyinelemeli).
    static func size(of url: URL, isCancelled: () -> Bool = { Task.isCancelled }) -> Int64 {
        guard let rv = try? url.resourceValues(forKeys: sizeKeys) else { return 0 }
        if rv.isSymbolicLink == true { return 0 }
        if rv.isDirectory != true {
            return Int64(rv.totalFileAllocatedSize ?? rv.fileAllocatedSize ?? 0)
        }
        guard let e = FileManager.default.enumerator(
            at: url, includingPropertiesForKeys: Array(sizeKeys), options: [],
            errorHandler: { _, _ in true }
        ) else { return 0 }

        var total: Int64 = 0
        var n = 0
        while let f = e.nextObject() as? URL {
            n += 1
            if n % 2000 == 0, isCancelled() { break }
            guard let v = try? f.resourceValues(forKeys: sizeKeys), v.isRegularFile == true else { continue }
            total += Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
        }
        return total
    }

    static func modified(_ url: URL) -> Date? {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    static func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }

    static func children(of url: URL, keys: [URLResourceKey] = []) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: keys, options: [])) ?? []
    }
}
