import SwiftUI

struct ServerPage: View {
    @Environment(Store.self) private var store
    var body: some View {
        let s = store.data
        Page(title: "Server", accent: Theme.cpu, lede: lede(s)) { appeared in
            if let say = Power.shared.say { PowerCard(say: say, appeared: appeared) }
            Group {
                PiHoleStrip(appeared: appeared)
                AppsCard(index: 0, appeared: appeared)
                vitals(s, appeared)
                machine(s, appeared)
                websites(s, appeared)
                memory(s, appeared)
                cpuHistory(s, appeared)
            }
            .opacity(Power.shared.away ? 0.4 : 1)
            .disabled(Power.shared.away)
        }
    }

    // MARK: sentence under the title

    private func lede(_ s: J) -> Text {
        let ctrs = s["containers"].list, hidden = s["hiddenList"].list
        let bad = ctrs.filter { $0["cls"].s != "ok" }
        let down = s["sites"].list.filter { !$0["up"].b }
        if s.isNull { return Text("Connecting to your server…") }
        if Power.shared.away {
            return Text("The numbers below are old\(s["ts"].d.map { ", from " + Date(timeIntervalSince1970: $0 / 1000).formatted(date: .omitted, time: .shortened) } ?? "").")
        }
        if let first = bad.first {
            let name = Names.app(first["name"].s ?? "").name
            let what = Text("\(name) is \((first["status"].s ?? "down").lowercased())").foregroundStyle(Theme.bad)
            return Text("\(what)\(bad.count > 1 ? ", and \(bad.count - 1) more." : ".")")
        }
        if let d = down.first {
            let what = Text("\(Names.sites[d["name"].s ?? ""] ?? d["name"].s ?? "A site") is down.").foregroundStyle(Theme.bad)
            return Text("\(what) Everything else is running.")
        }
        let off = ctrs.filter { $0["status"].s == "Off" }.count, on = ctrs.count + hidden.count - off
        let lead = Text(off > 0 ? "\(on) apps running, \(off) off" : "All \(on) apps running").foregroundStyle(.primary)
        return Text("\(lead), every site up. Up \(Fmt.uptime(s["uptime"].s)).")
    }

    // MARK: cards

    @ViewBuilder private func vitals(_ s: J, _ a: Bool) -> some View {
        let cpu = s["cpu"]["pct"].d, ram = s["ram"], disk = s["disk"], load = s["load"]
        Card(title: "Right now", index: 1, appeared: a) {
            HStack(spacing: 22) {
                Rings(rings: [
                    (cpu ?? 0, Theme.level(cpu, Theme.cpu)),
                    (ram["pct"].d ?? 0, Theme.level(ram["pct"].d, Theme.mem)),
                    (disk["pct"].d ?? 0, Theme.level(disk["pct"].d, Theme.disk))
                ], appeared: a)
                RingLegend(items: [
                    LegendItem(label: "CPU", color: Theme.cpu, value: Fmt.int(cpu), unit: "%",
                               sub: "\(load["cores"].i ?? 4) cores · load \(load["one"].d.map { String(format: "%.2f", $0) } ?? "–")"),
                    LegendItem(label: "Memory", color: Theme.mem, value: Fmt.int(ram["pct"].d), unit: "%",
                               sub: "\(Fmt.one(ram["usedGB"].d)) of \(Fmt.one(ram["totalGB"].d)) GB"),
                    LegendItem(label: "System disk", color: Theme.disk, value: Fmt.int(disk["pct"].d), unit: "%",
                               sub: "\(Fmt.gb(disk["usedGB"].d)) of \(Fmt.gb(disk["totalGB"].d))")
                ])
            }
        }
    }

    @ViewBuilder private func cpuHistory(_ s: J, _ a: Bool) -> some View {
        let h = s["hist"]["cpu"].nums
        if h.count > 2 {
            let avg = h.reduce(0, +) / Double(h.count)
            Card(title: "CPU, last 5 minutes", trailing: "avg \(Fmt.int(avg))% · peak \(Fmt.int(h.max()))%", index: 6, appeared: a) {
                LiveArea(values: h, color: Theme.cpu, appeared: a)
                HStack { Text("5 min ago"); Spacer(); Text("now") }
                    .font(.caption).foregroundStyle(.tertiary)
            }
        }
    }

