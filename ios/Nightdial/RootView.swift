import SwiftUI

@MainActor
struct RootView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var player: PlayerController
    @ObservedObject private var look = Look.shared

    var body: some View {
        ZStack {
            RoomBackground()
            Group {
                if model.provider?.kind == .emby {
                    // an Emby playlist is a library: its movies and shows are the main screen
                    OnDemandView(embedded: true).environmentObject(model.vod)
                } else {
                    MainView()
                }
            }
                .id(look.revision)   // rebuild with the new colors, font and size when the look changes
                .blur(radius: model.showLogin ? 8 : 0)
                .allowsHitTesting(!model.showLogin)
            if look.decorations, look.glow, let scene = SceneData.scenes[look.theme.id] {
                SceneFrame(scene: scene, themeId: look.theme.id).id("frame-" + look.theme.id)
            }
            if look.decorations, let kind = look.theme.deco {
                DecorationLayer(kind: kind).id("deco-" + kind)
            }
            if model.showLogin {
                LoginView()
                    .transition(.opacity)
            }
            if let text = model.toast {
                VStack {
                    Spacer()
                    ToastView(text: text).padding(.bottom, 84)
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.showLogin)
        .animation(.easeOut(duration: 0.2), value: model.toast)
        .fullScreenCover(isPresented: $model.isFullScreen) {
            FullScreenPlayer()
                .environmentObject(model)
                .environmentObject(player)
        }
        .background(
            // A second cover needs its own host view.
            Color.clear.fullScreenCover(isPresented: $model.showOnDemand, onDismiss: { model.onDemandClosed() }) {
                OnDemandView()
                    .environmentObject(model)
                    .environmentObject(model.vod)
                    .preferredColorScheme(.dark)
                    .tint(Theme.accent)
            }
        )
        .sheet(item: $model.sheet) { sheet in
            SheetHost(sheet: sheet)
                .environmentObject(model)
                .environmentObject(player)
        }
        .preferredColorScheme(.dark)
    }
}

@MainActor
struct MainView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        GeometryReader { geo in
            let sc = Look.shared.sizeScale
            let fold = geo.fold
            if geo.size.width >= 700 {
                let wideRail = geo.size.width >= 1100
                let railW: CGFloat = wideRail ? 200 : 78
                let hero = heroSize(min(max(geo.size.height * 0.34, 170), 360) * sc, heroX: 16 + railW + 18, fold: fold)
                let heroH = hero.height, afterPreview = hero.afterPreview
                HStack(spacing: 18) {
                    NavRail(style: wideRail ? .wide : .narrow).frame(width: railW)
                    VStack(spacing: 16) {
                        HStack(alignment: .top, spacing: 16) {
                            PreviewPlayer().frame(width: heroH * 16 / 9, height: heroH)
                                .padding(.trailing, afterPreview)
                            InfoPanel(compact: false).frame(height: heroH)
                            if geo.size.width >= 1180 {
                                UpNextCard().frame(width: 270, height: heroH)
                            }
                        }
                        .frame(height: heroH)
                        GuideHost()
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            } else if let f = fold, !f.isVertical, f.rect.minY > 260, geo.size.height - f.rect.maxY > 220 {
                // iPhone Duo held tall: picture and program info above the fold, the guide below it
                let topH = f.rect.minY - 6 - 8
                let playerH = min(max(0, geo.size.width - 24) * 9 / 16, max(150, topH - 118))
                VStack(spacing: 0) {
                    VStack(spacing: 10) {
                        PreviewPlayer().frame(height: playerH)
                        InfoPanel(compact: true)
                    }
                    .frame(height: topH, alignment: .top)
                    Color.clear.frame(height: f.rect.height + 16)
                    VStack(spacing: 10) {
                        GuideHost()
                        NavRail(style: .bar)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 6)
            } else {
                // a short, wide screen (iPhone Duo's outer display on its side) keeps room for the guide
                let playerH = min(max(0, geo.size.width - 24) * 9 / 16, geo.size.height * 0.42)
                VStack(spacing: 10) {
                    PreviewPlayer().frame(height: playerH)
                    InfoPanel(compact: true)
                    GuideHost()
                    NavRail(style: .bar)
                }
                .padding(.horizontal, 12)
                .padding(.top, 6)
            }
        }
    }
}

extension MainView {
    /// iPhone Duo held wide: the picture ends just before the fold and the program info starts just after it.
    func heroSize(_ height: CGFloat, heroX: CGFloat, fold: Fold?) -> (height: CGFloat, afterPreview: CGFloat) {
        guard let f = fold, f.isVertical, f.rect.minX - 8 - heroX >= 240 else { return (height, 0) }
        let h = min(height, (f.rect.minX - 8 - heroX) * 9 / 16)
        return (h, max(0, f.rect.maxX + 8 - (heroX + h * 16 / 9) - 16))
    }
}

@MainActor
struct GuideHost: View {
    @EnvironmentObject var model: AppModel
    @State private var renaming: Channel?
    @State private var renumbering: Channel?
    @State private var text = ""

    var body: some View {
        GuideGrid(
            snapshot: model.guideSnapshot,
            onTapProgram: { index, program in model.tapProgram(index, program) },
            onTapChannel: { index in model.tapChannel(index) },
            onLongPressChannel: { index in model.openChannelMenu(at: index) },
            onVisibleChannels: { ids in model.requestEPG(ids) },
            onTapCorner: { model.sheet = .groups }
        )
        // touch and hold a channel: its options, like TiviMate
        .confirmationDialog(model.channelMenu.map { "\($0.num)  \($0.name)" } ?? "", isPresented: Binding(get: { model.channelMenu != nil }, set: { if !$0 { model.channelMenu = nil } }), titleVisibility: .visible, presenting: model.channelMenu) { ch in
            let now = model.program(for: ch, at: Date())
            Button("Watch") { model.play(ch, fullScreen: true) }
            Button(model.favorites.contains(ch.id) ? "Remove from favorites" : "Add to favorites") { model.toggleFavorite(ch) }
            if let p = now {
                Button("Program details") { model.sheet = .details(DetailsTarget(channel: ch, program: p)) }
            }
            if PlayerController.hasVLC {
                Button(model.usesVLC(ch) ? "Play with Apple's player" : "Play with built-in VLC") { model.setUsesVLC(ch, !model.usesVLC(ch)) }
            }
            ForEach(ExternalPlayer.available.filter { $0 != .builtin }) { p in
                Button("Open in \(p.name)") { model.openExternally(ch, with: p) }
            }
            Button("Rename channel") { text = ch.name; renaming = ch }
            Button("Change channel number") { text = String(ch.num); renumbering = ch }
            if model.hasEdits(ch) {
                Button("Restore name and number") { model.restoreChannel(ch) }
            }
            Button("Hide channel", role: .destructive) { model.setHidden(ch, true, announce: true) }
            Button("Hide group \(model.groupLabel(ch.groupId))", role: .destructive) { model.hideGroup(of: ch) }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Rename channel", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $text)
            Button("Save") { if let ch = renaming { model.renameChannel(ch, to: text) }; renaming = nil }
            Button("Cancel", role: .cancel) { renaming = nil }
        } message: {
            Text("Leave it empty to use the playlist's name.")
        }
        .alert("Channel number", isPresented: Binding(get: { renumbering != nil }, set: { if !$0 { renumbering = nil } })) {
            TextField("Number", text: $text).keyboardType(.numberPad)
            Button("Save") { if let ch = renumbering { model.renumberChannel(ch, to: text) }; renumbering = nil }
            Button("Cancel", role: .cancel) { renumbering = nil }
        } message: {
            Text("Leave it empty for the original number.")
        }
    }
}

@MainActor
struct NavRail: View {
    enum Style { case wide, narrow, bar }
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var vod: OnDemandModel
    let style: Style

    var body: some View {
        switch style {
        case .wide, .narrow:
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 12) {
                    BrandMark(size: 40)
                    if style == .wide { Text("Nightdial").font(.cond(20, .semibold)).foregroundStyle(Theme.fg) }
                }
                .frame(maxWidth: .infinity, alignment: style == .wide ? .leading : .center)
                .padding(.horizontal, style == .wide ? 8 : 0)
                .padding(.bottom, 18)
                mainButtons
                item("Edit channels", "list.star", active: false) { model.sheet = .channels }
                item("Themes", "paintpalette", active: false) { model.sheet = .themes }
                Spacer()
                extraButtons
            }
            .padding(.vertical, 8)
            .padding(.horizontal, Theme.railBack == .clear ? 0 : 8)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.railBack))
        case .bar:
            HStack(spacing: 2) {
                mainButtons
                item("Settings", "slider.horizontal.3", active: false) { model.sheet = .settings }
            }
            .padding(5)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.panel))
        }
    }

    @ViewBuilder private var mainButtons: some View {
        item("Guide", "rectangle.grid.1x2", active: model.groupId != "fav") { model.showGuide() }
        item("Groups", "line.3.horizontal", active: false) { model.sheet = .groups }
        item("Favorites", "star", active: model.groupId == "fav") { model.toggleFavoritesGroup() }
        item("Search", "magnifyingglass", active: false) { model.sheet = .search }
        if vod.available {
            item("Movies & Series", "film", active: false) { model.openOnDemand() }
        }
    }

    @ViewBuilder private var extraButtons: some View {
        item("Playlists", "list.bullet.rectangle", active: false) { model.sheet = .playlists }
        item("Settings", "slider.horizontal.3", active: false) { model.sheet = .settings }
    }

    @ViewBuilder
    private func item(_ title: String, _ icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if style == .wide {
                    HStack(spacing: 12) {
                        Image(systemName: icon).font(.system(size: 17, weight: .medium)).frame(width: 22)
                        Text(title).font(.ui(14.5, .medium)).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 46)
                } else {
                    VStack(spacing: 4) {
                        Image(systemName: icon).font(.system(size: 18, weight: .medium))
                        Text(title == "Edit channels" ? "Channels" : title == "Movies & Series" ? "Movies" : title)
                            .font(.ui(10, .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
            }
            .foregroundStyle(active ? Theme.hlInk : Theme.fg2)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(active ? Theme.hl : Color.clear))
            .shadow(color: .black.opacity(active ? 0.25 : 0), radius: 10, y: 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

@MainActor
struct PreviewPlayer: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var player: PlayerController

    var body: some View {
        ZStack {
            Color.black
            VideoSurface(player: model.isFullScreen ? nil : player.player, aspect: player.aspect, controller: player)
            PlaybackOverlay(compact: true)
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.35), radius: 18, y: 10)
        .contentShape(Rectangle())
        .onTapGesture { model.openFullScreen() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Video preview")
        .accessibilityHint("Opens full screen")
        .accessibilityAddTraits(.isButton)
    }
}

/// Loading spinner, error message, or the drawn demo picture when a demo stream can't load.
@MainActor
struct PlaybackOverlay: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var player: PlayerController
    let compact: Bool

    var body: some View {
        switch player.state {
        case .loading:
            VStack(spacing: 12) {
                ProgressView()
                    .tint(Theme.accent)
                    .scaleEffect(compact ? 1 : 1.4)
                if player.isReconnecting {
                    Text("Reconnecting…")
                        .font(.ui(compact ? 12 : 14, .semibold))
                        .foregroundStyle(Theme.fg)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Capsule().fill(Color.black.opacity(0.55)))
                }
            }
        case .failed(let code):
            if model.provider?.kind == .demo, let ch = model.playingChannel {
                DemoScene(channel: ch, program: model.catchup ?? model.program(for: ch, at: model.now))
            } else {
                let message = PlaybackMessage.text(code)
                VStack(spacing: 8) {
                    Text(message.title).font(.cond(compact ? 16 : 22, .semibold)).foregroundStyle(Theme.fg)
                    Text(message.detail)
                        .font(.ui(compact ? 13 : 15))
                        .foregroundStyle(Theme.fg2)
                        .multilineTextAlignment(.center)
                    Button("Try again") { player.retry() }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.cellHover)
                }
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black.opacity(0.84))
            }
        case .idle, .playing:
            EmptyView()
        }
    }
}

