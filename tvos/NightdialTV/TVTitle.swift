import SwiftUI

/// A movie or a show: cover, description and what you can do with it; for shows, seasons and episodes too.
@MainActor
final class TitleState: ObservableObject, RemoteLayer {
    enum Zone { case actions, seasons, episodes }
    enum Action: Hashable { case play, startOver, watched }

    let id = UUID()
    let tv: TVModel
    let item: VodItem
    @Published private(set) var details: VodDetails?
    @Published private(set) var series: SeriesDetails?
    @Published private(set) var loading = true
    @Published private(set) var error: String?
    @Published private(set) var zone = Zone.actions
    @Published private(set) var action = 0
    @Published private(set) var season = 0       // position in series.seasons
    @Published private(set) var episode = 0
    private var starting = false

    var vod: OnDemandModel { tv.app.vod }

    init(_ tv: TVModel, _ item: VodItem) {
        self.tv = tv
        self.item = item
        Task { await self.load() }
    }

    var info: VodDetails { series?.info ?? details ?? VodDetails() }
    var seasons: [Int] { series?.seasons ?? [] }
    var episodes: [Episode] { seasons.indices.contains(season) ? series?.episodes[seasons[season]] ?? [] : [] }

    /// Where a movie stopped: Emby's own record, or this Apple TV's.
    var movieResume: Double? {
        if vod.isEmby { let p = details?.position ?? item.position; return p > 15 ? p : nil }
        return vod.resumes[item.resumeKey]?.pos
    }

    func resume(_ e: Episode) -> ResumePoint? {
        vod.isEmby ? (e.position > 15 ? ResumePoint(pos: e.position, dur: e.runtime, at: 0, title: e.title) : nil) : vod.resumes[e.resumeKey]
    }

    /// The episode to continue: the last one you were watching, the next one, or the first.
    var nextEpisode: (episode: Episode, from: Double)? {
        guard let s = series else { return nil }
        let all = s.seasons.flatMap { s.episodes[$0] ?? [] }
        if vod.isEmby {
            let e = all.first { $0.id == s.nextEpisodeId } ?? all.first { !$0.played && $0.season != 0 } ?? all.first
            return e.map { ($0, $0.position > 15 ? $0.position : 0) }
        }
        if let last = vod.lastEpisode(of: item.id), let e = all.first(where: { $0.resumeKey == last.key }) { return (e, last.point.pos) }
        return all.first.map { ($0, 0) }
    }

    var actions: [Action] {
        if item.kind == .movies { return [.play] + (movieResume != nil ? [.startOver] : []) + (vod.isEmby ? [.watched] : []) }
        return nextEpisode == nil ? [] : [.play]
    }

    func title(_ a: Action) -> (icon: String, text: String) {
        switch a {
        case .play:
            if item.kind == .movies { return ("play.fill", movieResume.map { "Resume from \(Fmt.clock($0))" } ?? "Play") }
            guard let n = nextEpisode else { return ("play.fill", "Play") }
            let name = "S\(n.episode.season) E\(n.episode.number)"
            return ("play.fill", n.from > 0 ? "Resume \(name) · \(Fmt.clock(n.from))" : "Play \(name)")
        case .startOver: return ("arrow.counterclockwise", "Start over")
        case .watched: return (details?.played ?? item.played) ? ("eye.slash", "Mark unwatched") : ("checkmark", "Mark watched")
        }
    }

    func load(quiet: Bool = false) async {
        if !quiet { loading = true }
        if item.kind == .movies {
            details = await vod.movieDetails(item) ?? details
        } else {
            do {
                let s = try await vod.seriesDetails(item)
                series = s
                if !quiet {
                    let n = nextEpisode?.episode
                    season = s.seasons.firstIndex { $0 == n?.season } ?? 0
                    episode = max(0, episodes.firstIndex { $0.id == n?.id } ?? 0)
                }
            } catch { self.error = error.localizedDescription }
        }
        loading = false
        action = max(0, min(action, actions.count - 1))
    }

