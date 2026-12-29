import SwiftUI
import UIKit

/// Where things sit on the 1920 x 1080 screen.
enum Stage {
    static let left: CGFloat = 126
    static let right: CGFloat = 1868
    static let top: CGFloat = 36
    static let heroH: CGFloat = 336
    static let preview = CGRect(x: right - 597, y: top, width: 597, height: heroH)
    static let guide = CGRect(x: left, y: top + heroH + 20, width: right - left, height: 1048 - (top + heroH + 20))
}

/// The guide: what's selected at the top, the picture beside it, and the channels with their programs below.
@MainActor
struct GuideScreen: View {
    @EnvironmentObject var app: AppModel

    var body: some View {
        ZStack(alignment: .topLeading) {
            Rail(current: app.groupId == "fav" ? .favorites : .guide).frame(width: 70, height: 1008).offset(x: 28, y: Stage.top)
            Hero().frame(width: Stage.preview.minX - Stage.left - 24, height: Stage.heroH).offset(x: Stage.left, y: Stage.top)
            TVGuideGrid(snapshot: app.guideSnapshot, onVisible: { app.requestEPG($0) })
                .frame(width: Stage.guide.width, height: Stage.guide.height)
                .offset(x: Stage.guide.minX, y: Stage.guide.minY)
                .accessibilityIdentifier("guide")
        }
        .frame(width: 1920, height: 1080, alignment: .topLeading)
    }
}

/// The icons down the left show where you are; Back opens the menu they stand for.
@MainActor
struct Rail: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var vod: OnDemandModel
    let current: MenuState.Item

    var body: some View {
        let emby = app.provider?.kind == .emby
        let upper: [MenuState.Item] = emby ? [.library, .themes] : [.guide, .favorites] + (vod.available ? [.library] : []) + [.search, .channels, .themes]
        VStack(spacing: 14) {
            BrandMark(size: 62).padding(.bottom, 28)
            ForEach(upper, id: \.self) { icon($0) }
            Spacer(minLength: 0)
            ForEach([MenuState.Item.playlists, .settings], id: \.self) { icon($0) }
        }
        .accessibilityHidden(true)
    }

    private func icon(_ i: MenuState.Item) -> some View {
        Image(systemName: SideMenu.icon(i))
            .font(.system(size: 26, weight: .medium))
            .foregroundStyle(i == current ? Theme.hlInk : Theme.fg2)
            .frame(width: 70, height: 66)
            .selectedPill(i == current, radius: 20)
    }
}

/// The selected program: title, times, how far along it is, and what it's about.
@MainActor
struct Hero: View {
    @EnvironmentObject var app: AppModel

