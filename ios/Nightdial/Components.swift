import SwiftUI
import UIKit

// Pieces used by the iPhone, iPad and Apple TV apps.

/// Digits in the longest channel number of the list, so numbers line up and never run into the logos.
enum GuideMetrics { static var maxDigits = 3 }

/// Everything the guide grid needs to draw one frame.
struct GuideSnapshot {
    var channels: [Channel]
    var listRevision: Int
    var epg: [String: [Program]]
    var epgState: [String: EPGLoad]
    var epgRevision: Int
    var isXtream: Bool
    var focusIndex: Int
    var focusStart: Date?
    var focusTime = Date()
    var playingId: String?
    var favorites: Set<String>
    var now: Date
    var clock24: Bool
    var compact: Bool
    var rangeStart: Date
    var rangeEnd: Date
    var scrollToken: Int
    var jumpNowToken: Int
    var groupTitle: String
    var emptyText: String
    var scale: CGFloat = 1
}

/// The room: theme background with two soft neon lights.
struct RoomBackground: View {
    @ObservedObject private var look = Look.shared

    var body: some View {
        ZStack {
            Theme.bg
            if look.glow, SceneData.scenes[look.theme.id] != nil {
                // The theme's scenery (moonlit sky, skyline, snowy hills...), as an overlay so it never changes the layout.
                Color.clear.overlay(Image("scene-\(look.theme.id)-back").resizable().scaledToFill()).clipped()
            } else if look.glow {
                RadialGradient(colors: [Theme.glowA, .clear], center: .topLeading, startRadius: 0, endRadius: 560 * dp)
                RadialGradient(colors: [Theme.glowB, .clear], center: .bottomTrailing, startRadius: 0, endRadius: 600 * dp)
            }
        }
        .ignoresSafeArea()
    }
}

/// True when the theme's scenery should show through the program info card.
enum SceneStyle {
    static var heroClear: Bool {
        let look = Look.shared
        return look.glow && (SceneData.scenes[look.theme.id]?.heroClear ?? false)
    }
}

/// Frame pieces over the app's edges (cobwebs, branches, garlands, fog) and the vignette. Kept clear of the guide's text.
struct SceneFrame: View {
    let scene: SceneDef
    let themeId: String

