import Foundation

// MARK: - Emby (and Jellyfin)

/// How a movie or episode is played from Emby: the file as it is, or converted to HLS by the server.
struct EmbyPlayback {
    let url: URL
    let session: String
    let mediaSourceId: String
    let method: String
    /// Apple's player can open it; otherwise it needs the built-in VLC engine.
    var forApple = true
}

/// Your own movies and shows from an Emby (or Jellyfin) server. Signing in gives an access token, which is kept in the
/// Keychain instead of the password. What you watch is reported back, so Continue watching and watched marks match
/// your other Emby apps.
final class EmbyClient {
    let server: String
    let userId: String
    let token: String

    init(server: String, userId: String, token: String) {
        self.server = server
        self.userId = userId
        self.token = token
    }

    struct HTTPError: Error { let code: Int }

    static let fields = "Genres,ProductionYear,CommunityRating,OfficialRating,DateCreated,RunTimeTicks"

    static var deviceId: String {
        let key = "nightdial.deviceId"
        if let d = UserDefaults.standard.string(forKey: key), !d.isEmpty { return d }
        let d = "nd" + String(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(24))
        UserDefaults.standard.set(d, forKey: key)
        return d
    }

    #if os(tvOS)
    static let deviceName = "Apple TV"
    #else
    static let deviceName = "iPhone"
    #endif

    static func authHeader(_ token: String?) -> String {
        var s = "MediaBrowser Client=\"Nightdial\", Device=\"\(deviceName)\", DeviceId=\"\(deviceId)\", Version=\"1.0\""
        if let token, !token.isEmpty { s += ", Token=\"\(token)\"" }
        return s
    }

