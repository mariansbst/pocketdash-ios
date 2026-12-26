import SwiftUI

/// Tolerant JSON: the dashboard's feed has optional sections and numbers that
/// sometimes arrive as strings, so everything is read through this.
enum J: Decodable, Equatable {
    case obj([String: J]), arr([J]), str(String), num(Double), bool(Bool), null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .num(n) }
        else if let s = try? c.decode(String.self) { self = .str(s) }
        else if let a = try? c.decode([J].self) { self = .arr(a) }
        else if let o = try? c.decode([String: J].self) { self = .obj(o) }
        else { self = .null }
    }

    subscript(_ k: String) -> J { if case .obj(let o) = self { return o[k] ?? .null }; return .null }
    subscript(_ i: Int) -> J { if case .arr(let a) = self, a.indices.contains(i) { return a[i] }; return .null }

    var d: Double? {
        switch self {
        case .num(let n): return n.isFinite ? n : nil
        case .str(let s): return Double(s)
        default: return nil
        }
    }
    var i: Int? { d.map { Int($0.rounded()) } }
    var s: String? {
        switch self {
        case .str(let s): return s
        case .num(let n): return n == n.rounded() ? String(Int(n)) : String(n)
        default: return nil
        }
    }
    var b: Bool { if case .bool(let v) = self { return v }; return false }
    var list: [J] { if case .arr(let a) = self { return a }; return [] }
    var isNull: Bool { if case .null = self { return true }; return false }
    var nums: [Double] { list.compactMap(\.d) }
}

@Observable @MainActor
final class Store {
    var data: J = .null
    var lastOK: Date?
    var reachable = true

    /// In the order given in Config.
    private let urls: [URL] = {
        #if DEBUG
        if let t = UserDefaults.standard.string(forKey: "base"), let u = URL(string: t + "/mstate") { return [u] }
        #endif
        return Config.servers.map { URL(string: $0 + "/mstate")! }
    }()
    /// Told after every try: the answer, or nil when nothing answered. (The widget has no use for it.)
    var heard: ((J?) -> Void)?
    private var preferred = 0
    private var loop: Task<Void, Never>?
    private var hidden = Store.hiddenIDs
    nonisolated static var hiddenIDs: Set<String> { Set(UserDefaults.standard.stringArray(forKey: "hiddenNotices") ?? []) }

    private var allNotices: [J] { data["alerts"].list }
    var notices: [Notice] { allNotices.map(Notice.init).filter { !hidden.contains($0.id) } }
    var hiddenCount: Int { allNotices.count { hidden.contains($0["id"].s ?? "") } }
    var urgentCount: Int { notices.count { $0.level != "info" } }

    func hide(_ id: String) { hidden.insert(id); saveHidden() }
    func unhideAll() { hidden = []; saveHidden() }
    private func saveHidden() { UserDefaults.standard.set(Array(hidden), forKey: "hiddenNotices") }

    /// Something that broke, got fixed and breaks again must show up again.
    private func forgetResolved() {
        let live = Set(allNotices.compactMap { $0["id"].s })
        let keep = hidden.intersection(live)
        if keep != hidden { hidden = keep; saveHidden() }
    }

    init() {
        if let raw = UserDefaults.standard.data(forKey: "state"),
           let j = try? JSONDecoder().decode(J.self, from: raw) {
            data = j
            lastOK = UserDefaults.standard.object(forKey: "stateAt") as? Date
        }
    }

    func start() {
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(for: .seconds(4))
            }
        }
    }

    /// One read outside the live loop (background check, notification buttons).
    nonisolated static func fetchOnce() async -> J? {
        for s in Config.servers.map({ $0 + "/mstate" }) {
            var req = URLRequest(url: URL(string: s)!)
            req.timeoutInterval = 5
            req.cachePolicy = .reloadIgnoringLocalCacheData
            if let (raw, r) = try? await URLSession.shared.data(for: req), (r as? HTTPURLResponse)?.statusCode == 200,
               let j = try? JSONDecoder().decode(J.self, from: raw) { return j }
        }
        return nil
    }

    func stop() { loop?.cancel(); loop = nil }

    func refresh() async {
        let order = [preferred] + urls.indices.filter { $0 != preferred }
        for idx in order {
            var req = URLRequest(url: urls[idx])
            req.timeoutInterval = 3.5
            req.cachePolicy = .reloadIgnoringLocalCacheData
            guard let (raw, resp) = try? await URLSession.shared.data(for: req),
                  (resp as? HTTPURLResponse)?.statusCode == 200,
                  let j = try? JSONDecoder().decode(J.self, from: raw) else { continue }
            preferred = idx
            heard?(j)       // first, so new numbers never sit under an "offline" title
            withAnimation(.smooth(duration: 0.6)) {
                data = j
                lastOK = .now
                reachable = true
                if case .arr = j["alerts"] { forgetResolved() }
            }
            UserDefaults.standard.set(raw, forKey: "state")
            UserDefaults.standard.set(Date.now, forKey: "stateAt")
            return
        }
        guard !Task.isCancelled else { return }
        withAnimation(.smooth) { reachable = false }
        heard?(nil)
    }
}
