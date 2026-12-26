import SwiftUI

enum AppLook {
    /// Containers that only serve another app: (glyph, tile colour, the app they belong to).
    static let helpers: [String: (String, Color, String)] = [
        "immich_postgres": ("glyph-postgresql", pg, "immich"), "picpeak-postgres": ("glyph-postgresql", pg, "picpeak"),
        "immich_redis": ("glyph-redis", red, "immich"), "picpeak-redis": ("glyph-redis", red, "picpeak"),
        "picpeak-tunnel-1": ("glyph-cloudflare", cf, "picpeak"),
        "immich_machine_learning": ("sparkles", Color(red: 0.36, green: 0.33, blue: 0.85), "immich"),
        "picpeak-frontend": ("globe", Color(red: 0.12, green: 0.43, blue: 0.37), "picpeak"),
    ]
    private static let pg = Color(red: 0.25, green: 0.41, blue: 0.88), red = Color(red: 0.86, green: 0.2, blue: 0.16), cf = Color(red: 0.95, green: 0.5, blue: 0.13)

    static let logos: [String: String] = [
        "immich_server": "immich", "picpeak-backend": "picpeak", "serverdash": "serverdash",
    ]
    static let symbols: [String: (String, Color)] = [
        "navidrome": ("music.note", Color(red: 0.1, green: 0.5, blue: 0.9)),
    ]
    static let short = ["immich_machine_learning": "Search",
                        "immich_postgres": "Database", "picpeak-postgres": "Database", "immich_redis": "Cache", "picpeak-redis": "Cache",
                        "picpeak-tunnel-1": "Tunnel", "picpeak-frontend": "Site"]
    static func name(_ raw: String) -> String { short[raw] ?? Names.app(raw).name }
}

struct AppLogo: View {
    var raw: String
    var size: CGFloat = 60

    var body: some View {
        tile
            .frame(width: size, height: size)
            .clipShape(.rect(cornerRadius: size * 0.235, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: size * 0.235, style: .continuous).strokeBorder(.white.opacity(0.1), lineWidth: 0.75) }
            .overlay(alignment: .bottomTrailing) {
                if let h = AppLook.helpers[raw], size >= 30 {
                    Image("logo-\(h.2)").resizable().frame(width: size * 0.38, height: size * 0.38)
                        .clipShape(.rect(cornerRadius: size * 0.1, style: .continuous))
                        .padding(2).background(Theme.surface, in: .rect(cornerRadius: size * 0.12, style: .continuous))
                        .offset(x: size * 0.085, y: size * 0.085)
                }
            }
            .accessibilityHidden(true)
    }

    @ViewBuilder private var tile: some View {
        if let l = AppLook.logos[raw] {
            Image("logo-\(l)").resizable().scaledToFill()
        } else if raw == "pihole" {
            ZStack { Color(white: 0.16); Image("PiHole").resizable().scaledToFit().padding(size * 0.15) }
        } else if let h = AppLook.helpers[raw] {
            glyph(h.0, h.1)
        } else if let s = AppLook.symbols[raw] {
            glyph(s.0, s.1)
        } else {
            ZStack { Color(white: 0.2); Text(AppLook.name(raw).prefix(1)).font(.system(size: size * 0.46, weight: .bold, design: .rounded)) }
        }
    }

    private func glyph(_ n: String, _ c: Color) -> some View {
        ZStack {
            c
            if n.hasPrefix("glyph-") { Image(n).resizable().scaledToFit().padding(size * 0.23).foregroundStyle(.white) }
            else { Image(systemName: n).font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(.white) }
        }
    }
}

/// Green running, orange busy, red trouble, grey switched off. Trouble also changes shape, so colour isn't the only sign.
struct StatusLight: View {
    var state: AppItem.Light
    var size: CGFloat = 13
    var body: some View {
        ZStack {
            Circle().fill(state.color).shadow(color: state.color.opacity(state == .off ? 0 : 0.8), radius: 4)
            if state == .bad { Image(systemName: "exclamationmark").font(.system(size: size * 0.66, weight: .black)).foregroundStyle(.black) }
        }
        .frame(width: state == .bad ? size + 5 : size, height: state == .bad ? size + 5 : size)
        .padding(2.5).background(Theme.surface, in: .circle)
    }
}

struct AppItem: Identifiable {
    enum Light { case ok, busy, bad, off
        var color: Color { switch self { case .ok: Theme.ok; case .busy: Theme.warn; case .bad: Theme.bad; case .off: Color(white: 0.45) } }
    }
    var id: String
    var light: Light
    var status: String
    var mem: String
    var memPct: Double

    static func all(_ s: J) -> [AppItem] {
        let busy = Set(s["restarting"].list.compactMap(\.s))
        return (s["containers"].list + s["hiddenList"].list).map { c in
            let st = c["status"].s ?? "Unknown"
            let light: Light = busy.contains(c.name) || ["Starting", "Restarting"].contains(st) ? .busy : st == "Off" ? .off : c["cls"].s == "ok" ? .ok : .bad
            return AppItem(id: c.name, light: light, status: busy.contains(c.name) ? "Working" : st == "Healthy" ? "Running" : st,
                           mem: light == .off ? "" : c["mem"]["txt"].s ?? c["memTxt"].s ?? "", memPct: c["mem"]["pct"].d ?? 0)
        }
    }
}