    var body: some View {
        GeometryReader { geo in
            let base = min(geo.size.width, geo.size.height)
            ZStack {
                if let v = scene.vignette {
                    RadialGradient(colors: [.clear, Color(uiColor: UIColor(hex: v.0)).opacity(v.1)], center: .center,
                                   startRadius: base * 0.45, endRadius: max(geo.size.width, geo.size.height) * 0.75)
                }
                ForEach(scene.pieces, id: \.id) { p in piece(p, geo.size, base) }
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private func piece(_ p: ScenePiece, _ size: CGSize, _ base: CGFloat) -> some View {
        let band = p.at == "top" || p.at == "bottom"
        let w = band ? size.width * (p.anim == "drift" ? 1.1 : 1) : base * p.w / 100
        let h = band ? base * p.h / 100 : w / max(0.01, p.aspect)
        let alignment: Alignment
        switch p.at {
        case "tr": alignment = .topTrailing
        case "bl": alignment = .bottomLeading
        case "br": alignment = .bottomTrailing
        case "top": alignment = .top
        case "bottom": alignment = .bottom
        default: alignment = .topLeading
        }
        return ScenePieceView(name: "scene-\(themeId)-\(p.id)", anim: p.anim, width: w, height: h)
            .opacity(p.opacity)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
    }
}

private struct ScenePieceView: View {
    let name: String
    let anim: String
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        if anim.isEmpty {
            Image(name).resizable().frame(width: width, height: height)
        } else {
            TimelineView(.animation(minimumInterval: anim == "blink" ? 0.05 : 1.0 / 30)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                Image(name).resizable().frame(width: width, height: height)
                    .offset(x: anim == "drift" ? CGFloat(sin(t / 38 * .pi) * 0.04) * width : 0)
                    .opacity(anim == "blink" ? Self.blink(t) : 1)
            }
        }
    }

    /// Eyes in the dark: appear, stare, blink, and fade away again (9-second cycle).
    static func blink(_ t: Double) -> Double {
        let p = (t / 9).truncatingRemainder(dividingBy: 1) * 100
        switch p {
        case ..<30: return 0
        case ..<34: return (p - 30) / 4
        case ..<62: return 1
        case ..<64.5: return 0
        case ..<78: return 1
        case ..<82: return 1 - (p - 78) / 4
        default: return 0
        }
    }
}

struct Badge: View {
    enum Style { case live, new, plain }
    let text: String
    var style: Style = .plain
    var icon: String? = nil

    var body: some View {
        HStack(spacing: 3 * dp) {
            if let icon { Image(systemName: icon).font(.system(size: 9 * dp, weight: .bold)) }
            Text(text).font(.cond(10.5, .semibold)).tracking(0.5)
        }
        .padding(.horizontal, 8 * dp)
        .padding(.vertical, 4 * dp)
        .foregroundStyle(foreground)
        .background(Capsule().fill(fill))
    }

    private var foreground: Color {
        switch style {
        case .live: return .white
        case .new: return Theme.accent
        case .plain: return Theme.fg2
        }
    }

    private var fill: Color {
        switch style {
        case .live: return Theme.live
        case .new: return Theme.accentSoft
        case .plain: return Theme.cell
        }
    }
}

struct ProgressBar: View {
    let value: Double

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.cell)
                Capsule().fill(Theme.accentGradient)
                    .frame(width: g.size.width * CGFloat(max(0, min(1, value))))
                    .shadow(color: Theme.accent.opacity(0.45), radius: 6)
            }
        }
        .frame(height: dp == 1 ? 6 : 8)
    }
}

struct LogoBadge: View {
    let channel: Channel
    var size: CGFloat = 30

