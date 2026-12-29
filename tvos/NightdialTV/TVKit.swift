import ImageIO
import SwiftUI
import UIKit

// Pieces every Apple TV screen uses. Sizes are in points on a 1920 x 1080 screen; font sizes are design units
// (see `dp` in Theme.swift).

/// Where the rows of a list sit, top to bottom.
struct RowLayout {
    private let uniform: CGFloat
    private let starts: [CGFloat]
    let count: Int

    init(count: Int, height: CGFloat) {
        self.count = count
        uniform = height
        starts = []
    }

    init(_ heights: [CGFloat]) {
        count = heights.count
        uniform = 0
        var y: CGFloat = 0
        var s: [CGFloat] = [0]
        s.reserveCapacity(heights.count + 1)
        for h in heights { y += h; s.append(y) }
        starts = s
    }

    func top(_ i: Int) -> CGFloat { starts.isEmpty ? CGFloat(i) * uniform : starts[max(0, min(count, i))] }
    func height(_ i: Int) -> CGFloat { starts.isEmpty ? uniform : top(i + 1) - top(i) }
    var total: CGFloat { top(count) }

    /// The row at a height from the top.
    func row(at y: CGFloat) -> Int {
        guard count > 0 else { return 0 }
        if starts.isEmpty { return max(0, min(count - 1, Int(y / max(1, uniform)))) }
        var lo = 0, hi = count - 1
        while lo < hi {
            let m = (lo + hi + 1) / 2
            if starts[m] <= y { lo = m } else { hi = m - 1 }
        }
        return lo
    }
}

/// Where a list was scrolled to, kept while its screen is drawn again (a theme change, say).
final class ScrollSpot { var top: CGFloat = 0 }

/// A list that glides to keep the selected row in view, with a row of room above and below it. Only the rows near the
/// screen are built, so ten thousand channels are as quick as ten. The first row you can select shows the very top
/// of the list, and the last one its very end.
struct RemoteList<Row: View>: View {
    let layout: RowLayout
    let selected: Int
    var firstSelectable = 0
    var lastSelectable: Int? = nil
    var spot: ScrollSpot? = nil
    @ViewBuilder let row: (Int) -> Row
    @State private var top: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            ZStack(alignment: .topLeading) {
                if layout.count > 0 {
                    let a = max(0, layout.row(at: top - h * 0.6)), b = max(a, layout.row(at: top + h * 1.6))
                    ForEach(a...b, id: \.self) { i in
                        row(i)
                            .frame(width: geo.size.width, height: layout.height(i), alignment: .leading)
                            .offset(y: layout.top(i))
                            .transition(.identity)
                    }
                }
            }
            .frame(width: geo.size.width, height: h, alignment: .topLeading)
            .offset(y: -top)
            .onAppear { top = spot?.top ?? 0; top = target(h); spot?.top = top }
            .onChange(of: selected) { _, _ in move(h) }
            .onChange(of: layout.total) { _, _ in move(h) }
            .onChange(of: h) { _, _ in top = target(h) }
        }
        .clipped()
    }

    private func move(_ h: CGFloat) {
        let t = target(h)
        guard t != top else { return }
        spot?.top = t
        if abs(t - top) > h * 1.2 { top = t } else { withAnimation(.easeOut(duration: 0.18)) { top = t } }
    }

    private func target(_ h: CGFloat) -> CGFloat {
        guard layout.count > 0, h > 0 else { return 0 }
        let end = max(0, layout.total - h)
        let i = max(0, min(layout.count - 1, selected))
        if i <= firstSelectable { return layout.top(i) + layout.height(i) <= h ? 0 : min(end, layout.top(i)) }
        if i >= (lastSelectable ?? layout.count - 1) { return end }
        let y = layout.top(i), rh = layout.height(i), room = min(rh, max(0, (h - rh) / 2))
        var t = top
        if y - room < t { t = y - room } else if y + rh + room > t + h { t = y + rh + room - h }
        return max(0, min(end, t))
    }
}

