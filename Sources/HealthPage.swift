import SwiftUI

struct HealthPage: View {
    @Environment(Store.self) private var store

    var body: some View {
        let h = store.data["health"]
        Page(title: "Health", accent: Theme.heart, lede: lede(h)) { a in
            if h["ok"].b {
                today(h, a)
                steps(h, a)
                hourly(h, a)
                sleep(h, a)
                heart(h, a)
                moving(h, a)
                let ins = patternTexts(h["insights"], max: 4)
                if !ins.isEmpty {
                    Card(title: "Patterns", index: 6, appeared: a) {
                        Patterns(items: ins, color: Theme.sleep, divider: false)
                    }
                }
            }
        }
    }

    private func lede(_ h: J) -> Text {
        if store.data.isNull { return Text("Connecting to your server…") }
        if !h["ok"].b { return Text(h["configured"].b && h["error"].isNull ? "Loading your data…" : "Not connected right now.") }
        let st = h["steps"], sl = h["sleep"]
        let hour = Calendar.current.component(.hour, from: .now)
        if let rem = st["remaining"].d, rem > 0, hour >= 14 {
            let lead = Text("\(Fmt.int(rem)) steps").foregroundStyle(.primary)
            return Text("\(lead) left to hit \(Fmt.int(st["goal"].d)) today.")
        }
        if let rem = st["remaining"].d, rem <= 0 {
            let lead = Text("Step goal done").foregroundStyle(.primary)
            return Text("\(lead), \(Fmt.int(st["today"].d)) and counting.")
        }
        let hrs = sl["hoursLast"].d ?? 0
        let lead = Text(Fmt.hours(hrs)).foregroundStyle(.primary)
        return Text("Slept \(lead) \(hrs >= 7 ? "last night, a good one." : "last night, a bit short.")")
    }

    @ViewBuilder private func today(_ h: J, _ a: Bool) -> some View {
        let st = h["steps"], hr = h["heart"], sl = h["sleep"]
        Card(title: "Today", index: 0, appeared: a) {
            HStack(spacing: 22) {
                Rings(rings: [
                    (st["goalPct"].d ?? 0, Theme.steps),
                    (hr["azmPct"].d ?? 0, Theme.heart),
                    (min(100, (sl["hoursLast"].d ?? 0) / 8 * 100), Theme.sleep)
                ], appeared: a)
                RingLegend(items: [
                    LegendItem(label: "Steps", color: Theme.steps, value: Fmt.int(st["today"].d), sub: "of \(Fmt.int(st["goal"].d))"),
                    LegendItem(label: "Cardio this week", color: Theme.heart, value: Fmt.int(hr["azmWeek"].d), unit: "min",
                               sub: "of \(Fmt.int(hr["azmGoal"].d ?? 150)) min"),
                    LegendItem(label: "Sleep", color: Theme.sleep, value: Fmt.hours(sl["hoursLast"].d),
                               sub: "score \(Fmt.int(sl["score"].d)) · of 8h")
                ])
            }
        }
    }

    @ViewBuilder private func steps(_ h: J, _ a: Bool) -> some View {
        let st = h["steps"], days = st["days"].list
        if !days.isEmpty {
            Card(title: "Steps", trailing: "avg \(Fmt.int(st["avg7"].d)) a day", index: 1, appeared: a) {
                BarChart(points: days.enumerated().map { i, d in
                    BarPoint(id: i, label: i == days.count - 1 ? "Today" : (d["label"].s ?? ""), value: d["steps"].d ?? 0)
                }, color: Theme.steps, goal: st["goal"].d, highlight: days.count - 1,
                   format: { $0 >= 1000 ? Fmt.one($0 / 1000) + "k" : Fmt.int($0) },
                   detail: { "\(Fmt.int($0.value)) steps" }, appeared: a)
                caption("dashed line = \(Fmt.int(st["goal"].d)) goal", "tap a bar for details")
                Patterns(items: patternTexts(st["patterns"]).filter { !$0.contains("steps to go") }, color: Theme.steps)
            }
        }
    }

    @ViewBuilder private func hourly(_ h: J, _ a: Bool) -> some View {
        let st = h["steps"], hours = st["hourly"].nums
        if hours.contains(where: { $0 > 0 }) {
            let now = Calendar.current.component(.hour, from: .now)
            let peak = st["peakHour"].i ?? -1
            Card(title: "Today by hour", trailing: peak >= 0 ? String(format: "busiest at %02d:00", peak) : nil, index: 2, appeared: a) {
                BarChart(points: hours.enumerated().map { i, v in
                    BarPoint(id: i, label: i % 6 == 0 ? String(format: "%02d:00", i) : "", value: v)
                }, color: Theme.steps, highlight: now, showValues: false, height: 100,
                   detail: { String(format: "%02d:00", $0.id) + " · \(Fmt.int($0.value)) steps" }, appeared: a)
            }
        }
    }

