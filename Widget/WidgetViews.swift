import WidgetKit
import SwiftUI
import AppIntents

struct Entry: TimelineEntry {
    var date: Date
    var data: J
    var fetchedAt: Date?

    static let oldAfter: TimeInterval = 75 * 60
    var isOld: Bool { fetchedAt.map { date.timeIntervalSince($0) > Self.oldAfter } ?? true }
}

// MARK: - data

enum Feed {
    static let urls = Config.servers.map { URL(string: $0 + "/mstate")! }

    /// Asks every address at once and takes whichever answers first;
    /// falls back to the last good copy.
    static func load() async -> Entry {
        let last = cached()
        if let t = last.fetchedAt, abs(t.timeIntervalSinceNow) < 8 { return last }   // the button just fetched it
        let raw = await withTaskGroup(of: Data?.self) { group in
            for url in urls { group.addTask { await fetch(url) } }
            for await r in group { if let r { group.cancelAll(); return r as Data? } }
            return nil
        }
        guard let raw, let j = try? JSONDecoder().decode(J.self, from: raw) else { return last }
        UserDefaults.standard.set(raw, forKey: "w-state")
        UserDefaults.standard.set(Date.now, forKey: "w-at")
        return Entry(date: .now, data: j, fetchedAt: .now)
    }

    private static func fetch(_ url: URL) async -> Data? {
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        req.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (raw, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              (try? JSONDecoder().decode(J.self, from: raw)) != nil else { return nil }
        return raw
    }

    static func cached() -> Entry {
        if let raw = UserDefaults.standard.data(forKey: "w-state"),
           let j = try? JSONDecoder().decode(J.self, from: raw) {
            return Entry(date: .now, data: j, fetchedAt: UserDefaults.standard.object(forKey: "w-at") as? Date)
        }
        return Entry(date: .now, data: .null, fetchedAt: nil)
    }
}

/// The refresh button. Taps don't count against iOS's daily refresh allowance.
struct RefreshWidget: AppIntent {
    static let title: LocalizedStringResource = "Refresh"
    static let isDiscoverable = false
    func perform() async throws -> some IntentResult {
        _ = await Feed.load()
        return .result()
    }
}

/// In the Clear and Tinted home-screen styles iOS swaps the card for Liquid Glass and keeps only
/// opacity, so colours that told things apart become steps of brightness instead.
func tone(_ i: Int, _ c: Color, _ mode: WidgetRenderingMode) -> Color {
    mode == .fullColor ? c : .white.opacity([1, 0.68, 0.42][min(i, 2)])
}

// MARK: - shared widget pieces

/// Static concentric rings (widgets render a snapshot, so no sweep animation here).
struct WRings: View {
    var rings: [(Double, Color)]
    var size: CGFloat
    var width: CGFloat
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        let rings = rings.enumerated().map { ($1.0, tone($0, $1.1, mode)) }
        let gap = width * 0.22
        ZStack {
            ForEach(Array(rings.enumerated()), id: \.offset) { i, r in
                let inset = CGFloat(i) * (width + gap) + width / 2
                Circle().stroke((mode == .fullColor ? r.1 : .white).opacity(mode == .fullColor ? 0.2 : 0.14), lineWidth: width).padding(inset)
                if r.0 > 0.5 {
                    RingArc(progress: min(1, r.0 / 100))
                        .stroke(AngularGradient(colors: mode == .fullColor ? [r.1.mix(with: .black, by: 0.1), r.1, r.1.mix(with: .white, by: 0.08)] : [r.1, r.1],
                                                center: .center, startAngle: .degrees(-90), endAngle: .degrees(270)),
                                style: StrokeStyle(lineWidth: width, lineCap: .round))
                        .padding(inset)
                        .widgetAccentable()
                }
            }
        }
        .frame(width: size, height: size)
    }
}

