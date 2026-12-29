import AVKit
import SwiftUI

/// Everything on screen: the room, the guide (or the library), the picture, and whatever menu is open on top.
/// One video surface serves both the preview and full screen, so opening full screen never interrupts the picture.
@MainActor
struct TVRootView: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var player: PlayerController
    @EnvironmentObject var tv: TVModel
    @ObservedObject private var look = Look.shared

    var body: some View {
        let full = app.isFullScreen, library = tv.library
        ZStack(alignment: .topLeading) {
            RoomBackground()
            Group {
                if let library {
                    LibraryScreen(state: library)
                } else if app.provider?.kind != .emby {
                    GuideScreen()
                }
            }
            .id(look.revision)      // rebuilt with the new colors, font and size when the look changes
            .opacity(full ? 0 : 1)
            if look.decorations, look.glow, !full, let scene = SceneData.scenes[look.theme.id] {
                SceneFrame(scene: scene, themeId: look.theme.id).id("frame-" + look.theme.id)
            }
            if library == nil && app.provider != nil && !tv.isEmby { video(full) }
            if look.decorations, !full, let kind = look.theme.deco {
                DecorationLayer(kind: kind).id("deco-" + kind)
            }
            if full { FullScreenOverlay().id("full-\(look.revision)") }
            ForEach(tv.drawnLayers) { d in
                if !(d.layer is MoviePlayerState) {
                    // the scrim belongs to the lowest menu, so stacked ones don't get darker and darker
                    Color.black.opacity(d.depth == 0 ? 0.55 : 0.25).ignoresSafeArea().transition(.opacity)
                }
                LayerView(layer: d.layer).id("\(d.id)-\(look.revision)").transition(.opacity)
            }
            if let text = app.toast {
                ToastView(text: text)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: full ? .top : .bottom)      // clear of the banner and player panel
                    .padding(.vertical, 60)
                    .transition(.opacity)
                    .accessibilityIdentifier("toast")
            }
            RemoteInput(tv: tv).frame(width: 1920, height: 1080)
        }
        .frame(width: 1920, height: 1080, alignment: .topLeading)
        .ignoresSafeArea()
        .animation(.easeOut(duration: 0.16), value: tv.layers.count)
        .animation(.easeOut(duration: 0.2), value: app.toast)
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
        .onChange(of: player.streamBadges) { _, _ in DisplayMatch.update(player, on: full) }
        .onChange(of: full) { _, now in DisplayMatch.update(player, on: now) }
    }

    private func video(_ full: Bool) -> some View {
        let r = full ? CGRect(x: 0, y: 0, width: 1920, height: 1080) : Stage.preview
        return ZStack {
            Color.black
            VideoSurface(player: player.player, aspect: player.aspect, controller: player)
            if !full { PlaybackStatus(big: false) }
        }
        .frame(width: r.width, height: r.height)
        .clipShape(RoundedRectangle(cornerRadius: full ? 0 : 34, style: .continuous))
        .shadow(color: .black.opacity(full ? 0 : 0.4), radius: 24, y: 12)
        .offset(x: r.minX, y: r.minY)
    }
}

/// Draws the right screen for each layer.
@MainActor
struct LayerView: View {
    let layer: any RemoteLayer

    var body: some View {
        if let m = layer as? MenuState { SideMenu(state: m) }
        else if let p = layer as? PanelState { PanelView(state: p) }
        else if let d = layer as? TitleState { TitleScreen(state: d) }
        else if let v = layer as? MoviePlayerState { MoviePlayerScreen(state: v) }
    }
}

/// With "Match Content" on in the Apple TV's own settings, full screen switches the TV to the channel's frame rate
/// (50 frames a second for European channels, say), so motion stays smooth.
@MainActor
enum DisplayMatch {
    static func update(_ player: PlayerController, on: Bool) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let window = scenes.flatMap({ $0.windows }).first(where: { $0.isKeyWindow }) else { return }
        let manager = window.avDisplayManager
        guard manager.isDisplayCriteriaMatchingEnabled else { return }
        guard on, player.engine == .av, let item = player.player.currentItem else {
            if !on, manager.preferredDisplayCriteria != nil { manager.preferredDisplayCriteria = nil }
            return
        }
        for t in item.tracks {
            guard let a = t.assetTrack, a.mediaType == .video, let any = a.formatDescriptions.first else { continue }
            let rate = a.nominalFrameRate > 0 ? a.nominalFrameRate : t.currentVideoFrameRate
            guard rate > 0 else { return }
            manager.preferredDisplayCriteria = AVDisplayCriteria(refreshRate: rate, formatDescription: any as! CMFormatDescription)
            return
        }
    }
}
