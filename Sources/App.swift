import SwiftUI
import WidgetKit

@main
struct PocketDashApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var store = Store()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Root()
                .environment(store)
                .task {
                    guard WidgetRender.requested else { return }
                    await store.refresh()
                    WidgetRender.run(store.data)
                }
                .preferredColorScheme(.dark)
                .onChange(of: phase, initial: true) { _, p in
                    switch p {
                    case .active:
                        Power.shared.resume()
                        store.heard = { if let j = $0 { Power.shared.seen(j) } else { Power.shared.missed() } }
                        store.start()
                        guard !WidgetRender.requested else { break }
                        Task {
                            await Remote.link()
                            await Reminders.ask()
                            await Reminders.plan(store.data, hidden: Store.hiddenIDs)
                        }
                    case .background:
                        store.stop()
                        Reminders.scheduleCheck()
                        let latest = store.data
                        Task { await Reminders.plan(latest, hidden: Store.hiddenIDs) }
                        WidgetCenter.shared.reloadAllTimelines()   // leave the widgets as fresh as the app
                    default: break
                    }
                }
        }
        .backgroundTask(.appRefresh(Reminders.task)) { await Reminders.check() }
    }
}

enum Section: Hashable { case server, storage, galleries, health, alerts }

struct Root: View {
    @State private var router = Router.shared
    @Environment(Store.self) private var store

    var body: some View {
        TabView(selection: $router.tab) {
            Tab("Server", systemImage: "server.rack", value: .server) { ServerPage() }
            Tab("Storage", systemImage: "internaldrive", value: .storage) { StoragePage() }
            Tab("Galleries", systemImage: "photo.on.rectangle.angled", value: .galleries) { GalleriesPage() }
            Tab("Health", systemImage: "heart.text.square", value: .health) { HealthPage() }
            Tab("Notifications", systemImage: "bell", value: .alerts) { AlertsPage() }
                .badge(store.urgentCount)
        }
        .tint(tint)
        .tabBarMinimizeBehavior(.onScrollDown)
        .sensoryFeedback(.selection, trigger: router.tab)
        .modifier(PowerQuestion())
        .onOpenURL { router.open($0.host() ?? "") }
    }

    private var tint: Color {
        switch router.tab {
        case .server: Theme.cpu
        case .storage: Theme.disk
        case .health: Theme.heart
        case .galleries: Theme.gallery
        case .alerts: Theme.warn
        }
    }
}

/// Shared page frame: big title, scroll, pull to refresh, live status in a glass toolbar pill,
/// and an inline title that only appears once the big one has scrolled away.
struct Page<Content: View>: View {
    var title: String
    var accent: Color
    var lede: Text
    @ViewBuilder var content: (Bool) -> Content

    @Environment(Store.self) private var store
    @State private var appeared = false
    @State private var scrolled = false
    @Environment(\.verticalSizeClass) private var vClass

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    Header(title: title, accent: accent, lede: lede, appeared: appeared)
                    // one column upright, two side by side when the phone is on its side
                    let cards = vClass == .compact ? AnyLayout(TwoColumns(spacing: 12)) : AnyLayout(VStackLayout(spacing: 12))
                    cards { content(appeared) }
                }
                .padding(.horizontal, Theme.margin)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .background(alignment: .top) { Glow(color: accent) }
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 70 } action: { _, v in
                withAnimation(.smooth(duration: 0.25)) { scrolled = v }
            }
            .refreshable { await store.refresh() }
            .navigationTitle(scrolled ? title : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { LiveBadge() }
            }
        }
        .onAppear {
            appeared = false
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(30))
                appeared = true
            }
        }
        .onDisappear { appeared = false }
    }
}

/// Soft coloured light behind the title, so the glass bars have something to bend.
struct Glow: View {
    var color: Color
    var body: some View {
        ZStack {
            RadialGradient(colors: [color.opacity(0.22), .clear], center: UnitPoint(x: 0.1, y: 0), startRadius: 0, endRadius: 420)
            RadialGradient(colors: [color.opacity(0.10), .clear], center: UnitPoint(x: 0.95, y: 0.05), startRadius: 0, endRadius: 300)
        }
        .frame(height: 480)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

struct LiveBadge: View {
    @Environment(Store.self) private var store

    var body: some View {
        let live = store.reachable && store.lastOK.map { Date.now.timeIntervalSince($0) < 20 } ?? false
        HStack(spacing: 6) {
            Circle()
                .fill(live ? Theme.ok : Theme.warn)
                .frame(width: 7, height: 7)
                .keyframeAnimator(initialValue: 1.0, trigger: store.lastOK) { dot, s in
                    dot.scaleEffect(s)
                } keyframes: { _ in
                    SpringKeyframe(1.7, duration: 0.18)
                    SpringKeyframe(1.0, duration: 0.5)
                }
            Text(live ? "Live" : offlineText)
                .font(.subheadline.weight(.medium))
                .contentTransition(.opacity)
        }
        .padding(.horizontal, 4)
    }

    private var offlineText: String {
        guard let t = store.lastOK else { return "Connecting" }
        return "Offline · " + t.formatted(date: .omitted, time: .shortened)
    }
}

/// Two equal columns; each card goes under whichever column is shorter, so there are no gaps.
struct TwoColumns: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.replacingUnspecifiedDimensions().width
        return CGSize(width: w, height: frames(w, subviews).map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, f) in zip(subviews, frames(bounds.width, subviews)) {
            v.place(at: CGPoint(x: bounds.minX + f.minX, y: bounds.minY + f.minY), proposal: ProposedViewSize(width: f.width, height: f.height))
        }
    }

    private func frames(_ width: CGFloat, _ subviews: Subviews) -> [CGRect] {
        let w = max(0, (width - spacing) / 2)
        var y: [CGFloat] = [0, 0]
        return subviews.map { v in
            let c = y[1] < y[0] ? 1 : 0
            let h = v.sizeThatFits(ProposedViewSize(width: w, height: nil)).height
            let top = y[c] > 0 && h > 0 ? y[c] + spacing : y[c]
            y[c] = top + h
            return CGRect(x: CGFloat(c) * (w + spacing), y: top, width: w, height: h)
        }
    }
}
