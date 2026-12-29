import Foundation
import SwiftUI

/// Movies and series from the provider (Xtream Codes accounts that include them).
@MainActor
final class OnDemandModel: ObservableObject {
    @Published private(set) var available = false
    @Published var kind: VodKind = .movies
    @Published private(set) var categories: [VodKind: [VodCategory]] = [:]
    @Published private(set) var items: [VodKind: [VodItem]] = [:]
    @Published private(set) var loading: Set<VodKind> = []
    @Published private(set) var errors: [VodKind: String] = [:]
    @Published private var selectedCategory: [VodKind: String] = [:]
    @Published var query = ""
    @Published private(set) var resumes: [String: ResumePoint] = [:]

    private(set) var client: XtreamClient?
    private(set) var emby: EmbyClient?
    private(set) var providerId = ""
    private(set) var isDemo = false
    /// Emby: Continue watching and Next up from the server, genres from the library, and a counter that tells open
    /// screens to refresh after something was played or marked watched.
    @Published private(set) var embyContinue: [VodKind: [(id: String, fraction: Double)]] = [:]
    @Published private(set) var embyNextUp: [String] = []
    @Published private(set) var embyGenres: [VodKind: [VodCategory]] = [:]
    @Published private(set) var embyRevision = 0
    var isEmby: Bool { emby != nil }
    private let store = Store.shared
    private var token = 0

    func reset() {
        token += 1
        available = false
        client = nil
        emby = nil
        embyContinue = [:]
        embyNextUp = []
        embyGenres = [:]
        providerId = ""
        isDemo = false
        kind = .movies
        categories = [:]
        items = [:]
        loading = []
        errors = [:]
        selectedCategory = [:]
        query = ""
        resumes = [:]
    }

    /// Called after signing in: checks whether the account has movies or series.
    func configure(client: XtreamClient?, providerId: String, demo: Bool) {
        reset()
        self.client = client
        self.providerId = providerId
        self.isDemo = demo
        resumes = store.resumes(providerId)
        if demo {
            categories = DemoVod.categories
            available = true
            return
        }
        guard let client else { return }
        let t = token
        Task {
            async let m = client.vodCategories(.movies)
            async let s = client.vodCategories(.series)
            let (mc, sc) = await (m, s)
            guard t == self.token else { return }
            self.categories = [.movies: mc, .series: sc]
            self.available = !mc.isEmpty || !sc.isEmpty
            if mc.isEmpty && !sc.isEmpty { self.kind = .series }
        }
    }

    /// Emby: libraries first, then Continue watching and Next up.
    func configureEmby(_ client: EmbyClient, providerId: String) {
        reset()
        emby = client
        self.providerId = providerId
        let t = token
        Task {
            let libs = await client.libraries()
            guard t == self.token else { return }
            self.categories = libs
            self.available = true
            if (libs[.movies] ?? []).isEmpty && !(libs[.series] ?? []).isEmpty { self.kind = .series }
            self.ensureLoaded(self.kind)
            await self.refreshEmbyHome()
        }
    }

    func refreshEmbyHome() async {
        guard let emby else { return }
        let t = token
        async let m = emby.resumeList(.movies)
        async let s = emby.resumeList(.series)
        async let n = emby.nextUpSeries()
        let (mc, sc, nu) = await (m, s, n)
        guard t == token else { return }
        embyContinue = [.movies: mc, .series: sc]
        embyNextUp = nu
    }

    func title(_ k: VodKind) -> String { k == .movies ? "Movies" : (isEmby ? "TV shows" : "Series") }

    /// Emby: after playing or marking something, keep the library in step (progress bars, watched marks).
    func embyNote(_ id: String, kind k: VodKind, position: Double, runtime: Double, finished: Bool) {
        if var list = items[k], let i = list.firstIndex(where: { $0.id == id }) {
            let done = finished || (runtime > 0 && position / runtime > 0.9)
            list[i].played = done || list[i].played
            list[i].position = done ? 0 : position
            if runtime > 0 { list[i].runtime = runtime }
            items[k] = list
        }
        embyRevision += 1
        Task { await self.refreshEmbyHome() }
    }

