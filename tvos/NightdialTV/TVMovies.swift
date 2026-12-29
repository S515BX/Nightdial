import AVKit
import SwiftUI
import UIKit
#if canImport(TVVLCKit)
import TVVLCKit
#endif

/// Something to play from Movies & Series or Emby.
struct Movie {
    let url: URL
    let title: String
    let subtitle: String
    let start: Double
    let ext: String
    /// Emby: a version the server converts, for when the original won't play.
    var converted: (() async -> URL?)? = nil
    var onSave: (Double, Double) -> Void = { _, _ in }
    var onStop: (Double, Double, Bool) -> Void = { _, _, _ in }
}

/// MP4, MOV and HLS open in the Apple TV's own player (4K, HDR, Dolby Atmos, Siri). Other files, like MKV, and any the
/// Apple TV can't show open in the built-in VLC engine.
@MainActor
enum TVMovies {
    static func play(_ tv: TVModel, _ m: Movie) {
        if !PlayerController.hasVLC || ["mp4", "m4v", "mov", "m3u8"].contains(m.ext.lowercased()) { apple(tv, m, from: m.start) } else { vlc(tv, m, from: m.start) }
    }

    static func vlc(_ tv: TVModel, _ m: Movie, from start: Double) { tv.push(MoviePlayerState(tv, m, from: start)) }

    static func apple(_ tv: TVModel, _ m: Movie, from start: Double, last: Bool = false) {
        guard let top = VodPlayback.topController() else { return }
        let vc = VodPlayerController()
        vc.modalPresentationStyle = .fullScreen
        var at = start
        vc.onSave = { pos, dur in if pos > 0 { at = pos }; m.onSave(pos, dur) }
        vc.onStop = m.onStop
        let giveUp: () -> Void = { [weak vc] in
            vc?.onSave = nil
            vc?.onStop = nil
            let next: () -> Void = {
                if !last && PlayerController.hasVLC { vlc(tv, m, from: at) } else {
                    m.onStop(at, 0, false)
                    tv.app.showToast("This video couldn't be played. Try again in a moment.", seconds: 4)
                }
            }
            if let vc, vc.presentingViewController != nil { vc.dismiss(animated: false) { next() } } else { next() }
        }
        vc.onError = giveUp
        top.present(vc, animated: true) {
            vc.start(url: m.url, title: m.title, subtitle: m.subtitle, startAt: start)
            // sound without a picture (HEVC files Apple's player can't show): move to VLC
            Task { @MainActor [weak vc] in
                for _ in 0..<20 {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    guard let vc, let p = vc.player, let item = p.currentItem else { return }
                    if item.presentationSize != .zero { return }
                    if p.timeControlStatus == .playing, p.currentTime().seconds - start > 3 { giveUp(); return }
                }
            }
        }
    }
}

/// The VLC movie player: its picture, and controls like the live player's.
@MainActor
final class MoviePlayerState: ObservableObject, RemoteLayer {
    enum Control: Hashable { case back10, pause, ahead30, audio, subtitles, restart }

    let id = UUID()
    let tv: TVModel
    let movie: Movie
    let picture = VLCHolderView()
    @Published private(set) var loading = true
    @Published private(set) var paused = false
    @Published private(set) var controls = true
    @Published private(set) var onTimeline = true
    @Published private(set) var control = Control.pause
    @Published private(set) var target: Double?
    @Published private(set) var position: Double
    @Published private(set) var length: Double = 0
    @Published private(set) var audio: [(id: Int32, name: String)] = []
    @Published private(set) var subtitles: [(id: Int32, name: String)] = []

    #if canImport(TVVLCKit)
    private var backend: VLCBackend?
    #endif
    private var closed = false
    private var started = false
    private var hideTask: Task<Void, Never>?
    private var scrubTask: Task<Void, Never>?
    private var ticker: Task<Void, Never>?
    private var streak = 0
    private var lastStep = Date.distantPast
    private var savedAt = Date()

    init(_ tv: TVModel, _ movie: Movie, from start: Double) {
        self.tv = tv
        self.movie = movie
        position = start
        begin(at: start)
    }

    private func begin(at start: Double) {
        #if canImport(TVVLCKit)
        let b = VLCBackend()
        backend = b
        b.player.drawable = picture.drawable
        b.onState = { [weak self] s in self?.changed(s) }
        b.onTime = { [weak self] in self?.tick() }
        let media = VLCMedia(url: movie.url)
        media.addOption(":http-user-agent=\(Net.userAgent)")
        media.addOption(":network-caching=2500")
        if start > 5 { media.addOption(":start-time=\(Int(start))") }
        b.player.media = media
        b.player.play()
        UIApplication.shared.isIdleTimerDisabled = true
        ticker = Task { @MainActor [weak self] in
            // nothing after 30 seconds: give up on this file
            for _ in 0..<60 {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard let self, !Task.isCancelled else { return }
                if self.started { return }
            }
            self?.failed()
        }
        #endif
    }

