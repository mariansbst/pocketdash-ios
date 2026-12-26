import SwiftUI

/// PicPeak client galleries: how many, how big, who is looking, what closes next.
struct GalleriesPage: View {
    @Environment(Store.self) private var store

    var body: some View {
        let g = store.data["galleries"], drive = store.data["picpeak"]
        Page(title: "Galleries", accent: Theme.gallery, lede: lede(g)) { a in
            BrowseCard(index: 0, appeared: a)
            if g["ok"].b {
                Card(title: "PicPeak", trailing: "\(Fmt.int(g["closed"].d)) closed · \(Fmt.int(g["archived"].d)) archived", index: 0, appeared: a) {
                    StatRow(stats: [
                        Stat(value: Fmt.int(g["active"].d), label: "active"),
                        Stat(value: Fmt.int(g["photos"].d), label: "photos in them"),
                        Stat(value: Fmt.int(g["activeGB"].d), unit: "GB", label: "originals")
                    ])
                }
                storage(g, drive, a)
                activity(g, a)
                list("Closing next", "next 30 days", g["expiring"].list, index: 3, a) { x in
                    (Self.daysText(x["days"].i ?? 0), (x["days"].i ?? 99) <= 7 ? Theme.warn : .primary)
                }
                list("Biggest", "active galleries", g["biggest"].list, index: 4, a) { x in ("\(Fmt.one(x["gb"].d)) GB", .primary) }
            }
        }
    }

    static func daysText(_ n: Int) -> String { n <= 0 ? "today" : n == 1 ? "tomorrow" : "\(n) days" }

    private func lede(_ g: J) -> Text {
        guard g["ok"].b else { return Text(store.data.isNull ? "Connecting to your server…" : "No gallery numbers from PicPeak right now.") }
        let lead = Text("\(Fmt.int(g["active"].d)) galleries online").foregroundStyle(.primary)
        let soon = g["expiring"].list.filter { ($0["days"].d ?? 99) <= 7 }.count
        if soon > 0 {
            let warn = Text("\(soon) \(soon == 1 ? "closes" : "close") within a week.").foregroundStyle(Theme.warn)
            return Text("\(lead). \(warn)")
        }
        return Text("\(lead), none closing this week.")
    }

    @ViewBuilder private func storage(_ g: J, _ d: J, _ a: Bool) -> some View {
        if let used = d["usedGB"].d, let total = d["totalGB"].d, total > 0 {
            let act = g["activeGB"].d ?? 0, closed = g["closedGB"].d ?? 0, rest = max(0, used - act - closed)
            Card(title: "Storage used", trailing: "\(Fmt.gb(used)) of \(Fmt.gb(total))", index: 1, appeared: a) {
                SegmentBar(segments: [(act / total, Theme.gallery), (closed / total, Theme.warn), (rest / total, .white.opacity(0.28))], appeared: a)
                VStack(spacing: 9) {
                    key("Active galleries", act, Theme.gallery)
                    key("Closed galleries", closed, Theme.warn)
                    key("Everything else on the drive", rest, .white.opacity(0.28))
                    key("Free", total - used, .white.opacity(0.08))
                }
            }
        }
    }

    private func key(_ label: String, _ gb: Double, _ c: Color) -> some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 3, style: .continuous).fill(c).frame(width: 10, height: 10)
            Text(label).font(.subheadline)
            Spacer()
            Text(Fmt.gb(gb)).font(.system(.subheadline, design: .rounded).weight(.semibold)).contentTransition(.numericText())
        }
    }

    @ViewBuilder private func activity(_ g: J, _ a: Bool) -> some View {
        let top = g["top"].list, most = max(top.first?["views"].d ?? 1, 1)
        Card(title: "Last 30 days", index: 2, appeared: a) {
            StatRow(stats: [
                Stat(value: Fmt.int(g["views"].d), label: "gallery views", note: deltaNote(g["views"].d, g["viewsPrev"].d, unit: "", than: "30 before")),
                Stat(value: Fmt.int(g["downloads"].d), label: "downloads", note: deltaNote(g["downloads"].d, g["downloadsPrev"].d, unit: "", than: "30 before"))
            ])
            if !top.isEmpty {
                VStack(spacing: 0) {
                    ForEach(top, id: \.galleryID) { x in
                        Rectangle().fill(Theme.hair).frame(height: 1)
                        VStack(spacing: 8) {
                            HStack {
                                Text(x.name).font(.subheadline).lineLimit(1)
                                Spacer()
                                Text("\(Fmt.int(x["views"].d)) views").font(.system(.subheadline, design: .rounded).weight(.semibold))
                            }
                            Track(pct: (x["views"].d ?? 0) / most * 100, color: Theme.gallery, height: 4, appeared: a)
                        }
                        .padding(.vertical, 11)
                    }
                }
            }
        }
    }

    @ViewBuilder private func list(_ title: String, _ sub: String, _ items: [J], index: Int, _ a: Bool,
                                   value: @escaping (J) -> (String, Color)) -> some View {
        if !items.isEmpty {
            Card(title: title, trailing: sub, index: index, appeared: a) {
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.galleryID) { i, x in
                        if i > 0 { Rectangle().fill(Theme.hair).frame(height: 1) }
                        let v = value(x)
                        ExpandRow(title: x.name, value: v.0, color: v.1) {
                            VStack(alignment: .leading, spacing: 14) { GalleryFacts(g: x); HStack(spacing: 10) { OpenGalleryButton(id: x.galleryID); ExtendButton(g: x) } }
                        }
                    }
                }
            }
        }
    }
}

extension J {
    var galleryID: Int { self["id"].i ?? 0 }
}

struct GalleryFacts: View {
    var g: J
    var body: some View {
        StatRow(stats: [
            Stat(value: Fmt.int(g["photos"].d), label: "photos"),
            Stat(value: Fmt.one(g["gb"].d), unit: "GB", label: "originals"),
            Stat(value: Fmt.int(g["views"].d), label: "views, 30d"),
            Stat(value: g["date"].s ?? "–", label: g["state"].s == "closed" ? "closed" : "closes")
        ])
    }
}

/// One line that opens in place to show the details under it.
struct ExpandRow<Detail: View>: View {
    var title: String
    var sub: String? = nil
    var value: String
    var color: Color = .primary
    var icon: AnyView? = nil
    @ViewBuilder var detail: Detail
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.spring(duration: 0.4, bounce: 0.15)) { open.toggle() }
            } label: {
                HStack(spacing: 12) {
                    if let icon { icon }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title).font(.body).lineLimit(open ? 3 : 1).multilineTextAlignment(.leading)
                        if let sub { Text(sub).font(.caption).foregroundStyle(.secondary) }
                    }
                    Spacer(minLength: 8)
                    Text(value).font(.system(.subheadline, design: .rounded).weight(.semibold)).foregroundStyle(color)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(open ? 90 : 0))
                }
                .padding(.vertical, 12)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(open ? "expanded" : "collapsed")
            if open { detail.padding(.bottom, 14).transition(.opacity) }
        }
        .clipped()
        .sensoryFeedback(.impact(weight: .light), trigger: open)
    }
}
