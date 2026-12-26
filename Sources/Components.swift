import SwiftUI
import Charts

enum Theme {
    static let cpu = Color(red: 0.23, green: 0.84, blue: 0.95)
    static let mem = Color(red: 0.70, green: 0.55, blue: 1.00)
    static let disk = Color(red: 0.25, green: 0.88, blue: 0.68)
    static let sleep = Color(red: 0.56, green: 0.49, blue: 1.00)
    static let heart = Color(red: 1.00, green: 0.42, blue: 0.34)
    static let steps = Color(red: 1.00, green: 0.71, blue: 0.28)
    static let gallery = Color(red: 0.78, green: 0.88, blue: 0.35)
    static let ok = Color(red: 0.25, green: 0.88, blue: 0.68)
    static let warn = Color(red: 1.00, green: 0.65, blue: 0.24)
    static let bad = Color(red: 1.00, green: 0.33, blue: 0.41)
    static let surface = Color(white: 0.075)
    static let hair = Color.white.opacity(0.07)

    // Concentric geometry: anything nested in a card uses (outer radius - padding),
    // so the curves run parallel instead of looking pinched.
    static let margin: CGFloat = 16
    static let cardRadius: CGFloat = 30
    static let cardPad: CGFloat = 18
    static var inner: CGFloat { cardRadius - cardPad }      // 12

    static func level(_ pct: Double?, _ base: Color) -> Color {
        guard let p = pct else { return base }
        return p >= 92 ? bad : p >= 80 ? warn : base
    }

    static let spring = Animation.spring(duration: 0.6, bounce: 0.22)
}

// MARK: - formatting

enum Fmt {
    static let en = Locale(identifier: "en_US")
    static func int(_ v: Double?) -> String {
        guard let v else { return "–" }
        return Int(v.rounded()).formatted(.number.locale(en))
    }
    static func one(_ v: Double?) -> String {
        guard let v else { return "–" }
        return v.formatted(.number.precision(.fractionLength(0...1)).locale(en))
    }
    static func gb(_ v: Double?) -> String {
        guard let v else { return "–" }
        return v >= 1000 ? one(v / 1000) + " TB" : int(v) + " GB"
    }
    static func hours(_ v: Double?) -> String {
        guard let v else { return "–" }
        var h = Int(v), m = Int(((v - Double(h)) * 60).rounded())
        if m == 60 { h += 1; m = 0 }
        return m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }
    /// "148b" / "12k" / "3.4M" (bytes per second from the server) -> "12 KB/s"
    static func rate(_ s: String?) -> (String, String) {
        guard let s, let unit = s.last else { return ("–", "") }
        let n = String(s.dropLast())
        switch unit {
        case "b": return (n, "B/s")
        case "k": return (n, "KB/s")
        case "M": return (n, "MB/s")
        case "G": return (n, "GB/s")
        default: return (s, "")
        }
    }
    static func uptime(_ s: String?) -> String {
        guard let s else { return "a while" }
        if let d = s.firstMatch(of: /(\d+)d/)?.1, let n = Int(d) { return n == 1 ? "1 day" : "\(n) days" }
        if let h = s.firstMatch(of: /(\d+)h/)?.1, let n = Int(h) { return n == 1 ? "1 hour" : "\(n) hours" }
        return "a few minutes"
    }
}

/// Human names for the containers and sites, instead of image tags and slugs.
enum Names {
    static let apps: [String: (String, String?)] = [
        "immich_server": ("Immich", "photo library"),
        "immich_postgres": ("Immich database", nil),
        "immich_machine_learning": ("Immich search", "faces + objects"),
        "immich_redis": ("Immich cache", nil),
        "picpeak-backend": ("PicPeak", "client galleries"),
        "picpeak-postgres": ("PicPeak database", nil),
        "picpeak-frontend": ("PicPeak site", nil),
        "picpeak-redis": ("PicPeak cache", nil),
        "picpeak-tunnel-1": ("PicPeak tunnel", "Cloudflare"),
        "pihole": ("Pi-hole", "ad blocking"),
        "serverdash": ("Dashboard", "this app"),
        "navidrome": ("Navidrome", "music"),
    ]
    static func app(_ raw: String) -> (name: String, role: String?) {
        if let hit = apps[raw] { return hit }
        let pretty = raw.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
        return (pretty.prefix(1).uppercased() + pretty.dropFirst(), nil)
    }
    /// Site name from the feed: the address to show.
    static let sites: [String: String] = [:]
    static let drives = ["root": "System", "storage_ssd": "Storage SSD", "immich_data": "Immich photos",
                         "picpeak_data": "PicPeak galleries", "musicdrive": "Music"]
}

