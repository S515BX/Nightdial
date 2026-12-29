import AVKit
import SwiftUI
import UIKit

// MARK: - Player

/// Apple's own full-screen player for movies and episodes: scrubbing, pause, skip, AirPlay and audio/subtitle menus.
@MainActor
enum VodPlayback {
    static func present(url: URL, title: String, subtitle: String, start: Double, ext: String,
                        onSave: @escaping (Double, Double) -> Void, onError: @escaping (String) -> Void,
                        onStop: ((Double, Double, Bool) -> Void)? = nil) {
        guard let top = topController() else { return }
        let vc = VodPlayerController()
        vc.modalPresentationStyle = .fullScreen
        vc.onSave = onSave
        vc.onStop = onStop
        vc.onError = { [weak vc] in
            vc?.dismiss(animated: true)
            let e = ext.lowercased()
            onError(["mkv", "avi", "wmv", "flv"].contains(e)
                    ? "This video is a .\(e) file, which iPhone and iPad can't play. Try it on Fire TV or in the browser."
                    : "This video couldn't be played. Try again in a moment.")
        }
        top.present(vc, animated: true) {
            vc.start(url: url, title: title, subtitle: subtitle, startAt: start)
        }
    }

    static func topController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap { $0.windows }.first { $0.isKeyWindow } ?? scenes.first?.windows.first
        var vc = window?.rootViewController
        while let p = vc?.presentedViewController, !p.isBeingDismissed { vc = p }
        return vc
    }
}

final class VodPlayerController: AVPlayerViewController {
    var onSave: ((Double, Double) -> Void)?
    var onError: (() -> Void)?
    /// Where playback ended (position, length, played to the end), once.
    var onStop: ((Double, Double, Bool) -> Void)?
    private var stopSent = false
    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    private var finished = false

    override func viewDidLoad() {
        super.viewDidLoad()
        allowsPictureInPicturePlayback = false
        view.backgroundColor = .black
    }

    func start(url: URL, title: String, subtitle: String, startAt: Double) {
        let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": ["User-Agent": Net.userAgent]])
        let item = AVPlayerItem(asset: asset)
        item.externalMetadata = [Self.meta(.commonIdentifierTitle, title), Self.meta(.iTunesMetadataTrackSubTitle, subtitle)]
        let p = AVPlayer(playerItem: item)
        p.allowsExternalPlayback = true
        player = p
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] observed, _ in
            let failed = observed.status == .failed
            Task { @MainActor [weak self] in if failed { self?.fail() } }
        }
        timeObserver = p.addPeriodicTimeObserver(forInterval: CMTime(seconds: 10, preferredTimescale: 1), queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.report() }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.reachedEnd() }
        }
        if startAt > 5 { p.seek(to: CMTime(seconds: startAt, preferredTimescale: 600)) }
        p.play()
    }

    private static func meta(_ id: AVMetadataIdentifier, _ value: String) -> AVMetadataItem {
        let m = AVMutableMetadataItem()
        m.identifier = id
        m.value = value as NSString
        m.extendedLanguageTag = "und"
        return m
    }

    private func report() {
        guard !finished, let p = player, let item = p.currentItem, item.status == .readyToPlay else { return }
        let pos = p.currentTime().seconds
        let dur = item.duration.seconds
        if pos.isFinite { onSave?(pos, dur.isFinite ? dur : 0) }
    }

    private func reachedEnd() {
        guard !finished else { return }
        finished = true
        onSave?(0, 0)          // finished: forget the position
        if !stopSent, let item = player?.currentItem {
            stopSent = true
            let d = item.duration.seconds
            onStop?(d.isFinite ? d : 0, d.isFinite ? d : 0, true)
        }
        dismiss(animated: true)
    }

    private func fail() {
        guard !finished else { return }
        finished = true
        onError?()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard isBeingDismissed || presentingViewController == nil else { return }
        report()
        if !stopSent, let p = player, let item = p.currentItem {
            stopSent = true
            let pos = p.currentTime().seconds, d = item.duration.seconds
            onStop?(pos.isFinite ? pos : 0, d.isFinite ? d : 0, false)
        }
        finished = true
        player?.pause()
        if let timeObserver { player?.removeTimeObserver(timeObserver) }
        timeObserver = nil
        statusObservation?.invalidate()
        statusObservation = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        player?.replaceCurrentItem(with: nil)
    }
}
