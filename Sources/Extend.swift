import SwiftUI

/// Commands to the server. Needs a linked phone, and always goes over Tailscale (encrypted).
enum Remote {
    static var base: URL {
        #if DEBUG
        if let t = UserDefaults.standard.string(forKey: "base"), let u = URL(string: t) { return u }     // simulator: a scratch server
        #endif
        return URL(string: Config.servers[0])!
    }

    /// This phone's own key, made once. The server only keeps its hash.
    private static var key: String {
        if let k = UserDefaults.standard.string(forKey: "deviceKey") { return k }
        let k = UUID().uuidString + "-" + UUID().uuidString
        UserDefaults.standard.set(k, forKey: "deviceKey")
        return k
    }

    private static func post(_ path: String, _ timeout: TimeInterval = 12) -> URLRequest {
        var req = URLRequest(url: base.appending(path: path))
        req.httpMethod = "POST"
        req.timeoutInterval = timeout
        req.setValue(key, forHTTPHeaderField: "X-PocketDash-Key")
        return req
    }

    struct Trouble: Error { var text: String }
    static let keyHeader = "X-PocketDash-Key"
    static var headers: [String: String] { [keyHeader: key] }

    /// Reads something only a linked phone may see.
    static func get<T: Decodable>(_ path: String, _ query: [String: String] = [:]) async -> Result<T, Trouble> {
        var req = URLRequest(url: base.appending(path: path).appending(queryItems: query.map { URLQueryItem(name: $0.key, value: $0.value) }))
        req.timeoutInterval = 15
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue(key, forHTTPHeaderField: keyHeader)
        guard let (raw, resp) = try? await URLSession.shared.data(for: req) else { return .failure(Trouble(text: "Couldn't reach the server. Is Tailscale on?")) }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 403 { UserDefaults.standard.set(false, forKey: "linked"); return .failure(Trouble(text: "This phone isn't linked to the server.")) }
        guard code == 200, let x = try? JSONDecoder().decode(T.self, from: raw) else { return .failure(Trouble(text: "PicPeak didn't answer. Try again.")) }
        return .success(x)
    }

    /// A picture (s small, t medium, d full screen) or a video (v).
    static func file(_ id: Int, _ size: String) -> URLRequest {
        var req = URLRequest(url: base.appending(path: "g/file").appending(queryItems: [URLQueryItem(name: "id", value: "\(id)"), URLQueryItem(name: "s", value: size)]))
        req.setValue(key, forHTTPHeaderField: keyHeader)
        return req
    }

    /// Links this phone if the server is accepting new ones right now; otherwise does nothing.
    static func link() async {
        guard !UserDefaults.standard.bool(forKey: "linked") else { return }
        var req = post("pair")
        await req.setValue(UIDevice.current.model, forHTTPHeaderField: "X-PocketDash-Name")
        if let (_, r) = try? await URLSession.shared.data(for: req), (r as? HTTPURLResponse)?.statusCode == 200 {
            UserDefaults.standard.set(true, forKey: "linked")
        }
    }

    /// nil = done, otherwise a sentence to show.
    static func send(_ path: String, _ body: [String: Any], timeout: TimeInterval = 12) async -> String? {
        var req = post(path, timeout)
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let (raw, resp) = try? await URLSession.shared.data(for: req) else {
            return "Couldn't reach the server. Is Tailscale on?"
        }
        guard let j = try? JSONDecoder().decode(J.self, from: raw) else { return "The server gave an odd answer. Try again." }
        if j["ok"].b { return nil }
        if (resp as? HTTPURLResponse)?.statusCode == 403 { UserDefaults.standard.set(false, forKey: "linked") }
        return "Didn't work: \(j["error"].s ?? "unknown problem")."
    }
}

/// Moves a gallery's closing date.
enum Extend {
    static func send(id: Int, until: Date) async -> String? {
        await Remote.send("extend", ["id": id, "until": day.string(from: until)])
    }

