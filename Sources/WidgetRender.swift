import SwiftUI
import WidgetKit

/// Debug only: launch with `-renderWidgets` and every widget size is written as a PNG to
/// Documents/widgets, so the layouts can be checked without adding each one to a home screen.
@MainActor
enum WidgetRender {
    static var requested: Bool { ProcessInfo.processInfo.arguments.contains("-renderWidgets") }

    static func run(_ data: J) {
        let e = Entry(date: .now, data: data, fetchedAt: .now)
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appending(path: "widgets")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let sizes: [(WidgetFamily, String, CGSize)] = [
            (.systemSmall, "small", CGSize(width: 170, height: 170)),
            (.systemMedium, "medium", CGSize(width: 364, height: 170)),
            (.accessoryRectangular, "rect", CGSize(width: 172, height: 76)),
            (.accessoryCircular, "circle", CGSize(width: 76, height: 76)),
            (.accessoryInline, "inline", CGSize(width: 260, height: 24)),
        ]
        for (fam, name, size) in sizes {
            save(ServerWidgetView(entry: e, family: fam), fam, size, dir.appending(path: "server-\(name).png"))
            save(HealthWidgetView(entry: e, family: fam), fam, size, dir.appending(path: "health-\(name).png"))
        }
        print("WIDGETS:", dir.path)
    }

    private static func save<V: View>(_ v: V, _ fam: WidgetFamily, _ size: CGSize, _ url: URL) {
        let home = fam == .systemSmall || fam == .systemMedium
        let card = v
            .modifier(DarkOnHomeScreen(family: fam))
            .padding(home ? 16 : 0)
            .frame(width: size.width, height: size.height)
            .background {
                if home {
                    WBackground(accent: Theme.cpu).clipShape(.rect(cornerRadius: 22, style: .continuous))
                } else {
                    Color(white: 0.25).clipShape(.rect(cornerRadius: 12))
                }
            }
            .environment(\.colorScheme, .dark)
            .padding(8)
            .background(Color(red: 0.2, green: 0.35, blue: 0.6))
        let r = ImageRenderer(content: card)
        r.scale = 3
        if let img = r.uiImage, let png = img.pngData() { try? png.write(to: url) }
    }
}