    var body: some View {
        let ch = app.focusedChannel ?? app.playingChannel
        VStack(alignment: .leading, spacing: 6) {
            if let ch { details(ch, app.focusedChannel != nil ? app.focusedProgram : app.program(for: ch, at: app.now)) } else if app.provider == nil {
                Text("Welcome to Nightdial").font(.cond(33, .semibold)).foregroundStyle(Theme.fg)
                Text("Add a playlist to start watching.").font(.ui(15)).foregroundStyle(Theme.fg2)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(back)
        .clipped()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("hero")
    }

    @ViewBuilder private func details(_ ch: Channel, _ p: Program?) -> some View {
        HStack(spacing: 16) {
            TVLogo(channel: ch, size: 50)
            Text("\(ch.num)").font(.cond(14.5, .medium)).foregroundStyle(Theme.fg3).monospacedDigit()
            Text(ch.name).font(.cond(14.5, .medium)).foregroundStyle(Theme.fg2).lineLimit(1)
            Spacer(minLength: 20)
            Text(Fmt.time(app.now, app.clock24)).font(.cond(26, .semibold)).foregroundStyle(Theme.fg).monospacedDigit()
        }
        Text(p?.title ?? ch.name).font(.cond(33, .semibold)).foregroundStyle(Theme.fg).lineLimit(1).padding(.vertical, -10)
        ProgramFacts(channel: ch, program: p)
        if let p, p.isNow(app.now) { TVProgress(value: app.progress(p)).padding(.vertical, 3) }
        if let d = p?.desc, !d.isEmpty {
            Text(d).font(.ui(14)).foregroundStyle(Theme.fg2).lineLimit(2).lineSpacing(-3).fixedSize(horizontal: false, vertical: true)
        }
        if let p, let n = app.next(after: p, on: ch) {
            HStack(spacing: 8) {
                Text("Next · ").foregroundStyle(Theme.fg3) + Text(Fmt.time(n.start, app.clock24)).foregroundStyle(Theme.fg2).fontWeight(.semibold)
                    + Text(" \(n.title)").foregroundStyle(Theme.fg3)
            }
            .font(.ui(14)).lineLimit(1)
        }
    }

    @ViewBuilder private var back: some View {
        let shape = RoundedRectangle(cornerRadius: 34, style: .continuous)
        if SceneStyle.heroClear {
            shape.fill(LinearGradient(colors: [Theme.bg.opacity(0.84), Theme.bg.opacity(0.42), Theme.bg.opacity(0.08)], startPoint: .leading, endPoint: .trailing))
        } else {
            shape.fill(Theme.panel)
        }
    }
}

/// "7:30 – 8:30 pm · 15 min left" and the badges beside it.
@MainActor
struct ProgramFacts: View {
    @EnvironmentObject var app: AppModel
    let channel: Channel
    let program: Program?

    var body: some View {
        HStack(spacing: 14) {
            if let p = program {
                Text(facts(p)).monospacedDigit()
                if p.live && p.isNow(app.now) { Badge(text: "LIVE", style: .live) }
                if p.isNew { Badge(text: "NEW", style: .new) }
                if !p.rating.isEmpty { Badge(text: p.rating) }
                if app.canCatchup(channel, p) { Badge(text: "CATCH-UP", icon: "gobackward") }
            } else {
                Text(app.isLoadingGuide(channel) ? "Loading guide…" : "No program information")
            }
        }
        .font(.ui(14.5))
        .foregroundStyle(Theme.fg2)
        .lineLimit(1)
    }

    private func facts(_ p: Program) -> String {
        let n = app.now
        var out: [String] = []
        let day = Fmt.day(p.start, now: n)
        out.append((day == "Today" ? "" : day + " · ") + "\(Fmt.time(p.start, app.clock24)) – \(Fmt.time(p.end, app.clock24))")
        if p.isNow(n) { out.append("\(Fmt.duration(p.end.timeIntervalSince(n))) left") }
        else if p.start > n { out.append("Starts in \(Fmt.duration(p.start.timeIntervalSince(n)))") }
        else { out.append(Fmt.duration(p.end.timeIntervalSince(p.start))) }
        if !p.episode.isEmpty { out.append(p.episode) }
        return out.joined(separator: "  ·  ")
    }
}

// MARK: - The grid

struct TVGuideGrid: UIViewRepresentable {
    let snapshot: GuideSnapshot
    let onVisible: @MainActor ([String]) -> Void

    func makeUIView(context: Context) -> TVGuideView { TVGuideView(frame: .zero) }

    func updateUIView(_ view: TVGuideView, context: Context) {
        view.onVisible = onVisible
        view.apply(snapshot)
    }
}

/// Channels down the side and time across the top. It draws only what's on screen (and what it's gliding to), and it
/// never takes the remote itself: the model says what's selected and this view follows it.
final class TVGuideView: UIView {
    var onVisible: @MainActor ([String]) -> Void = { _ in }
    private var snap: GuideSnapshot?
    private var offset = CGPoint.zero           // x: into the guide's time, y: into the rows
    private var chanW: CGFloat = 334
    private var rowH: CGFloat = 74
    private var ppm: CGFloat = 8                // points per minute
    private let headH: CGFloat = 72
    private let pad: CGFloat = 12

    private let rowsClip = UIView()
    private let ruler = UIView()
    private var rows: [Int: GuideRowView] = [:]
    private var spare: [GuideRowView] = []
    private var ticks: [Int: TickView] = [:]
    private var spareTicks: [TickView] = []
    private let titleLabel = UILabel()
    private let dayLabel = UILabel()
    private let nowLine = UIView()
    private let nowPill = PillView()
    private let emptyLabel = UILabel()
    private var laidOut = CGSize.zero
    private var reportTask: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = Palette.panel
        layer.cornerRadius = 34
        layer.cornerCurve = .continuous
        clipsToBounds = true
        rowsClip.clipsToBounds = true
        ruler.clipsToBounds = true
        titleLabel.font = TFont.cond(14.5, .semibold)
        titleLabel.textColor = Palette.fg
        dayLabel.font = TFont.cond(12, .medium)
        dayLabel.textColor = Palette.fg3
        nowLine.backgroundColor = Palette.accent
        nowLine.layer.shadowColor = Palette.accent.cgColor
        nowLine.layer.shadowOpacity = 0.6
        nowLine.layer.shadowRadius = 8
        nowLine.layer.shadowOffset = .zero
        emptyLabel.font = TFont.ui(15)
        emptyLabel.textColor = Palette.fg2
        emptyLabel.numberOfLines = 0
        emptyLabel.textAlignment = .center
        for v in [rowsClip, ruler, titleLabel, dayLabel, nowLine, nowPill, emptyLabel] as [UIView] { addSubview(v) }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != laidOut, bounds.width > 0 else { return }
        laidOut = bounds.size
        rowsClip.frame = CGRect(x: pad, y: headH, width: bounds.width - pad * 2, height: bounds.height - headH - pad)
        rowsClip.layer.cornerRadius = 20
        rowsClip.layer.cornerCurve = .continuous
        ruler.frame = CGRect(x: pad + chanW, y: 0, width: bounds.width - pad * 2 - chanW, height: headH)
        titleLabel.frame = CGRect(x: 24, y: 13, width: chanW - 24, height: 30)
        dayLabel.frame = CGRect(x: 24, y: 42, width: chanW - 24, height: 24)
        emptyLabel.frame = bounds.insetBy(dx: 80, dy: 40)
        if let s = snap { offset = home(s); draw(animated: false) }
    }

    private var viewW: CGFloat { max(1, bounds.width - pad * 2 - chanW) }
    private var viewH: CGFloat { max(1, bounds.height - headH - pad) }

    private func x(_ t: Date, _ s: GuideSnapshot) -> CGFloat { CGFloat(t.timeIntervalSince(s.rangeStart) / 60) * ppm }

    private func clamp(_ p: CGPoint, _ s: GuideSnapshot) -> CGPoint {
        CGPoint(x: max(0, min(p.x, x(s.rangeEnd, s) - viewW)), y: max(0, min(p.y, CGFloat(s.channels.count) * rowH - viewH)))
    }

    // MARK: Updates

    func apply(_ s: GuideSnapshot) {
        let old = snap
        snap = s
        let k = s.scale / 0.93
        rowH = ((s.compact ? 62 : 74) * k).rounded()
        ppm = 8 * k
        titleLabel.text = s.groupTitle
        emptyLabel.text = s.channels.isEmpty ? s.emptyText : nil
        guard laidOut.width > 0 else { return }
        var animated = false
        if old == nil || old?.jumpNowToken != s.jumpNowToken || old?.rangeStart != s.rangeStart {
            offset = home(s)
        } else if old?.listRevision != s.listRevision {
            offset = follow(s, row: true)
        } else if old?.scrollToken != s.scrollToken || old?.focusIndex != s.focusIndex {
            let t = follow(s, row: old?.focusIndex != s.focusIndex)
            animated = abs(t.y - offset.y) < viewH * 1.5 && abs(t.x - offset.x) < viewW * 1.5
            offset = t
        } else {
            offset = clamp(offset, s)
        }
        draw(animated: animated)
    }

    /// The selected channel at the current half hour.
    private func home(_ s: GuideSnapshot) -> CGPoint {
        let half = Date(timeIntervalSince1970: floor(s.now.timeIntervalSince1970 / 1800) * 1800)
        var p = CGPoint(x: x(half, s), y: offset.y)
        let top = CGFloat(s.focusIndex) * rowH
        if top - rowH < p.y || top + rowH * 2 > p.y + viewH { p.y = top - rowH }
        return clamp(p, s)
    }

    /// A row of room above and below the selected channel; sideways only as far as it takes to see the program.
    private func follow(_ s: GuideSnapshot, row: Bool) -> CGPoint {
        var p = offset
        let room = max(0, min(rowH, (viewH - rowH) / 2)), top = CGFloat(s.focusIndex) * rowH
        if top - room < p.y { p.y = top - room } else if top + rowH + room > p.y + viewH { p.y = top + rowH + room - viewH }
        var l = x(s.now, s), r = l + 30 * ppm
        if s.channels.indices.contains(s.focusIndex) {
            let list = s.epg[s.channels[s.focusIndex].id] ?? []
            if let start = s.focusStart, let q = list.first(where: { $0.start == start }) {
                l = x(max(q.start, s.rangeStart), s)
                r = x(min(q.end, s.rangeEnd), s)
            } else {
                l = x(s.focusTime, s)
                r = l + 30 * ppm
            }
        }
        let m = min(30 * ppm, viewW / 6), seen = min(r, p.x + viewW) - max(l, p.x)
        if !row || seen < min(r - l, m) {
            if r - l + 2 * m <= viewW {
                if l - m < p.x { p.x = l - m } else if r + m > p.x + viewW { p.x = r + m - viewW }
            } else if l - m < p.x || l + m > p.x + viewW {
                p.x = l - m
            }
        }
        return clamp(p, s)
    }

    private var shown = CGPoint.zero

    private func draw(animated: Bool) {
        guard let s = snap else { return }
        let from = animated ? shown : offset, to = offset
        shown = offset
        // rows and hours needed for the whole glide
        let first = max(0, Int(min(from.y, to.y) / rowH)), last = min(s.channels.count - 1, Int((max(from.y, to.y) + viewH) / rowH))
        let t0 = s.rangeStart.addingTimeInterval(Double(min(from.x, to.x) / ppm) * 60)
        let t1 = s.rangeStart.addingTimeInterval(Double((max(from.x, to.x) + viewW) / ppm) * 60)
        for (i, r) in rows where i < first || i > last || i >= s.channels.count {
            r.removeFromSuperview()
            spare.append(r)
            rows[i] = nil
        }
        UIView.performWithoutAnimation {
            if first <= last {
                for i in first...last {
                    let isNew = rows[i] == nil
                    let r = rows[i] ?? spare.popLast() ?? GuideRowView()
                    if isNew { rows[i] = r; rowsClip.addSubview(r) }
                    if isNew || r.frame.width != rowsClip.bounds.width || r.frame.height != rowH {
                        r.frame = CGRect(x: 0, y: CGFloat(i) * rowH, width: rowsClip.bounds.width, height: rowH)
                    } else {
                        r.frame.origin.y = CGFloat(i) * rowH
                    }
                    let ch = s.channels[i]
                    r.set(ch, s, focused: i == s.focusIndex, chanW: chanW, ppm: ppm, from: t0, to: t1, offsetX: from.x)
                }
            }
            drawRuler(s, t0, t1)
            position(s, from)
        }
        if animated {
            UIView.animate(withDuration: 0.2, delay: 0, options: [.curveEaseOut]) { self.position(s, to) }
        }
        dayLabel.text = Fmt.day(s.rangeStart.addingTimeInterval(Double(to.x / ppm) * 60 + 1200), now: s.now)
        report(s, first, last)
    }

    private func drawRuler(_ s: GuideSnapshot, _ t0: Date, _ t1: Date) {
        let a = max(0, Int(t0.timeIntervalSince(s.rangeStart) / 1800)), b = max(a, Int(t1.timeIntervalSince(s.rangeStart) / 1800))
        for (k, v) in ticks where k < a || k > b { v.removeFromSuperview(); spareTicks.append(v); ticks[k] = nil }
        let nowX = x(s.now, s)
        for k in a...b {
            let v = ticks[k] ?? spareTicks.popLast() ?? TickView()
            if ticks[k] == nil { ticks[k] = v; ruler.addSubview(v) }
            v.frame = CGRect(x: CGFloat(k) * 30 * ppm, y: 0, width: 30 * ppm, height: headH)
            v.set(s.rangeStart.addingTimeInterval(Double(k) * 1800), s.clock24, now: s.now, nowX: nowX - v.frame.minX)
        }
        nowPill.set(Fmt.time(s.now, s.clock24))
    }

    private func position(_ s: GuideSnapshot, _ o: CGPoint) {
        rowsClip.bounds.origin.y = o.y
        ruler.bounds.origin.x = o.x
        for r in rows.values { r.scroll(to: o.x) }
        let nx = pad + chanW + x(s.now, s) - o.x
        let visible = nx >= pad + chanW + 2 && nx <= bounds.width - pad
        nowLine.frame = CGRect(x: nx - 1.5, y: headH - 4, width: 3, height: max(0, bounds.height - headH - pad + 4))
        nowPill.center = CGPoint(x: nx, y: headH / 2 + 2)
        nowLine.alpha = visible && !s.channels.isEmpty ? 1 : 0
        nowPill.alpha = nowLine.alpha
    }

    private func report(_ s: GuideSnapshot, _ first: Int, _ last: Int) {
        guard s.isXtream, first <= last else { return }
        reportTask?.cancel()
        let a = max(0, first - 3), b = min(s.channels.count - 1, last + 5)
        let ids = s.channels[a...b].map { $0.id }
        reportTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard !Task.isCancelled else { return }
            self?.onVisible(ids)
        }
    }
}