// MARK: - notifications

/// One thing worth knowing, worked out by the server (`alerts` in /mstate).
struct Notice: Identifiable {
    var id: String
    var level: String
    var kind: String
    var title: String
    var detail: String
    var gallery: J
    /// Container name, for restarts.
    var raw: String

    init(_ j: J) {
        id = j["id"].s ?? ""
        level = j["level"].s ?? "info"
        kind = j["kind"].s ?? ""
        detail = j["detail"].s ?? ""
        gallery = j["gallery"]
        raw = j["title"].s ?? ""
        switch kind {
        case "app", "fixed": title = Names.app(raw).name
        case "site": title = Names.sites[raw] ?? raw
        case "drive": title = Names.drives[raw] ?? raw
        default: title = raw
        }
        if kind == "fixed", let at = j["at"].d {
            detail += " by itself at " + Date(timeIntervalSince1970: at / 1000).formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(Locale(identifier: "en_GB")))
        }
    }

    var color: Color { level == "bad" ? Theme.bad : level == "warn" ? Theme.warn : .secondary }
}

// MARK: - building blocks

/// Content card. Its index staggers the entrance so the page settles top to bottom.
struct Card<Content: View>: View {
    var title: String
    var trailing: String? = nil
    var index: Int = 0
    var appeared: Bool
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.system(size: 17, weight: .semibold))
                Spacer()
                if let trailing {
                    Text(trailing).font(.footnote).foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }
            }
            content
        }
        .padding(Theme.cardPad)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .fill(Theme.surface)
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                        .fill(LinearGradient(colors: [.white.opacity(0.045), .clear], startPoint: .top, endPoint: .center))
                }
        }
        .containerShape(.rect(cornerRadius: Theme.cardRadius, style: .continuous))
        .geometryGroup()
        .animation(.spring(duration: 0.7, bounce: 0).delay(Double(index) * 0.06)) { card in
            card
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 18)
        }
        .scrollTransition(.interactive, axis: .vertical) { view, phase in
            view
                .scaleEffect(phase.value < 0 ? 1 + phase.value * 0.06 : 1, anchor: .bottom)
                .opacity(phase.value < 0 ? 1 + phase.value * 0.5 : 1)
        }
    }
}

/// Big title with the accent full stop, plus one computed sentence.
struct Header: View {
    var title: String
    var accent: Color
    var lede: Text
    var appeared: Bool
    @Environment(\.verticalSizeClass) private var vClass

    var body: some View {
        let side = vClass == .compact
        let stack = side ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 18)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
        stack {
            Text("\(title)\(Text(".").foregroundStyle(accent))")
                .font(.system(size: side ? 32 : 44, weight: .heavy))
                .kerning(side ? -1 : -1.4)
                .fixedSize(horizontal: side, vertical: false)
            lede
                .font(.system(size: side ? 16 : 18, weight: .regular))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 6)
        .padding(.top, vClass == .compact ? -42 : 8)
        .padding(.trailing, vClass == .compact ? 130 : 0)
        .padding(.bottom, 6)
        .animation(.spring(duration: 0.6, bounce: 0)) { head in
            head
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 12)
        }
    }
}

struct Stat: Identifiable {
    var id: String { label }
    var value: String
    var unit: String = ""
    var label: String
    var note: Text? = nil
    /// Shown instead of the label.
    var icon: String? = nil
}

