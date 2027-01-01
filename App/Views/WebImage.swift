import CompanionKit
import ImageIO
import SwiftUI
import UIKit

/// Pictures, in memory for showing at once and on disk for next time.
final class ImageStore: @unchecked Sendable {
    static let shared = ImageStore()

    private let lock = NSLock()
    private var ready: [URL: (image: UIImage, cost: Int, used: Int)] = [:]
    private var cost = 0
    private var clock = 0
    private var running: [URL: Task<UIImage?, Never>] = [:]
    private let limit = 180 << 20
    private let folder = URL.cachesDirectory.appending(path: "Pictures")
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = nil
        configuration.httpAdditionalHeaders = ["User-Agent": WebLoader.userAgent]
        configuration.httpMaximumConnectionsPerHost = 10
        return URLSession(configuration: configuration)
    }()

    private init() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: nil) { [weak self] _ in self?.shrink(to: 40 << 20) }
        Task.detached(priority: .background) { [self] in tidy() }
    }

    /// The picture if it can be shown this instant.
    func now(_ url: URL?) -> UIImage? {
        guard let url else { return nil }
        return lock.withLock {
            clock += 1
            ready[url]?.used = clock
            return ready[url]?.image
        }
    }

    func load(_ url: URL) async -> UIImage? {
        if let image = now(url) { return image }
        let task = lock.withLock { () -> Task<UIImage?, Never> in
            if let task = running[url] { return task }
            let task = Task.detached(priority: .userInitiated) { [self] in await fetch(url) }
            running[url] = task
            return task
        }
        return await task.value
    }

    /// Gets pictures ready before they're scrolled to.
    func prepare(_ urls: [URL?]) {
        Task.detached(priority: .utility) { [self] in
            await withTaskGroup(of: Void.self) { group in
                for (index, url) in urls.compactMap({ $0 }).enumerated() {
                    if index >= 6 { await group.next() }
                    group.addTask { _ = await self.load(url) }
                }
            }
        }
    }

    private func fetch(_ url: URL) async -> UIImage? {
        defer { lock.withLock { running[url] = nil } }
        let file = folder.appending(path: CachingLoader.key(url))
        if let data = try? Data(contentsOf: file), let image = Self.decode(data) {
            keep(image, url)
            return image
        }
        guard let (data, response) = try? await session.data(from: url), (response as? HTTPURLResponse)?.statusCode == 200,
              let image = Self.decode(data) else { return nil }
        try? data.write(to: file, options: .atomic)
        keep(image, url)
        return image
    }

    /// Decoded here, off the main thread, so showing it costs nothing. Nothing is shown larger than this.
    private static func decode(_ data: Data) -> UIImage? {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: 1400]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }

    private func keep(_ image: UIImage, _ url: URL) {
        let size = (image.cgImage?.bytesPerRow ?? 0) * (image.cgImage?.height ?? 0)
        lock.withLock {
            clock += 1
            cost += size - (ready[url]?.cost ?? 0)
            ready[url] = (image, size, clock)
        }
        if lock.withLock({ cost > limit }) { shrink(to: limit * 3 / 4) }
    }

    private func shrink(to size: Int) {
        lock.withLock {
            for (url, entry) in ready.sorted(by: { $0.value.used < $1.value.used }) where cost > size {
                ready[url] = nil
                cost -= entry.cost
            }
        }
    }

    /// Keeps the disk copy under 400 MB, the oldest out first.
    private func tidy() {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))) ?? []).compactMap { file -> (URL, Date, Int)? in
            guard let values = try? file.resourceValues(forKeys: keys) else { return nil }
            return (file, values.contentModificationDate ?? .distantPast, values.fileSize ?? 0)
        }
        var total = files.reduce(0) { $0 + $1.2 }
        for (file, _, size) in files.sorted(by: { $0.1 < $1.1 }) where total > 400 << 20 {
            try? FileManager.default.removeItem(at: file)
            total -= size
        }
    }
}

/// A picture from the web. One that's been seen shows at once; a new one fades in.
struct WebImage: View {
    let url: URL?
    /// A logo is shown whole, on white.
    var isLogo = false
    /// Shown when there is no picture.
    var name: String?
    @State private var isMissing = false
    @State private var loaded: (url: URL, image: UIImage)?

    var body: some View {
        let image = loaded.flatMap { $0.url == url ? $0.image : nil } ?? ImageStore.shared.now(url)
        // The picture fills whatever space it's given without changing its size.
        Rectangle().fill(isLogo ? Color.white : Color.card)
            .overlay {
                if let image {
                    if isLogo { Image(uiImage: image).resizable().scaledToFit().padding(10) } else { Image(uiImage: image).resizable().scaledToFill().transition(.opacity) }
                }
            }
            .overlay {
                if image == nil, url == nil || isMissing, let name {
                    Text(name).font(.footnote.weight(.bold)).foregroundStyle(Color.quiet).multilineTextAlignment(.center).lineLimit(5).minimumScaleFactor(0.7).padding(8)
                }
            }
            .clipped()
            .task(id: url) {
                isMissing = false
                guard let url else { return }
                if let image = ImageStore.shared.now(url) { return loaded = (url, image) }
                let image = await ImageStore.shared.load(url)
                guard !Task.isCancelled else { return }
                guard let image else { return isMissing = true }
                withAnimation(.easeOut(duration: 0.18)) { loaded = (url, image) }
            }
            .accessibilityHidden(true)
    }
}
