import SwiftUI
import CoreImage.CIFilterBuiltins

// MARK: - on the Galleries page

/// The newest galleries as a strip of covers, and the way into all of them.
struct BrowseCard: View {
    @State private var g = Galleries.shared
    var index: Int
    var appeared: Bool

    var body: some View {
        Card(title: "Browse", trailing: g.all.isEmpty ? nil : "\(g.all.count) galleries", index: index, appeared: appeared) {
            if g.all.isEmpty {
                HStack(spacing: 12) {
                    if g.problem == nil { ProgressView() }
                    Text(g.problem ?? "Loading your galleries").font(.subheadline).foregroundStyle(.secondary)
                }
            } else {
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(g.all.prefix(8)) { x in NavigationLink { GalleryScreen(id: x.id) } label: { Cover(g: x).frame(width: 150) } }
                    }
                }
                .buttonStyle(PressDown())
                .scrollIndicators(.hidden)
                .contentMargins(.horizontal, Theme.cardPad, for: .scrollContent)
                .padding(.horizontal, -Theme.cardPad)       // runs to the card's own edges
                NavigationLink { AllGalleries() } label: {
                    Text("See all").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 5)
                }
                .buttonStyle(.glass)
            }
        }
        .task { await g.load() }
    }
}

struct Cover: View {
    var g: Gal
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Pic(id: g.cover)
                .aspectRatio(4 / 3, contentMode: .fit)
                .clipShape(.rect(cornerRadius: Theme.inner, style: .continuous))
                .saturation(g.closed ? 0 : 1).opacity(g.closed ? 0.55 : 1)
            VStack(alignment: .leading, spacing: 1) {
                Text(g.name).font(.subheadline.weight(.medium)).foregroundStyle(.primary).lineLimit(1)
                Text(g.short).font(.caption).foregroundStyle(g.soon ? Theme.warn : .secondary).lineLimit(1)
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// Opens a gallery from any row that knows its number.
struct OpenGalleryButton: View {
    var id: Int
    var body: some View {
        if id > 0 {
            NavigationLink("Open") { GalleryScreen(id: id) }.font(.subheadline.weight(.medium)).buttonStyle(.glass)
        }
    }
}

struct AllGalleries: View {
    @State private var g = Galleries.shared
    @State private var find = ""

    var body: some View {
        let hits = find.isEmpty ? g.all : g.all.filter { $0.name.localizedStandardContains(find) }
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12, alignment: .top)], spacing: 18) {
                ForEach(hits) { x in NavigationLink { GalleryScreen(id: x.id) } label: { Cover(g: x) }.buttonStyle(PressDown()) }
            }
            .padding(.horizontal, Theme.margin).padding(.vertical, 12)
            if hits.isEmpty && !find.isEmpty { ContentUnavailableView.search(text: find) }
        }
        .background(alignment: .top) { Glow(color: Theme.gallery) }
        .navigationTitle("Galleries").navigationBarTitleDisplayMode(.inline)
        .searchable(text: $find, placement: .navigationBarDrawer(displayMode: .always), prompt: "Find a gallery")
        .refreshable { await g.load() }
    }
}

// MARK: - one gallery, on white like the client sees it

struct GalleryScreen: View {
    var id: Int
    @State private var store = Galleries.shared
    @State private var shots: [Shot] = []
    @State private var loading = true
    @State private var problem: String?
    @State private var open: Opened?
    @State private var sheet: Sheet?
    @State private var closing = false
    @State private var copied = 0
    @Environment(\.verticalSizeClass) private var vClass
    @Namespace private var zoom
    private enum Sheet: Identifiable { case extend, qr; var id: Self { self } }
    struct Opened: Identifiable { var id: Int }