struct WValue: View {
    var index: Int? = nil
    var label: String
    var color: Color
    var value: String
    var unit: String = ""
    var big: CGFloat = 19
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                if let index {
                    RoundedRectangle(cornerRadius: 2, style: .continuous).fill(tone(index, color, mode))
                        .frame(width: 7, height: 7).widgetAccentable()
                }
                Text(label).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
            }
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text(value).font(.system(size: big, weight: .bold, design: .rounded))
                if !unit.isEmpty {
                    Text(unit).font(.system(size: big * 0.55, weight: .semibold, design: .rounded)).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.55)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Title with the accent full stop, and when the numbers were fetched (tap to refresh, orange when old).
struct WHead: View {
    var title: String
    var accent: Color
    var entry: Entry

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("\(title)\(Text(".").foregroundStyle(accent))")
                .font(.system(size: 15, weight: .heavy))
            Spacer(minLength: 4)
            Button(intent: RefreshWidget()) {
                HStack(spacing: 3) {
                    if let t = entry.fetchedAt {
                        Text(t, format: Date.VerbatimFormatStyle(format: "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)", timeZone: .current, calendar: .current))
                            .fixedSize()
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                    }
                    Image(systemName: "arrow.clockwise").font(.system(size: 10, weight: .bold))
                }
                .foregroundStyle(entry.isOld ? AnyShapeStyle(Theme.warn) : AnyShapeStyle(.secondary))
                .padding(.leading, 10).padding(.vertical, 5)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(.vertical, -5)
            .accessibilityLabel("Refresh")
        }
    }
}

struct WBackground: View {
    var accent: Color
    var body: some View {
        ZStack {
            Color(white: 0.06)
            RadialGradient(colors: [accent.opacity(0.22), .clear], center: UnitPoint(x: 0.05, y: 0), startRadius: 0, endRadius: 220)
        }
    }
}

/// Home-screen widgets sit on their own dark card, so their text stays light even in light mode.
/// Lock-screen widgets keep the system's look.
struct DarkOnHomeScreen: ViewModifier {
    var family: WidgetFamily
    @Environment(\.widgetRenderingMode) private var mode
    func body(content: Content) -> some View {
        let home = family == .systemSmall || family == .systemMedium
        if home && mode == .fullColor { content.environment(\.colorScheme, .dark) } else { content }
    }
}

struct NoData: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("No data yet").font(.headline)
            Text("Open the app with Tailscale on.").font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

struct ServerWidgetView: View {
    var entry: Entry
    var family: WidgetFamily