    var body: some View {
        ZStack {
            Color(uiColor: Palette.logo(channel.hue))
            Text(channel.initials).font(.cond(size * 0.4 / dp, .bold)).foregroundStyle(Color.white)
            if let url = channel.logo {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFit().padding(2).background(Color(uiColor: Palette.logoBack))
                } placeholder: {
                    Color.clear
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// The Nightdial logo, with a little holiday badge when a holiday theme is on.
struct BrandMark: View {
    var size: CGFloat = 38

    var body: some View {
        let t = Look.shared.theme
        ZStack(alignment: .topTrailing) {
            Image("Logo")
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
                .shadow(color: Theme.accent2.opacity(0.25), radius: 10, y: 4)
            if let g = t.glyph {
                Image(g)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(Color(uiColor: UIColor(hex: t.glyphColor ?? 0xFFFFFF)))
                    .frame(width: size * 0.5, height: size * 0.5)
                    .shadow(color: .black.opacity(0.5), radius: 2, y: 1)
                    .offset(x: size * 0.2, y: -size * 0.22)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct ToastView: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.ui(14, .medium))
            .foregroundStyle(Theme.paperInk)
            .padding(.horizontal, 18 * dp)
            .padding(.vertical, 12 * dp)
            .background(Capsule().fill(Theme.paper))
            .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
            .padding(.horizontal, 24)
    }
}

/// Theme particles over the app: snow, bats, leaves, petals, hearts, fireworks... Each particle has a depth
/// (far = small, dim and slow; near = big, bright and quick). Runs at the screen's full rate (120 Hz on ProMotion).
struct DecorationLayer: View {
    let kind: String

    private struct Particle {
        let x, y, size, duration, offset, opacity, spin, sway, tilt: Double
        let color: Color
    }

    private var spec: DecoSpec? { SceneData.deco[kind] }

    private var particles: [Particle] {
        guard let s = spec else { return [] }
        var seed: UInt64 = 0x9E3779B97F4A7C15 &+ UInt64(fnv1a(kind))
        func rnd() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 11) / Double(1 << 53)
        }
        let n = max(4, Int((Double(s.n) * 0.75).rounded()))
        return (0..<n).map { k in
            let depth = rnd()
            let size = (s.size.lowerBound + depth * (s.size.upperBound - s.size.lowerBound)) * (0.85 + rnd() * 0.3) * Double(dp)
            let dur = (s.dur.upperBound - depth * (s.dur.upperBound - s.dur.lowerBound)) * (0.9 + rnd() * 0.2)
            let op = s.op.lowerBound + depth * (s.op.upperBound - s.op.lowerBound)
            let y: Double = s.mode == "burst" ? 0.02 + rnd() * 0.22 : s.mode == "fly" ? 0.03 + rnd() * 0.3 : 0.03 + rnd() * 0.4
            return Particle(x: (Double(k) + rnd() * 0.9) / Double(n), y: y, size: size, duration: dur, offset: rnd(), opacity: op,
                            spin: rnd() * 540 - 270, sway: (8 + rnd() * 22 * (0.55 + depth * 0.75)) * Double(dp), tilt: 1 + rnd() * 2,
                            color: Color(uiColor: UIColor(hex: s.colors[k % s.colors.count])))
        }
    }

    var body: some View {
        if let s = spec {
            let ps = particles
            TimelineView(.animation) { timeline in
                Canvas { ctx, size in
                    let t = timeline.date.timeIntervalSinceReferenceDate
                    let W = Double(size.width), H = Double(size.height)
                    var image = ctx.resolve(Image("deco-" + s.glyph).renderingMode(.template))
                    for (k, p) in ps.enumerated() {
                        let phase = (t / p.duration + p.offset).truncatingRemainder(dividingBy: 1)
                        let swing = sin(t * 2 * Double.pi / (p.duration / 3) + Double(k))
                        var x = p.x * W, y = 0.0, opacity = p.opacity, sx = 1.0, sy = 1.0, angle = 0.0
                        switch s.mode {
                        case "rise":
                            y = H * 1.1 - phase * H * 1.25
                            x += swing * p.sway
                        case "fly":
                            x = -0.14 * W + phase * W * 1.32
                            y = p.y * H + sin(phase * Double.pi * 4 + Double(k)) * H * 0.03
                            sy = 0.32 + 0.68 * abs(cos(t * Double.pi / 0.3 + Double(k)))
                        case "burst":
                            y = p.y * H
                            if phase < 0.06 { sx = 0.05 + phase * 2.4; opacity = p.opacity * phase / 0.06 }
                            else if phase < 0.4 { sx = 0.05 + 0.95 * phase / 0.4; opacity = p.opacity * (1 - 0.15 * (phase - 0.06) / 0.34) }
                            else if phase < 0.7 { sx = 1 + 0.08 * (phase - 0.4) / 0.3; opacity = p.opacity * 0.85 * (1 - (phase - 0.4) / 0.3); y += (phase - 0.4) / 0.3 * p.size * 0.05 }
                            else { opacity = 0 }
                            sy = sx
                        case "tumble":
                            y = -0.1 * H + phase * H * 1.25
                            x += swing * p.sway
                            let a = t / (p.duration / 2.4) * 2 * Double.pi + Double(k)
                            sx = cos(a * p.tilt * 0.5)             // turning edge-on and back, as if spinning in 3D
                            sy = 0.6 + 0.4 * abs(cos(a * 0.7))
                            angle = p.spin * phase + swing * 12
                        default:
                            y = -0.1 * H + phase * H * 1.25
                            x += swing * p.sway
                            angle = swing * 12
                        }
                        guard opacity > 0.01 else { continue }
                        image.shading = .color(p.color)
                        var c = ctx
                        c.opacity = opacity
                        c.translateBy(x: CGFloat(x), y: CGFloat(y))
                        c.rotate(by: .degrees(angle))
                        c.scaleBy(x: CGFloat(abs(sx) < 0.02 ? 0.02 : sx), y: CGFloat(sy))
                        let sz = CGFloat(p.size)
                        c.draw(image, in: CGRect(x: -sz / 2, y: -sz / 2, width: sz, height: sz))
                    }
                }
            }
            .allowsHitTesting(false)
            .ignoresSafeArea()
            .accessibilityHidden(true)
        }
    }
}

/// Poster art: the provider's image over a colored card with the title, so missing artwork still looks deliberate.
struct PosterArt: View {
    let name: String
    let url: URL?
    let hue: Double
    var showTitle = true

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [Color(hue: hue.truncatingRemainder(dividingBy: 360) / 360, saturation: 0.42, brightness: 0.42),
                                    Color(hue: (hue + 40).truncatingRemainder(dividingBy: 360) / 360, saturation: 0.55, brightness: 0.16)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            if showTitle {
                Text(name)
                    .font(.cond(15, .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(4)
                    .padding(10 * dp)
            }
            if let url {
                AsyncImage(url: url) { phase in
                    if case .success(let image) = phase {
                        image.resizable().scaledToFill()
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// A tiny drawing of a theme: its room, side menu, highlight pill and accent.
struct ThemePreview: View {
    let theme: ThemeDef

    var body: some View {
        let c = { (h: UInt32) in Color(uiColor: UIColor(hex: h)) }
        ZStack(alignment: .topLeading) {
            c(theme.bg)
            if let a = theme.glowA { RadialGradient(colors: [Color(uiColor: UIColor(hex: a, alpha: 0.5)), .clear], center: .topLeading, startRadius: 0, endRadius: 70) }
            if let b = theme.glowB { RadialGradient(colors: [Color(uiColor: UIColor(hex: b, alpha: 0.4)), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 70) }
            GeometryReader { g in
                let side = g.size.width * 0.15
                RoundedRectangle(cornerRadius: 5).fill(c(Hex.mix(theme.panel, 0xFFFFFF, 0.07)))
                    .frame(width: side, height: g.size.height - 14).offset(x: 7, y: 7)
                RoundedRectangle(cornerRadius: 5).fill(c(theme.hl ?? 0xFFFFFF))
                    .frame(width: g.size.width - side - 20, height: 10).offset(x: side + 13, y: 7)
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 5).fill(c(Hex.mix(theme.panel, 0xFFFFFF, 0.07)))
                    RoundedRectangle(cornerRadius: 5).fill(LinearGradient(colors: [c(theme.accent).opacity(0), c(theme.accent).opacity(0.6)], startPoint: .leading, endPoint: .trailing))
                        .frame(width: (g.size.width - side - 20) * 0.62)
                }
                .frame(width: g.size.width - side - 20, height: 18).offset(x: side + 13, y: g.size.height - 25)
                if let glyph = theme.glyph {
                    Image(glyph).renderingMode(.template).resizable().scaledToFit()
                        .foregroundStyle(c(theme.glyphColor ?? theme.accent))
                        .frame(width: 15, height: 15).offset(x: g.size.width - 21, y: 22)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// Channel logos for the guide, kept in memory while the app runs.
final class ImageCache {
    static let shared = ImageCache()
    private let cache = NSCache<NSURL, UIImage>()
    private var failed = Set<URL>()
    private var waiting: [URL: [(UIImage?) -> Void]] = [:]

    func load(_ url: URL, _ done: @escaping (UIImage?) -> Void) {
        if let image = cache.object(forKey: url as NSURL) { done(image); return }
        if failed.contains(url) { done(nil); return }
        if waiting[url] != nil { waiting[url]?.append(done); return }
        waiting[url] = [done]
        URLSession.shared.dataTask(with: url) { data, _, _ in
            let image = data.flatMap { UIImage(data: $0) }
            DispatchQueue.main.async {
                let shared = ImageCache.shared
                if let image { shared.cache.setObject(image, forKey: url as NSURL) } else { shared.failed.insert(url) }
                let callbacks = shared.waiting.removeValue(forKey: url) ?? []
                for cb in callbacks { cb(image) }
            }
        }.resume()
    }
}
