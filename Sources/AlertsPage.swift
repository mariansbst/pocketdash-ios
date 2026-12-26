import SwiftUI

struct AlertsPage: View {
    @Environment(Store.self) private var store

    var body: some View {
        let all = store.notices
        let now = all.filter { $0.level != "info" }
        let closed = all.filter { $0.kind == "closed" }, later = all.filter { $0.level == "info" && !["closed", "fixed"].contains($0.kind) }
        let fixed = all.filter { $0.kind == "fixed" }
        Page(title: "Notifications", accent: Theme.warn, lede: lede(now.count, later.count)) { a in
            if !now.isEmpty { card("Needs a look", now, 0, a) }
            if !later.isEmpty { card("Coming up", later, 1, a) }
            if !fixed.isEmpty { card("Restarted for you", fixed, 1, a) }
            if !closed.isEmpty { card("Closed, still taking space", closed, 2, a) }
            ReminderNote()
            if store.hiddenCount > 0 {
                Button("Show \(store.hiddenCount) hidden") { withAnimation(.smooth) { store.unhideAll() } }
                    .buttonStyle(.glass)
                    .padding(.top, 8)
            }
        }
    }

    private func lede(_ now: Int, _ later: Int) -> Text {
        if store.data.isNull { return Text("Connecting to your server…") }
        if now > 0 {
            return Text("\(Text("\(now) \(now == 1 ? "thing needs" : "things need") a look").foregroundStyle(.primary))\(later > 0 ? ", \(later) more coming up." : ".")")
        }
        return Text(later > 0 ? "Nothing urgent. \(later) coming up." : "Nothing needs you right now.")
    }

    private func card(_ title: String, _ items: [Notice], _ index: Int, _ a: Bool) -> some View {
        Card(title: title, index: index, appeared: a) {
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { i, n in
                    if i > 0 { Rectangle().fill(Theme.hair).frame(height: 1) }
                    if n.kind == "expiry" {
                        ExpandRow(title: n.title, sub: "Gallery closes \(n.gallery["date"].s ?? "soon")",
                                  value: GalleriesPage.daysText(n.gallery["days"].i ?? 0), color: n.color, icon: icon(n)) {
                            VStack(alignment: .leading, spacing: 14) { GalleryFacts(g: n.gallery); buttons(n) }
                        }
                    } else if n.kind == "closed" {
                        ExpandRow(title: n.title, sub: n.detail, value: "\(Fmt.one(n.gallery["gb"].d)) GB", icon: icon(n)) {
                            VStack(alignment: .leading, spacing: 14) { GalleryFacts(g: n.gallery); buttons(n) }
                        }
                    } else if n.kind == "app" {
                        ExpandRow(title: n.title, value: n.detail.lowercased(), color: n.color, icon: icon(n)) {
                            HStack(alignment: .top, spacing: 10) { RestartButton(raw: n.raw); hide(n) }
                        }
                    } else if n.kind == "fixed" {
                        ExpandRow(title: n.title, sub: n.detail.prefix(1).uppercased() + n.detail.dropFirst(), value: "", icon: icon(n)) { hide(n) }
                    } else {
                        ExpandRow(title: n.title, value: n.detail.lowercased(), color: n.color, icon: icon(n)) { hide(n) }
                    }
                }
            }
        }
    }

    private func icon(_ n: Notice) -> AnyView {
        switch n.kind {
        case "app", "fixed": return AnyView(AppLogo(raw: n.raw, size: 34))
        case "site": return AnyView(SiteIcon(name: n.raw))
        default:
            let pick: (String, Color) = switch n.kind {
            case "expiry": ("hourglass", n.level == "info" ? Theme.gallery : Theme.warn)
            case "closed": ("archivebox.fill", .secondary)
            case "drive": ("internaldrive.fill", n.color)
            default: n.id == "reboot" ? ("power", Theme.cpu) : n.id == "pihole-off" ? ("shield.slash.fill", Theme.warn) : ("externaldrive.badge.exclamationmark", n.color)
            }
            return AnyView(Image(systemName: pick.0).font(.system(size: 16, weight: .semibold)).foregroundStyle(pick.1)
                .frame(width: 34, height: 34).background(.white.opacity(0.07), in: .rect(cornerRadius: 8, style: .continuous)).accessibilityHidden(true))
        }
    }

    private func buttons(_ n: Notice) -> some View {
        HStack(spacing: 10) { OpenGalleryButton(id: n.gallery.galleryID); ExtendButton(g: n.gallery); hide(n) }
    }

    private func hide(_ n: Notice) -> some View {
        Button("Hide this") { withAnimation(.smooth) { store.hide(n.id) } }
            .font(.subheadline.weight(.medium))
            .buttonStyle(.glass)
    }
}

/// Says when the phone will speak up, or how to let it.
struct ReminderNote: View {
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @State private var allowed = true

    var body: some View {
        VStack(spacing: 10) {
            Text(allowed ? "You get a reminder 7 days and 1 day before a gallery closes, at 17:00."
                         : "iPhone notifications are off, so you won't get gallery reminders.")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if !allowed {
                Button("Open Settings") { openURL(URL(string: UIApplication.openNotificationSettingsURLString)!) }.buttonStyle(.glass)
            }
        }
        .padding(.horizontal, 24).padding(.top, 8)
        .task(id: phase) { allowed = await Reminders.allowed() }
    }
}
