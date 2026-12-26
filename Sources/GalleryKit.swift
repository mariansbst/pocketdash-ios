import SwiftUI
import ImageIO

struct Gal: Decodable, Identifiable, Equatable {
    var id: Int
    var name: String
    var link: String?
    var state: String
    var pw: Bool
    var days: Int?
    var date: String?
    var until: String?
    var day: String?
    var photos: Int
    var videos: Int
    var views: Int
    var cover: Int?

    var closed: Bool { state == "closed" }
    var url: URL? { link.flatMap(URL.init(string:)) }
    var soon: Bool { !closed && (days ?? 99) <= 7 }
    /// "closes tomorrow", "closes in 11 days", "closed"
    var short: String {
        if closed { return "closed" }
        guard let days else { return "stays online" }
        return days <= 1 ? "closes \(GalleriesPage.daysText(days))" : "closes in \(days) days"
    }
}

struct Shot: Decodable, Identifiable, Equatable {
    var id: Int
    var w: Double?
    var h: Double?
    var v: Bool
    var s: J?
    var cat: String?
    /// Height for a width of 1, kept within reason so one odd file can't break the wall.
    var ratio: CGFloat {
        guard let w, let h, w > 0, h > 0 else { return v ? 9 / 16 : 2 / 3 }
        return min(2, max(0.4, h / w))
    }
    var length: String? {
        guard v, let t = s?.d, t > 0 else { return nil }
        return String(format: "%d:%02d", Int(t) / 60, Int(t) % 60)
    }
}

/// Every gallery, straight from PicPeak through the server.
@Observable @MainActor
final class Galleries {
    static let shared = Galleries()
    private(set) var all: [Gal] = []
    private(set) var problem: String?
    private struct Reply: Decodable { var galleries: [Gal]? }

    func load() async {
        let r: Result<Reply, Remote.Trouble> = await Remote.get("g/list")
        withAnimation(.smooth) {
            switch r {
            case .success(let x): all = x.galleries ?? []; problem = nil
            case .failure(let e): problem = e.text
            }
        }
    }

    private struct Shots: Decodable { var photos: [Shot]? }
    func shots(_ id: Int) async -> Result<[Shot], Remote.Trouble> {
        let r: Result<Shots, Remote.Trouble> = await Remote.get("g/photos", ["id": "\(id)"])
        return r.map { $0.photos ?? [] }
    }

    func change(_ body: sending [String: Any]) async -> String? {
        let p = await Remote.send("g/change", body)
        await load()
        return p
    }
}

/// Client pictures, kept small in memory and on disk by the system's own cache.
final class Pictures: @unchecked Sendable {
    static let shared = Pictures()
    private let mem = NSCache<NSString, UIImage>()
    private let net: URLSession

    private init() {
        mem.totalCostLimit = 160 << 20
        let c = URLSessionConfiguration.default
        c.urlCache = URLCache(memoryCapacity: 8 << 20, diskCapacity: 400 << 20, directory: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: "pictures"))
        c.requestCachePolicy = .returnCacheDataElseLoad      // a photo never changes under its number
        c.httpMaximumConnectionsPerHost = 6
        c.timeoutIntervalForRequest = 20
        net = URLSession(configuration: c)
    }

    func cached(_ id: Int, _ size: String) -> UIImage? { mem.object(forKey: "\(id)\(size)" as NSString) }

    func image(_ id: Int, _ size: String, px: CGFloat) async -> UIImage? {
        if let hit = cached(id, size) { return hit }
        guard let (raw, r) = try? await net.data(for: Remote.file(id, size)), (r as? HTTPURLResponse)?.statusCode == 200, !Task.isCancelled else { return nil }
        let img = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard let s = CGImageSourceCreateWithData(raw as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
                  let c = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                                                     kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: px] as CFDictionary) else { return nil }
            return UIImage(cgImage: c)
        }.value
        if let img, let c = img.cgImage { mem.setObject(img, forKey: "\(id)\(size)" as NSString, cost: c.bytesPerRow * c.height) }
        return img
    }
}

/// One picture, filling whatever frame it is given.
struct Pic: View {
    var id: Int?
    var size = "s"
    var px: CGFloat = 700
    @State private var img: (id: Int, pic: UIImage)?       // knows whose it is, so a new cover replaces the old one

    var body: some View {
        Color.gray.opacity(0.15)
            .overlay {
                if let id, let i = img?.id == id ? img?.pic : Pictures.shared.cached(id, size) {
                    Image(uiImage: i).resizable().scaledToFill().transition(.opacity)
                }
            }
            .clipped()
            .contentShape(.rect)
            .task(id: id) {
                guard let id, img?.id != id else { return }
                if let hit = Pictures.shared.cached(id, size) { img = (id, hit); return }
                if let i = await Pictures.shared.image(id, size, px: px) { withAnimation(.easeOut(duration: 0.2)) { img = (id, i) } }
            }
    }
}
