import Combine
import SwiftUI
import UIKit

/// Something on top of the guide or the picture that takes the remote while it's open: a menu, a list of settings,
/// a movie's details. The newest one is on top; Back closes it.
@MainActor
protocol RemoteLayer: AnyObject {
    var id: UUID { get }
    func handle(_ e: RemoteEvent) -> Bool
}

/// What's on the Apple TV's screen, and what each button of the remote does there. Channels, guide data, playback and
/// playlists live in AppModel, which the iPhone app uses too.
@MainActor
final class TVModel: ObservableObject {
    let app: AppModel
    let full = FullScreenState()
    @Published private(set) var layers: [any RemoteLayer] = []
    /// Movies & Series, or an Emby playlist's library.
    @Published private(set) var library: LibraryState?

    private var watching = Set<AnyCancellable>()
    private var backAt = Date.distantPast
    private var resumeOnReturn = false

    init(_ app: AppModel) {
        self.app = app
        full.tv = self
        // the shared model opens screens by setting these; here they become layers
        app.$showLogin.removeDuplicates().receive(on: RunLoop.main).sink { [weak self] on in self?.showLogin(on) }.store(in: &watching)
        app.$sheet.receive(on: RunLoop.main).sink { [weak self] s in if let s { self?.open(s) } }.store(in: &watching)
        app.$isFullScreen.removeDuplicates().receive(on: RunLoop.main).sink { [weak self] on in self?.full.changed(on) }.store(in: &watching)
        app.$showOnDemand.removeDuplicates().receive(on: RunLoop.main).sink { [weak self] _ in self?.updateLibrary() }.store(in: &watching)
        app.$provider.map { $0?.id }.removeDuplicates().receive(on: RunLoop.main).sink { [weak self] _ in self?.updateLibrary() }.store(in: &watching)
        // the screen saver stays away while something plays
        app.player.$state.combineLatest(app.player.$isPaused).receive(on: RunLoop.main).sink { state, paused in
            UIApplication.shared.isIdleTimerDisabled = (state == .playing || state == .loading) && !paused
        }.store(in: &watching)
    }

    struct DrawnLayer: Identifiable { let id: UUID; let depth: Int; let layer: any RemoteLayer }
    var drawnLayers: [DrawnLayer] { layers.enumerated().map { DrawnLayer(id: $0.element.id, depth: $0.offset, layer: $0.element) } }

    var isEmby: Bool { app.provider?.kind == .emby }
    /// Full screen with nothing on top: arrows change channels.
    var isJustWatching: Bool { layers.isEmpty && app.isFullScreen && full.bar == nil && full.list == nil }

    // MARK: Layers

    func push(_ l: any RemoteLayer) { layers.append(l) }

    func close(_ l: any RemoteLayer) { layers.removeAll { $0.id == l.id } }

    /// Closes everything except the sign-in screen, which stays until you're signed in or cancel it.
    func closeAll() { layers.removeAll { !Self.isLogin($0) } }

    private static func isLogin(_ l: any RemoteLayer) -> Bool { (l as? PanelState)?.isLogin == true }

    private func showLogin(_ on: Bool) {
        let open = layers.contains { Self.isLogin($0) }
        if on && !open {
            closeAll()
            push(TVPanels.login(self))
        } else if !on && open {
            layers.removeAll { Self.isLogin($0) }
        }
    }

    private func open(_ s: ActiveSheet) {
        app.sheet = nil
        switch s {
        case .groups: openMenu(groups: true)
        case .search: push(TVPanels.search(self))
        case .playlists: push(TVPanels.playlists(self))
        case .settings: push(TVPanels.settings(self))
        case .channels: push(TVPanels.editChannels(self))
        case .themes: push(TVPanels.themes(self))
        case .details(let t): push(TVPanels.program(self, t.channel, t.program))
        }
    }