/// One channel: its number, logo and name, then its programs.
final class GuideRowView: UIView {
    private let tile = UIView()
    private let marker = UIView()
    private let number = UILabel()
    private let logo = TVLogoView()
    private let name = UILabel()
    private let badge = UIImageView()
    private let lane = UIView()
    private var blocks: [Double: BlockView] = [:]
    private var spare: [BlockView] = []
    private var channelId = ""

    override init(frame: CGRect) {
        super.init(frame: frame)
        tile.layer.cornerRadius = 16
        tile.layer.cornerCurve = .continuous
        tile.clipsToBounds = true
        marker.backgroundColor = Palette.accent
        tile.addSubview(marker)
        number.font = TFont.cond(13, .semibold)
        number.textAlignment = .right
        name.font = TFont.cond(14.5, .medium)
        badge.contentMode = .scaleAspectFit
        lane.clipsToBounds = true
        for v in [tile, number, logo, name, badge, lane] as [UIView] { addSubview(v) }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private static func numberWidth(_ font: UIFont) -> CGFloat {
        ceil((String(repeating: "8", count: max(1, GuideMetrics.maxDigits)) as NSString).size(withAttributes: [.font: font]).width) + 4
    }

    func set(_ ch: Channel, _ s: GuideSnapshot, focused: Bool, chanW: CGFloat, ppm: CGFloat, from t0: Date, to t1: Date, offsetX: CGFloat) {
        let h = bounds.height
        if channelId != ch.id {
            channelId = ch.id
            for b in blocks.values { b.removeFromSuperview(); spare.append(b) }
            blocks = [:]
        }
        let playing = ch.id == s.playingId, fav = s.favorites.contains(ch.id)
        tile.frame = CGRect(x: 0, y: 4, width: chanW - 10, height: h - 8)
        marker.frame = CGRect(x: 0, y: 0, width: 5, height: tile.bounds.height)
        marker.isHidden = !focused
        tile.backgroundColor = focused ? Palette.cellHover : Palette.cell
        number.text = String(ch.num)
        number.textColor = focused || playing ? Palette.accent : Palette.fg3
        let nw = Self.numberWidth(number.font), ls = min(50, h - 22)
        number.frame = CGRect(x: 14, y: 0, width: nw, height: h)
        logo.frame = CGRect(x: 14 + nw + 12, y: (h - ls) / 2, width: ls, height: ls)
        logo.set(ch)
        let nx = logo.frame.maxX + 14, mark = playing || fav
        name.text = ch.name
        name.textColor = focused ? Palette.fg : Palette.fg
        name.frame = CGRect(x: nx, y: 0, width: max(0, chanW - 10 - nx - (mark ? 44 : 12)), height: h)
        badge.isHidden = !mark
        badge.image = UIImage(systemName: playing ? "speaker.wave.2.fill" : "star.fill")
        badge.tintColor = playing ? Palette.accent : Palette.warn
        badge.frame = CGRect(x: chanW - 10 - 36, y: (h - 24) / 2, width: 24, height: 24)

        lane.frame = CGRect(x: chanW, y: 0, width: max(0, bounds.width - chanW), height: h)
        let list = s.epg[ch.id] ?? []
        var keep = Set<Double>()
        if list.isEmpty {
            let st = s.epgState[ch.id], loading = s.isXtream && st != .done && st != .failed
            let b = block(-1)
            keep.insert(-1)
            b.frame = CGRect(x: 0, y: 4, width: CGFloat(s.rangeEnd.timeIntervalSince(s.rangeStart) / 60) * ppm, height: h - 8)
            b.setEmpty(loading ? "Loading guide…" : "No program information", focused: focused)
        } else {
            var k = list.firstIndex(endingAfter: t0)
            while k < list.count, list[k].start < t1 {
                let p = list[k], key = p.start.timeIntervalSince1970
                let l = max(0, CGFloat(p.start.timeIntervalSince(s.rangeStart) / 60) * ppm), r = CGFloat(min(p.end, s.rangeEnd).timeIntervalSince(s.rangeStart) / 60) * ppm
                if r - l > 1 {
                    let b = block(key)
                    keep.insert(key)
                    b.frame = CGRect(x: l + 2, y: 4, width: max(0, r - l - 4), height: h - 8)
                    let past = p.end <= s.now
                    let replay = past && ch.archive && p.start >= s.now.addingTimeInterval(-Double(max(1, ch.archiveDays)) * 86400)
                    b.set(p, now: s.now, replay: replay, focused: focused && s.focusStart == p.start)
                }
                k += 1
            }
        }
        for (key, b) in blocks where !keep.contains(key) { b.removeFromSuperview(); spare.append(b); blocks[key] = nil }
        scroll(to: offsetX)
    }

    private func block(_ key: Double) -> BlockView {
        if let b = blocks[key] { return b }
        let b = spare.popLast() ?? BlockView()
        blocks[key] = b
        lane.addSubview(b)
        return b
    }

    /// Moves the programs sideways; titles of shows that started earlier stay readable at the left edge.
    func scroll(to x: CGFloat) {
        lane.bounds.origin.x = x
        for b in blocks.values { b.pin(max(0, x - b.frame.minX)) }
    }
}

/// One program in the guide.
final class BlockView: UIView {
    private let title = UILabel()
    private let live = UILabel()
    private let replay = UIImageView(image: UIImage(systemName: "gobackward"))
    private let elapsed = CAGradientLayer()
    private let bar = UIView()
    private var progress: CGFloat = 0
    private var pinned: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = 16
        layer.cornerCurve = .continuous
        clipsToBounds = true
        elapsed.startPoint = CGPoint(x: 0, y: 0.5)
        elapsed.endPoint = CGPoint(x: 1, y: 0.5)
        layer.addSublayer(elapsed)
        title.font = TFont.cond(14.5, .medium)
        live.text = "LIVE"
        live.font = TFont.cond(10, .bold)
        live.textColor = .white
        live.backgroundColor = Palette.live
        live.textAlignment = .center
        live.layer.cornerRadius = 12
        live.clipsToBounds = true
        replay.contentMode = .scaleAspectFit
        bar.backgroundColor = Palette.accent
        for v in [bar, title, live, replay] as [UIView] { addSubview(v) }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func set(_ p: Program, now: Date, replay canReplay: Bool, focused: Bool) {
        let isNow = p.isNow(now), past = p.end <= now
        title.text = p.title
        live.isHidden = !(p.live && isNow)
        replay.isHidden = !canReplay
        progress = isNow ? CGFloat(max(0, min(1, now.timeIntervalSince(p.start) / max(1, p.end.timeIntervalSince(p.start))))) : 0
        layer.borderWidth = 0
        if focused {
            backgroundColor = Palette.hl
            title.textColor = Palette.hlInk
            replay.tintColor = Palette.hlInk
            elapsed.colors = [UIColor.black.withAlphaComponent(0).cgColor, UIColor.black.withAlphaComponent(0.08).cgColor]
        } else {
            backgroundColor = isNow ? Palette.cellNow : Palette.cell
            title.textColor = past ? Palette.fg2 : Palette.fg
            replay.tintColor = Palette.fg2
            elapsed.colors = [Palette.accent.withAlphaComponent(0).cgColor, Palette.accent.withAlphaComponent(0.24).cgColor]
        }
        place()
    }