@MainActor
struct InfoPanel: View {
    @EnvironmentObject var model: AppModel
    let compact: Bool

    var body: some View {
        let channel = model.focusedChannel ?? model.playingChannel
        let program: Program? = model.focusedChannel != nil
            ? model.focusedProgram
            : channel.flatMap { model.program(for: $0, at: model.now) }
        VStack(alignment: .leading, spacing: compact ? 5 : 8) {
            if let ch = channel {
                HStack(spacing: 10) {
                    LogoBadge(channel: ch, size: compact ? 24 : 30)
                    Text("\(ch.num)").font(.cond(14, .medium)).foregroundStyle(Theme.fg3).monospacedDigit()
                    Text(ch.name).font(.cond(14, .medium)).foregroundStyle(Theme.fg2).lineLimit(1)
                    Spacer(minLength: 8)
                    if !compact {
                        Text(Fmt.time(model.now, model.clock24)).font(.cond(22, .semibold)).foregroundStyle(Theme.fg).monospacedDigit()
                    }
                }
                Text(program?.title ?? ch.name)
                    .font(.cond(compact ? 20 : 32, .semibold))
                    .foregroundStyle(Theme.fg)
                    .lineLimit(compact ? 1 : 2)
                MetaLine(channel: ch, program: program)
                if let p = program, p.isNow(model.now) {
                    ProgressBar(value: model.progress(p)).frame(maxWidth: 540)
                }
                if !compact {
                    if let d = program?.desc, !d.isEmpty {
                        Text(d).font(.ui(14)).foregroundStyle(Theme.fg2).lineLimit(3)
                    }
                    if let p = program, let n = model.next(after: p, on: ch) {
                        Text("Next · \(Fmt.time(n.start, model.clock24))  \(n.title)")
                            .font(.ui(13)).foregroundStyle(Theme.fg3).lineLimit(1)
                    }
                }
            }
            if channel == nil && model.provider == nil {
                Text("Welcome to Nightdial").font(.cond(compact ? 20 : 30, .semibold)).foregroundStyle(Theme.fg)
                Text("Add an Xtream Codes or M3U playlist to start watching.").font(.ui(14)).foregroundStyle(Theme.fg2)
                Button { model.addPlaylist() } label: {
                    Label("Add playlist", systemImage: "plus")
                        .font(.cond(15, .semibold))
                        .foregroundStyle(Theme.accentInk)
                        .padding(.horizontal, 18)
                        .frame(height: 40)
                        .background(Capsule().fill(Theme.accentGradient))
                }
                .buttonStyle(.plain)
            }
            if !compact { Spacer(minLength: 0) }
        }
        .padding(.horizontal, compact ? 14 : 22)
        .padding(.vertical, compact ? 12 : 18)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(card)
    }