    @ViewBuilder private func sleep(_ h: J, _ a: Bool) -> some View {
        let sl = h["sleep"], nights = Array(sl["nightDays"].list.suffix(7)), sp = sl["stagePct"]
        if !nights.isEmpty {
            Card(title: "Sleep", trailing: "avg \(Fmt.hours(sl["avg7"].d))", index: 3, appeared: a) {
                HStack(spacing: 0) {
                    timeBlock("fell asleep", sl["bedStart"].s ?? "–")
                    timeBlock("woke up", sl["bedEnd"].s ?? "–")
                    timeBlock("efficiency", "\(Fmt.int(sl["efficiency"].d))%")
                }
                SegmentBar(segments: [
                    ((sp["deep"].d ?? 0) / 100, Color(red: 0.35, green: 0.28, blue: 1)),
                    ((sp["rem"].d ?? 0) / 100, Theme.sleep),
                    ((sp["light"].d ?? 0) / 100, Theme.sleep.opacity(0.35)),
                    ((sp["awake"].d ?? 0) / 100, Theme.warn)
                ], height: 12, appeared: a)
                caption("deep \(Fmt.int(sp["deep"].d))% · REM \(Fmt.int(sp["rem"].d))% · light \(Fmt.int(sp["light"].d))%", "awake \(Fmt.int(sp["awake"].d))%")
                    .padding(.bottom, 10)
                BarChart(points: nights.enumerated().map { i, n in
                    BarPoint(id: i, label: n["label"].s ?? "", value: n["hours"].d ?? 0)
                }, color: Theme.sleep, goal: 7, highlight: nights.count - 1, format: { Fmt.one($0) },
                   detail: { "\($0.label) · \(Fmt.hours($0.value))" }, appeared: a)
                caption("dashed line = 7 hours", "last 7 nights")
                Patterns(items: patternTexts(sl["patterns"]), color: Theme.sleep)
            }
        }
    }

    @ViewBuilder private func heart(_ h: J, _ a: Bool) -> some View {
        let hr = h["heart"], az = hr["azmDays"].list
        Card(title: "Heart", trailing: "30-day range \(Fmt.int(hr["low"].d))–\(Fmt.int(hr["high"].d)) bpm", index: 4, appeared: a) {
            StatRow(stats: [
                Stat(value: Fmt.int(hr["latest"].d), unit: "bpm", label: "resting",
                     note: deltaNote(hr["avg7"].d, hr["avgPrior7"].d, unit: " bpm", lowerIsGood: true)),
                Stat(value: Fmt.int(hr["avg30"].d), unit: "bpm", label: "30-day average")
            ])
            if !az.isEmpty {
                BarChart(points: az.enumerated().map { i, d in
                    BarPoint(id: i, label: i == az.count - 1 ? "Today" : (d["label"].s ?? ""), value: d["azm"].d ?? 0)
                }, color: Theme.heart, highlight: az.count - 1,
                   detail: { "\(Fmt.int($0.value)) active min" }, appeared: a)
                .padding(.top, 8)
                caption("active zone minutes per day", "")
            }
            Patterns(items: patternTexts(hr["patterns"]), color: Theme.heart)
        }
    }

    @ViewBuilder private func moving(_ h: J, _ a: Bool) -> some View {
        let w = h["workouts"], wk = w["week"], pv = w["prev"]
        if w["ok"].b && !wk.isNull {
            Card(title: "Moving this week", trailing: "\(Fmt.int(wk["count"].d)) sessions", index: 5, appeared: a) {
                StatRow(stats: [
                    Stat(value: Fmt.one(wk["distanceKm"].d), unit: "km", label: "distance",
                         note: deltaNote(wk["distanceKm"].d, pv["distanceKm"].d, unit: " km")),
                    Stat(value: Fmt.int(wk["activeMin"].d), unit: "min", label: "active",
                         note: deltaNote(wk["activeMin"].d, pv["activeMin"].d, unit: " min")),
                    Stat(value: Fmt.int(wk["kcal"].d), label: "kcal burned")
                ])
            }
        }
    }

    private func timeBlock(_ k: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(k).font(.caption).foregroundStyle(.secondary)
            Text(v).font(.system(size: 21, weight: .bold, design: .rounded))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func caption(_ l: String, _ r: String) -> some View {
        HStack { Text(l); Spacer(); Text(r) }.font(.caption).foregroundStyle(.tertiary)
    }
}