/// Pictures from the internet at the size they're drawn, kept in memory: posters, covers and logos don't blink when
/// you come back to them.
final class PictureStore {
    static let shared = PictureStore()
    private let cache = NSCache<NSString, UIImage>()
    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.urlCache = URLCache(memoryCapacity: 8 << 20, diskCapacity: 200 << 20)
        c.requestCachePolicy = .returnCacheDataElseLoad
        c.httpMaximumConnectionsPerHost = 6
        return URLSession(configuration: c)
    }()

    init() { cache.totalCostLimit = 120 << 20 }

    private func key(_ url: URL, _ px: CGFloat) -> NSString { "\(Int(px))|\(url.absoluteString)" as NSString }

    func ready(_ url: URL, _ px: CGFloat) -> UIImage? { cache.object(forKey: key(url, px)) }

    func load(_ url: URL, _ px: CGFloat) async -> UIImage? {
        if let hit = ready(url, px) { return hit }
        guard let (data, _) = try? await session.data(from: url), !Task.isCancelled else { return nil }
        let image = await Task.detached(priority: .utility) { Self.decode(data, px) }.value
        if let image { cache.setObject(image, forKey: key(url, px), cost: Int(image.size.width * image.size.height * 4)) }
        return image
    }

    private static func decode(_ data: Data, _ px: CGFloat) -> UIImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                     kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: px]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary).map { UIImage(cgImage: $0) }
    }
}

struct WebPicture: View {
    let url: URL?
    /// The longer side on screen, in points.
    let side: CGFloat
    var fill = true
    @State private var image: UIImage?
    @State private var loaded: URL?
    @Environment(\.displayScale) private var scale

    var body: some View {
        let px = side * scale
        let now = url.flatMap { u in loaded == u ? image : PictureStore.shared.ready(u, px) }
        Color.clear
            .overlay {
                if let now { Image(uiImage: now).resizable().aspectRatio(contentMode: fill ? .fill : .fit) }
            }
            .clipped()
            .task(id: url) {
                guard let url else { image = nil; return }
                let i = await PictureStore.shared.load(url, px)
                if !Task.isCancelled { image = i; loaded = url }
            }
    }
}

/// A channel's logo, or its initials on a color.
struct TVLogo: View {
    let channel: Channel
    var size: CGFloat

    var body: some View {
        let has = channel.logo != nil
        ZStack {
            LinearGradient(colors: [Color(uiColor: Palette.logo(channel.hue)), Color(uiColor: Palette.logo(channel.hue + 40)).opacity(0.75)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Text(channel.initials).font(.cond(size * 0.19, .bold)).foregroundStyle(Color.white)
            if has { WebPicture(url: channel.logo, side: size * 1.6, fill: false).padding(size * 0.07) }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
    }
}

/// A movie, show or episode picture over a colored card with its title, so missing artwork still looks deliberate.
struct TVPoster: View {
    let name: String
    let url: URL?
    let hue: Double
    let size: CGSize
    var showTitle = true
    var radius: CGFloat = 16

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hue: wrap(hue), saturation: 0.55, brightness: 0.45), Color(hue: wrap(hue + 50), saturation: 0.6, brightness: 0.2)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            if showTitle {
                Text(name).font(.cond(12.5, .semibold)).foregroundStyle(.white.opacity(0.95)).multilineTextAlignment(.center).lineLimit(4).minimumScaleFactor(0.7).padding(12)
            }
            if url != nil { WebPicture(url: url, side: max(size.width, size.height)) }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    private func wrap(_ h: Double) -> Double { h.truncatingRemainder(dividingBy: 360) / 360 }
}

/// Small facts about the picture and sound: 1080p, 50 fps, H.264, Dolby Digital 5.1.
struct FactChips: View {
    let facts: [String]

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Array(facts.enumerated()), id: \.offset) { i, f in
                Text(f)
                    .font(.cond(10.5, .semibold))
                    .foregroundStyle(i == 0 ? Theme.accentInk : Theme.fg2)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(i == 0 ? Theme.accent : Theme.cellHover))
            }
        }
        .lineLimit(1)
    }
}

/// How far along something is.
struct TVProgress: View {
    let value: Double
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.13))
                Capsule().fill(Theme.accentGradient).frame(width: g.size.width * CGFloat(max(0, min(1, value))))
            }
        }
        .frame(height: height)
    }
}

/// The dark card behind menus, settings and details.
struct CardBack: View {
    var radius: CGFloat = 36
    var color: Color? = nil

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(color ?? Theme.menu)
            .shadow(color: .black.opacity(0.45), radius: 40, y: 16)
    }
}

extension View {
    /// The white pill that marks what's selected.
    func selectedPill(_ on: Bool, radius: CGFloat = 24, idle: Color = .clear) -> some View {
        background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(on ? Theme.hl : idle))
    }
}

/// How tall a text is when it wraps at a width.
func wrappedHeight(_ text: String, _ font: UIFont, _ width: CGFloat) -> CGFloat {
    ceil((text as NSString).boundingRect(with: CGSize(width: width, height: 4000), options: [.usesLineFragmentOrigin, .usesFontLeading],
                                         attributes: [.font: font], context: nil).height)
}
