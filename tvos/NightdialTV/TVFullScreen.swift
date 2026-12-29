import SwiftUI

/// Watching in full screen: the banner, the player panel with its timeline, and the channel list.
@MainActor
final class FullScreenState: ObservableObject {
    enum Control: Hashable { case back30, pause, ahead30, live, aspect, audio, favorite, channels, options }

    /// The player panel. `target`: where you've scrubbed to, before it's applied.
    struct Bar {
        var onTimeline = true
        var control = Control.pause
        var target: Date?
        var streak = 0
        var lastStep = Date.distantPast
    }

    weak var tv: TVModel?
    @Published private(set) var banner = false
    @Published private(set) var bar: Bar?
    /// The channel list over the picture: the highlighted row.
    @Published private(set) var list: Int?
    private var bannerTask: Task<Void, Never>?
    private var barTask: Task<Void, Never>?
    private var scrubTask: Task<Void, Never>?
    private var listTask: Task<Void, Never>?

    func changed(_ on: Bool) {
        if on { showBanner() } else { banner = false; closeBar(); list = nil }
    }

    func showBanner(_ seconds: Double = 4.5) {
        banner = true
        bannerTask?.cancel()
        bannerTask = after(seconds) { $0.banner = false }
    }

    private func after(_ seconds: Double, _ run: @escaping @MainActor (FullScreenState) -> Void) -> Task<Void, Never> {
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            run(self)
        }
    }

    // MARK: Remote

    func handle(_ e: RemoteEvent) -> Bool {
        guard let tv else { return true }
        let app = tv.app
        if list != nil { return handleList(e, tv) }
        if bar != nil { return handleBar(e, tv) }
        switch e.key {
        case .select:
            if e.hold {
                banner = false
                if let ch = app.playingChannel { tv.push(TVPanels.watching(tv, ch)) }
            } else if case .failed = app.player.state, app.provider?.kind != .demo {
                app.player.retry()
            } else {
                openBar()
            }
        case .up, .down, .pageUp, .pageDown:
            // kept down, it moves on about three channels a second
            guard e.count % 3 == 0 else { return true }
            app.stepChannel(e.key == .up || e.key == .pageUp ? -1 : 1)
            showBanner()
        case .left:
            openList()
        case .right:
            showBanner()
        case .play:
            app.togglePause()
            openBar()
        case .back:
            // the first press clears the banner off the picture, the next one goes back to the guide
            if banner { banner = false } else { app.isFullScreen = false }
        }
        return true
    }

    // MARK: Channel list

    func openList() {
        guard let app = tv?.app else { return }
        closeBar()
        banner = false
        let base = app.list.isEmpty ? app.channels : app.list
        list = base.firstIndex { $0.id == app.playingId } ?? 0
        keepList()
    }

    private func keepList() {
        listTask?.cancel()
        listTask = after(10) { $0.list = nil }
    }

    private func handleList(_ e: RemoteEvent, _ tv: TVModel) -> Bool {
        guard let i = list else { return true }
        let app = tv.app, base = app.list.isEmpty ? app.channels : app.list
        keepList()
        switch e.key {
        case .up: list = clampStep(i, -1, base.count)
        case .down: list = clampStep(i, 1, base.count)
        case .pageUp: list = clampStep(i, -8, base.count)
        case .pageDown: list = clampStep(i, 8, base.count)
        case .select:
            guard base.indices.contains(i) else { return true }
            list = nil
            if e.hold { tv.push(TVPanels.channel(tv, base[i], app.program(for: base[i], at: Date()))) } else {
                app.playFromList(base[i])
                showBanner()
            }
        case .play: app.togglePause()
        case .left, .right, .back: list = nil
        }
        return true
    }

    // MARK: Player panel

    func openBar(_ control: Control? = nil) {
        banner = false
        list = nil
        bar = Bar(onTimeline: control == nil, control: control ?? .pause)
        keepBar()
    }

    func closeBar() {
        barTask?.cancel()
        scrubTask?.cancel()
        bar = nil
    }

    /// The panel hides after 8 seconds, but stays while paused or scrubbing.
    private func keepBar() {
        barTask?.cancel()
        barTask = after(8) { me in
            if me.tv?.app.player.isPaused == true || me.bar?.target != nil { me.keepBar() } else { me.closeBar() }
        }
    }

    var controls: [Control] {
        let audio = (tv?.app.player.audioOptions.count ?? 0) > 1
        return [.back30, .pause, .ahead30, .live, .aspect] + (audio ? [.audio] : []) + [.favorite, .channels, .options]
    }

    private func handleBar(_ e: RemoteEvent, _ tv: TVModel) -> Bool {
        guard var b = bar else { return true }
        let app = tv.app
        keepBar()
        switch e.key {
        case .play:
            app.togglePause()
        case .pageUp, .pageDown:
            app.stepChannel(e.key == .pageUp ? -1 : 1)
        case .back:
            if b.target != nil { scrubTask?.cancel(); b.target = nil; bar = b } else { closeBar() }
        case .left, .right:
            if b.onTimeline {
                scrub(e.key == .left ? -1 : 1)
            } else {
                let all = controls, i = all.firstIndex(of: b.control) ?? 1
                b.control = all[clampStep(i, e.key == .left ? -1 : 1, all.count)]
                bar = b
            }
        case .down:
            if b.onTimeline { commitScrub(); bar?.onTimeline = false }
        case .up:
            if !b.onTimeline { b.onTimeline = true; bar = b }
        case .select:
            if e.hold {
                closeBar()
                if let ch = app.playingChannel { tv.push(TVPanels.watching(tv, ch)) }
            } else if b.onTimeline {
                if b.target != nil { commitScrub() } else { app.togglePause() }
            } else {
                press(b.control, tv)
            }
        }
        return true
    }

    private func press(_ c: Control, _ tv: TVModel) {
        let app = tv.app, player = app.player
        switch c {
        case .back30: app.seekLive(-30)
        case .ahead30: app.seekLive(30)
        case .pause: app.togglePause()
        case .live:
            if app.catchup == nil && app.timeshift == nil && !player.isPaused && player.timeInfo.behind < 15 { app.showToast("You're watching live", seconds: 1.5) } else { app.goLive() }
        case .aspect:
            let all = PlayerController.aspects, i = all.firstIndex { $0.0 == player.aspect } ?? 0
            player.aspect = all[(i + 1) % all.count].0
        case .audio:
            if !player.audioOptions.isEmpty { player.selectAudio((player.audioIndex + 1) % player.audioOptions.count) }
        case .favorite:
            if let ch = app.playingChannel { app.toggleFavorite(ch, quiet: true) }
        case .channels: openList()
        case .options:
            closeBar()
            if let ch = app.playingChannel { tv.push(TVPanels.watching(tv, ch)) }
        }
    }

    private static let steps: [Double] = [10, 10, 10, 15, 15, 30, 30, 30, 60, 60, 60, 120, 120, 300]

    /// Left and right on the timeline: 10 seconds at a time, growing up to 5 minutes while the arrow is kept down.
    private func scrub(_ dir: Int) {
        guard let app = tv?.app, var b = bar, let tl = app.liveTimeline() else { return }
        guard tl.canScrub else {
            app.showToast(dir < 0 ? "This channel can't be rewound" : "You're watching live", seconds: 2)
            return
        }
        let now = Date()
        b.streak = now.timeIntervalSince(b.lastStep) < 0.45 ? b.streak + 1 : 0
        b.lastStep = now
        let step = Self.steps[min(b.streak, Self.steps.count - 1)] * Double(dir)
        b.target = min(tl.max, max(tl.min, (b.target ?? tl.pos).addingTimeInterval(step)))
        bar = b
        scrubTask?.cancel()
        scrubTask = after(1.2) { $0.commitScrub() }
    }

    private func commitScrub() {
        scrubTask?.cancel()
        guard let t = bar?.target else { return }
        bar?.target = nil
        tv?.app.seekLive(to: t)
    }
}