    private static let paper = Color(red: 0.992, green: 0.988, blue: 0.984)
    private static let ink = Color(white: 0.13)
    private var g: Gal? { store.all.first { $0.id == id } }

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 0) {
                    hero(geo.safeAreaInsets.top)
                    facts
                    wall(geo.size.width)
                }
            }
            .ignoresSafeArea(edges: .top)
            .scrollIndicators(.hidden)
            .scrollEdgeEffectHidden(true, for: .top)
            .overlay(alignment: .top) {         // the clock is white in this app: keep something dark behind it
                LinearGradient(colors: [.black.opacity(0.5), .black.opacity(0.28), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: vClass == .compact ? 0 : geo.safeAreaInsets.top * 0.8).ignoresSafeArea(edges: .top).allowsHitTesting(false)
            }
        }
        .background(Self.paper.ignoresSafeArea())
        .environment(\.colorScheme, .light)
        .toolbarColorScheme(.light, for: .navigationBar)
        .toolbarVisibility(.hidden, for: .tabBar)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if let g { ToolbarItem(placement: .topBarTrailing) { more(g).tint(Self.ink) } } }
        .task {
            if store.all.isEmpty { await store.load() }
            await load()
        }
        .fullScreenCover(item: $open) { o in
            Viewer(gallery: id, shots: shots, start: o.id).navigationTransition(.zoom(sourceID: o.id, in: zoom))
        }
        .sheet(item: $sheet, onDismiss: { Task { await store.load() } }) { s in
            if let g {
                switch s {
                case .extend:
                    ExtendSheet(id: id, name: g.name, until: g.until.flatMap(Extend.day.date(from:)) ?? .now, closed: g.closed)
                case .qr: QRSheet(g: g)
                }
            }
        }
        .sensoryFeedback(.success, trigger: copied)
    }

    private func load() async {
        switch await store.shots(id) {
        case .success(let s): shots = s; problem = nil
        case .failure(let e): problem = e.text
        }
        loading = false
    }

    private func hero(_ top: CGFloat) -> some View {
        Pic(id: g?.cover, size: "d", px: 1600)
            .overlay(Color.black.opacity(0.32))
            .overlay {
                VStack(spacing: 10) {
                    Text((g?.name ?? "").uppercased()).font(.system(size: 26, weight: .medium)).kerning(3)
                        .multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.6)
                    if let d = g?.day { Text(d.uppercased()).font(.system(size: 12, weight: .medium)).kerning(2).opacity(0.9) }
                }
                .foregroundStyle(.white).padding(.horizontal, 28).padding(.top, top)
            }
            .frame(height: 300 + top)
    }

    @ViewBuilder private var facts: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let g {
                let state = Text(g.closed ? "Closed." : g.date.map { "Online until \($0)." } ?? "Online.")
                    .foregroundStyle(g.closed || g.soon ? Color(red: 0.72, green: 0.33, blue: 0.05) : Self.ink)
                Text("\(state) \(counts(g))").font(.subheadline).foregroundStyle(Color(white: 0.42))
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    if !g.closed, let u = g.url {
                        ShareLink(item: u) { label("Send link", .white) }.background(Self.ink, in: .capsule)
                    }
                    Button { sheet = .extend } label: { label(g.closed ? "Reopen" : "Extend", g.closed ? .white : Self.ink) }
                        .background(g.closed ? Self.ink : Color.black.opacity(0.06), in: .capsule)
                }
                .buttonStyle(PressDown())
            }
            if let problem { Text(problem).font(.subheadline).foregroundStyle(Color(red: 0.8, green: 0.15, blue: 0.2)) }
        }
        .padding(.horizontal, 20).padding(.vertical, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func label(_ t: String, _ c: Color) -> some View {
        Text(t).font(.headline).foregroundStyle(c).frame(maxWidth: .infinity).padding(.vertical, 13).contentShape(.capsule)
    }

    private func counts(_ g: Gal) -> String {
        var s = "\(Fmt.int(Double(g.photos))) \(g.photos == 1 ? "photo" : "photos")"
        if g.videos > 0 { s += ", \(g.videos) \(g.videos == 1 ? "video" : "videos")" }
        return s + ", \(Fmt.int(Double(g.views))) \(g.views == 1 ? "view" : "views") this month.\(g.pw ? " Needs its password." : "")"
    }

    private func more(_ g: Gal) -> some View {
        Menu("More", systemImage: "ellipsis") {
            if let u = g.url, !g.closed {
                Button("Copy link", systemImage: "doc.on.doc") { UIPasteboard.general.url = u; copied += 1 }
                Button("QR code", systemImage: "qrcode") { sheet = .qr }
                Link(destination: u) { Label("See as client", systemImage: "eye") }
                Divider()
                Button("Close gallery", systemImage: "lock", role: .destructive) { closing = true }
            } else {
                Button("Reopen", systemImage: "lock.open") { sheet = .extend }
            }
        }
        .confirmationDialog("Close \(g.name)?", isPresented: $closing, titleVisibility: .visible) {
            Button("Close gallery", role: .destructive) { Task { problem = await store.change(["id": id, "online": false]) } }
        } message: { Text("The client's link stops working. The photos stay, and you can reopen it.") }
    }

    // MARK: the wall

    @ViewBuilder private func wall(_ width: CGFloat) -> some View {
        if loading {
            ProgressView().padding(.top, 60)
        } else {
            let cols = width > 600 ? 4 : 2, gap: CGFloat = 8, w = max(1, (width - gap * CGFloat(cols + 1)) / CGFloat(cols))
            LazyVStack(alignment: .leading, spacing: gap) {
                ForEach(Band.make(shots, cols: cols)) { b in
                    if let t = b.title { Text(t).font(.title3.weight(.semibold)).foregroundStyle(Self.ink).padding(.leading, 12).padding(.top, 18).padding(.bottom, 4) }
                    let tall = b.height(w, gap)
                    HStack(alignment: .top, spacing: gap) {
                        ForEach(Array(b.columns.enumerated()), id: \.offset) { _, col in
                            VStack(spacing: gap) {
                                ForEach(col) { s in tile(s).frame(width: w, height: b.tile(s, in: col, w, gap, tall)) }
                            }
                            .frame(width: w)
                        }
                    }
                    .padding(.horizontal, gap)
                }
            }
            .padding(.bottom, 40)
        }
    }

    private func tile(_ s: Shot) -> some View {
        Button { open = Opened(id: s.id) } label: {
            Pic(id: s.id)
                .overlay(alignment: .bottomLeading) {
                    if s.v {
                        Label(s.length ?? "Video", systemImage: "play.fill").font(.caption.weight(.semibold)).foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.6), radius: 3).padding(8)
                    }
                }
        }
        .buttonStyle(.plain)
        .matchedTransitionSource(id: s.id, in: zoom)
        .accessibilityLabel(s.v ? "Video" : "Photo")
    }
}