    func handle(_ e: RemoteEvent) -> Bool {
        switch e.key {
        case .back:
            tv.close(self)
            return true
        case .play:
            if zone == .episodes, episodes.indices.contains(episode) { play(episodes[episode]) } else { run(.play) }
            return true
        default: break
        }
        switch zone {
        case .actions:
            switch e.key {
            case .left: action = clampStep(action, -1, actions.count)
            case .right: action = clampStep(action, 1, actions.count)
            case .down: if !seasons.isEmpty { zone = seasons.count > 1 ? .seasons : .episodes }
            case .select: if actions.indices.contains(action) { run(actions[action]) }
            default: break
            }
        case .seasons:
            switch e.key {
            case .left, .right:
                let s = clampStep(season, e.key == .left ? -1 : 1, seasons.count)
                if s != season { season = s; episode = 0 }
            case .up: zone = .actions
            case .down, .select: if !episodes.isEmpty { zone = .episodes }
            default: break
            }
        case .episodes:
            switch e.key {
            case .up: if episode == 0 { zone = seasons.count > 1 ? .seasons : .actions } else { episode -= 1 }
            case .down: episode = clampStep(episode, 1, episodes.count)
            case .pageUp: episode = clampStep(episode, -4, episodes.count)
            case .pageDown: episode = clampStep(episode, 4, episodes.count)
            case .select: if episodes.indices.contains(episode) { play(episodes[episode]) }
            default: break
            }
        }
        return true
    }

    private func run(_ a: Action) {
        switch a {
        case .play:
            if item.kind == .movies { playMovie(from: movieResume ?? 0) } else if let n = nextEpisode { play(n.episode, from: n.from) }
        case .startOver: playMovie(from: 0)
        case .watched:
            let seen = details?.played ?? item.played
            Task { @MainActor in
                let ok = await vod.embySetPlayed(item.id, kind: .movies, played: !seen)
                tv.app.showToast(ok ? (seen ? "Marked as unwatched" : "Marked as watched") : "Emby didn't save that. Try again.", seconds: 2)
                await load(quiet: true)
            }
        }
    }

    // MARK: Playing

    private func playMovie(from start: Double) {
        guard !starting else { return }
        if let emby = vod.emby { playEmby(emby, item.id, title: item.name, subtitle: facts, details: details, from: start); return }
        guard let url = vod.movieURL(item, ext: details?.ext) else { return }
        let key = item.resumeKey, name = item.name, store = vod
        TVMovies.play(tv, Movie(url: url, title: name, subtitle: facts, start: start, ext: details?.ext.nonEmpty ?? item.ext,
                                onSave: { store.saveResume(key, pos: $0, dur: $1, title: name, series: nil) }))
    }

    private func play(_ e: Episode, from: Double? = nil) {
        guard !starting else { return }
        let start = from ?? resume(e)?.pos ?? 0, name = "\(item.name) · S\(e.season) E\(e.number)"
        if let emby = vod.emby { playEmby(emby, e.id, title: name, subtitle: e.title, details: nil, from: start); return }
        guard let url = vod.episodeURL(e) else { return }
        let key = e.resumeKey, show = item.id, store = vod
        TVMovies.play(tv, Movie(url: url, title: name, subtitle: e.title, start: start, ext: vod.isDemo ? "m3u8" : e.ext,
                                onSave: { store.saveResume(key, pos: $0, dur: $1, title: name, series: show) }))
    }

    /// Emby: the original file, in whichever player can show it; what you watch is reported back to the server.
    private func playEmby(_ emby: EmbyClient, _ id: String, title: String, subtitle: String, details: VodDetails?, from start: Double) {
        starting = true
        let store = vod, item = item, tv = tv
        Task { @MainActor in
            defer { starting = false }
            guard var pb = await emby.playback(id, details: details, original: PlayerController.hasVLC) else {
                tv.app.showToast("Couldn't start this on your Emby server. Try again.", seconds: 4)
                return
            }
            Task { await emby.report("start", pb, itemId: id, position: start) }
            let converted: (() async -> URL?)? = pb.method == "Transcode" ? nil : {
                guard let c = await emby.playback(id, details: details.map { var d = $0; d.ext = "mkv"; return d } ?? VodDetails(ext: "mkv", mediaSourceId: pb.mediaSourceId)) else { return nil }
                pb = c
                return c.url
            }
            TVMovies.play(tv, Movie(url: pb.url, title: title, subtitle: subtitle, start: start, ext: pb.forApple ? "mp4" : "mkv", converted: converted,
                                    onSave: { pos, dur in
                                        guard pos > 0 || dur > 0 else { return }
                                        let now = pb
                                        Task { await emby.report("progress", now, itemId: id, position: pos) }
                                    },
                                    onStop: { pos, dur, finished in
                                        let now = pb
                                        Task { @MainActor in
                                            await emby.report("stop", now, itemId: id, position: finished ? max(pos, dur) : pos)
                                            store.embyNote(item.id, kind: item.kind, position: finished ? 0 : pos, runtime: item.kind == .movies ? dur : 0, finished: finished && item.kind == .movies)
                                        }
                                    }))
        }
    }