    #if canImport(TVVLCKit)
    private func changed(_ s: VLCMediaPlayerState) {
        guard !closed else { return }
        switch s {
        case .playing:
            // VLC says "playing" many times over: only real changes count
            guard !started || loading || paused else { return }
            started = true; loading = false; paused = false; readTracks(); keepControls()
        case .paused: paused = true; controls = true
        case .error: failed()
        case .ended, .stopped: if started { finish(ended: length <= 0 || position > length * 0.9) }
        default: break
        }
    }

    private func readTracks() {
        guard let p = backend?.player else { return }
        let pairs = { (ids: [Any]?, names: [Any]?) -> [(id: Int32, name: String)] in
            zip((ids ?? []).compactMap { ($0 as? NSNumber)?.int32Value }, (names ?? []).compactMap { $0 as? String }).map { (id: $0.0, name: $0.1) }
        }
        audio = pairs(p.audioTrackIndexes, p.audioTrackNames).filter { $0.id >= 0 }
        subtitles = pairs(p.videoSubTitlesIndexes, p.videoSubTitlesNames)
    }
    #endif

    private func tick() {
        #if canImport(TVVLCKit)
        guard !closed, let p = backend?.player else { return }
        started = true
        if loading { loading = false; readTracks(); keepControls() }
        let t = Double(p.time.intValue) / 1000, l = Double(p.media?.length.intValue ?? 0) / 1000
        if abs(t - position) >= 0.5 { position = t }
        if l > 0, l != length { length = l; readTracks() }
        if Date().timeIntervalSince(savedAt) > 10 { savedAt = Date(); movie.onSave(position, length) }
        #endif
    }

    private func failed() {
        guard !closed else { return }
        stop()
        if let convert = movie.converted {
            let m = movie, tv = tv, at = position
            Task { @MainActor in
                if let u = await convert() {
                    TVMovies.apple(tv, Movie(url: u, title: m.title, subtitle: m.subtitle, start: at, ext: "m3u8", onSave: m.onSave, onStop: m.onStop), from: at, last: true)
                } else { tv.app.showToast("This video couldn't be played.", seconds: 4) }
            }
        } else {
            movie.onStop(position, length, false)
            tv.app.showToast("This video couldn't be played. Try again in a moment.", seconds: 4)
        }
    }

    private func finish(ended: Bool) {
        guard !closed else { return }
        if ended { movie.onSave(0, 0) } else { movie.onSave(position, length) }
        movie.onStop(ended ? length : position, length, ended)
        stop()
    }

    private func stop() {
        closed = true
        hideTask?.cancel()
        scrubTask?.cancel()
        ticker?.cancel()
        #if canImport(TVVLCKit)
        if let b = backend {
            backend = nil
            b.onState = nil
            b.onTime = nil
            b.player.delegate = nil
            // VLC's stop waits for its own threads: never on the main thread
            DispatchQueue.global(qos: .userInitiated).async { b.player.stop(); _ = b }
        }
        #endif
        UIApplication.shared.isIdleTimerDisabled = false
        tv.close(self)
    }

    func pause() { if !paused { togglePause() } }

    private func togglePause() {
        #if canImport(TVVLCKit)
        guard let p = backend?.player else { return }
        if paused { p.play() } else { p.pause() }
        paused.toggle()
        #endif
        showControls()
    }

    private func seek(to t: Double) {
        let at = max(0, length > 0 ? min(length - 3, t) : t)
        #if canImport(TVVLCKit)
        backend?.player.time = VLCTime(int: Int32(min(at * 1000, Double(Int32.max))))
        #endif
        position = at
    }

    // MARK: Remote

    var buttons: [Control] { [.back10, .pause, .ahead30] + (audio.count > 1 ? [.audio] : []) + (subtitles.count > 1 ? [.subtitles] : []) + [.restart] }

    private func showControls() {
        controls = true
        keepControls()
    }