    /// "2027-01-23", the way the server writes days.
    static let day: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func short(_ d: Date) -> String {
        let sameYear = Calendar.current.isDate(d, equalTo: .now, toGranularity: .year)
        return d.formatted((sameYear ? Date.FormatStyle().month(.abbreviated).day() : .dateTime.month(.abbreviated).day().year()).locale(Fmt.en))
    }

    /// Counted from the closing date, or from today if it has already closed.
    static func later(than until: Date, _ unit: Calendar.Component, _ n: Int) -> Date {
        Calendar.current.date(byAdding: unit, value: n, to: max(until, Calendar.current.startOfDay(for: .now))) ?? until
    }
}

struct ExtendButton: View {
    var g: J
    @State private var open = false

    var body: some View {
        if g["state"].s != "archived", let until = g["until"].s.flatMap(Extend.day.date(from:)) {
            let closed = g["state"].s == "closed"
            Button(closed ? "Reopen until…" : "Extend until…") { open = true }
                .font(.subheadline.weight(.medium))
                .buttonStyle(.glass)
                .sheet(isPresented: $open) { ExtendSheet(id: g.galleryID, name: g.name, until: until, closed: closed) }
        }
    }
}

struct ExtendSheet: View {
    var id: Int
    var name: String
    var until: Date
    var closed: Bool
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var date: Date
    @State private var busy = false
    @State private var problem: String?
    @State private var done = 0
    @Environment(\.verticalSizeClass) private var vClass

    init(id: Int, name: String, until: Date, closed: Bool) {
        self.id = id; self.name = name; self.until = until; self.closed = closed
        _date = State(initialValue: Extend.later(than: until, .day, 30))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if vClass == .compact {
                    HStack(alignment: .top, spacing: 24) {
                        VStack(alignment: .leading, spacing: 16) { intro; quicks; confirm }.frame(maxWidth: .infinity)
                        picker.frame(width: 340)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 16) { intro; quicks; picker; confirm }
                }
            }
            .contentMargins(.horizontal, 20, for: .scrollContent)
            .contentMargins(.bottom, 20, for: .scrollContent)
            .scrollBounceBehavior(.basedOnSize)
            .navigationTitle(name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() } } }
        }
        .tint(Theme.gallery)
        .presentationDetents([.height(640), .large])
        .sensoryFeedback(.success, trigger: done)
    }

    private var intro: some View {
        Text(closed ? "Closed\(until < .now ? " \(Extend.short(until))" : ""). Reopening puts the client's link back online." : "Closes \(Extend.short(until)) now.")
            .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private var quicks: some View {
        HStack(spacing: 8) {
            quick("30 days", .day, 30)
            quick("3 months", .month, 3)
            quick("1 year", .year, 1)
        }
        .lineLimit(1).minimumScaleFactor(0.8)
    }

    private var picker: some View {
        DatePicker("Open until", selection: $date,
                   in: Extend.later(than: until, .day, 1)...Extend.later(than: .now, .year, 2),
                   displayedComponents: .date)
            .datePickerStyle(.graphical)
            .labelsHidden()
            .environment(\.locale, Locale(identifier: "en_GB"))
    }

    @ViewBuilder private var confirm: some View {
        if let problem { Text(problem).font(.subheadline).foregroundStyle(Theme.bad) }
        Button { Task { await save() } } label: {
            Text(busy ? "Saving" : "\(closed ? "Reopen" : "Extend") until \(Extend.short(date))")
                .font(.headline).foregroundStyle(.black).frame(maxWidth: .infinity).padding(.vertical, 6)
        }
        .buttonStyle(.glassProminent)
        .disabled(busy)
    }

    private func quick(_ label: String, _ unit: Calendar.Component, _ n: Int) -> some View {
        let d = Extend.later(than: until, unit, n), on = Calendar.current.isDate(d, inSameDayAs: date)
        return Button { withAnimation(.smooth) { date = d } } label: {
            Text(label).font(.subheadline.weight(.semibold)).foregroundStyle(on ? Theme.gallery : .primary)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.glass)
    }

    private func save() async {
        busy = true; problem = nil
        problem = await Extend.send(id: id, until: date)
        busy = false
        guard problem == nil else { return }
        done += 1
        await store.refresh()
        dismiss()
    }
}