/// A slice of the wall with a known height, so hundreds of photos scroll without jumping.
/// Inside a slice the columns are evened out by cropping a little; the last one keeps its ragged end.
struct Band: Identifiable {
    var id: Int
    var title: String?
    var columns: [[Shot]]
    var even: Bool

    static func make(_ shots: [Shot], cols: Int) -> [Band] {
        var out: [Band] = [], i = 0
        while i < shots.count {
            let cat = shots[i].cat, end = shots[i...].firstIndex { $0.cat != cat } ?? shots.count
            var k = i
            while k < end {
                let n = min(cols * 5, end - k) , stop = end - (k + n) < cols ? end : k + n      // no lonely last row
                var c = Array(repeating: [Shot](), count: cols), h = Array(repeating: CGFloat(0), count: cols)
                for s in shots[k..<stop] { let m = h.indices.min { h[$0] < h[$1] }!; c[m].append(s); h[m] += s.ratio }
                out.append(Band(id: shots[k].id, title: k == i ? cat : nil, columns: c, even: stop < end))
                k = stop
            }
            i = end
        }
        return out
    }
    private func natural(_ c: [Shot], _ w: CGFloat, _ gap: CGFloat) -> CGFloat { c.reduce(0) { $0 + $1.ratio * w } + gap * CGFloat(max(0, c.count - 1)) }
    func height(_ w: CGFloat, _ gap: CGFloat) -> CGFloat {
        let h = columns.map { natural($0, w, gap) }
        return even ? h.reduce(0, +) / CGFloat(h.count) : h.max() ?? 0
    }
    func tile(_ s: Shot, in c: [Shot], _ w: CGFloat, _ gap: CGFloat, _ tall: CGFloat) -> CGFloat {
        guard even else { return s.ratio * w }
        let gaps = gap * CGFloat(max(0, c.count - 1))
        return s.ratio * w * (tall - gaps) / max(1, natural(c, w, gap) - gaps)
    }
}

struct QRSheet: View {
    var g: Gal
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                if let i = code { Image(uiImage: i).interpolation(.none).resizable().scaledToFit().frame(maxWidth: 260).padding(18).background(.white, in: .rect(cornerRadius: 24, style: .continuous)) }
                Text("Scan to open the gallery\(g.pw ? ". It asks for the password." : "")").font(.subheadline).foregroundStyle(.secondary)
            }
            .padding(20).frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle(g.name).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private var code: UIImage? {
        guard let l = g.link else { return nil }
        let f = CIFilter.qrCodeGenerator(); f.message = Data(l.utf8); f.correctionLevel = "M"
        guard let o = f.outputImage, let c = CIContext().createCGImage(o, from: o.extent) else { return nil }
        return UIImage(cgImage: c)
    }
}