    var facts: String {
        let i = info, rating = i.rating > 0 ? i.rating : item.rating
        var p = [i.year.nonEmpty ?? item.year, i.duration, i.official]
        if rating > 0 { p.append("★ " + String(format: "%.1f", rating)) }
        p.append(i.genre.nonEmpty ?? item.genre)
        if let s = series { p.append(s.seasons.count == 1 ? "1 season" : "\(s.seasons.count) seasons") }
        return p.filter { !$0.isEmpty }.joined(separator: "  ·  ")
    }
}

@MainActor
struct TitleScreen: View {
    @EnvironmentObject var vod: OnDemandModel
    @ObservedObject var state: TitleState

    var body: some View {
        let i = state.info, item = state.item, show = item.kind == .series
        ZStack(alignment: .topLeading) {
            Theme.bg
            if let b = i.backdrop {
                WebPicture(url: b, side: 1920).frame(width: 1920, height: 1080).opacity(0.5)
                LinearGradient(colors: [Theme.bg, Theme.bg.opacity(0.75), Theme.bg.opacity(0.25)], startPoint: .leading, endPoint: .trailing)
                LinearGradient(colors: [.clear, Theme.bg.opacity(0.9)], startPoint: .center, endPoint: .bottom)
            } else {
                RadialGradient(colors: [Color(hue: item.hue / 360, saturation: 0.5, brightness: 0.35), .clear], center: .topLeading, startRadius: 0, endRadius: 1300).opacity(0.7)
            }
            HStack(alignment: .top, spacing: 60) {
                TVPoster(name: item.name, url: i.poster ?? item.poster, hue: item.hue, size: CGSize(width: show ? 300 : 420, height: show ? 450 : 630), radius: 26)
                    .shadow(color: .black.opacity(0.5), radius: 34, y: 18)
                VStack(alignment: .leading, spacing: 18) {
                    Text(item.name).font(.cond(show ? 34 : 40, .semibold)).foregroundStyle(Theme.fg).lineLimit(2).minimumScaleFactor(0.7)
                    Text(state.facts).font(.ui(15.5)).foregroundStyle(Theme.fg2).lineLimit(1)
                    if !i.tagline.isEmpty && !show { Text(i.tagline).font(.ui(16)).italic().foregroundStyle(Theme.fg2).lineLimit(2) }
                    let plot = i.plot.nonEmpty ?? item.plot
                    if !plot.isEmpty { Text(plot).font(.ui(16)).foregroundStyle(Theme.fg.opacity(0.88)).lineLimit(show ? 3 : 7).lineSpacing(4) }
                    if !show {
                        if !i.cast.isEmpty { credit("Cast", i.cast) }
                        if !i.director.isEmpty { credit("Director", i.director) }
                    }
                    actions.padding(.top, 10)
                    if show { episodes }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .padding(.horizontal, 110)
            .padding(.top, show ? 84 : 200)
        }
        .frame(width: 1920, height: 1080, alignment: .topLeading)
        .clipped()
        .task(id: vod.embyRevision) { if !state.loading { await state.load(quiet: true) } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("title-screen")
    }

    private func credit(_ t: String, _ v: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 20) {
            Text(t).font(.ui(14, .semibold)).foregroundStyle(Theme.fg3).frame(width: 120, alignment: .leading)
            Text(v).font(.ui(14.5)).foregroundStyle(Theme.fg2).lineLimit(2)
        }
    }

    @ViewBuilder private var actions: some View {
        if state.actions.isEmpty {
            if state.loading {
                HStack(spacing: 20) { ProgressView().tint(Theme.accent); Text("Loading…").font(.ui(15)).foregroundStyle(Theme.fg2) }.frame(height: 76)
            } else {
                Text(state.error ?? "No episodes are available.").font(.ui(15)).foregroundStyle(Theme.fg2).frame(height: 76)
            }
        } else {
            HStack(spacing: 22) {
                ForEach(Array(state.actions.enumerated()), id: \.element) { k, a in
                    let on = state.zone == .actions && state.action == k, t = state.title(a), main = a == .play
                    HStack(spacing: 14) {
                        Image(systemName: t.icon).font(.system(size: 25, weight: .semibold))
                        Text(t.text).font(.cond(16.5, .semibold)).monospacedDigit()
                    }
                    .foregroundStyle(main ? Theme.accentInk : on ? Theme.hlInk : Theme.fg)
                    .padding(.horizontal, 38).frame(height: 76)
                    .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(main ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(on ? Theme.hl : Theme.cellHover)))
                    .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).stroke(on && main ? Theme.hl : .clear, lineWidth: 5).padding(-9))
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }

    @ViewBuilder private var episodes: some View {
        if !state.seasons.isEmpty {
            let name = { (n: Int) in n == 0 && vod.isEmby ? "Specials" : "Season \(n)" }
            VStack(alignment: .leading, spacing: 18) {
                if state.seasons.count > 1 {
                    // a window of seasons around the chosen one
                    let a = max(0, min(state.season - 3, state.seasons.count - 8)), b = min(state.seasons.count - 1, a + 7)
                    HStack(spacing: 12) {
                        ForEach(a...b, id: \.self) { k in
                            let on = state.season == k, focus = on && state.zone == .seasons
                            Text(name(state.seasons[k])).font(.cond(14, .semibold)).lineLimit(1)
                                .foregroundStyle(focus ? Theme.hlInk : on ? Theme.accent : Theme.fg2)
                                .padding(.horizontal, 26).frame(height: 60)
                                .background(Capsule().fill(focus ? Theme.hl : on ? Theme.accentSoft : Theme.cell.opacity(0.8)))
                        }
                    }
                } else {
                    Text(name(state.seasons[0])).font(.cond(18, .semibold)).foregroundStyle(Theme.fg)
                }
                RemoteList(layout: RowLayout(count: state.episodes.count, height: 158), selected: state.episode) { k in
                    if state.episodes.indices.contains(k) { row(state.episodes[k], state.zone == .episodes && state.episode == k) }
                }
                .frame(height: state.seasons.count > 1 ? 470 : 490)
                .id(state.season)
            }
            .padding(.top, 14)
        }
    }

    private func row(_ e: Episode, _ on: Bool) -> some View {
        let r = state.resume(e)
        return HStack(alignment: .center, spacing: 24) {
            TVPoster(name: "E\(e.number)", url: e.image, hue: state.item.hue + Double(e.number * 9), size: CGSize(width: 224, height: 126), radius: 16)
                .overlay(alignment: .bottom) { if let r, r.fraction > 0.01 { TVProgress(value: r.fraction, height: 6).padding(10) } }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 12) {
                    Text("\(e.number). \(e.title)").font(.cond(16, .semibold)).lineLimit(1)
                    if e.played { Image(systemName: "checkmark.circle.fill").font(.system(size: 24)).foregroundStyle(on ? Theme.hlInk : Theme.accent) }
                }
                let sub = [e.duration, r.map { "\(Fmt.clock($0.pos)) watched" } ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
                if !sub.isEmpty { Text(sub).font(.ui(13)).opacity(0.7) }
                if !e.plot.isEmpty { Text(e.plot).font(.ui(13)).lineLimit(2).opacity(0.8) }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(on ? Theme.hlInk : Theme.fg)
        .padding(12)
        .frame(height: 150)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(on ? Theme.hl : Theme.cell.opacity(0.55)))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
