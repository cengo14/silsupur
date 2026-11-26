import AppKit
import AVFoundation
import QuickLookThumbnailing
import SwiftUI

/// Quick Look ile üretilen küçük resimler, bellek içi önbellekte tutulur.
final class Thumbnails: @unchecked Sendable {
    static let shared = Thumbnails()
    private let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 3000
        return c
    }()

    func cached(_ url: URL) -> NSImage? { cache.object(forKey: url.path as NSString) }

    func image(for url: URL) async -> NSImage {
        if let c = cached(url) { return c }
        let req = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 220, height: 220), scale: 2,
                                               representationTypes: .all)
        let img: NSImage
        if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: req) {
            img = rep.nsImage
        } else {
            img = NSWorkspace.shared.icon(forFile: url.path)
        }
        cache.setObject(img, forKey: url.path as NSString)
        return img
    }
}

/// Video / ses süreleri (önbellekli).
actor Durations {
    static let shared = Durations()
    private var cache: [String: String] = [:]

    func text(for url: URL) async -> String? {
        if let c = cache[url.path] { return c }
        let asset = AVURLAsset(url: url)
        guard let d = try? await asset.load(.duration), d.isNumeric else { return nil }
        let s = Int(d.seconds.rounded())
        let t = s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60)
                          : String(format: "%d:%02d", s / 60, s % 60)
        cache[url.path] = t
        return t
    }
}

struct ThumbnailView: View {
    let url: URL
    var side: CGFloat
    var corner: CGFloat = 12
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            Rectangle().fill(.primary.opacity(0.06))
            if let image {
                Image(nsImage: image).resizable().interpolation(.medium).scaledToFill()
                    .transition(.opacity)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .frame(width: side, height: side)
        .clipShape(.rect(cornerRadius: corner))
        .task(id: url) {
            if let c = Thumbnails.shared.cached(url) { image = c; return }
            let img = await Thumbnails.shared.image(for: url)
            withAnimation(.easeOut(duration: 0.25)) { image = img }
        }
    }
}

struct DurationText: View {
    let url: URL
    var badge = false
    @State private var text: String?

    var body: some View {
        Group {
            if let text {
                if badge {
                    Label(text, systemImage: "play.fill")
                        .font(.caption2.weight(.bold).monospacedDigit())
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .glassEffect(.regular, in: .capsule)
                        .transition(.scale.combined(with: .opacity))
                } else {
                    Text(text).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
        }
        .task(id: url) {
            let t = await Durations.shared.text(for: url)
            withAnimation(.smooth) { text = t }
        }
    }
}

/// Ses önizlemesi için tek bir oynatıcı.
@MainActor
final class AudioPreviewPlayer: ObservableObject {
    @Published var current: URL?
    @Published var isPlaying = false
    @Published var progress: Double = 0
    private var player: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?

    func toggle(_ url: URL) {
        if current == url, let player {
            if isPlaying { player.pause(); isPlaying = false } else { player.play(); isPlaying = true }
            return
        }
        stop()
        let p = AVPlayer(url: url)
        player = p
        current = url
        timeObserver = p.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.2, preferredTimescale: 600), queue: .main) { [weak self] t in
            guard let item = p.currentItem, item.duration.isNumeric, item.duration.seconds > 0 else { return }
            let v = t.seconds / item.duration.seconds
            Task { @MainActor in self?.progress = v }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: p.currentItem,
                                                             queue: .main) { [weak self] _ in
            Task { @MainActor in self?.stop() }
        }
        p.play()
        isPlaying = true
    }

    func stop() {
        player?.pause()
        if let timeObserver { player?.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        timeObserver = nil
        endObserver = nil
        player = nil
        current = nil
        isPlaying = false
        progress = 0
    }
}
