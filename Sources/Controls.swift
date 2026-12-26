import SwiftUI

/// The slim Pi-hole strip on the main page. Hold it to switch off for a while only.
struct PiHoleStrip: View {
    @Environment(Store.self) private var store
    var appeared: Bool
    @State private var wanted: Bool?
    @State private var problem: String?

    var body: some View {
        let p = store.data["pihole"]
        if !p.isNull {
            HStack(spacing: 12) {
                Image("PiHole").resizable().scaledToFit().frame(width: 20, height: 28)
                    .saturation(isOn(p) ? 1 : 0).opacity(isOn(p) ? 1 : 0.6)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Pi-hole").font(.subheadline.weight(.semibold))
                    Text(problem ?? status(p)).font(.caption)
                        .foregroundStyle(problem != nil ? Theme.bad : p["ok"].b && !isOn(p) ? Theme.warn : .secondary)
                        .contentTransition(.numericText())
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Toggle("Pi-hole", isOn: Binding { isOn(p) } set: { set($0) })
                    .labelsHidden().tint(Theme.ok)
                    .disabled(wanted != nil || !p["ok"].b)
            }
            .padding(.leading, 18).padding(.trailing, 14).padding(.vertical, 9)
            .background(Theme.surface, in: .capsule)
            .contentShape(.contextMenuPreview, .capsule)
            .contextMenu {
                if p["ok"].b {
                    Section("Switch off for") {
                        Button("5 minutes") { set(false, 300) }
                        Button("30 minutes") { set(false, 1800) }
                        Button("2 hours") { set(false, 7200) }
                    }
                }
            }
            .sensoryFeedback(.impact(weight: .light), trigger: isOn(p))
            .animation(.smooth(duration: 0.3), value: isOn(p))
            .animation(.spring(duration: 0.7, bounce: 0)) { $0.opacity(appeared ? 1 : 0).offset(y: appeared ? 0 : 18) }
        }
    }

    private typealias Section = SwiftUI.Section

    private func isOn(_ p: J) -> Bool { wanted ?? p["on"].b }

    private func status(_ p: J) -> String {
        if !p["ok"].b { return "Not answering" }
        if wanted != nil { return "Switching" }
        if p["on"].b { return "\(Fmt.int(p["blocked"].d)) ads and trackers blocked in 24 h" }
        guard let back = p["backOnAt"].d else { return "Off, nothing is blocked" }
        let min = max(1, Int(((back / 1000 - Date.now.timeIntervalSince1970) / 60).rounded(.up)))
        return "Off, back on in \(min) min"
    }

    private func set(_ on: Bool, _ seconds: Int? = nil) {
        wanted = on; problem = nil
        Task {
            var body: [String: Any] = ["on": on]
            if let seconds { body["seconds"] = seconds }
            problem = await Remote.send("pihole", body)
            await store.refresh()
            wanted = nil
            if problem != nil { try? await Task.sleep(for: .seconds(6)); problem = nil }
        }
    }
}

/// Restart with a confirm, the spinner while it happens, and the outcome (Notifications tab).
struct RestartButton: View {
    @Environment(Store.self) private var store
    var raw: String
    @State private var asking = false
    @State private var busy = false
    @State private var result: (text: String, ok: Bool)?

    var body: some View {
        let working = busy || store.data["restarting"].list.contains { $0.s == raw }
        VStack(alignment: .leading, spacing: 8) {
            Button { asking = true } label: {
                HStack(spacing: 8) {
                    if working { ProgressView().controlSize(.small) } else { Image(systemName: "arrow.clockwise") }
                    Text(working ? "Restarting" : "Restart")
                }
            }
            .font(.subheadline.weight(.medium))
            .buttonStyle(.glass)
            .disabled(working)
            .confirmationDialog("Restart \(Names.app(raw).name)?", isPresented: $asking, titleVisibility: .visible) {
                Button("Restart") { run() }
            } message: { Text(warning) }
            if let result {
                Text(result.text).font(.footnote).foregroundStyle(result.ok ? Theme.ok : Theme.bad)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var warning: String {
        if raw == "pihole" { return "Home internet can drop for a few seconds." }
        if raw == "serverdash" { return "This app disconnects for a few seconds." }
        if raw.contains("postgres") || raw.contains("redis") { return "The app using it stops for a moment too." }
        return "Offline for a few seconds."
    }

    private func run() {
        busy = true; result = nil
        Task {
            let p = await Remote.send("restart", ["name": raw], timeout: 70)
            await store.refresh()
            result = p.map { ($0, false) } ?? ("Restarted", true)
            busy = false
        }
    }
}

/// Restart and Stop in the logo pop-up, or just Start when the app is off.
/// Restart goes at once; Stop needs a second tap, because it stays off.
struct PowerButtons: View {
    @Environment(Store.self) private var store
    var app: AppItem
    @State private var working: String?
    @State private var sure = false
    @State private var problem: String?

    var body: some View {
        let off = app.light == .off, busy = working != nil || app.status == "Working"
        VStack(spacing: 10) {
            button(off ? "Start" : "Restart", off ? "play.fill" : "arrow.clockwise", nil) { run("restart", off ? "Starting" : "Restarting") }
                .disabled(busy)
            if !off && app.id != "serverdash" {
                button(sure ? "Tap again to stop" : "Stop", "stop.fill", Theme.bad) {
                    if sure { run("stop", "Stopping") } else { withAnimation(.smooth) { sure = true } }
                }
                .disabled(busy)
            }
            if let t = problem ?? working ?? (sure ? warning : nil) {
                Text(t).font(.footnote).foregroundStyle(problem != nil ? Theme.bad : .secondary)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
        }
        .sensoryFeedback(.warning, trigger: sure) { _, n in n }
    }

    private func button(_ t: String, _ icon: String, _ color: Color?, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Label(t, systemImage: icon).font(.headline).foregroundStyle(color.map(AnyShapeStyle.init) ?? AnyShapeStyle(.tint))
                .frame(maxWidth: .infinity).padding(.vertical, 6)
        }
        .buttonStyle(.glass)
    }

    private var warning: String {
        if app.id == "pihole" { return "Your home internet may stop working until you start it again. To only pause ad blocking, use the switch." }
        if app.id.contains("postgres") || app.id.contains("redis") { return "The app that uses it will break until you start it again." }
        return "It stays off until you start it, even after a server restart."
    }

    private func run(_ path: String, _ label: String) {
        working = label; problem = nil; sure = false
        Task {
            problem = await Remote.send(path, ["name": app.id], timeout: 70)
            await store.refresh()
            working = nil
        }
    }
}