    var body: some View {
        let s = entry.data
        if s.isNull { NoData() } else {
            let cpu = s["cpu"]["pct"].d ?? 0, ram = s["ram"]["pct"].d ?? 0, disk = s["disk"]["pct"].d ?? 0
            switch family {
            case .accessoryCircular:
                Gauge(value: cpu, in: 0...100) {
                    Text("CPU")
                } currentValueLabel: {
                    Text(Fmt.int(cpu))
                }
                .gaugeStyle(.accessoryCircular)
                .widgetLabel(status(s).text)
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Text(status(s).short).font(.headline).widgetAccentable()
                    Text("CPU \(Fmt.int(cpu))% · RAM \(Fmt.int(ram))%")
                    Text("Disk \(Fmt.int(disk))% · \(Fmt.int(s["power"].d)) W").foregroundStyle(.secondary)
                }
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .frame(maxWidth: .infinity, alignment: .leading)
            case .accessoryInline:
                Text("\(status(s).short) · CPU \(Fmt.int(cpu))%")
            case .systemMedium:
                medium(s, cpu, ram, disk)
            default:
                small(s, cpu, ram, disk)
            }
        }
    }

    private func rings(_ c: Double, _ r: Double, _ d: Double) -> [(Double, Color)] {
        [(c, Theme.level(c, Theme.cpu)), (r, Theme.level(r, Theme.mem)), (d, Theme.level(d, Theme.disk))]
    }

    private func small(_ s: J, _ c: Double, _ r: Double, _ d: Double) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            WHead(title: "Server", accent: Theme.cpu, entry: entry)
            Spacer(minLength: 6)
            HStack(spacing: 10) {
                WRings(rings: rings(c, r, d), size: 60, width: 7.5)
                VStack(alignment: .leading, spacing: 2) {
                    mini("CPU", c, Theme.cpu)
                    mini("RAM", r, Theme.mem)
                    mini("Disk", d, Theme.disk)
                }
            }
            Spacer(minLength: 6)
            statusLine(s)
        }
    }

    private func medium(_ s: J, _ c: Double, _ r: Double, _ d: Double) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                WHead(title: "Server", accent: Theme.cpu, entry: entry)
                Spacer(minLength: 6)
                WRings(rings: rings(c, r, d), size: 92, width: 11)
                Spacer(minLength: 0)
            }
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 14) {
                    WValue(index: 0, label: "CPU", color: Theme.cpu, value: Fmt.int(c), unit: "%")
                    WValue(index: 1, label: "RAM", color: Theme.mem, value: Fmt.int(r), unit: "%")
                    WValue(index: 2, label: "Disk", color: Theme.disk, value: Fmt.int(d), unit: "%")
                }
                Rectangle().fill(.white.opacity(0.08)).frame(height: 1)
                HStack(spacing: 14) {
                    WValue(label: "Temp", color: .white.opacity(0.4), value: Fmt.int(s["temp"]["c"].d), unit: "°C", big: 15)
                    WValue(label: "Power", color: .white.opacity(0.4), value: Fmt.int(s["power"].d), unit: "W", big: 15)
                    WValue(label: "Sites", color: .white.opacity(0.4), value: sitesText(s), big: 15)
                }
                Spacer(minLength: 0)
                statusLine(s)
            }
        }
    }

    /// "17% RAM" as one line of text, so it scales down instead of truncating.
    private func mini(_ k: String, _ v: Double, _ c: Color) -> some View {
        let num = Text("\(Fmt.int(v))%").font(.system(size: 16, weight: .bold, design: .rounded))
        let lab = Text(" \(k)").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
        return Text("\(num)\(lab)").lineLimit(1).minimumScaleFactor(0.6)
    }

    private func sitesText(_ s: J) -> String {
        let sites = s["sites"].list
        let up = sites.filter { $0["up"].b }.count
        return "\(up)/\(sites.count)"
    }

    private func statusLine(_ s: J) -> some View {
        let st = status(s)
        // the symbol carries the warning when Clear or Tinted mode drops the red
        return (st.ok ? Text(st.text) : Text("\(Image(systemName: "exclamationmark.triangle.fill")) \(st.text)"))
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(st.ok ? Color.secondary : Theme.bad)
            .lineLimit(1)
    }

    private func status(_ s: J) -> (ok: Bool, text: String, short: String) {
        let ctrs = s["containers"].list, hidden = s["hiddenList"].list
        if let bad = ctrs.first(where: { $0["cls"].s != "ok" }) {
            let n = Names.app(bad["name"].s ?? "").name
            return (false, "\(n) is \((bad["status"].s ?? "down").lowercased())", "\(n) down")
        }
        if let d = s["sites"].list.first(where: { !$0["up"].b }) {
            let n = Names.sites[d["name"].s ?? ""] ?? d["name"].s ?? "A site"
            return (false, "\(n) is down", "Site down")
        }
        let closing = s["alerts"].list.filter { $0["kind"].s == "expiry" && $0["level"].s == "warn" }.count
        if closing > 0 {
            return (true, "\(closing) \(closing == 1 ? "gallery" : "galleries") closing", "All running")
        }
        let off = ctrs.filter { $0["status"].s == "Off" }.count, on = ctrs.count + hidden.count - off
        return (true, off > 0 ? "\(on) apps running, \(off) off" : "All \(on) apps running", "All running")
    }
}

struct HealthWidgetView: View {
    var entry: Entry
    var family: WidgetFamily