    func openMenu(groups: Bool) {
        guard !layers.contains(where: { $0 is MenuState }) else { return }
        push(MenuState(self, groups: groups))
    }

    private func updateLibrary() {
        if isEmby || app.showOnDemand {
            if library == nil || library?.providerId != app.provider?.id { library = LibraryState(self) }
        } else if library != nil {
            library = nil
        }
    }

    func openLibrary() {
        closeAll()
        app.openOnDemand()
    }

    func closeLibrary() {
        guard !isEmby else { return }
        app.closeOnDemand()
        app.onDemandClosed()
    }

    // MARK: The remote

    func handle(_ e: RemoteEvent) -> Bool {
        if let l = layers.last { return l.handle(e) }
        if app.isFullScreen { return full.handle(e) }
        if let library { return library.handle(e) }
        return handleGuide(e)
    }

    /// Back at the top level opens the menu; pressing it again within two seconds leaves Nightdial.
    func backAtTop() -> Bool {
        backAt = Date()
        openMenu(groups: !isEmby && library == nil)
        return true
    }

    var isLeaving: Bool { Date().timeIntervalSince(backAt) < 2 }

    private func handleGuide(_ e: RemoteEvent) -> Bool {
        guard app.provider != nil else {
            if e.key == .back { return backAtTop() }
            if e.key == .select { app.addPlaylist() }
            return true
        }
        switch e.key {
        case .up, .down:
            // at the end of the list a kept-down arrow stops instead of starting over
            app.moveRow(e.key == .up ? -1 : 1)
        case .left, .right:
            app.moveProgram(e.key == .left ? -1 : 1)
        case .pageUp, .pageDown:
            app.moveRow(e.key == .pageUp ? -7 : 7)
        case .select:
            if e.hold {
                if let ch = app.focusedChannel { push(TVPanels.channel(self, ch, app.focusedProgram)) }
            } else {
                selectInGuide()
            }
        case .play:
            watchFocused()
        case .back:
            if !app.guideHome() { return backAtTop() }
        }
        return true
    }

    private func selectInGuide() {
        guard let ch = app.focusedChannel else { return }
        if let p = app.focusedProgram, !p.isNow(Date()) {
            push(TVPanels.program(self, ch, p))
        } else {
            watch(ch)
        }
    }

    /// Full screen for the channel that's already on; other channels start and open full screen.
    func watch(_ ch: Channel) {
        if app.playingId == ch.id && app.catchup == nil && app.timeshift == nil && app.externalPlayer == .builtin {
            if case .failed = app.player.state { app.player.retry() }
            app.isFullScreen = true
        } else {
            app.play(ch, fullScreen: true)
        }
    }

    private func watchFocused() {
        guard let ch = app.focusedChannel else { return }
        if let p = app.focusedProgram, app.canCatchup(ch, p) { app.play(ch, catchup: p, fullScreen: true) } else { watch(ch) }
    }

    // MARK: Leaving and coming back

    /// Live TV stops when you leave Nightdial (so it doesn't keep one of your provider's connections) and starts again
    /// when you come back.
    func phaseChanged(_ p: ScenePhase) {
        if p == .background {
            layers.removeAll { $0 is MenuState }      // back to the guide or the picture next time, not the menu
            if app.player.state != .idle {
                resumeOnReturn = true
                app.player.stop()
            }
            layers.compactMap { $0 as? MoviePlayerState }.forEach { $0.pause() }
        } else if p == .active, resumeOnReturn {
            resumeOnReturn = false
            if let ch = app.playingChannel, library == nil, !layers.contains(where: { $0 is MoviePlayerState }) {
                app.play(ch, catchup: app.timeshift == nil ? app.catchup : nil, quiet: true)
            }
        }
    }
}

/// The remote's rule for moving through a row or a list: one step at a time, stopping at the ends.
func clampStep(_ i: Int, _ d: Int, _ count: Int) -> Int { max(0, min(count - 1, i + d)) }
