import SwiftUI
import AVKit

/// Photos and videos full screen: swipe sideways, pinch or double-tap to zoom, pull down to close.
struct Viewer: View {
    var gallery: Int
    var shots: [Shot]
    var start: Int
    @Environment(\.dismiss) private var dismiss
    @State private var at: Int?
    @State private var bars = true
    @State private var note: String?

    init(gallery: Int, shots: [Shot], start: Int) {
        self.gallery = gallery; self.shots = shots; self.start = start
        _at = State(initialValue: start)
    }

    var body: some View {
        let i = shots.firstIndex { $0.id == at } ?? 0
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(shots) { s in
                    Group {
                        if s.v { Clip(id: s.id, playing: at == s.id) } else { Zoomable(id: s.id) { withAnimation(.smooth(duration: 0.2)) { bars.toggle() } } }
                    }
                    .containerRelativeFrame([.horizontal, .vertical])
                    .id(s.id)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $at)
        .scrollIndicators(.hidden)
        .background(.black)
        .ignoresSafeArea()
        .overlay(alignment: .top) {
            if bars {
                HStack {
                    Button("Close", systemImage: "xmark") { dismiss() }.buttonStyle(.glass).buttonBorderShape(.circle)
                    Spacer()
                    if shots.indices.contains(i), !shots[i].v {
                        Menu("More", systemImage: "ellipsis") {
                            Button("Use as cover", systemImage: "photo") { cover(shots[i].id) }
                        }
                        .buttonStyle(.glass).buttonBorderShape(.circle)
                    }
                }
                .labelStyle(.iconOnly).controlSize(.large)
                .overlay {
                    Text(note ?? "\(i + 1) of \(shots.count)").font(.subheadline.weight(.medium)).monospacedDigit()
                        .padding(.horizontal, 14).padding(.vertical, 8).glassEffect()
                }
                .padding(.horizontal, 16).padding(.top, 6)
                .transition(.opacity)
            }
        }
        .statusBarHidden(!bars)
        .preferredColorScheme(.dark)
        .environment(\.colorScheme, .dark)
        .tint(.white)
    }

    private func cover(_ id: Int) {
        Task {
            let p = await Galleries.shared.change(["id": gallery, "cover": id])
            withAnimation { note = p ?? "New cover" }
            try? await Task.sleep(for: .seconds(p == nil ? 2 : 5))
            withAnimation { note = nil }
        }
    }
}

/// A video from the server; only plays while it is the one on screen.
struct Clip: View {
    var id: Int
    var playing: Bool
    @State private var player: AVPlayer?
    @Environment(\.verticalSizeClass) private var vClass

    var body: some View {
        ZStack { if let player { VideoPlayer(player: player).padding(vClass == .compact ? .horizontal : .vertical, 116) } else { Color.black } }
            .onChange(of: playing, initial: true) { _, on in
                if on {
                    if player == nil, let u = Remote.file(id, "v").url {
                        try? AVAudioSession.sharedInstance().setCategory(.playback)
                        player = AVPlayer(playerItem: AVPlayerItem(asset: AVURLAsset(url: u, options: ["AVURLAssetHTTPHeaderFieldsKey": Remote.headers])))
                        #if targetEnvironment(simulator)
                        player?.isMuted = true
                        #endif
                    }
                    player?.play()
                } else { player?.pause() }
            }
            .onDisappear { player?.pause() }
    }
}

struct Zoomable: UIViewRepresentable {
    var id: Int
    var tap: () -> Void

    func makeCoordinator() -> C { C() }
    func makeUIView(context: Context) -> Zoomer {
        let v = Zoomer(); v.delegate = context.coordinator; v.tap = tap
        v.image = Pictures.shared.cached(id, "d") ?? Pictures.shared.cached(id, "s")
        if Pictures.shared.cached(id, "d") == nil {
            context.coordinator.task = Task { @MainActor [weak v, id] in
                if let i = await Pictures.shared.image(id, "d", px: 2600), !Task.isCancelled { v?.image = i }
            }
        }
        return v
    }
    func updateUIView(_ v: Zoomer, context: Context) { v.tap = tap }
    static func dismantleUIView(_ v: Zoomer, coordinator: C) { coordinator.task?.cancel() }

    final class C: NSObject, UIScrollViewDelegate {
        var task: Task<Void, Never>?
        func viewForZooming(in v: UIScrollView) -> UIView? { (v as? Zoomer)?.pic }
        func scrollViewDidZoom(_ v: UIScrollView) { (v as? Zoomer)?.center() }
    }

    final class Zoomer: UIScrollView {
        let pic = UIImageView()
        var tap: () -> Void = {}
        private var fitted = CGSize.zero
        var image: UIImage? { didSet { pic.image = image; if zoomScale == 1 { fitted = .zero; setNeedsLayout() } } }

        init() {
            super.init(frame: .zero)
            maximumZoomScale = 4; bouncesZoom = true; contentInsetAdjustmentBehavior = .never
            showsVerticalScrollIndicator = false; showsHorizontalScrollIndicator = false
            pic.contentMode = .scaleAspectFit; addSubview(pic)
            let two = UITapGestureRecognizer(target: self, action: #selector(double(_:))); two.numberOfTapsRequired = 2
            let one = UITapGestureRecognizer(target: self, action: #selector(single)); one.require(toFail: two)
            addGestureRecognizer(two); addGestureRecognizer(one)
        }
        required init?(coder: NSCoder) { fatalError() }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard let s = image?.size, s.width > 0, bounds.width > 0, fitted != bounds.size else { return }
            fitted = bounds.size; zoomScale = 1
            let k = min(bounds.width / s.width, bounds.height / s.height)
            pic.frame = CGRect(origin: .zero, size: CGSize(width: s.width * k, height: s.height * k))
            contentSize = pic.frame.size
            center()
        }
        func center() {
            contentInset = UIEdgeInsets(top: max(0, (bounds.height - pic.frame.height) / 2), left: max(0, (bounds.width - pic.frame.width) / 2), bottom: 0, right: 0)
            isScrollEnabled = zoomScale > 1.01      // at rest every drag belongs to the pager and the pull-down
        }
        @objc private func single() { tap() }
        @objc private func double(_ g: UITapGestureRecognizer) {
            if zoomScale > 1.01 { setZoomScale(1, animated: true); return }
            let p = g.location(in: pic), w = bounds.width / 2.5, h = bounds.height / 2.5
            zoom(to: CGRect(x: p.x - w / 2, y: p.y - h / 2, width: w, height: h), animated: true)
        }
    }
}
