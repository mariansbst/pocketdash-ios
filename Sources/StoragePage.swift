import SwiftUI

struct Drive: Identifiable {
    var id: String
    var label: String
    var used: Double
    var total: Double
    var pct: Double
    var rate: String?
    var eta: String?
    var color: Color
}

struct StoragePage: View {
    @Environment(Store.self) private var store
    private static let palette: [Color] = [Theme.disk, Theme.cpu, Theme.mem, Theme.steps,
                                           Color(red: 1, green: 0.48, blue: 0.78), Color(red: 0.78, green: 0.88, blue: 0.35)]

    var body: some View {
        let s = store.data
        let drives = Self.drives(s)
        let used = drives.reduce(0) { $0 + $1.used }, total = drives.reduce(0) { $0 + $1.total }
        Page(title: "Storage", accent: Theme.disk, lede: lede(drives, used, total)) { a in
            Card(title: "All drives", trailing: total > 0 ? "\(Int((used / total * 100).rounded()))% full" : nil, index: 0, appeared: a) {
                SegmentBar(segments: drives.map { (total > 0 ? $0.used / total : 0, $0.color) }, appeared: a)
                HStack { Text("\(Fmt.gb(used)) used"); Spacer(); Text("\(Fmt.gb(total - used)) free") }
                    .font(.caption).foregroundStyle(.tertiary)
                    .padding(.bottom, 4)
                VStack(spacing: 0) {
                    ForEach(Array(drives.enumerated()), id: \.element.id) { i, d in
                        Rectangle().fill(Theme.hair).frame(height: 1)
                        DriveRow(d: d, appeared: a)
                    }
                }
            }
            let im = s["immich"]
            if im["ok"].b {
                Card(title: "Immich", trailing: "photo library", index: 1, appeared: a) {
                    StatRow(stats: [
                        Stat(value: Fmt.int(im["photos"].d), label: "photos"),
                        Stat(value: Fmt.int(im["videos"].d), label: "videos"),
                        Stat(value: Fmt.one(im["diskUsedGB"].d), unit: "GB", label: "on disk")
                    ])
                }
            }
        }
    }

    private func lede(_ drives: [Drive], _ used: Double, _ total: Double) -> Text {
        if drives.isEmpty { return Text("Connecting to your server…") }
        let full = drives.first { $0.pct >= 85 }
        let growing = drives.first { $0.eta?.isEmpty == false }
        let lead = Text("\(Fmt.gb(used)) used").foregroundStyle(.primary)
        let base = "of \(Fmt.gb(total)) across \(drives.count) drives."
        if let full {
            let warn = Text("\(full.label) is \(Int(full.pct))% full.").foregroundStyle(Theme.warn)
            return Text("\(lead) \(base) \(warn)")
        }
        if let g = growing, let eta = g.eta {
            return Text("\(lead) \(base) \(g.label) fills up in \(eta.replacingOccurrences(of: " to full", with: "")).")
        }
        return Text("\(lead) \(base) Nothing is filling up.")
    }

    static func drives(_ s: J) -> [Drive] {
        let disk = s["disk"]
        var raw = disk["mounts"].list
        if !raw.contains(where: { $0["mount"].s == "/" }) && disk["totalGB"].d != nil {
            raw.insert(.obj(["name": .str("root"), "mount": .str("/"), "usedGB": disk["usedGB"], "totalGB": disk["totalGB"],
                             "pct": disk["pct"], "rate": disk["rate"], "eta": disk["eta"]]), at: 0)
        }
        let sorted = raw.sorted { ($0["usedGB"].d ?? 0) > ($1["usedGB"].d ?? 0) }
        return sorted.enumerated().map { i, m in
            let name = m["name"].s ?? "?"
            return Drive(id: m["mount"].s ?? name, label: Names.drives[name] ?? name,
                         used: m["usedGB"].d ?? 0, total: m["totalGB"].d ?? 0, pct: m["pct"].d ?? 0,
                         rate: m["rate"].s, eta: m["eta"].s.flatMap { $0.isEmpty ? nil : $0 },
                         color: palette[i % palette.count])
        }
    }
}

struct DriveRow: View {
    var d: Drive
    var appeared: Bool

    var body: some View {
        VStack(spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                RoundedRectangle(cornerRadius: 3, style: .continuous).fill(d.color).frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 1) {
                    Text(d.label).font(.body)
                    if let meta { Text(meta).font(.caption).foregroundStyle(Theme.warn.opacity(0.9)) }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Text("\(Int(d.pct.rounded()))%").font(.system(.body, design: .rounded).weight(.semibold))
                        .contentTransition(.numericText())
                    Text("\(Fmt.gb(d.used)) of \(Fmt.gb(d.total))").font(.caption).foregroundStyle(.secondary)
                }
            }
            Track(pct: d.pct, color: Theme.level(d.pct, d.color), height: 4, appeared: appeared)
                .padding(.leading, 22)
        }
        .padding(.vertical, 12)
    }

    private var meta: String? {
        if let eta = d.eta { return "\(d.rate ?? "") · full in \(eta.replacingOccurrences(of: " to full", with: ""))" }
        if let r = d.rate, !r.hasPrefix("±0") { return r }
        return nil
    }
}