/// A row of numbers split by hairlines.
struct StatRow: View {
    var stats: [Stat]
    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(stats.enumerated()), id: \.element.id) { i, s in
                if i > 0 { Rectangle().fill(Theme.hair).frame(width: 1).padding(.horizontal, 10) }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(s.value).font(.system(size: 23, weight: .bold, design: .rounded))
                            .contentTransition(.numericText())
                        if !s.unit.isEmpty {
                            Text(s.unit).font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(1).minimumScaleFactor(0.7)
                    if let icon = s.icon {
                        Image(systemName: icon).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                            .frame(height: 18).accessibilityLabel(s.label)
                    } else {
                        Text(s.label).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    if let n = s.note { n.font(.caption).lineLimit(1).minimumScaleFactor(0.8) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

func deltaNote(_ now: Double?, _ prev: Double?, unit: String, lowerIsGood: Bool = false, than: String = "last week") -> Text? {
    guard let now, let prev else { return nil }
    let d = ((now - prev) * 10).rounded() / 10
    if d == 0 { return Text("same as \(than)").foregroundStyle(.tertiary) }
    let good = lowerIsGood ? d < 0 : d > 0
    return Text("\(d > 0 ? "▲" : "▼") \(Fmt.one(abs(d)))\(unit) vs \(than)").foregroundStyle(good ? Theme.ok : Theme.bad)
}

/// Thin capacity bar that grows in from the left.
struct Track: View {
    var pct: Double
    var color: Color
    var height: CGFloat = 5
    var appeared: Bool = true
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.07))
                Capsule().fill(color)
                    .frame(width: max(height, g.size.width * min(1, max(0, pct / 100)) * (appeared ? 1 : 0)))
            }
        }
        .frame(height: height)
        .animation(.spring(duration: 0.9, bounce: 0.15).delay(0.25), value: appeared)
        .animation(.smooth, value: pct)
    }
}

/// Segmented capacity bar (iOS Storage style). Segments are (fraction 0-1, color).
struct SegmentBar: View {
    var segments: [(Double, Color)]
    var height: CGFloat = 16
    var appeared: Bool
    var body: some View {
        GeometryReader { g in
            HStack(spacing: 2) {
                ForEach(Array(segments.enumerated()), id: \.offset) { i, s in
                    Rectangle().fill(s.1)
                        .frame(width: max(0, (g.size.width - CGFloat(segments.count) * 2) * s.0 * (appeared ? 1 : 0)))
                        .animation(.spring(duration: 0.9, bounce: 0.12).delay(0.2 + Double(i) * 0.06), value: appeared)
                }
                Spacer(minLength: 0)
            }
            .background(.white.opacity(0.06))
            .clipShape(Capsule())
        }
        .frame(height: height)
    }
}

/// One ring's arc. Only `progress` animates, so the ring can sweep but never move.
struct RingArc: Shape {
    var progress: Double
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addArc(center: CGPoint(x: rect.midX, y: rect.midY), radius: min(rect.width, rect.height) / 2,
                 startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * max(0.0005, min(1, progress))), clockwise: false)
        return p
    }
}

/// Apple Fitness-style concentric rings, outer to inner.
struct Rings: View {
    var rings: [(Double, Color)]
    var size: CGFloat = 146
    var width: CGFloat = 16
    var gap: CGFloat = 3.5
    var appeared: Bool
    @State private var shown: [Double] = []

    var body: some View {
        ZStack {
            ForEach(Array(rings.enumerated()), id: \.offset) { i, r in
                let inset = CGFloat(i) * (width + gap) + width / 2
                let p = i < shown.count ? shown[i] : 0
                Circle()
                    .stroke(r.1.opacity(0.17), lineWidth: width)
                    .padding(inset)
                RingArc(progress: p)
                    .stroke(
                        AngularGradient(colors: [r.1.mix(with: .black, by: 0.1), r.1, r.1.mix(with: .white, by: 0.08)],
                                        center: .center, startAngle: .degrees(-90), endAngle: .degrees(270)),
                        style: StrokeStyle(lineWidth: width, lineCap: .round))
                    .padding(inset)
                    .opacity(p > 0.004 ? 1 : 0)
            }
        }
        .frame(width: size, height: size)
        .geometryGroup()
        .onAppear { sync(animated: appeared) }
        .onChange(of: appeared) { _, on in
            if on { sync(animated: true) } else { reset() }
        }
        .onChange(of: rings.map(\.0)) { _, _ in
            guard appeared else { return }
            withAnimation(.smooth(duration: 0.8)) { shown = targets }
        }
    }

