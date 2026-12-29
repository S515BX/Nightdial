import AVKit
import SwiftUI
import UIKit

// MARK: - Browse screen

@MainActor
struct OnDemandView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var vod: OnDemandModel
    /// Emby playlists: the library is the app's main screen instead of a screen over the guide.
    let embedded: Bool
    @State private var selected: VodItem?
    @FocusState private var searchFocused: Bool

    init(embedded: Bool = false) { self.embedded = embedded }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 700
            let sc = Look.shared.sizeScale
            ZStack {
                RoomBackground()
                VStack(spacing: 12) {
                    header(wide: wide)
                    if wide {
                        HStack(alignment: .top, spacing: 16) {
                            sidebar.frame(width: 220 * sc)
                            content(width: geo.size.width - 220 * sc - 48)
                        }
                    } else {
                        chipRow
                        content(width: geo.size.width - 24)
                    }
                }
                .padding(.horizontal, wide ? 16 : 12)
                .padding(.top, 8)
            }
        }
        .foregroundStyle(Theme.fg)
        .overlay(alignment: .bottom) { if !embedded { ToastOverlay() } }
        .sheet(item: $selected) { item in
            VodDetailView(item: item)
                .environmentObject(model)
                .environmentObject(vod)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
        }
        .onAppear {
            vod.ensureLoaded(vod.kind)
            if let d = UserDefaults.standard.string(forKey: "nightdial.debug.vod"), d == "details" || d == "series" {
                if d == "series" { vod.kind = .series; vod.ensureLoaded(.series) }
                Task {
                    try? await Task.sleep(nanoseconds: 800_000_000)
                    selected = vod.visible(vod.kind).first
                }
            }
        }
        .onChange(of: vod.kind) { k in vod.ensureLoaded(k) }
    }

    private func header(wide: Bool) -> some View {
        HStack(spacing: 12) {
            if embedded {
                Menu {
                    Button { model.sheet = .playlists } label: { Label("Playlists", systemImage: "list.bullet.rectangle") }
                    Button { model.sheet = .settings } label: { Label("Settings", systemImage: "gearshape") }
                    Button { model.sheet = .themes } label: { Label("Themes & look", systemImage: "paintpalette") }
                } label: {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Theme.cell))
                }
                .accessibilityLabel("Menu")
            } else {
                Button { model.closeOnDemand() } label: {
                    Label("Guide", systemImage: "chevron.left")
                        .font(.ui(14.5, .semibold))
                        .padding(.horizontal, 14)
                        .frame(height: 40)
                        .background(Capsule().fill(Theme.cell))
                }
                .buttonStyle(.plain)
            }
            if wide {
                Text(embedded ? (model.provider?.name ?? "Library") : "Movies & Series").font(.cond(24, .semibold)).lineLimit(1)
            }
            if vod.kinds.count > 1 {
                Picker("Type", selection: $vod.kind) {
                    ForEach(vod.kinds, id: \.self) { k in Text(vod.title(k)).tag(k) }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 240)
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.fg3)
                TextField("", text: $vod.query, prompt: Text("Search \(vod.title(vod.kind).lowercased())").foregroundColor(Theme.fg3))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($searchFocused)
                    .submitLabel(.search)
                if !vod.query.isEmpty {
                    Button { vod.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.fg3) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear search")
                }
            }
            .font(.ui(15))
            .padding(.horizontal, 14)
            .frame(height: 40)
            .frame(maxWidth: wide ? 300 : 190)
            .background(Capsule().fill(Theme.cell))
        }
    }

    private var sidebar: some View {
        let k = vod.kind
        let current = vod.query.isEmpty ? vod.category(k) : ""
        return ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(vod.chips(k)) { c in
                    Button { vod.query = ""; vod.setCategory(c.id, for: k) } label: {
                        HStack(spacing: 10) {
                            if c.id == "continue" { Image(systemName: "play.circle").font(.system(size: 14, weight: .semibold)) }
                            if c.id == "nextup" { Image(systemName: "forward.end.circle").font(.system(size: 14, weight: .semibold)) }
                            Text(c.name).font(.ui(14, .medium)).lineLimit(2).multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .foregroundStyle(current == c.id ? Theme.hlInk : Theme.fg2)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(current == c.id ? Theme.hl : Color.clear))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(8)
        }
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.panel))
    }

    private var chipRow: some View {
        let k = vod.kind
        let current = vod.query.isEmpty ? vod.category(k) : ""
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(vod.chips(k)) { c in
                    Button { vod.query = ""; vod.setCategory(c.id, for: k) } label: {
                        Text(c.name)
                            .font(.ui(13.5, .medium))
                            .lineLimit(1)
                            .padding(.horizontal, 14)
                            .frame(height: 34)
                            .foregroundStyle(current == c.id ? Theme.hlInk : Theme.fg2)
                            .background(Capsule().fill(current == c.id ? Theme.hl : Theme.cell))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private func content(width: CGFloat) -> some View {
        let k = vod.kind
        if let message = vod.errors[k] {
            centered {
                Text("Couldn't load \(vod.title(k).lowercased())").font(.cond(20, .semibold))
                Text(message).font(.ui(14)).foregroundStyle(Theme.fg2).multilineTextAlignment(.center)
                Button("Try again") { vod.retry(k) }.buttonStyle(.borderedProminent).tint(Theme.accent)
            }
        } else if vod.items[k] == nil {
            centered {
                ProgressView().tint(Theme.accent).scaleEffect(1.3)
                Text("Loading \(vod.title(k).lowercased())…").font(.ui(15)).foregroundStyle(Theme.fg2)
            }
        } else {
            let list = vod.visible(k)
            if list.isEmpty {
                centered {
                    Image(systemName: "film").font(.system(size: 30)).foregroundStyle(Theme.fg3)
                    Text(vod.query.isEmpty ? "Nothing in this category." : "Nothing matches \u{201C}\(vod.query)\u{201D}.")
                        .font(.ui(15)).foregroundStyle(Theme.fg2)
                }
            } else {
                let sc = Look.shared.sizeScale
                let minW = (width < 500 ? 104 : 138) * sc
                GeometryReader { area in
                    ScrollView {
                        LazyVGrid(columns: posterColumns(minW: minW, area: area), alignment: .leading, spacing: 18) {
                            ForEach(list) { item in
                                Button { searchFocused = false; selected = item } label: {
                                    PosterCard(item: item, progress: progress(item))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .frame(width: area.size.width, alignment: .leading)
                        .padding(.vertical, 6)
                        .padding(.bottom, 20)
                    }
                    .scrollDismissesKeyboard(.immediately)
                }
                .id(k.rawValue + "|" + vod.category(k))
            }
        }
    }

    /// Poster columns. On iPhone Duo's inner display held wide, the fold falls in the gap between two columns, so no
    /// cover is folded in half.
    private func posterColumns(minW: CGFloat, area: GeometryProxy) -> [GridItem] {
        let gap: CGFloat = 14
        let adaptive = [GridItem(.adaptive(minimum: minW, maximum: minW * 1.45), spacing: gap, alignment: .top)]
        guard let f = area.fold, f.isVertical else { return adaptive }
        let leftW = f.rect.minX - 4, rightStart = f.rect.maxX + 4, rightW = area.size.width - rightStart
        guard leftW >= minW, rightW >= minW else { return adaptive }
        let ideal = minW * 1.15
        let kL = max(1, Int((leftW + gap) / (ideal + gap))), kR = max(1, Int((rightW + gap) / (ideal + gap)))
        let wL = (leftW - CGFloat(kL - 1) * gap) / CGFloat(kL), wR = (rightW - CGFloat(kR - 1) * gap) / CGFloat(kR)
        let w = floor(min(wL, wR))
        let foldGap = rightStart - (CGFloat(kL) * w + CGFloat(kL - 1) * gap)
        return (0..<kL).map { i in GridItem(.fixed(w), spacing: i == kL - 1 ? foldGap : gap, alignment: .top) }
            + (0..<kR).map { _ in GridItem(.fixed(w), spacing: gap, alignment: .top) }
    }

    private func centered<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        VStack(spacing: 12) { c() }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func progress(_ item: VodItem) -> Double { vod.progress(item) }
}

struct PosterCard: View {
    let item: VodItem
    let progress: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.clear
                .aspectRatio(2 / 3, contentMode: .fit)
                .overlay { PosterArt(name: item.name, url: item.poster, hue: item.hue) }
                .overlay(alignment: .bottom) {
                    if progress > 0.01 {
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Rectangle().fill(Color.black.opacity(0.55))
                                Rectangle().fill(Theme.accentGradient).frame(width: g.size.width * CGFloat(progress))
                            }
                        }
                        .frame(height: 5)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if item.played {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .heavy))
                            .foregroundStyle(Theme.accentInk)
                            .frame(width: 22, height: 22)
                            .background(Circle().fill(Theme.accent))
                            .padding(6)
                            .accessibilityLabel("Watched")
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .shadow(color: .black.opacity(0.3), radius: 8, y: 5)
            Text(item.name).font(.cond(13.5, .semibold)).foregroundStyle(Theme.fg).lineLimit(2)
            if !meta.isEmpty {
                Text(meta).font(.ui(11.5)).foregroundStyle(Theme.fg3).lineLimit(1)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([item.name, meta].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
    }

    private var meta: String {
        [item.rating > 0 ? "★ " + String(format: "%.1f", item.rating) : "", item.year].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

// MARK: - Details

@MainActor
struct VodDetailView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var vod: OnDemandModel
    @Environment(\.dismiss) private var dismiss
    let item: VodItem

    @State private var details: VodDetails?
    @State private var series: SeriesDetails?
    @State private var season = 1
    @State private var loading = true
    @State private var error: String?

    var body: some View {
        let info = series?.info ?? details ?? VodDetails()
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                hero(info)
                VStack(alignment: .leading, spacing: 14) {
                    actions
                    if !info.tagline.isEmpty {
                        Text(info.tagline).font(.ui(15).italic()).foregroundStyle(Theme.fg2)
                    }
                    let plot = info.plot.nonEmpty ?? item.plot
                    if !plot.isEmpty {
                        Text(plot).font(.ui(15)).foregroundStyle(Theme.fg2).fixedSize(horizontal: false, vertical: true)
                    }
                    if !info.cast.isEmpty { credit("Cast", info.cast) }
                    if !info.director.isEmpty { credit("Director", info.director) }
                    if item.kind == .series { episodesSection }
                    if let error {
                        Text(error).font(.ui(14)).foregroundStyle(Color(uiColor: UIColor(hex: 0xFFC0BA)))
                    }
                }
                .padding(.horizontal, 20)
            }
            .padding(.bottom, 30)
        }
        .background(Theme.menu.ignoresSafeArea())
        .foregroundStyle(Theme.fg)
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Color.black.opacity(0.5)))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .padding(14)
            .accessibilityLabel("Close")
        }
        .overlay(alignment: .bottom) { ToastOverlay() }
        .task { await load() }
        .onChange(of: vod.embyRevision) { _ in Task { await load(quiet: true) } }
    }

    private func hero(_ info: VodDetails) -> some View {
        ZStack(alignment: .bottomLeading) {
            // Overlay, so a wide backdrop image can't make the sheet wider than the screen.
            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: 230)
                .overlay {
                    ZStack {
                        PosterArt(name: item.name, url: info.backdrop ?? info.poster ?? item.poster, hue: item.hue, showTitle: false)
                            .blur(radius: info.backdrop == nil ? 18 : 0)
                        LinearGradient(colors: [Theme.menu.opacity(0.1), Theme.menu], startPoint: .top, endPoint: .bottom)
                    }
                }
                .clipped()
            HStack(alignment: .bottom, spacing: 16) {
                Color.clear
                    .frame(width: 104, height: 156)
                    .overlay { PosterArt(name: item.name, url: info.poster ?? item.poster, hue: item.hue) }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .shadow(color: .black.opacity(0.45), radius: 14, y: 8)
                VStack(alignment: .leading, spacing: 8) {
                    Text(item.kind == .movies ? "MOVIE" : "SERIES")
                        .font(.cond(11, .semibold)).tracking(1)
                        .foregroundStyle(Theme.accent)
                    Text(item.name).font(.cond(26, .semibold)).lineLimit(3)
                    Text(metaLine(info)).font(.ui(13.5)).foregroundStyle(Theme.fg2).lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
            .offset(y: 40)
        }
        .padding(.bottom, 40)
    }

    private func metaLine(_ info: VodDetails) -> String {
        let rating: Double = info.rating > 0 ? info.rating : item.rating
        var parts: [String] = []
        parts.append(info.year.nonEmpty ?? item.year)
        parts.append(info.duration)
        parts.append(info.official)
        if rating > 0 { parts.append("★ " + String(format: "%.1f", rating)) }
        parts.append(info.genre.nonEmpty ?? item.genre)
        if let s = series { parts.append(s.seasons.count == 1 ? "1 season" : "\(s.seasons.count) seasons") }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func credit(_ title: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title).font(.ui(13, .semibold)).foregroundStyle(Theme.fg3).frame(width: 64, alignment: .leading)
            Text(text).font(.ui(13.5)).foregroundStyle(Theme.fg2).lineLimit(3)
        }
    }

    /// Where a movie stopped: Emby's own record, or this device's.
    private var movieResume: Double? {
        if vod.isEmby { let p = details?.position ?? item.position; return p > 15 ? p : nil }
        return vod.resumes[item.resumeKey]?.pos
    }

    @ViewBuilder private var actions: some View {
        if item.kind == .movies {
            let r = movieResume
            HStack(spacing: 10) {
                Button { playMovie(from: r ?? 0) } label: {
                    Label(r != nil ? "Resume from \(Fmt.clock(r ?? 0))" : "Play", systemImage: "play.fill").primaryButton()
                }
                if r != nil {
                    Button { playMovie(from: 0) } label: {
                        Label("Start over", systemImage: "arrow.counterclockwise").secondaryButton()
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(loading && details == nil && !vod.isDemo)
            if vod.isEmby {
                let seen = details?.played ?? item.played
                Button {
                    Task {
                        let ok = await vod.embySetPlayed(item.id, kind: .movies, played: !seen)
                        model.showToast(ok ? (seen ? "Marked as unwatched" : "Marked as watched") : "Emby didn't save that. Try again.", seconds: 2)
                    }
                } label: {
                    Label(seen ? "Mark unwatched" : "Mark watched", systemImage: seen ? "eye.slash" : "checkmark").secondaryButton()
                }
                .buttonStyle(.plain)
            }
        } else if let s = series {
            if let first = nextEpisode(s) {
                Button { play(first.episode, from: first.from) } label: {
                    Label(first.from > 0 ? "Resume S\(first.episode.season) E\(first.episode.number) · \(Fmt.clock(first.from))"
                                         : "Play S\(first.episode.season) E\(first.episode.number)",
                          systemImage: "play.fill").primaryButton()
                }
                .buttonStyle(.plain)
            }
        } else if loading {
            HStack(spacing: 10) {
                ProgressView().tint(Theme.accent)
                Text("Loading episodes…").font(.ui(14)).foregroundStyle(Theme.fg2)
            }
        }
    }

    @ViewBuilder private var episodesSection: some View {
        if let s = series, !s.seasons.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                if s.seasons.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(s.seasons, id: \.self) { n in
                                Button { season = n } label: {
                                    Text(n == 0 && vod.isEmby ? "Specials" : "Season \(n)")
                                        .font(.ui(13.5, .semibold))
                                        .padding(.horizontal, 14)
                                        .frame(height: 34)
                                        .foregroundStyle(season == n ? Theme.hlInk : Theme.fg2)
                                        .background(Capsule().fill(season == n ? Theme.hl : Theme.cell))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                } else {
                    Text(s.seasons[0] == 0 && vod.isEmby ? "Specials" : "Season \(s.seasons[0])").font(.cond(18, .semibold))
                }
                ForEach(s.episodes[season] ?? []) { e in episodeRow(e) }
            }
            .padding(.top, 6)
        } else if series != nil {
            Text("No episodes are available for this series.").font(.ui(14)).foregroundStyle(Theme.fg3)
        }
    }

    private func episodeRow(_ e: Episode) -> some View {
        let r: ResumePoint? = vod.isEmby ? (e.position > 15 ? ResumePoint(pos: e.position, dur: e.runtime, at: 0, title: e.title) : nil) : vod.resumes[e.resumeKey]
        return Button { play(e, from: r?.pos ?? 0) } label: {
            HStack(alignment: .top, spacing: 12) {
                Color.clear
                    .frame(width: 124, height: 70)
                    .overlay { PosterArt(name: "E\(e.number)", url: e.image, hue: item.hue + Double(e.number * 9)) }
                    .overlay {
                        Image(systemName: "play.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(Color.black.opacity(0.45)))
                    }
                    .overlay(alignment: .bottom) {
                        if let r, r.fraction > 0.01 {
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Rectangle().fill(Color.black.opacity(0.55))
                                    Rectangle().fill(Theme.accentGradient).frame(width: g.size.width * CGFloat(r.fraction))
                                }
                            }
                            .frame(height: 4)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("\(e.number). \(e.title)").font(.cond(14.5, .semibold)).lineLimit(2).multilineTextAlignment(.leading)
                        if e.played {
                            Image(systemName: "checkmark.circle.fill").font(.system(size: 13)).foregroundStyle(Theme.accent).accessibilityLabel("Watched")
                        }
                    }
                    let sub = [e.duration, r.map { "\(Fmt.clock($0.pos)) watched" } ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
                    if !sub.isEmpty { Text(sub).font(.ui(12)).foregroundStyle(Theme.fg3) }
                    if !e.plot.isEmpty {
                        Text(e.plot).font(.ui(12.5)).foregroundStyle(Theme.fg2).lineLimit(2).multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.cell.opacity(0.6)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// The episode to continue: the last one you were watching, or the first.
    private func nextEpisode(_ s: SeriesDetails) -> (episode: Episode, from: Double)? {
        let all = s.seasons.flatMap { s.episodes[$0] ?? [] }
        if vod.isEmby {
            if let id = s.nextEpisodeId, let e = all.first(where: { $0.id == id }) { return (episode: e, from: e.position > 15 ? e.position : 0) }
            if let e = all.first(where: { !$0.played && $0.season != 0 }) ?? all.first { return (episode: e, from: e.position > 15 ? e.position : 0) }
            return nil
        }
        if let last = vod.lastEpisode(of: item.id), let e = all.first(where: { $0.resumeKey == last.key }) {
            return (episode: e, from: last.point.pos)
        }
        if let f = all.first { return (episode: f, from: 0) }
        return nil
    }

    private func load(quiet: Bool = false) async {
        if !quiet { loading = true }
        if item.kind == .movies {
            details = await vod.movieDetails(item)
        } else {
            do {
                let s = try await vod.seriesDetails(item)
                series = s
                if quiet {
                    // after watching: stay on the season you're in
                } else if vod.isEmby, let next = nextEpisode(s) {
                    season = next.episode.season
                } else if let last = vod.lastEpisode(of: item.id),
                   let e = s.seasons.flatMap({ s.episodes[$0] ?? [] }).first(where: { $0.resumeKey == last.key }) {
                    season = e.season
                } else {
                    season = s.seasons.first ?? 1
                }
            } catch {
                self.error = error.localizedDescription
            }
        }
        loading = false
    }

    private func playMovie(from start: Double) {
        if let emby = vod.emby {
            playEmby(emby, id: item.id, kind: .movies, title: item.name, subtitle: metaLine(details ?? VodDetails()), details: details, from: start)
            return
        }
        guard let url = vod.movieURL(item, ext: details?.ext) else { return }
        let key = item.resumeKey, title = item.name
        let store = vod, app = model     // keep the objects themselves; the closures outlive this view
        VodPlayback.present(url: url, title: title, subtitle: metaLine(details ?? VodDetails()), start: start, ext: details?.ext.nonEmpty ?? item.ext) { pos, dur in
            store.saveResume(key, pos: pos, dur: dur, title: title, series: nil)
        } onError: { message in
            app.showToast(message, seconds: 5)
        }
    }

    /// Emby: ask how to play it, then report start, progress every 10 s and where you stopped.
    private func playEmby(_ emby: EmbyClient, id: String, kind: VodKind, title: String, subtitle: String, details: VodDetails?, from start: Double) {
        let store = vod, app = model, seriesItem = item
        Task { @MainActor in
            guard let pb = await emby.playback(id, details: details) else { app.showToast("Couldn't start this on your Emby server. Try again.", seconds: 4); return }
            Task { await emby.report("start", pb, itemId: id, position: start) }
            VodPlayback.present(url: pb.url, title: title, subtitle: subtitle, start: start, ext: "") { pos, dur in
                guard pos > 0 || dur > 0 else { return }
                Task { await emby.report("progress", pb, itemId: id, position: pos) }
            } onError: { message in
                app.showToast(message, seconds: 5)
            } onStop: { pos, dur, finished in
                Task { @MainActor in
                    await emby.report("stop", pb, itemId: id, position: finished ? max(pos, dur) : pos)
                    store.embyNote(kind == .movies ? id : seriesItem.id, kind: kind, position: finished ? 0 : pos, runtime: kind == .movies ? dur : 0, finished: finished && kind == .movies)
                }
            }
        }
    }

    private func play(_ e: Episode, from start: Double) {
        if let emby = vod.emby {
            playEmby(emby, id: e.id, kind: .series, title: "\(item.name) · S\(e.season) E\(e.number)", subtitle: e.title, details: nil, from: start)
            return
        }
        guard let url = vod.episodeURL(e) else { return }
        let key = e.resumeKey, seriesId = item.id
        let title = "\(item.name) · S\(e.season) E\(e.number)"
        let store = vod, app = model
        VodPlayback.present(url: url, title: title, subtitle: e.title, start: start, ext: e.ext) { pos, dur in
            store.saveResume(key, pos: pos, dur: dur, title: title, series: seriesId)
        } onError: { message in
            app.showToast(message, seconds: 5)
        }
    }
}

/// Toasts also show over screens presented on top of the guide.
@MainActor
struct ToastOverlay: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Group {
            if let text = model.toast {
                ToastView(text: text).padding(.bottom, 30).transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.2), value: model.toast)
    }
}