    var body: some View {
        let h = entry.data["health"]
        if !h["ok"].b { NoData() } else {
            let st = h["steps"], hr = h["heart"], sl = h["sleep"]
            let steps = st["today"].d ?? 0, goal = st["goal"].d ?? 8000
            switch family {
            case .accessoryCircular:
                Gauge(value: min(steps, goal), in: 0...goal) {
                    Image(systemName: "figure.walk")
                } currentValueLabel: {
                    Text(steps >= 1000 ? Fmt.one(steps / 1000) + "k" : Fmt.int(steps))
                }
                .gaugeStyle(.accessoryCircular)
                .widgetLabel("\(Fmt.int(steps)) steps")
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(Fmt.int(steps)) steps").font(.headline).widgetAccentable()
                    Text("Slept \(Fmt.hours(sl["hoursLast"].d))")
                    Text("Cardio \(Fmt.int(hr["azmWeek"].d)) of \(Fmt.int(hr["azmGoal"].d ?? 150)) min").foregroundStyle(.secondary)
                }
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .frame(maxWidth: .infinity, alignment: .leading)
            case .accessoryInline:
                Text("\(Fmt.int(steps)) steps · slept \(Fmt.hours(sl["hoursLast"].d))")
            case .systemMedium:
                medium(st, hr, sl)
            default:
                small(st, hr, sl)
            }
        }
    }

    private func rings(_ st: J, _ hr: J, _ sl: J) -> [(Double, Color)] {
        [(st["goalPct"].d ?? 0, Theme.steps), (hr["azmPct"].d ?? 0, Theme.heart),
         (min(100, (sl["hoursLast"].d ?? 0) / 8 * 100), Theme.sleep)]
    }

    private func small(_ st: J, _ hr: J, _ sl: J) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            WHead(title: "Health", accent: Theme.heart, entry: entry)
            Spacer(minLength: 4)
            HStack(alignment: .center, spacing: 10) {
                WRings(rings: rings(st, hr, sl), size: 58, width: 7.5)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Fmt.int(st["today"].d)).font(.system(size: 22, weight: .bold, design: .rounded))
                        .lineLimit(1).minimumScaleFactor(0.6)
                    Text("steps").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            Text("Slept \(Fmt.hours(sl["hoursLast"].d))")
                .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
        }
    }

    private func medium(_ st: J, _ hr: J, _ sl: J) -> some View {
        let days = st["days"].list.suffix(7).map { $0["steps"].d ?? 0 }
        let goal = st["goal"].d ?? 8000
        return HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                WHead(title: "Health", accent: Theme.heart, entry: entry)
                Spacer(minLength: 6)
                WRings(rings: rings(st, hr, sl), size: 92, width: 11)
                Spacer(minLength: 0)
            }
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    WValue(index: 0, label: "Steps", color: Theme.steps, value: Fmt.int(st["today"].d), big: 17)
                    WValue(index: 1, label: "Cardio", color: Theme.heart, value: Fmt.int(hr["azmWeek"].d), unit: "min", big: 17)
                    WValue(index: 2, label: "Sleep", color: Theme.sleep, value: Fmt.hours(sl["hoursLast"].d), big: 17)
                }
                Spacer(minLength: 0)
                // last 7 days of steps, today brightest
                GeometryReader { g in
                    let maxV = max(days.max() ?? 1, goal, 1)
                    HStack(alignment: .bottom, spacing: 6) {
                        ForEach(Array(days.enumerated()), id: \.offset) { i, v in
                            UnevenRoundedRectangle(topLeadingRadius: 3.5, bottomLeadingRadius: 1.5,
                                                   bottomTrailingRadius: 1.5, topTrailingRadius: 3.5, style: .continuous)
                                .fill(Theme.steps.opacity(i == days.count - 1 || v >= goal ? 1 : 0.35))
                                .frame(height: max(2, g.size.height * v / maxV))
                                .widgetAccentable()
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .bottom)
                }
                .frame(height: 34)
                Text("steps, last 7 days").font(.system(size: 10.5, weight: .medium)).foregroundStyle(.tertiary)
            }
        }
    }
}