    private var targets: [Double] { rings.map { max(0, min(1, $0.0 / 100)) } }

    private func reset() {
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { shown = Array(repeating: 0, count: rings.count) }
    }

    private func sync(animated: Bool) {
        reset()
        guard animated else { return }
        for (i, v) in targets.enumerated() {
            withAnimation(.spring(duration: 1.25, bounce: 0).delay(0.18 + Double(i) * 0.09)) {
                if i < shown.count { shown[i] = v }
            }
        }
    }
}

struct LegendItem: Identifiable {
    var id: String { label }
    var label: String
    var color: Color
    var value: String
    var unit: String = ""
    var sub: String
}

struct RingLegend: View {
    var items: [LegendItem]
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            ForEach(items) { it in
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 7) {
                        RoundedRectangle(cornerRadius: 3, style: .continuous).fill(it.color).frame(width: 9, height: 9)
                        Text(it.label).font(.footnote).foregroundStyle(.secondary)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(it.value).font(.system(size: 28, weight: .bold, design: .rounded))
                            .contentTransition(.numericText())
                        if !it.unit.isEmpty {
                            Text(it.unit).font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(.secondary)
                        }
                    }
                    Text(it.sub).font(.caption).foregroundStyle(.tertiary).lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Short computed conclusions under a chart.
struct Patterns: View {
    var items: [String]
    var color: Color
    var divider = true
    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                if divider { Rectangle().fill(Theme.hair).frame(height: 1).padding(.bottom, 2) }
                ForEach(items, id: \.self) { t in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        RoundedRectangle(cornerRadius: 1.5).fill(color).frame(width: 6, height: 6).rotationEffect(.degrees(45))
                            .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                        Text(t).font(.subheadline).foregroundStyle(.primary.opacity(0.9))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}

func patternTexts(_ j: J, max: Int = 3) -> [String] {
    Array(j.list.compactMap { $0["text"].s }.filter { !$0.isEmpty }.prefix(max))
}

// MARK: - charts

struct BarPoint: Identifiable {
    var id: Int
    var label: String
    var value: Double
}

/// Rounded bars with day labels, an optional dashed goal and a highlighted bar.
/// Touch and slide across it to read exact values.
struct BarChart: View {
    var points: [BarPoint]
    var color: Color
    var goal: Double? = nil
    var highlight: Int? = nil
    var showValues = true
    var height: CGFloat = 150
    var format: (Double) -> String = { Fmt.int($0) }
    var detail: (BarPoint) -> String = { Fmt.int($0.value) }
    var appeared: Bool
    @State private var picked: String?