    private func keepControls() {
        hideTask?.cancel()
        hideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled, let self, !self.paused, self.target == nil, !self.loading else { return }
            self.controls = false
            self.onTimeline = true
        }
    }

    func handle(_ e: RemoteEvent) -> Bool {
        if e.key == .back {
            if target != nil { scrubTask?.cancel(); target = nil } else if controls && !loading && !paused { controls = false; onTimeline = true } else { finish(ended: false) }
            return true
        }
        if e.key == .play { togglePause(); return true }
        let wasHidden = !controls
        showControls()
        switch e.key {
        case .left, .right:
            let d = e.key == .left ? -1 : 1
            if onTimeline || wasHidden { onTimeline = true; scrub(d) } else {
                control = buttons[clampStep(buttons.firstIndex(of: control) ?? 1, d, buttons.count)]
            }
        case .down: if !wasHidden, onTimeline { commit(); onTimeline = false; control = .pause }
        case .up: onTimeline = true
        case .select:
            if wasHidden || onTimeline { if target != nil { commit() } else { togglePause() } } else { press() }
        default: break
        }
        return true
    }

    private func press() {
        switch control {
        case .back10: seek(to: position - 10)
        case .ahead30: seek(to: position + 30)
        case .pause: togglePause()
        case .restart: seek(to: 0)
        case .audio:
            #if canImport(TVVLCKit)
            guard let p = backend?.player else { return }
            tv.push(TVPanels.choice(tv, "Audio", audio.map { (String($0.id), $0.name) }, { String(p.currentAudioTrackIndex) }) { p.currentAudioTrackIndex = Int32($0) ?? 0 })
            #endif
        case .subtitles:
            #if canImport(TVVLCKit)
            guard let p = backend?.player else { return }
            tv.push(TVPanels.choice(tv, "Subtitles", subtitles.map { (String($0.id), $0.id < 0 ? "Off" : $0.name) }, { String(p.currentVideoSubTitleIndex) }) { p.currentVideoSubTitleIndex = Int32($0) ?? -1 })
            #endif
        }
    }

    private static let steps: [Double] = [10, 10, 10, 15, 30, 30, 60, 60, 120, 120, 300]

    private func scrub(_ d: Int) {
        let now = Date()
        streak = now.timeIntervalSince(lastStep) < 0.45 ? streak + 1 : 0
        lastStep = now
        target = max(0, min(max(0, length - 3), (target ?? position) + Self.steps[min(streak, Self.steps.count - 1)] * Double(d)))
        scrubTask?.cancel()
        scrubTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 900_000_000)
            if !Task.isCancelled { self?.commit() }
        }
    }

    private func commit() {
        scrubTask?.cancel()
        guard let t = target else { return }
        target = nil
        seek(to: t)
    }
}

/// Hosts the view VLC draws into.
private struct PictureHost: UIViewRepresentable {
    let view: UIView
    func makeUIView(context: Context) -> UIView { view }
    func updateUIView(_ uiView: UIView, context: Context) {}
}

@MainActor
struct MoviePlayerScreen: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var state: MoviePlayerState

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black
            PictureHost(view: state.picture)
            if state.loading {
                ProgressView().controlSize(.extraLarge).tint(Theme.accent).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if state.controls { panel.transition(.opacity) }
        }
        .frame(width: 1920, height: 1080)
        .animation(.easeOut(duration: 0.18), value: state.controls)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("movie-player")
    }

    private var panel: some View {
        let at = state.target ?? state.position, part = state.length > 0 ? at / state.length : 0
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(state.movie.title).font(.cond(26, .semibold)).foregroundStyle(Theme.fg).lineLimit(1)
                Spacer()
                Text(Fmt.time(app.now, app.clock24)).font(.cond(22, .semibold)).foregroundStyle(Theme.fg).monospacedDigit()
            }
            if !state.movie.subtitle.isEmpty { Text(state.movie.subtitle).font(.ui(14)).foregroundStyle(Theme.fg2).lineLimit(1) }
            HStack(spacing: 24) {
                Text(Fmt.clock(at)).font(.ui(13.5)).foregroundStyle(Theme.fg).monospacedDigit().accessibilityIdentifier("movie-time")
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.18)).frame(height: 12)
                        Capsule().fill(Theme.accentGradient).frame(width: max(12, g.size.width * CGFloat(min(1, part))), height: 12)
                        Circle().fill(.white).frame(width: state.onTimeline ? 36 : 24, height: state.onTimeline ? 36 : 24)
                            .position(x: g.size.width * CGFloat(min(1, part)), y: g.size.height / 2)
                    }
                    .frame(height: g.size.height)
                }
                .frame(height: 36)
                Text(state.length > 0 ? "−" + Fmt.clock(state.length - at) : "").font(.ui(13.5)).foregroundStyle(Theme.fg2).monospacedDigit()
            }
            .padding(.vertical, 8)
            HStack(spacing: 14) {
                ForEach(state.buttons, id: \.self) { b in
                    let on = !state.onTimeline && state.control == b, t = label(b)
                    HStack(spacing: 10) {
                        if let i = t.0 { Image(systemName: i).font(.system(size: 21, weight: .semibold)) }
                        Text(t.1)
                    }
                    .font(.cond(14, .medium)).foregroundStyle(on ? Theme.hlInk : Theme.fg)
                    .padding(.horizontal, 26).frame(height: 60)
                    .background(Capsule().fill(on ? Theme.hl : Theme.cellHover))
                }
            }
        }
        .padding(34)
        .background(RoundedRectangle(cornerRadius: 32, style: .continuous).fill(Theme.panel.opacity(0.94)))
        .padding(.horizontal, 52)
        .padding(.bottom, 40)
    }

    private func label(_ c: MoviePlayerState.Control) -> (String?, String) {
        switch c {
        case .back10: return (nil, "−10 s")
        case .ahead30: return (nil, "+30 s")
        case .pause: return (state.paused ? "play.fill" : "pause.fill", state.paused ? "Play" : "Pause")
        case .audio: return ("speaker.wave.2", "Audio")
        case .subtitles: return ("captions.bubble", "Subtitles")
        case .restart: return ("arrow.counterclockwise", "Start over")
        }
    }
}