    func embySetPlayed(_ id: String, kind k: VodKind, played: Bool) async -> Bool {
        guard let emby else { return false }
        do { try await emby.setPlayed(id, played) } catch { return false }
        if var list = items[k], let i = list.firstIndex(where: { $0.id == id }) {
            list[i].played = played
            list[i].position = 0
            items[k] = list
        }
        embyRevision += 1
        await refreshEmbyHome()
        return true
    }

    var kinds: [VodKind] { VodKind.allCases.filter { !(categories[$0] ?? []).isEmpty } }

    func ensureLoaded(_ k: VodKind) {
        guard items[k] == nil, !loading.contains(k) else { return }
        if isDemo { items[k] = DemoVod.items(k); return }
        if let emby {
            guard available else { return }      // the libraries come first, so each title knows which one it's in
            loading.insert(k)
            errors[k] = nil
            let t = token, libs = categories[k] ?? []
            Task {
                do {
                    let list = try await emby.items(k, in: libs)
                    guard t == self.token else { return }
                    self.items[k] = list
                    let genres = Set(list.flatMap { $0.categories.filter { $0.hasPrefix("g:") } })
                    self.embyGenres[k] = genres.sorted().map { VodCategory(id: $0, name: String($0.dropFirst(2))) }
                } catch {
                    guard t == self.token else { return }
                    self.errors[k] = "Your Emby server didn't send the library. Check that it's on."
                }
                self.loading.remove(k)
            }
            return
        }
        guard let client else { return }
        loading.insert(k)
        errors[k] = nil
        let t = token
        Task {
            do {
                let list = try await client.vodItems(k)
                guard t == self.token else { return }
                self.items[k] = list
            } catch {
                guard t == self.token else { return }
                self.errors[k] = error.localizedDescription
            }
            self.loading.remove(k)
        }
    }

    func retry(_ k: VodKind) {
        errors[k] = nil
        items[k] = nil
        ensureLoaded(k)
    }

    // MARK: Browsing

    func category(_ k: VodKind) -> String {
        let c = selectedCategory[k] ?? "all"
        if c == "continue" && continueItems(k).isEmpty { return "all" }
        if c == "nextup" && nextUpItems().isEmpty { return "all" }
        return c
    }

    func setCategory(_ id: String, for k: VodKind) { selectedCategory[k] = id }

    /// Continue watching (when there's any), everything, recently added, then the provider's categories.
    func chips(_ k: VodKind) -> [VodCategory] {
        var out: [VodCategory] = []
        if isEmby {
            if !continueItems(k).isEmpty { out.append(VodCategory(id: "continue", name: "Continue watching")) }
            if k == .series && !nextUpItems().isEmpty { out.append(VodCategory(id: "nextup", name: "Next up")) }
            out.append(VodCategory(id: "all", name: k == .movies ? "All movies" : "All TV shows"))
            out.append(VodCategory(id: "new", name: "Recently added"))
            let libs = categories[k] ?? []
            if libs.count > 1 { out += libs }
            out += embyGenres[k] ?? []
            return out
        }
        if !continueItems(k).isEmpty { out.append(VodCategory(id: "continue", name: "Continue watching")) }
        out.append(VodCategory(id: "all", name: k == .movies ? "All movies" : "All series"))
        out.append(VodCategory(id: "new", name: "Recently added"))
        let cats = categories[k] ?? []
        if let list = items[k] {
            let used = Set(list.map { $0.categoryId })
            out += cats.filter { used.contains($0.id) }
        } else {
            out += cats
        }
        return out
    }

    func continueItems(_ k: VodKind) -> [VodItem] {
        guard let list = items[k] else { return [] }
        if isEmby {
            let byId = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            return (embyContinue[k] ?? []).compactMap { byId[$0.id] }
        }
        var latest: [String: Double] = [:]
        for (key, r) in resumes {
            let id: String?
            if k == .movies { id = key.hasPrefix("m:") ? String(key.dropFirst(2)) : nil }
            else { id = key.hasPrefix("e:") ? r.series : nil }
            if let id { latest[id] = max(latest[id] ?? 0, r.at) }
        }
        guard !latest.isEmpty else { return [] }
        return list.filter { latest[$0.id] != nil }.sorted { (latest[$0.id] ?? 0) > (latest[$1.id] ?? 0) }
    }

    func nextUpItems() -> [VodItem] {
        guard isEmby, let list = items[.series] else { return [] }
        let byId = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return embyNextUp.compactMap { byId[$0] }
    }