    var body: some View {
        let maxV = max(points.map(\.value).max() ?? 1, goal ?? 0, 1)
        let sel = picked.flatMap(Int.init)
        Chart {
            ForEach(points) { p in
                let reached = p.id == highlight || goal.map { p.value >= $0 } ?? true
                let dim = sel != nil && sel != p.id
                BarMark(
                    x: .value("i", String(p.id)),
                    y: .value("v", appeared ? max(p.value, maxV * 0.012) : 0),
                    width: .ratio(points.count > 12 ? 0.7 : 0.62)
                )
                .cornerRadius(points.count > 12 ? 3 : 7, style: .continuous)
                .foregroundStyle(p.value <= 0 ? Color.white.opacity(0.1) : color.opacity(dim ? 0.18 : (reached ? 1 : 0.36)))
                .annotation(position: .top, spacing: 4) {
                    if showValues && p.value > 0 && sel == nil {
                        Text(format(p.value))
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(p.id == highlight ? .primary : .secondary)
                            .opacity(appeared ? 1 : 0)
                    }
                }
            }
            if let goal {
                RuleMark(y: .value("goal", goal))
                    .lineStyle(StrokeStyle(lineWidth: 1, lineCap: .round, dash: [2, 5]))
                    .foregroundStyle(.white.opacity(0.32))
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle().fill(.clear).contentShape(.rect)
                    .onTapGesture { loc in
                        guard let plot = proxy.plotFrame, !points.isEmpty else { return }
                        let f = geo[plot]
                        let idx = Int(((loc.x - f.minX) / f.width * CGFloat(points.count)).rounded(.down))
                        guard points.indices.contains(idx) else { return }
                        let v = String(points[idx].id)
                        picked = picked == v ? nil : v
                    }
                // the readout floats just above the tapped bar, in glass
                if let sel, let p = points.first(where: { $0.id == sel }), let plot = proxy.plotFrame,
                   let x = proxy.position(forX: String(p.id)), let y = proxy.position(forY: max(p.value, maxV * 0.012)) {
                    let f = geo[plot]
                    Text(detail(p))
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .fixedSize()
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .glassEffect(.regular, in: .capsule)
                        .alignmentGuide(HorizontalAlignment.center) { $0.width / 2 }
                        .position(x: min(max(f.minX + x, f.minX + 70), f.maxX - 70), y: f.minY + y - 22)
                        .transition(.scale(scale: 0.7, anchor: .bottom).combined(with: .opacity))
                        .allowsHitTesting(false)
                        .id(sel)
                }
            }
        }
        .task(id: picked) {
            guard picked != nil else { return }
            try? await Task.sleep(for: .seconds(4))
            picked = nil
        }
        .chartYScale(domain: 0...(maxV * (showValues ? 1.32 : 1.12)))
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks { v in
                AxisValueLabel {
                    if let s = v.as(String.self), let i = Int(s), let p = points.first(where: { $0.id == i }) {
                        Text(p.label)
                            .font(.system(size: 10.5, weight: i == highlight || i == sel ? .bold : .medium, design: .rounded))
                            .foregroundStyle(i == highlight || i == sel ? .primary : .secondary)
                    }
                }
            }
        }
        .frame(height: height)
        .sensoryFeedback(.selection, trigger: picked) { _, new in new != nil }
        .animation(.spring(duration: 0.35, bounce: 0.2), value: picked)
        .animation(.spring(duration: 0.9, bounce: 0.25).delay(0.2), value: appeared)
        .animation(.smooth, value: points.map(\.value))
    }
}

/// Smooth live line with a soft fill and labelled % gridlines.
struct LiveArea: View {
    var values: [Double]
    var color: Color
    var appeared: Bool

    var body: some View {
        let values = smooth(values)
        let peak = values.max() ?? 1
        let top = max(10, (peak * 1.3 / 5).rounded(.up) * 5)
        let step: Double = top > 60 ? 25 : top > 30 ? 10 : 5
        Chart {
            ForEach(Array(values.enumerated()), id: \.offset) { i, v in
                AreaMark(x: .value("t", i), y: .value("cpu", appeared ? v : 0))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(LinearGradient(colors: [color.opacity(0.38), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("t", i), y: .value("cpu", appeared ? v : 0))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(color)
                    .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            }
            if let last = values.last {
                PointMark(x: .value("t", values.count - 1), y: .value("cpu", appeared ? last : 0))
                    .symbolSize(60)
                    .foregroundStyle(color)
            }
        }
        .chartXAxis(.hidden)
        .chartYScale(domain: 0...top)
        .chartYAxis {
            AxisMarks(position: .leading, values: Array(stride(from: step, to: top, by: step))) { v in
                AxisGridLine().foregroundStyle(.white.opacity(0.07))
                AxisValueLabel { if let d = v.as(Double.self) { Text("\(Int(d))%").font(.system(size: 10, weight: .medium, design: .rounded)) } }
            }
        }
        .frame(height: 110)
        .animation(.spring(duration: 1.0, bounce: 0.1).delay(0.15), value: appeared)
        .animation(.smooth(duration: 0.8), value: values)
    }

    /// 3-point moving average: keeps the shape, drops the 2-second jitter.
    private func smooth(_ v: [Double]) -> [Double] {
        guard v.count > 4 else { return v }
        return v.indices.map { i in
            let lo = max(0, i - 1), hi = min(v.count - 1, i + 1)
            return v[lo...hi].reduce(0, +) / Double(hi - lo + 1)
        }
    }
}
