import Foundation

/// Kendi temizliğini yapan komut satırı araçları (brew, npm, docker…).
struct ToolCommand: Identifiable {
    var id: String { command }
    let title: String
    let detail: String
    let command: String
    let binary: String
    let risk: RiskLevel
}

enum Tools {
    static let commands: [ToolCommand] = [
        .init(title: "Homebrew temizliği", detail: "Eski sürümleri ve indirme önbelleğini siler.",
              command: "brew cleanup --prune=all -s", binary: "brew", risk: .safe),
        .init(title: "Homebrew: kullanılmayan bağımlılıklar", detail: "Artık hiçbir paketin ihtiyaç duymadığı bağımlılıkları kaldırır.",
              command: "brew autoremove", binary: "brew", risk: .caution),
        .init(title: "npm önbelleği", detail: "~/.npm önbelleğini boşaltır.",
              command: "npm cache clean --force", binary: "npm", risk: .safe),
        .init(title: "Yarn önbelleği", detail: "Yarn paket önbelleğini temizler.",
              command: "yarn cache clean", binary: "yarn", risk: .safe),
        .init(title: "pnpm deposu", detail: "Hiçbir projenin kullanmadığı paketleri depodan siler.",
              command: "pnpm store prune", binary: "pnpm", risk: .safe),
        .init(title: "pip önbelleği", detail: "Python paket indirme önbelleği.",
              command: "pip3 cache purge", binary: "pip3", risk: .safe),
        .init(title: "Kullanılamayan simülatörler", detail: "Artık kurulu olmayan iOS sürümlerine ait simülatörleri siler.",
              command: "xcrun simctl delete unavailable", binary: "xcrun", risk: .safe),
        .init(title: "Quick Look önbelleği", detail: "Önizleme küçük resim önbelleğini sıfırlar.",
              command: "qlmanage -r cache", binary: "qlmanage", risk: .safe),
        .init(title: "Docker: durdurulmuş / sahipsiz öğeler", detail: "Durmuş konteynerler, etiketsiz imajlar, kullanılmayan ağlar ve derleme önbelleği.",
              command: "docker system prune -f", binary: "docker", risk: .caution),
        .init(title: "Docker: HER ŞEY (volume dahil)", detail: "Kullanılmayan TÜM imajlar ve volume'lar. Veritabanı verileri gidebilir!",
              command: "docker system prune -a --volumes -f", binary: "docker", risk: .risky),
        .init(title: "Go modül önbelleği", detail: "İndirilmiş Go modüllerini siler.",
              command: "go clean -modcache", binary: "go", risk: .caution),
        .init(title: "Time Machine yerel anlık görüntüleri", detail: "Diskte tutulan yerel yedek anlık görüntülerini inceltir.",
              command: "tmutil thinlocalsnapshots / 999999999999 4", binary: "tmutil", risk: .caution),
        .init(title: "Yerel anlık görüntüleri listele", detail: "Sadece bilgi: kaç yerel anlık görüntü var?",
              command: "tmutil listlocalsnapshots /", binary: "tmutil", risk: .safe),
        .init(title: "Docker disk kullanımı", detail: "Sadece bilgi: Docker ne kadar yer kaplıyor?",
              command: "docker system df", binary: "docker", risk: .safe),
    ]

    static func shell(_ cmd: String) -> (code: Int32, output: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-l", "-c", cmd]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return (-1, error.localizedDescription) }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    /// Kabuk kullanmadan bir programı çalıştırır; çıktı ve hata ayrı döner.
    static func exec(_ exe: String, _ args: [String]) -> (code: Int32, out: String, err: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        let o = Pipe(), e = Pipe()
        p.standardOutput = o
        p.standardError = e
        do { try p.run() } catch { return (-1, "", error.localizedDescription) }
        // Büyük çıktılarda tıkanmamak için önce oku, sonra bekle.
        let od = o.fileHandleForReading.readDataToEndOfFile()
        let ed = e.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: od, as: UTF8.self), String(decoding: ed, as: UTF8.self))
    }

    static func available(_ binaries: Set<String>) -> Set<String> {
        let script = binaries.map { "command -v \($0) >/dev/null 2>&1 && echo \($0)" }.joined(separator: "; ")
        let out = shell(script).output
        return Set(out.split(separator: "\n").map { String($0).trimmingCharacters(in: .whitespaces) })
    }
}