    func visible(_ k: VodKind) -> [VodItem] {
        guard let list = items[k] else { return [] }
        let q = query.trimmed.lowercased()
        if !q.isEmpty { return list.filter { $0.name.lowercased().contains(q) } }
        switch category(k) {
        case "continue": return continueItems(k)
        case "nextup": return nextUpItems()
        case "all": return list
        case "new": return Array(list.sorted { $0.added > $1.added }.prefix(isEmby ? 60 : 300))
        case let id: return list.filter { $0.categoryId == id || $0.categories.contains(id) }
        }
    }

    /// The progress bar under a poster.
    func progress(_ item: VodItem) -> Double {
        if isEmby {
            if item.kind == .movies { return item.runtime > 0 && item.position > 0 ? min(1, item.position / item.runtime) : 0 }
            return embyContinue[.series]?.first(where: { $0.id == item.id })?.fraction ?? 0
        }
        if item.kind == .movies { return resumes[item.resumeKey]?.fraction ?? 0 }
        return lastEpisode(of: item.id)?.point.fraction ?? 0
    }

    // MARK: Details and playback

    func movieDetails(_ item: VodItem) async -> VodDetails? {
        if isDemo { return DemoVod.movieDetails(item) }
        if let emby { return try? await emby.details(item.id) }
        return try? await client?.movieInfo(item.id)
    }

    func seriesDetails(_ item: VodItem) async throws -> SeriesDetails {
        if isDemo { return DemoVod.seriesDetails(item) }
        if let emby {
            do { return try await emby.seriesDetails(item.id) }
            catch { throw AppError("Your Emby server didn't send the episodes. Check that it's on.") }
        }
        guard let client else { throw AppError("Not signed in.") }
        do { return try await client.seriesInfo(item.id) }
        catch { throw XtreamClient.friendly(error, server: client.server) }
    }

    func movieURL(_ item: VodItem, ext: String?) -> URL? {
        isDemo ? DemoVod.stream : client?.movieURL(item, ext: ext)
    }

    func episodeURL(_ e: Episode) -> URL? {
        isDemo ? DemoVod.stream : client?.episodeURL(e)
    }

    /// Remembers where you stopped. Near the start or the end it forgets instead.
    func saveResume(_ key: String, pos: Double, dur: Double, title: String, series: String?) {
        guard !providerId.isEmpty, pos.isFinite else { return }
        if pos < 20 || (dur > 0 && (pos > dur * 0.95 || dur - pos < 45)) {
            resumes[key] = nil
        } else {
            resumes[key] = ResumePoint(pos: pos, dur: dur.isFinite ? dur : 0, at: Date().timeIntervalSince1970, title: title, series: series)
        }
        if resumes.count > 80 {
            let keep = resumes.sorted { $0.value.at > $1.value.at }.prefix(80)
            resumes = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
        }
        store.setResumes(resumes, providerId)
    }

    /// The episode of a series you watched last.
    func lastEpisode(of seriesId: String) -> (key: String, point: ResumePoint)? {
        resumes.filter { $0.key.hasPrefix("e:") && $0.value.series == seriesId }
            .max { $0.value.at < $1.value.at }
            .map { (key: $0.key, point: $0.value) }
    }
}

// MARK: - Demo catalog (only used for screenshots with -nightdial.debug.demo)

enum DemoVod {
    static let stream = URL(string: "https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8")

    static let categories: [VodKind: [VodCategory]] = [
        .movies: [VodCategory(id: "1", name: "Drama"), VodCategory(id: "2", name: "Thriller"), VodCategory(id: "3", name: "Family")],
        .series: [VodCategory(id: "10", name: "Drama series"), VodCategory(id: "11", name: "Comedy & reality"), VodCategory(id: "12", name: "Documentary & kids")]
    ]