    @ViewBuilder private var card: some View {
        let shape = RoundedRectangle(cornerRadius: compact ? 18 : 22, style: .continuous)
        if SceneStyle.heroClear {
            shape.fill(LinearGradient(colors: [Theme.bg.opacity(0.84), Theme.bg.opacity(0.42), Theme.bg.opacity(0.08)], startPoint: .leading, endPoint: .trailing))
        } else {
            shape.fill(Theme.panel)
        }
    }
}

/// The one white card: what's on next on the selected channel (wide screens).
@MainActor
struct UpNextCard: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let ch = model.focusedChannel ?? model.playingChannel
        var items: [Program] = []
        if let ch, var p = model.focusedChannel != nil ? model.focusedProgram : model.program(for: ch, at: model.now) {
            items.append(p)
            while items.count < 4, let n = model.next(after: p, on: ch) { items.append(n); p = n }
        }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Up next").font(.cond(16, .semibold))
                Spacer()
                Text(ch?.name ?? "").font(.ui(12, .medium)).foregroundStyle(Theme.paper2).lineLimit(1)
            }
            if items.isEmpty {
                Text("No guide information for this channel.").font(.ui(13)).foregroundStyle(Theme.paper2)
            }
            ForEach(items, id: \.start) { p in
                let on = p.isNow(model.now)
                HStack(spacing: 12) {
                    Text(Fmt.time(p.start, model.clock24)).font(.cond(12.5, .semibold)).monospacedDigit().frame(minWidth: 52, alignment: .leading)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(p.title).font(.cond(13.5, .semibold)).lineLimit(1)
                        Text(on ? "\(Fmt.duration(p.end.timeIntervalSince(model.now))) left" : p.start > model.now ? "In \(Fmt.duration(p.start.timeIntervalSince(model.now)))" : Fmt.duration(p.end.timeIntervalSince(p.start)))
                            .font(.ui(11.5)).opacity(0.7).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .foregroundStyle(on ? Theme.accentInk : Theme.paperInk)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(on ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Theme.paperInk.opacity(0.06))))
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Theme.paperInk)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.paper))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