/// The logo grid. Helpers stay folded away unless one of them needs attention.
struct AppsCard: View {
    @Environment(Store.self) private var store
    var index: Int
    var appeared: Bool
    @State private var showHelpers = false
    @AppStorage("pinnedApps") private var pinnedRaw = ""
    private static let order = ["immich_server", "picpeak-backend", "pihole", "navidrome", "serverdash"]

    var body: some View {
        let all = AppItem.all(store.data)
        let pins = pinnedRaw.split(separator: ",").map(String.init)
        let isMain = { (a: AppItem) in AppLook.helpers[a.id] == nil || a.light == .bad || a.light == .off || pins.contains(a.id) }
        let main = all.filter(isMain).sorted { (rank($0, pins), $0.id) < (rank($1, pins), $1.id) }
        let helpers = all.filter { !isMain($0) }.sorted { $0.id < $1.id }
        let bad = all.count { $0.light == .bad }, off = all.count { $0.light == .off }
        Card(title: "Apps", trailing: bad > 0 ? "\(bad) down" : off > 0 ? "\(off) off" : "all running", index: index, appeared: appeared) {
            grid(main).animation(.spring(duration: 0.5, bounce: 0.2), value: main.map(\.id))
            if !helpers.isEmpty {
                Button { withAnimation(.spring(duration: 0.45, bounce: 0.15)) { showHelpers.toggle() } } label: {
                    HStack(spacing: -7) {
                        if !showHelpers {
                            ForEach(helpers.prefix(5)) { AppLogo(raw: $0.id, size: 24) }
                            Text("+\(max(0, helpers.count - 5))").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).padding(.leading, 14)
                        } else { Text("Helpers").font(.footnote.weight(.semibold)).foregroundStyle(.secondary) }
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                            .rotationEffect(.degrees(showHelpers ? 90 : 0))
                    }
                    .frame(minHeight: 30).padding(.top, 10)
                    .overlay(alignment: .top) { Rectangle().fill(Theme.hair).frame(height: 1) }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Databases and other helpers").accessibilityValue(showHelpers ? "expanded" : "collapsed")
                if showHelpers { grid(helpers).transition(.opacity) }
            }
        }
    }

    /// Pinned first, in the order they were pinned; then anything broken; then the usual order.
    private func rank(_ a: AppItem, _ pins: [String]) -> Int {
        if let p = pins.firstIndex(of: a.id) { return p - 1000 }
        return (a.light == .bad ? -100 : 0) + (Self.order.firstIndex(of: a.id) ?? 50)
    }

    private func grid(_ items: [AppItem]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 18) {
            ForEach(items) { AppTile(app: $0) }
        }
    }
}

struct AppTile: View {
    var app: AppItem
    @State private var open = false
    @AppStorage("pinnedApps") private var pinnedRaw = ""
    private var pins: [String] { pinnedRaw.split(separator: ",").map(String.init) }
    private var pinned: Bool { pins.contains(app.id) }

    var body: some View {
        Button { open = true } label: {
            VStack(spacing: 7) {
                AppLogo(raw: app.id).saturation(app.light == .off ? 0 : 1).opacity(app.light == .off ? 0.45 : 1)
                    .overlay(alignment: .topTrailing) { StatusLight(state: app.light).offset(x: 6, y: -6) }
                (pinned ? Text("\(Text(Image(systemName: "pin.fill")).font(.system(size: 8)).foregroundStyle(.secondary)) \(AppLook.name(app.id))") : Text(AppLook.name(app.id)))
                    .font(.caption).lineLimit(1).minimumScaleFactor(0.8)
                    .foregroundStyle(app.light == .bad ? Theme.bad : .primary)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(PressDown())
        .accessibilityLabel("\(Names.app(app.id).name), \(app.status)\(pinned ? ", pinned" : "")")
        .sensoryFeedback(.impact(weight: .light), trigger: open) { _, n in n }
        .popover(isPresented: $open) {
            VStack(spacing: 14) {
                HStack(spacing: 12) {
                    AppLogo(raw: app.id, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Names.app(app.id).name).font(.headline)
                        HStack(spacing: 6) {
                            Circle().fill(app.light.color).frame(width: 8, height: 8)
                            Text(app.mem.isEmpty ? app.status : "\(app.status) · \(app.mem)").font(.subheadline).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                        }
                    }
                    Spacer(minLength: 0)
                    Button {
                        pinnedRaw = (pinned ? pins.filter { $0 != app.id } : pins + [app.id]).joined(separator: ",")
                        open = false
                    } label: {
                        Image(systemName: pinned ? "pin.slash.fill" : "pin.fill").font(.subheadline.weight(.semibold)).frame(width: 22, height: 26)
                    }
                    .buttonStyle(.glass).buttonBorderShape(.circle)
                    .accessibilityLabel(pinned ? "Unpin" : "Pin to the front")
                }
                PowerButtons(app: app)
            }
            .padding(18).frame(width: 290)
            .presentationCompactAdaptation(.popover)
        }
    }
}

struct PressDown: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.scaleEffect(c.isPressed ? 0.92 : 1).animation(.spring(duration: 0.25, bounce: 0.3), value: c.isPressed)
    }
}

struct SiteIcon: View {
    var name: String
    /// Site name from the feed: an image in the asset catalog, without "logo-".
    private static let files: [String: String] = [:]
    var body: some View {
        Group {
            if let f = Self.files[name] { Image("logo-\(f)").resizable() }
            else { Image(systemName: "globe").resizable().padding(5).background(Color(white: 0.2)) }
        }
        .frame(width: 30, height: 30).clipShape(.rect(cornerRadius: 7.5, style: .continuous)).accessibilityHidden(true)
    }
}