    func setEmpty(_ text: String, focused: Bool) {
        title.text = text
        live.isHidden = true
        replay.isHidden = true
        progress = 0
        elapsed.colors = nil
        backgroundColor = focused ? Palette.accent.withAlphaComponent(0.16) : .clear
        layer.borderWidth = 2
        layer.borderColor = (focused ? Palette.accent : Palette.line).cgColor
        title.textColor = focused ? Palette.fg : Palette.fg3
        place()
    }

    func pin(_ x: CGFloat) {
        pinned = x
        place()
    }

    private func place() {
        let w = bounds.width, h = bounds.height
        let hidden = w < 56
        title.alpha = hidden ? 0 : 1
        var x = 20 + min(pinned, max(0, w - 110))
        if !live.isHidden {
            live.alpha = hidden ? 0 : 1
            live.frame = CGRect(x: x, y: (h - 25) / 2, width: 56, height: 25)
            x += 68
        }
        if !replay.isHidden {
            replay.alpha = hidden ? 0 : 1
            replay.frame = CGRect(x: x, y: (h - 22) / 2, width: 22, height: 22)
            x += 34
        }
        title.frame = CGRect(x: x, y: 0, width: max(0, w - x - 12), height: h)
        bar.frame = CGRect(x: 0, y: h - 5, width: w * progress, height: 5)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        elapsed.frame = CGRect(x: 0, y: 0, width: w * progress, height: h)
        CATransaction.commit()
    }
}

/// A channel logo for the guide's rows.
final class TVLogoView: UIView {
    private let initials = UILabel()
    private let picture = UIImageView()
    private var shown: String?
    private var task: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = 12
        layer.cornerCurve = .continuous
        clipsToBounds = true
        initials.font = TFont.cond(12, .bold)
        initials.textColor = .white
        initials.textAlignment = .center
        picture.contentMode = .scaleAspectFit
        addSubview(initials)
        addSubview(picture)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        initials.frame = bounds
        picture.frame = bounds.insetBy(dx: 4, dy: 4)
    }