    private static let movies: [(String, String)] = [
        ("The Lantern Keeper", "A lighthouse keeper on a storm-bound island finds a logbook that rewrites her family history."),
        ("Northbound Express", "Strangers on an overnight train realize one of them isn't who they claim to be."),
        ("A Quiet Harbor", "A retired ferry captain and his estranged son spend one summer restoring an old boat."),
        ("Glass Orchard", "Two rival glassblowers are forced to share a workshop in a small mountain town."),
        ("The Cartographer's Daughter", "A young mapmaker sets out to finish the survey her father never completed."),
        ("Seven Winters", "A love story told across seven winters in the same snowed-in cabin."),
        ("Static Bloom", "A radio engineer picks up a signal that seems to come from tomorrow."),
        ("Iron Meridian", "A railway detective chases a gang of thieves across the frontier."),
        ("Paper Moons", "A struggling puppet theater gets one last chance at a sold-out show."),
        ("The Long Field", "A farming family fights to keep their land through a year of drought."),
        ("Neon Tide", "A night-shift paramedic is pulled into a citywide conspiracy."),
        ("Under Copper Skies", "Miners trapped underground keep each other going for nine days."),
        ("Saltwater Kings", "Two brothers inherit a failing fishing fleet and a dangerous debt."),
        ("The Last Ferry", "Passengers on the final crossing of the season are stranded by fog.")
    ]

    private static let series: [(String, String, String)] = [
        ("Harbor Lights", "A coastal town keeps its secrets until a new harbor master starts asking questions.", "Drama"),
        ("The Night Desk", "Reporters on the overnight shift of a city newspaper chase the stories nobody else will.", "Drama"),
        ("Kitchen Rivals: Grand Tour", "Twelve cooks travel the country, one regional dish at a time.", "Reality"),
        ("Wild Atlas", "Six landscapes followed through a single year.", "Documentary"),
        ("Flat 4B", "Three friends, one tiny apartment and a landlord who never fixes anything.", "Comedy"),
        ("Northbound", "A train crew and its passengers cross a continent over one long winter.", "Thriller"),
        ("Pip & Pebble", "Small adventures around the harbor for little viewers.", "Kids"),
        ("The Clockmakers", "A family workshop, five generations and one impossible commission.", "Drama")
    ]

    static func items(_ k: VodKind) -> [VodItem] {
        if k == .movies {
            return movies.enumerated().map { i, m in
                let h = fnv1a(m.0)
                return VodItem(id: "dm\(i)", kind: .movies, name: m.0, poster: nil, categoryId: ["1", "2", "3"][i % 3],
                               rating: 6.4 + Double(h % 30) / 10, year: String(1986 + Int(h % 38)), ext: "mp4", added: Double(i), plot: m.1)
            }
        }
        return series.enumerated().map { i, s in
            let h = fnv1a(s.0)
            let cat = s.2 == "Documentary" || s.2 == "Kids" ? "12" : s.2 == "Comedy" || s.2 == "Reality" ? "11" : "10"
            return VodItem(id: "ds\(i)", kind: .series, name: s.0, poster: nil, categoryId: cat,
                           rating: 7 + Double(h % 25) / 10, year: String(2012 + Int(h % 13)), ext: "mp4", added: Double(i), plot: s.1, genre: s.2)
        }
    }

    static func movieDetails(_ item: VodItem) -> VodDetails {
        var d = VodDetails()
        d.plot = item.plot
        d.genre = DemoVod.categories[.movies]?.first(where: { $0.id == item.categoryId })?.name ?? ""
        d.cast = "Mara Ellison, Tom Avery, June Okafor"
        d.director = "Lena Hart"
        d.duration = Fmt.duration(Double(5400 + Int(fnv1a(item.name) % 2400)))
        d.year = item.year
        d.rating = item.rating
        return d
    }

    static func seriesDetails(_ item: VodItem) -> SeriesDetails {
        var s = SeriesDetails()
        s.info.plot = item.plot
        s.info.genre = item.genre
        s.info.cast = "Ana Ruiz, Ben Calder, Priya Shah"
        s.info.year = item.year
        s.info.rating = item.rating
        let seasons = 1 + Int(fnv1a(item.name) % 3)
        let titles = ["Pilot", "Low Tide", "The Visitor", "Old Debts", "Crossing", "Signals", "Undertow", "Homecoming"]
        for n in 1...seasons {
            s.episodes[n] = (1...6).map { e in
                Episode(id: "\(item.id)-\(n)-\(e)", season: n, number: e, title: titles[(e - 1 + n) % titles.count], ext: "mp4",
                        plot: "Episode \(e) of season \(n).", duration: Fmt.duration(Double(2400 + e * 60)))
            }
        }
        s.seasons = Array(1...seasons)
        return s
    }
}