// MARK: - Views

@MainActor
struct FullScreenOverlay: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var player: PlayerController
    @EnvironmentObject var full: FullScreenState

    var body: some View {
        ZStack(alignment: .bottom) {
            PlaybackStatus(big: true)
            if full.bar != nil {
                PlayerPanel().transition(.opacity)
            } else if full.banner && full.list == nil {
                ChannelBanner().transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .overlay(alignment: .topLeading) {
            if let i = full.list { ChannelStrip(index: i).transition(.move(edge: .leading).combined(with: .opacity)) }
        }
        .animation(.easeOut(duration: 0.18), value: full.banner)
        .animation(.easeOut(duration: 0.18), value: full.bar != nil)
        .animation(.easeOut(duration: 0.2), value: full.list != nil)
    }
}

/// Spinner, "Reconnecting", or what went wrong.
@MainActor
struct PlaybackStatus: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var player: PlayerController
    let big: Bool

    var body: some View {
        ZStack {
            switch player.state {
            case .loading:
                VStack(spacing: 18) {
                    ProgressView().controlSize(big ? .extraLarge : .regular).tint(Theme.accent)
                    if player.isReconnecting {
                        Text("Reconnecting…").font(.ui(big ? 14 : 11.5, .semibold)).foregroundStyle(Theme.fg)
                            .padding(.horizontal, 20).padding(.vertical, 8)
                            .background(Capsule().fill(Color.black.opacity(0.55)))
                    }
                }
            case .failed(let code):
                if app.provider?.kind == .demo, let ch = app.playingChannel {
                    DemoScene(channel: ch, program: app.catchup ?? app.program(for: ch, at: app.now))
                } else {
                    let m = PlaybackMessage.text(code)
                    ZStack {
                        Color.black.opacity(0.86)
                        VStack(spacing: big ? 16 : 6) {
                            Text(m.title).font(.cond(big ? 26 : 14, .semibold)).foregroundStyle(Theme.fg)
                            Text(m.detail).font(.ui(big ? 15 : 11)).foregroundStyle(Theme.fg2).multilineTextAlignment(.center)
                            if big {
                                Label("Try again", systemImage: "arrow.clockwise")
                                    .font(.cond(15, .semibold)).foregroundStyle(Theme.hlInk)
                                    .padding(.horizontal, 36).frame(height: 68)
                                    .background(Capsule().fill(Theme.hl)).padding(.top, 14)
                            }
                        }
                        .padding(24)
                    }
                }
            case .idle, .playing:
                EmptyView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// What's on, along the bottom: for a few seconds after changing the channel. Back clears it.
@MainActor
struct ChannelBanner: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var player: PlayerController

    var body: some View {
        if let ch = app.playingChannel {
            let p = app.timeshift == nil && app.catchup != nil ? app.catchup : app.program(for: ch, at: app.now)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 16) {
                    TVLogo(channel: ch, size: 62)
                    Text("\(ch.num)").font(.cond(16.5, .semibold)).foregroundStyle(Theme.accent).monospacedDigit()
                    Text(ch.name).font(.cond(16.5, .semibold)).foregroundStyle(Theme.fg).lineLimit(1)
                    Spacer()
                    Text(Fmt.time(app.now, app.clock24)).font(.cond(24, .semibold)).foregroundStyle(Theme.fg).monospacedDigit()
                }
                HStack(alignment: .firstTextBaseline, spacing: 20) {
                    Text(p?.title ?? "No program information").font(.cond(30, .semibold)).foregroundStyle(Theme.fg).lineLimit(1)
                    if let p { Text("\(Fmt.time(p.start, app.clock24)) – \(Fmt.time(p.end, app.clock24))").font(.ui(14)).foregroundStyle(Theme.fg2).fixedSize() }
                }
                if !player.streamBadges.isEmpty { FactChips(facts: player.streamBadges) }
                if let p {
                    TVProgress(value: app.catchup != nil && app.timeshift == nil ? min(1, player.timeInfo.position / max(1, p.end.timeIntervalSince(p.start))) : app.progress(p))
                    if app.catchup == nil || app.timeshift != nil, let n = app.next(after: p, on: ch) {
                        HStack(spacing: 14) {
                            Text("NEXT").font(.cond(11, .semibold)).tracking(2).foregroundStyle(Theme.fg3)
                            Text("\(Fmt.time(n.start, app.clock24)) \(n.title)").font(.ui(14)).foregroundStyle(Theme.fg2).lineLimit(1)
                        }
                    }
                }
            }
            .padding(32)
            .background(RoundedRectangle(cornerRadius: 32, style: .continuous).fill(Theme.panel.opacity(0.94)))
            .padding(.horizontal, 52)
            .padding(.bottom, 40)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("banner")
        }
    }
}

/// The player panel: what's on, a timeline to scrub, and the player's buttons.
@MainActor
struct PlayerPanel: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var player: PlayerController
    @EnvironmentObject var full: FullScreenState

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            if let ch = app.playingChannel, let b = full.bar, let tl = app.liveTimeline() { content(ch, b, tl) }
        }
    }

    private func content(_ ch: Channel, _ b: FullScreenState.Bar, _ tl: AppModel.LiveTimeline) -> some View {
        let head = b.target ?? tl.pos, behind = Date().timeIntervalSince(head)
        let p = tl.catchupProgram ? app.catchup : app.program(for: ch, at: head)
        let live = !tl.catchupProgram && behind < 15
        let ws = tl.catchupProgram ? tl.programStart : (p?.start ?? head.addingTimeInterval(-1800))
        let we = tl.catchupProgram ? tl.programEnd : (p?.end ?? head.addingTimeInterval(1800))
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                TVLogo(channel: ch, size: 56)
                Text("\(ch.num)").font(.cond(15.5, .semibold)).foregroundStyle(Theme.accent).monospacedDigit()
                Text(ch.name).font(.cond(15.5, .semibold)).foregroundStyle(Theme.fg).lineLimit(1)
                flag(tl, live: live, behind: behind)
                FactChips(facts: player.streamBadges)
                Spacer()
                Text(Fmt.time(app.now, app.clock24)).font(.cond(24, .semibold)).foregroundStyle(Theme.fg).monospacedDigit()
            }
            Text(p?.title ?? "No program information").font(.cond(29, .semibold)).foregroundStyle(Theme.fg).lineLimit(1)
            HStack(spacing: 18) {
                if let p { Text("\(Fmt.time(p.start, app.clock24)) – \(Fmt.time(p.end, app.clock24))").foregroundStyle(Theme.fg2) }
                if !tl.catchupProgram, let p, let n = app.next(after: p, on: ch) {
                    Text("NEXT").font(.cond(11, .semibold)).tracking(2).foregroundStyle(Theme.fg3)
                    Text("\(Fmt.time(n.start, app.clock24)) \(n.title)").foregroundStyle(Theme.fg2).lineLimit(1)
                }
            }
            .font(.ui(13.5))
            timeline(tl, b, head: head, ws: ws, we: we, live: live, behind: behind).padding(.top, 44)
            HStack(spacing: 12) {
                ForEach(full.controls, id: \.self) { c in button(c, ch, selected: !b.onTimeline && b.control == c, live: live) }
            }
            .padding(.top, 10)
        }
        .padding(32)
        .background(RoundedRectangle(cornerRadius: 32, style: .continuous).fill(Theme.panel.opacity(0.95)))
        .padding(.horizontal, 52)
        .padding(.bottom, 40)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("panel")
    }

    @ViewBuilder private func flag(_ tl: AppModel.LiveTimeline, live: Bool, behind: Double) -> some View {
        let text = tl.catchupProgram ? "CATCH-UP" : player.isPaused ? "PAUSED" : live ? "LIVE" : "−" + Fmt.clock(behind)
        Text(text).font(.cond(12, .bold)).foregroundStyle(.white).monospacedDigit()
            .padding(.horizontal, 18).padding(.vertical, 6)
            .background(Capsule().fill(live && !player.isPaused ? Theme.live : Theme.cellHover))
    }

    private func timeline(_ tl: AppModel.LiveTimeline, _ b: FullScreenState.Bar, head: Date, ws: Date, we: Date, live: Bool, behind: Double) -> some View {
        let span = max(1, we.timeIntervalSince(ws))
        let at = { (d: Date) in CGFloat(max(0, min(1, d.timeIntervalSince(ws) / span))) }
        let label = tl.catchupProgram ? "\(Fmt.clock(head.timeIntervalSince(tl.min))) / \(Fmt.clock(we.timeIntervalSince(ws)))"
            : Fmt.time(head, app.clock24) + (live ? "  live" : "  −" + Fmt.clock(behind))
        return HStack(spacing: 26) {
            Text(Fmt.time(ws, app.clock24)).font(.ui(12.5)).foregroundStyle(Theme.fg2).fixedSize()
            GeometryReader { g in
                let w = g.size.width, a = at(max(tl.min, ws)) * w, z = at(min(tl.max, we)) * w, x = at(head) * w
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.1)).frame(height: 12)
                    Capsule().fill(Color.white.opacity(0.2)).frame(width: max(0, z - a), height: 12).offset(x: a)
                    Capsule().fill(Theme.accentGradient).frame(width: max(12, at(tl.pos) * w), height: 12)
                    Circle().fill(Color.white).frame(width: b.onTimeline ? 36 : 26, height: b.onTimeline ? 36 : 26)
                        .shadow(color: .black.opacity(0.4), radius: 6)
                        .position(x: x, y: g.size.height / 2)
                    Text(label).font(.cond(12.5, .semibold)).monospacedDigit().foregroundStyle(Theme.hlInk)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(b.onTimeline ? Theme.hl : Theme.fg2))
                        .fixedSize()
                        .position(x: max(110, min(w - 110, x)), y: g.size.height / 2 - 48)
                }
                .frame(height: g.size.height)
            }
            .frame(height: 36)
            Text(Fmt.time(we, app.clock24)).font(.ui(12.5)).foregroundStyle(Theme.fg2).fixedSize()
        }
    }

    private func button(_ c: FullScreenState.Control, _ ch: Channel, selected: Bool, live: Bool) -> some View {
        let fav = app.favorites.contains(ch.id)
        let (icon, text): (String?, String) = {
            switch c {
            case .back30: return (nil, "−30 s")
            case .ahead30: return (nil, "+30 s")
            case .pause: return (player.isPaused ? "play.fill" : "pause.fill", player.isPaused ? "Play" : "Pause")
            case .live: return ("dot.radiowaves.left.and.right", "Live")
            case .aspect: return ("arrow.up.left.and.arrow.down.right", PlayerController.aspectName(player.aspect))
            case .audio: return ("speaker.wave.2", player.audioOptions.indices.contains(player.audioIndex) ? player.audioOptions[player.audioIndex] : "Audio")
            case .favorite: return (fav ? "star.fill" : "star", fav ? "Favorite" : "Add favorite")
            case .channels: return ("list.bullet", "Channels")
            case .options: return ("slider.horizontal.3", "Options")
            }
        }()
        return HStack(spacing: 10) {
            if let icon { Image(systemName: icon).font(.system(size: 21, weight: .semibold)) }
            Text(text).lineLimit(1)
        }
        .font(.cond(14, .medium))
        .foregroundStyle(selected ? Theme.hlInk : c == .live && live ? Theme.fg3 : c == .favorite && fav ? Theme.warn : Theme.fg)
        .padding(.horizontal, 24)
        .frame(height: 58)
        .background(Capsule().fill(selected ? Theme.hl : Theme.cellHover))
        .accessibilityIdentifier("control-\(text)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The channel list over the picture.
@MainActor
struct ChannelStrip: View {
    @EnvironmentObject var app: AppModel
    let index: Int

    var body: some View {
        let base = app.list.isEmpty ? app.channels : app.list
        VStack(spacing: 14) {
            HStack {
                Text(app.groupLabel(app.groupId)).font(.cond(19, .semibold)).foregroundStyle(Theme.fg).lineLimit(1)
                Spacer()
                Text(Fmt.time(app.now, app.clock24)).font(.cond(19, .semibold)).foregroundStyle(Theme.fg2).monospacedDigit()
            }
            .padding(.horizontal, 12)
            RemoteList(layout: RowLayout(count: base.count, height: 98), selected: index) { i in
                if base.indices.contains(i) { row(base[i], selected: i == index) }
            }
        }
        .padding(26)
        .frame(width: 716, height: 1016)
        .background(RoundedRectangle(cornerRadius: 32, style: .continuous).fill(Theme.panel.opacity(0.95)))
        .padding(.leading, 40)
        .padding(.top, 32)
        .accessibilityIdentifier("channel-strip")
    }

    private func row(_ ch: Channel, selected: Bool) -> some View {
        let p = app.program(for: ch, at: app.now), playing = ch.id == app.playingId
        return HStack(spacing: 14) {
            Text("\(ch.num)").font(.cond(13, .semibold)).monospacedDigit()
                .foregroundStyle(selected ? Theme.hlInk : playing ? Theme.accent : Theme.fg3)
                .frame(width: CGFloat(app.numberDigits) * 17 + 8, alignment: .trailing)
            TVLogo(channel: ch, size: 60)
            VStack(alignment: .leading, spacing: 2) {
                Text(ch.name).font(.cond(14.5, .medium)).foregroundStyle(selected ? Theme.hlInk : Theme.fg).lineLimit(1)
                Text(p?.title ?? (app.isLoadingGuide(ch) ? "Loading guide…" : "No program information")).font(.ui(12.5))
                    .foregroundStyle(selected ? Theme.hlInk.opacity(0.7) : Theme.fg3).lineLimit(1)
                TVProgress(value: p.map { app.progress($0) } ?? 0, height: 5).opacity(p == nil ? 0 : 1).padding(.top, 3)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .frame(height: 90)
        .selectedPill(selected, radius: 18)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .task(id: ch.id) { app.requestEPG(app.epgWindow(around: index)) }
    }
}