    func set(_ ch: Channel) {
        let key = ch.id + ch.name
        guard shown != key else { return }
        shown = key
        task?.cancel()
        backgroundColor = Palette.logo(ch.hue)
        initials.text = ch.initials
        initials.isHidden = false
        picture.image = nil
        guard let u = ch.logo else { return }
        let px: CGFloat = 200
        if let hit = PictureStore.shared.ready(u, px) { show(hit); return }
        task = Task { @MainActor [weak self] in
            let i = await PictureStore.shared.load(u, px)
            guard !Task.isCancelled, let self, self.shown == key, let i else { return }
            self.show(i)
        }
    }

    private func show(_ i: UIImage) {
        picture.image = i
        initials.isHidden = true
        backgroundColor = Palette.logoBack
    }
}

/// A half hour on the ruler.
final class TickView: UIView {
    private let label = UILabel()
    private let line = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.font = TFont.cond(12.5, .medium)
        line.backgroundColor = Palette.line
        addSubview(line)
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func set(_ t: Date, _ clock24: Bool, now: Date, nowX: CGFloat) {
        let c = Calendar.current.dateComponents([.hour, .minute], from: t), midnight = c.hour == 0 && c.minute == 0
        label.text = midnight ? "\(Fmt.day(t, now: now)) · \(Fmt.time(t, clock24))" : Fmt.time(t, clock24)
        label.textColor = midnight ? Palette.accent : Palette.fg3
        line.frame = CGRect(x: 0, y: bounds.height / 2 - 9, width: 2, height: 18)
        let w = min(bounds.width - 16, ceil(label.intrinsicContentSize.width))
        label.frame = CGRect(x: 14, y: 2, width: w, height: bounds.height)
        // the label steps aside where the clock's pill covers it
        label.isHidden = nowX > 14 - 66 && nowX < 14 + w + 66
    }
}

/// The time now, on the ruler.
final class PillView: UIView {
    private let label = UILabel()
    private let fill = CAGradientLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.shadowColor = Palette.accent.cgColor
        layer.shadowOpacity = 0.5
        layer.shadowRadius = 12
        layer.shadowOffset = .zero
        fill.colors = [Palette.accent.cgColor, Palette.accent2.cgColor]
        fill.startPoint = CGPoint(x: 0, y: 0.5)
        fill.endPoint = CGPoint(x: 1, y: 0.5)
        fill.cornerRadius = 16
        layer.addSublayer(fill)
        label.font = TFont.cond(12, .bold)
        label.textColor = Palette.accentInk
        label.textAlignment = .center
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func set(_ text: String) {
        guard label.text != text else { return }
        label.text = text
        let w = ceil(label.intrinsicContentSize.width) + 28
        bounds = CGRect(x: 0, y: 0, width: w, height: 32)
        fill.frame = bounds
        label.frame = bounds
    }
}