    static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 30
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    static func call(_ server: String, _ method: String, _ path: String, token: String?, body: [String: Any]? = nil, timeout: TimeInterval = 30) async throws -> Any? {
        guard let url = URL(string: server + path) else { throw AppError("That server address doesn't look right.") }
        var r = URLRequest(url: url, timeoutInterval: timeout)
        r.httpMethod = method
        r.setValue(authHeader(token), forHTTPHeaderField: "X-Emby-Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        r.setValue(Net.userAgent, forHTTPHeaderField: "User-Agent")
        if let body {
            r.httpBody = try JSONSerialization.data(withJSONObject: body)
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await session.data(for: r)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code >= 400 { throw HTTPError(code: code) }
        if data.isEmpty { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    private func get(_ path: String, timeout: TimeInterval = 30) async throws -> [String: Any] {
        (try await Self.call(server, "GET", path, token: token, timeout: timeout) as? [String: Any]) ?? [:]
    }

    private func send(_ method: String, _ path: String, _ body: [String: Any]? = nil) async throws {
        _ = try await Self.call(server, method, path, token: token, body: body)
    }

    // MARK: Sign-in

    /// What people type: "192.168.1.20:8096", "emby.example.com", or the address of Emby's web page.
    static func servers(_ raw: String) -> [String] {
        var s = raw.trimmed
        if let i = s.firstIndex(where: { $0 == "#" || $0 == "?" }) { s = String(s[..<i]) }
        if let r = s.range(of: "/web", options: [.caseInsensitive, .backwards]), s[r.upperBound...].isEmpty || s[r.upperBound...].hasPrefix("/") { s = String(s[..<r.lowerBound]) }
        while s.hasSuffix("/") { s.removeLast() }
        if s.isEmpty { return [] }
        if !s.lowercased().hasPrefix("http://") && !s.lowercased().hasPrefix("https://") { s = "http://" + s }
        guard var c = URLComponents(string: s) else { return [s] }
        c.query = nil
        c.fragment = nil
        guard let base = c.string else { return [s] }
        var out = [base]
        if c.port == nil {
            c.port = c.scheme == "https" ? 8920 : 8096
            if let alt = c.string { out.append(alt) }
        }
        return out
    }

    private static func provider(_ base: String, _ user: String, _ uid: String, _ token: String, _ info: [String: Any], _ name: String) -> Provider {
        let jelly = ((info["ProductName"] as? String) ?? "").lowercased().contains("jellyfin")
        var p = Provider(id: "e" + String(fnv1a(base + "|" + uid), radix: 36), kind: .emby,
                         name: name.trimmed.nonEmpty ?? (info["ServerName"] as? String)?.nonEmpty ?? (jelly ? "Jellyfin" : "Emby"))
        p.server = base
        p.user = user
        p.userId = uid
        p.token = token
        p.info = AccountInfo(status: (jelly ? "Jellyfin " : "Emby ") + ((info["Version"] as? String) ?? ""))
        return p
    }

    static func connect(name: String, server raw: String, user: String, pass: String,
                        step: @escaping @MainActor (String) -> Void) async throws -> XtreamClient.LoginResult {
        let list = servers(raw)
        guard let first = list.first else { throw AppError("Enter your Emby server address, like http://192.168.1.20:8096") }
        guard !user.trimmed.isEmpty else { throw AppError("Enter your Emby username.") }
        await step("Finding your server…")
        var found: (String, [String: Any])? = nil
        for s in list {
            if let info = (try? await call(s, "GET", "/System/Info/Public", token: nil, timeout: 12)) as? [String: Any],
               info["Id"] != nil || info["ServerName"] != nil {
                found = (s, info)
                break
            }
        }
        guard let found else {
            throw AppError("No Emby server answered at \(URL(string: first)?.host ?? first). Check the address and port (Emby uses 8096, or 8920 for https).")
        }
        let (base, info) = found
        await step("Signing in…")
        let auth: [String: Any]
        do {
            auth = (try await call(base, "POST", "/Users/AuthenticateByName", token: nil, body: ["Username": user.trimmed, "Pw": pass]) as? [String: Any]) ?? [:]
        } catch let e as HTTPError where e.code == 401 {
            throw AppError("Emby didn't accept that username and password.")
        } catch {
            throw AppError("Emby couldn't sign you in (\(error.localizedDescription)).")
        }
        guard let token = auth["AccessToken"] as? String, let u = auth["User"] as? [String: Any], let uid = u["Id"] as? String else {
            throw AppError("Emby didn't accept that username and password.")
        }
        return XtreamClient.LoginResult(provider: provider(base, user.trimmed, uid, token, info, name), channels: [], groups: [])
    }

    /// A saved Emby playlist signs in with its saved access token.
    static func resume(_ pl: Playlist, token: String) async throws -> XtreamClient.LoginResult {
        guard !token.isEmpty, let uid = pl.userId, !uid.isEmpty else { throw AppError("Sign in to Emby again.") }
        let host = URL(string: pl.server)?.host ?? pl.server
        let info: [String: Any]
        do { info = (try await call(pl.server, "GET", "/System/Info/Public", token: nil, timeout: 15) as? [String: Any]) ?? [:] }
        catch { throw AppError("Couldn't reach your Emby server at \(host). Is it on?") }
        do { _ = try await call(pl.server, "GET", "/Users/\(uid)", token: token, timeout: 15) }
        catch let e as HTTPError where e.code == 401 { throw AppError("Emby signed you out. Enter your password to sign in again.") }
        catch { throw AppError("Couldn't reach your Emby server at \(host).") }
        return XtreamClient.LoginResult(provider: provider(pl.server, pl.user, uid, token, info, pl.name), channels: [], groups: [])
    }

    func logout() async { try? await send("POST", "/Sessions/Logout") }

    // MARK: Library

    func image(_ id: String, tag: String?, kind: String = "Primary", size: String = "maxHeight=450") -> URL? {
        var s = "\(server)/Items/\(id)/Images/\(kind)?\(size)&quality=90"
        if let tag, !tag.isEmpty { s += "&tag=\(tag)" }
        return URL(string: s)
    }

    private static func num(_ d: [String: Any], _ k: String) -> Double { (d[k] as? NSNumber)?.doubleValue ?? 0 }
    private static func text(_ d: [String: Any], _ k: String) -> String { (d[k] as? String) ?? "" }
    private static func items(_ d: [String: Any]) -> [[String: Any]] { (d["Items"] as? [[String: Any]]) ?? [] }
    private static let created: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return f
    }()

    /// Libraries for movies and for TV shows.
    func libraries() async -> [VodKind: [VodCategory]] {
        guard let d = try? await get("/Users/\(userId)/Views") else { return [:] }
        var out: [VodKind: [VodCategory]] = [.movies: [], .series: []]
        for v in Self.items(d) {
            let id = Self.text(v, "Id"), name = Self.text(v, "Name").nonEmpty ?? "Library"
            let type = (Self.text(v, "CollectionType").nonEmpty ?? "mixed").lowercased()
            if type == "movies" || type == "mixed" { out[.movies, default: []].append(VodCategory(id: id, name: name)) }
            if type == "tvshows" || type == "mixed" { out[.series, default: []].append(VodCategory(id: id, name: name)) }
        }
        return out
    }

    func vodItem(_ it: [String: Any], library: String?) -> VodItem {
        let ud = it["UserData"] as? [String: Any] ?? [:]
        let id = Self.text(it, "Id"), type = Self.text(it, "Type")
        let tags = it["ImageTags"] as? [String: Any] ?? [:]
        let genres = it["Genres"] as? [String] ?? []
        let year = Self.num(it, "ProductionYear")
        let added = Self.created.date(from: String(Self.text(it, "DateCreated").prefix(19)))?.timeIntervalSince1970 ?? 0
        var item = VodItem(id: id, kind: type == "Series" ? .series : .movies, name: Self.text(it, "Name"),
                           poster: (tags["Primary"] as? String).flatMap { image(id, tag: $0) }, categoryId: library ?? "",
                           rating: Self.num(it, "CommunityRating"), year: year > 0 ? String(Int(year)) : "", ext: "", added: added,
                           genre: genres.prefix(3).joined(separator: ", "))
        item.played = (ud["Played"] as? Bool) ?? false
        item.position = Self.num(ud, "PlaybackPositionTicks") / 1e7
        item.runtime = Self.num(it, "RunTimeTicks") / 1e7
        item.categories = ([library].compactMap { $0 } + genres.map { "g:" + $0 }).filter { !$0.isEmpty }
        return item
    }

    func items(_ k: VodKind, in libraries: [VodCategory]) async throws -> [VodItem] {
        let type = k == .movies ? "Movie" : "Series"
        var seen: [String: Int] = [:]
        var out: [VodItem] = []
        let libs: [VodCategory?] = libraries.isEmpty ? [nil] : libraries.map { Optional($0) }
        for lib in libs {
            let parent = lib.map { "ParentId=\($0.id)&" } ?? ""
            let d = try await get("/Users/\(userId)/Items?\(parent)IncludeItemTypes=\(type)&Recursive=true&Fields=\(Self.fields)&SortBy=SortName&SortOrder=Ascending&EnableImageTypes=Primary&ImageTypeLimit=1", timeout: 120)
            for it in Self.items(d) {
                let id = Self.text(it, "Id")
                if let i = seen[id] {
                    if let lib, !out[i].categories.contains(lib.id) { out[i].categories.append(lib.id) }
                } else {
                    seen[id] = out.count
                    out.append(vodItem(it, library: lib?.id))
                }
            }
        }
        return out
    }

    /// Continue watching: movies, or the series of episodes you're partway through (with how far in).
    func resumeList(_ k: VodKind) async -> [(id: String, fraction: Double)] {
        let type = k == .movies ? "Movie" : "Episode"
        guard let d = try? await get("/Users/\(userId)/Items/Resume?Limit=40&Recursive=true&IncludeItemTypes=\(type)&Fields=\(Self.fields)") else { return [] }
        var out: [(id: String, fraction: Double)] = []
        for it in Self.items(d) {
            let ud = it["UserData"] as? [String: Any] ?? [:]
            let run = Self.num(it, "RunTimeTicks"), pos = Self.num(ud, "PlaybackPositionTicks")
            let id = k == .movies ? Self.text(it, "Id") : Self.text(it, "SeriesId")
            if !id.isEmpty, !out.contains(where: { $0.id == id }) { out.append((id: id, fraction: run > 0 ? pos / run : 0)) }
        }
        return out
    }

    /// Next up: series with an episode waiting.
    func nextUpSeries() async -> [String] {
        guard let d = try? await get("/Shows/NextUp?UserId=\(userId)&Limit=40&Fields=\(Self.fields)") else { return [] }
        var out: [String] = []
        for it in Self.items(d) { let s = Self.text(it, "SeriesId"); if !s.isEmpty, !out.contains(s) { out.append(s) } }
        return out
    }

    private func people(_ d: [String: Any], _ type: String) -> String {
        ((d["People"] as? [[String: Any]]) ?? []).filter { Self.text($0, "Type") == type }.prefix(6).map { Self.text($0, "Name") }.joined(separator: ", ")
    }

    func details(_ id: String) async throws -> VodDetails {
        let d = try await get("/Users/\(userId)/Items/\(id)?Fields=MediaSources,People,Genres,Overview,Taglines")
        var v = VodDetails()
        v.plot = Self.text(d, "Overview")
        v.genre = ((d["Genres"] as? [String]) ?? []).prefix(3).joined(separator: ", ")
        v.cast = people(d, "Actor")
        v.director = people(d, "Director")
        let run = Self.num(d, "RunTimeTicks") / 1e7
        v.runtime = run
        v.duration = run > 0 ? Fmt.duration(run) : ""
        let year = Self.num(d, "ProductionYear")
        v.year = year > 0 ? String(Int(year)) : ""
        v.rating = Self.num(d, "CommunityRating")
        v.official = Self.text(d, "OfficialRating")
        v.tagline = ((d["Taglines"] as? [String]) ?? []).first ?? ""
        if let tags = d["BackdropImageTags"] as? [String], let t = tags.first { v.backdrop = image(id, tag: t, kind: "Backdrop/0", size: "maxWidth=1280") }
        if let tags = d["ImageTags"] as? [String: Any], let t = tags["Primary"] as? String { v.poster = image(id, tag: t) }
        let ud = d["UserData"] as? [String: Any] ?? [:]
        v.played = (ud["Played"] as? Bool) ?? false
        v.position = Self.num(ud, "PlaybackPositionTicks") / 1e7
        if let ms = (d["MediaSources"] as? [[String: Any]])?.first {
            v.mediaSourceId = Self.text(ms, "Id")
            v.ext = (Self.text(ms, "Container").split(separator: ",").first.map(String.init) ?? "").lowercased()
            let streams = (ms["MediaStreams"] as? [[String: Any]]) ?? []
            v.videoCodec = streams.first(where: { Self.text($0, "Type") == "Video" }).map { Self.text($0, "Codec").lowercased() } ?? ""
            let audio = streams.first(where: { Self.text($0, "Type") == "Audio" && (($0["IsDefault"] as? Bool) ?? false) }) ?? streams.first(where: { Self.text($0, "Type") == "Audio" })
            v.audioCodec = audio.map { Self.text($0, "Codec").lowercased() } ?? ""
        }
        return v
    }

    func seriesDetails(_ id: String) async throws -> SeriesDetails {
        async let info = self.details(id)
        async let eps = self.get("/Shows/\(id)/Episodes?UserId=\(userId)&Fields=Overview,RunTimeTicks&EnableImageTypes=Primary&ImageTypeLimit=1", timeout: 60)
        async let next = try? self.get("/Shows/NextUp?UserId=\(userId)&SeriesId=\(id)&Limit=1")
        var s = SeriesDetails()
        s.info = (try? await info) ?? VodDetails()
        let list = try await eps
        for it in Self.items(list) {
            let ud = it["UserData"] as? [String: Any] ?? [:]
            let season = Int(Self.num(it, "ParentIndexNumber")), run = Self.num(it, "RunTimeTicks") / 1e7
            let eid = Self.text(it, "Id"), tags = it["ImageTags"] as? [String: Any] ?? [:]
            var e = Episode(id: eid, season: season, number: Int(Self.num(it, "IndexNumber")), title: Self.text(it, "Name"), ext: "",
                            plot: Self.text(it, "Overview"), duration: run > 0 ? Fmt.duration(run) : "",
                            image: (tags["Primary"] as? String).flatMap { image(eid, tag: $0, size: "maxWidth=400") })
            e.played = (ud["Played"] as? Bool) ?? false
            e.position = Self.num(ud, "PlaybackPositionTicks") / 1e7
            e.runtime = run
            s.episodes[season, default: []].append(e)
        }
        s.seasons = s.episodes.keys.sorted { ($0 == 0 ? Int.max : $0) < ($1 == 0 ? Int.max : $1) }   // specials last
        if let n = (await next).flatMap({ Self.items($0).first }) { s.nextEpisodeId = Self.text(n, "Id") }
        return s
    }

    // MARK: Playing

    /// Apple's player opens MP4/MOV with H.264 or HEVC as they are; anything else (MKV, other codecs) Emby converts
    /// to HLS. With `original`, those files come as they are too, for the built-in VLC engine.
    func playback(_ id: String, details: VodDetails?, original: Bool = false) async -> EmbyPlayback? {
        var d = details
        if d == nil || d?.mediaSourceId.isEmpty == true { d = try? await self.details(id) }
        let ps = "nd" + String(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(16))
        let container = d?.ext ?? "", v = d?.videoCodec ?? "", a = d?.audioCodec ?? ""
        let msid = d?.mediaSourceId.nonEmpty ?? id
        let q = "api_key=\(token)&DeviceId=\(Self.deviceId)&PlaySessionId=\(ps)"
        let direct = ["mp4", "m4v", "mov"].contains(container) && ["h264", "avc", "hevc", "h265"].contains(v) && ["aac", "ac3", "eac3", "mp3", "alac", "flac", ""].contains(a)
        let path = direct
            ? "/Videos/\(id)/stream.\(container)?static=true&MediaSourceId=\(msid)&\(q)"
            : "/Videos/\(id)/master.m3u8?MediaSourceId=\(msid)&VideoCodec=h264&AudioCodec=aac,ac3,eac3&MaxAudioChannels=6&TranscodingMaxAudioChannels=6&VideoBitRate=40000000&AudioBitRate=640000&SegmentContainer=ts&BreakOnNonKeyFrames=True&EnableAutoStreamCopy=true&\(q)"
        if original && !direct, let url = URL(string: server + "/Videos/\(id)/stream" + (container.isEmpty ? "" : ".\(container)") + "?static=true&MediaSourceId=\(msid)&\(q)") {
            return EmbyPlayback(url: url, session: ps, mediaSourceId: msid, method: "DirectStream", forApple: false)
        }
        guard let url = URL(string: server + path) else { return nil }
        return EmbyPlayback(url: url, session: ps, mediaSourceId: msid, method: direct ? "DirectStream" : "Transcode")
    }

    /// "start", "progress" or "stop", with where you are.
    func report(_ what: String, _ pb: EmbyPlayback, itemId: String, position: Double, paused: Bool = false) async {
        let path = what == "start" ? "/Sessions/Playing" : what == "stop" ? "/Sessions/Playing/Stopped" : "/Sessions/Playing/Progress"
        let body: [String: Any] = ["ItemId": itemId, "MediaSourceId": pb.mediaSourceId, "PlaySessionId": pb.session,
                                   "PositionTicks": Int64(max(0, position) * 1e7), "IsPaused": paused, "CanSeek": true, "PlayMethod": pb.method]
        try? await send("POST", path, body)
    }

    func setPlayed(_ id: String, _ played: Bool) async throws {
        try await send(played ? "POST" : "DELETE", "/Users/\(userId)/PlayedItems/\(id)")
    }
}