@MainActor
struct MetaLine: View {
    @EnvironmentObject var model: AppModel
    let channel: Channel
    let program: Program?

    var body: some View {
        HStack(spacing: 8) {
            if let p = program {
                Text("\(Fmt.time(p.start, model.clock24)) – \(Fmt.time(p.end, model.clock24))").monospacedDigit()
                Text(relative(p)).foregroundStyle(Theme.fg3)
                if !p.episode.isEmpty { Text(p.episode).foregroundStyle(Theme.fg3) }
                if p.live && p.isNow(model.now) { Badge(text: "LIVE", style: .live) }
                if p.isNew { Badge(text: "NEW", style: .new) }
                if !p.rating.isEmpty { Badge(text: p.rating) }
                if model.canCatchup(channel, p) { Badge(text: "CATCH-UP", icon: "gobackward") }
            } else {
                Text(model.isLoadingGuide(channel) ? "Loading guide…" : "No program information")
            }
        }
        .font(.ui(13.5))
        .foregroundStyle(Theme.fg2)
        .lineLimit(1)
    }

    private func relative(_ p: Program) -> String {
        let n = model.now
        if p.isNow(n) { return "\(Fmt.duration(p.end.timeIntervalSince(n))) left" }
        if p.start > n { return "in \(Fmt.duration(p.start.timeIntervalSince(n)))" }
        return Fmt.day(p.start, now: n)
    }
}

extension View {
    func inputBox(focused: Bool) -> some View {
        self
            .font(.ui(16))
            .foregroundStyle(Theme.fg)
            .padding(.horizontal, 16)
            .frame(height: 50)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.bg))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(focused ? Theme.accent : Theme.line, lineWidth: focused ? 2 : 1))
    }

    func primaryButton() -> some View {
        self
            .font(.cond(16, .semibold))
            .foregroundStyle(Theme.accentInk)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(LinearGradient(colors: [Theme.accent, Theme.accent2], startPoint: .topLeading, endPoint: .bottomTrailing)))
            .shadow(color: Theme.accent.opacity(0.25), radius: 12, y: 6)
    }

    func secondaryButton() -> some View {
        self
            .font(.cond(16, .semibold))
            .foregroundStyle(Theme.fg)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.cell))
    }

    @ViewBuilder func buttonLook(primary: Bool) -> some View {
        if primary { primaryButton() } else { secondaryButton() }
    }
}