    @ViewBuilder private func machine(_ s: J, _ a: Bool) -> some View {
        let down = Fmt.rate(s["net"]["rx"].s), up = Fmt.rate(s["net"]["tx"].s)
        Card(title: "Machine", index: 2, appeared: a) {
            StatRow(stats: [
                Stat(value: Fmt.int(s["temp"]["c"].d), unit: "°C", label: "CPU temp", icon: "thermometer.medium"),
                Stat(value: Fmt.int(s["power"].d), unit: "W", label: "power", icon: "bolt.fill"),
                Stat(value: down.0, unit: down.1, label: "download", icon: "arrow.down"),
                Stat(value: up.0, unit: up.1, label: "upload", icon: "arrow.up")
            ])
            PowerRow()
        }
    }

    @ViewBuilder private func websites(_ s: J, _ a: Bool) -> some View {
        let sites = s["sites"].list
        let down = sites.filter { !$0["up"].b }.count
        Card(title: "Websites", trailing: down > 0 ? "\(down) down" : "all up", index: 3, appeared: a) {
            VStack(spacing: 0) {
                ForEach(Array(sites.enumerated()), id: \.offset) { i, site in
                    if i > 0 { Rectangle().fill(Theme.hair).frame(height: 1) }
                    HStack(spacing: 12) {
                        SiteIcon(name: site["name"].s ?? "")
                        Text(Names.sites[site["name"].s ?? ""] ?? site["name"].s ?? "")
                            .font(.subheadline)
                        Spacer()
                        if site["up"].b {
                            Text("\(site["ms"].i ?? 0) ms")
                                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                                .foregroundStyle(Theme.ok)
                                .contentTransition(.numericText())
                        } else {
                            Text("down").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.bad)
                        }
                    }
                    .padding(.vertical, 10)
                }
            }
        }
    }

    /// RAM on its own: the whole machine, then who uses the most.
    @ViewBuilder private func memory(_ s: J, _ a: Bool) -> some View {
        let d = s["ram"]["detail"]
        let top = AppItem.all(s).sorted { $0.memPct > $1.memPct }.filter { $0.memPct > 0 }.prefix(5)
        let most = max(top.first?.memPct ?? 1, 1)
        if d["totalGB"].d != nil {
            Card(title: "RAM", trailing: "\(Fmt.one(d["appsGB"].d)) of \(Fmt.one(d["totalGB"].d)) GB", index: 5, appeared: a) {
                SegmentBar(segments: [
                    ((d["appsPct"].d ?? 0) / 100, Theme.mem),
                    ((d["cachePct"].d ?? 0) / 100, Theme.mem.opacity(0.32))
                ], appeared: a)
                HStack(spacing: 16) {
                    key("in use", Theme.mem); key("cache", Theme.mem.opacity(0.32)); key("free", .white.opacity(0.1))
                }
                VStack(spacing: 12) {
                    ForEach(Array(top)) { app in
                        HStack(spacing: 12) {
                            AppLogo(raw: app.id, size: 30)
                            Track(pct: app.memPct / most * 100, color: Theme.mem, height: 6, appeared: a)
                            Text(app.mem).font(.system(.subheadline, design: .rounded).weight(.semibold))
                                .frame(width: 72, alignment: .trailing)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(Names.app(app.id).name), \(app.mem)")
                    }
                }
                .padding(.top, 4)
            }
        }
    }

    private func key(_ t: String, _ c: Color) -> some View {
        HStack(spacing: 6) { Circle().fill(c).frame(width: 8, height: 8); Text(t).font(.caption).foregroundStyle(.secondary) }
    }
}

extension J {
    /// Stable identity for list rows.
    var name: String { self["name"].s ?? "" }
}

