import SwiftUI
import UIKit

/// A value the rows of a panel share while it's open.
final class Box<T> { var v: T; init(_ v: T) { self.v = v } }

/// What each menu and settings screen contains.
@MainActor
enum TVPanels {
    // MARK: Channels and programs

    /// Hold the center button on a channel: everything you can do with it.
    static func channel(_ tv: TVModel, _ ch0: Channel, _ p: Program?) -> PanelState {
        let app = tv.app
        return PanelState(tv, .card, "Channel options", channel: ch0, program: p) { me in
            let ch = app.channel(ch0.id) ?? ch0, now = Date(), playing = app.playingId == ch.id
            let live = p?.isNow(now) == true
            var rows: [PanelRow] = []
            rows.append(PanelRow(id: "watch", icon: "play", title: playing && app.catchup == nil ? "Watch full screen" : "Watch", press: { tv.closeAll(); app.focusGuide(on: ch); tv.watch(ch) }))
            if let p, !live, app.canCatchup(ch, p) {
                rows.append(PanelRow(id: "catchup", icon: "gobackward", title: "Watch from start", value: Fmt.time(p.start, app.clock24), press: { tv.closeAll(); app.play(ch, catchup: p, fullScreen: true) }))
            }
            let fav = app.favorites.contains(ch.id)
            rows.append(PanelRow(id: "fav", icon: fav ? "star.fill" : "star", title: fav ? "Remove from favorites" : "Add to favorites", press: { app.toggleFavorite(ch, quiet: true) }))
            if let p {
                rows.append(PanelRow(id: "details", icon: "rectangle.grid.1x2", title: "Program details", press: { me.close(); tv.push(program(tv, ch, p)) }))
                rows.append(PanelRow(id: "find", icon: "magnifyingglass", title: "Find other airings", value: p.title, press: { me.close(); tv.push(search(tv, p.title)) }))
            }
            if playing {
                let facts = app.player.streamBadges
                rows.append(PanelRow(id: "info", icon: "dot.radiowaves.left.and.right", title: "Stream info", value: facts.isEmpty ? "Loading…" : facts.joined(separator: " · "), press: { app.player.refreshStreamInfo() }))
            }
            rows += players(tv, ch, me)
            rows.append(PanelRow(id: "rename", icon: "pencil", title: "Rename channel", press: {
                TextEntry.shared.ask("Channel name (empty: the playlist's name)", value: ch.name) { app.renameChannel(ch, to: $0) }
            }))
            rows.append(PanelRow(id: "number", icon: "number", title: "Change channel number", value: String(ch.num), press: {
                TextEntry.shared.ask("Channel number (empty: the original)", value: String(ch.num), keyboard: .numberPad) { app.renumberChannel(ch, to: $0) }
            }))
            if app.hasEdits(ch) {
                rows.append(PanelRow(id: "restore", icon: "arrow.uturn.backward", title: "Restore name and number", value: app.originalName(ch), press: { app.restoreChannel(ch) }))
            }
            if app.groupId != ch.groupId {
                rows.append(PanelRow(id: "group", icon: "line.3.horizontal", title: "Go to group", value: app.groupLabel(ch.groupId), press: {
                    tv.closeAll(); app.isFullScreen = false; app.applyGroup(ch.groupId); app.focusGuide(on: ch); app.jumpToNow()
                }))
            }
            if app.provider?.kind == .xtream || app.provider?.kind == .m3u {
                rows.append(PanelRow(id: "reload", icon: "arrow.clockwise", title: "Reload guide", press: { me.close(); app.reloadGuide(); app.showToast("Loading the guide again…", seconds: 2) }))
            }
            rows.append(PanelRow(id: "hide", icon: "eye.slash", title: "Hide channel", press: { me.close(); app.setHidden(ch, true, announce: true) }))
            rows.append(PanelRow(id: "hidegroup", icon: "eye.slash", title: "Hide group", value: app.groupLabel(ch.groupId), press: { me.close(); app.hideGroup(of: ch) }))
            rows.append(PanelRow(id: "edit", icon: "list.star", title: "Edit channels", press: { me.close(); tv.push(editChannels(tv)) }))
            return rows
        }
    }

    /// Which player shows this channel.
    private static func players(_ tv: TVModel, _ ch: Channel, _ me: PanelState) -> [PanelRow] {
        let app = tv.app
        var rows: [PanelRow] = []
        if PlayerController.hasVLC {
            let vlc = app.usesVLC(ch)
            rows.append(PanelRow(id: "vlc", icon: "play.rectangle", title: "Player for this channel", value: vlc ? "VLC" : "Apple", press: { app.setUsesVLC(ch, !vlc) }, side: { _ in app.setUsesVLC(ch, !vlc) }))
        }
        if app.provider?.kind != .demo {
            for x in ExternalPlayer.available where x != .builtin {
                rows.append(PanelRow(id: "ext-" + x.rawValue, icon: "arrow.up.forward.app", title: "Open in \(x.name)", press: { me.close(); app.openExternally(ch, with: x) }))
            }
        }
        return rows
    }

    /// Options while watching in full screen.
    static func watching(_ tv: TVModel, _ ch0: Channel) -> PanelState {
        let app = tv.app, player = app.player
        return PanelState(tv, .card, "Options", channel: ch0, program: app.catchup ?? app.program(for: ch0, at: Date())) { me in
            let ch = app.channel(ch0.id) ?? ch0
            var rows: [PanelRow] = []
            rows.append(PanelRow(id: "list", icon: "list.bullet", title: "Channel list", press: { me.close(); tv.full.openList() }))
            rows.append(PanelRow(id: "pause", icon: player.isPaused ? "play" : "pause", title: player.isPaused ? "Resume" : "Pause", press: { me.close(); app.togglePause(); tv.full.openBar(.pause) }))
            if app.catchup != nil || player.isPaused || player.timeInfo.behind > 15 {
                rows.append(PanelRow(id: "live", icon: "dot.radiowaves.left.and.right", title: "Back to live", value: app.behindLiveText(), press: { me.close(); app.goLive(); tv.full.showBanner() }))
            }
            let fav = app.favorites.contains(ch.id)
            rows.append(PanelRow(id: "fav", icon: fav ? "star.fill" : "star", title: fav ? "Remove from favorites" : "Add to favorites", press: { app.toggleFavorite(ch, quiet: true) }))
            if let p = app.program(for: ch, at: Date()) {
                rows.append(PanelRow(id: "details", icon: "rectangle.grid.1x2", title: "Program details", press: { me.close(); tv.push(program(tv, ch, p)) }))
            }
            if player.audioOptions.count > 1 {
                let i = player.audioIndex, n = player.audioOptions.count
                rows.append(PanelRow(id: "audio", icon: "speaker.wave.2", title: "Audio track", value: player.audioOptions.indices.contains(i) ? player.audioOptions[i] : "", press: {
                    tv.push(choice(tv, "Audio track", player.audioOptions.enumerated().map { (String($0.offset), $0.element) }, { String(player.audioIndex) }) { player.selectAudio(Int($0) ?? 0) })
                }, side: { player.selectAudio((i + $0 + n) % n) }))
            }
            rows.append(aspectRow(tv))
            rows.append(PanelRow(id: "info", icon: "waveform", title: "Stream info", value: player.streamBadges.isEmpty ? "Loading…" : player.streamBadges.joined(separator: " · "), press: { player.refreshStreamInfo() }))
            rows += players(tv, ch, me)
            rows.append(PanelRow(id: "reload", icon: "arrow.clockwise", title: "Reload channel", press: { me.close(); app.play(ch, catchup: app.timeshift == nil ? app.catchup : nil, quiet: true); tv.full.showBanner() }))
            rows.append(PanelRow(id: "hide", icon: "eye.slash", title: "Hide channel", press: { me.close(); app.setHidden(ch, true, announce: true) }))
            rows.append(PanelRow(id: "guide", icon: "arrow.uturn.backward", title: "Back to guide", press: { me.close(); app.isFullScreen = false }))
            return rows
        }
    }

    /// A program's times and description, and what you can do with it.
    static func program(_ tv: TVModel, _ ch: Channel, _ p: Program) -> PanelState {
        let app = tv.app
        return PanelState(tv, .card, "Program", channel: ch, program: p) { me in
            let now = Date(), live = p.isNow(now), replay = app.canCatchup(ch, p)
            var rows: [PanelRow] = []
            if live { rows.append(PanelRow(id: "watch", icon: "play.fill", title: "Watch now", press: { tv.closeAll(); app.focusGuide(on: ch); tv.watch(ch) })) }
            if replay { rows.append(PanelRow(id: "replay", icon: "gobackward", title: "Watch from start", press: { tv.closeAll(); app.play(ch, catchup: p, fullScreen: true) })) }
            if live, app.canTimeshift(ch) { rows.append(PanelRow(id: "restart", icon: "gobackward", title: "Start from the beginning", press: { tv.closeAll(); app.focusGuide(on: ch); tv.watch(ch); app.seekLive(to: p.start) })) }
            if !live { rows.append(PanelRow(id: "live", icon: "dot.radiowaves.left.and.right", title: "Watch channel live", press: { tv.closeAll(); app.focusGuide(on: ch); tv.watch(ch) })) }
            rows.append(PanelRow(id: "find", icon: "magnifyingglass", title: "Find other airings", press: { me.close(); tv.push(search(tv, p.title)) }))
            let fav = app.favorites.contains(ch.id)
            rows.append(PanelRow(id: "fav", icon: fav ? "star.fill" : "star", title: fav ? "Remove \(ch.name) from favorites" : "Add \(ch.name) to favorites", press: { app.toggleFavorite(ch, quiet: true) }))
            if p.end <= now && !replay {
                rows.append(.note(ch.archive ? "This program is older than the catch-up window." : "This program has ended, and this channel has no catch-up."))
            }
            return rows
        }
    }

    // MARK: Search

    static func search(_ tv: TVModel, _ start: String = "") -> PanelState {
        let app = tv.app, query = Box(start)
        let ask = { (me: PanelState) in
            TextEntry.shared.ask("Channels and programs", value: query.v) { q in
                query.v = q
                me.refresh()
                if let first = me.rows.first(where: { $0.selectable && $0.id != "q" }) { me.select(first.id) }
            }
        }
        let state = PanelState(tv, .wide, "Search") { me in
            var rows = [PanelRow(id: "q", kind: .field, icon: "magnifyingglass", title: "Channel, number or program", sub: "Search", value: query.v, press: { ask(me) })]
            let r = app.search(query.v), empty = query.v.trimmed.isEmpty
            if !r.channels.isEmpty { rows.append(.header(empty ? "Recently watched" : "Channels")) }
            for ch in r.channels {
                let p = app.program(for: ch, at: Date())
                rows.append(PanelRow(id: "c-" + ch.id, title: "\(ch.num)  \(ch.name)", sub: p.map { "Now: \($0.title)" } ?? app.groupLabel(ch.groupId), channel: ch, press: {
                    tv.closeAll(); if tv.library != nil { app.closeOnDemand() }; app.focusGuide(on: ch); tv.watch(ch)
                }, hold: { tv.push(channel(tv, ch, p)) }))
            }
            if !r.programs.isEmpty { rows.append(.header("Programs")) }
            for h in r.programs {
                let p = h.program, on = p.isNow(Date())
                rows.append(PanelRow(id: "p-" + h.id, title: p.title, sub: "\(on ? "On now" : Fmt.day(p.start) + " " + Fmt.time(p.start, app.clock24)) · \(h.channel.num) \(h.channel.name)", channel: h.channel, press: {
                    tv.push(program(tv, h.channel, p))
                }))
            }
            if r.channels.isEmpty && r.programs.isEmpty { rows.append(.note(empty ? "Type a channel name, a number or a program title." : "Nothing matches \u{201C}\(query.v)\u{201D}.")) }
            return rows
        }
        if start.isEmpty {
            // nothing typed yet: straight to the keyboard
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 300_000_000)
                if tv.layers.last === state { ask(state) }
            }
        } else if let first = state.rows.first(where: { $0.selectable && $0.id != "q" }) {
            state.select(first.id)
        }
        return state
    }

    // MARK: Small ones

    /// Pick one of a few.
    static func choice(_ tv: TVModel, _ title: String, _ options: [(String, String)], _ current: @escaping () -> String, _ set: @escaping (String) -> Void) -> PanelState {
        let state = PanelState(tv, .card, title) { me in
            options.map { o in PanelRow(id: o.0, title: o.1, checked: current() == o.0, press: { set(o.0); me.close() }) }
        }
        state.select(current())
        return state
    }

    /// A row that shows a choice: left and right change it, the center button lists all of them.
    private static func pick(_ tv: TVModel, _ id: String, _ icon: String?, _ title: String, _ options: [(String, String)], _ current: @escaping () -> String, _ set: @escaping (String) -> Void) -> PanelRow {
        let i = options.firstIndex { $0.0 == current() } ?? 0
        return PanelRow(id: id, icon: icon, title: title, value: options[i].1,
                        press: { tv.push(choice(tv, title, options, current, set)) },
                        side: { set(options[(i + $0 + options.count) % options.count].0) })
    }

    static func confirm(_ tv: TVModel, _ title: String, _ message: String, _ action: String, _ run: @escaping () -> Void) -> PanelState {
        let state = PanelState(tv, .card, title) { me in
            [.note(message),
             PanelRow(id: "no", kind: .button, title: "Cancel", press: { me.close() }),
             PanelRow(id: "yes", kind: .button, title: action, warning: true, press: { me.close(); run() })]
        }
        return state
    }

    private static func aspectRow(_ tv: TVModel) -> PanelRow {
        pick(tv, "aspect", "aspectratio", "Picture shape", PlayerController.aspects, { tv.app.player.aspect }) { tv.app.player.aspect = $0 }
    }

    // MARK: Settings

    static func settings(_ tv: TVModel) -> PanelState {
        let app = tv.app, look = Look.shared
        return PanelState(tv, .drawer, "Settings") { me in
            var rows: [PanelRow] = []
            if let p = app.provider {
                let emby = p.kind == .emby, demo = p.kind == .demo
                rows.append(.header("Playlist"))
                rows.append(.fact("Name", p.name))
                rows.append(.fact("Type", demo ? "Built-in demo" : p.kind == .m3u ? "M3U playlist" : emby ? (p.info.status.hasPrefix("Jellyfin") ? "Jellyfin" : "Emby") : "Xtream Codes"))
                if emby || p.kind == .xtream { rows.append(.fact("Server", p.server)); rows.append(.fact("Username", p.user)) }
                if p.kind == .m3u { rows.append(.fact("Playlist from", URL(string: p.url)?.host ?? "–")) }
                if emby { rows.append(.fact("Version", p.info.status)) } else {
                    if p.kind != .m3u { rows.append(.fact("Status", p.info.status + (p.info.trial ? " · trial" : ""))) }
                    if p.kind != .m3u { rows.append(.fact("Expires", p.info.expires.map { Fmt.dateFormatter.string(from: $0) } ?? (demo ? "Never" : "Unlimited"))) }
                    if p.kind == .xtream { rows.append(.fact("Connections", "\(p.info.activeConnections ?? "–") of \(p.info.maxConnections ?? "–") in use")) }
                    rows.append(.fact("Channels", "\(app.channels.count) in \(app.groups.count) groups"))
                }
                if !demo { rows.append(PanelRow(id: "plopts", icon: "gearshape", title: "Playlist options", press: { tv.push(playlistOptions(tv)) })) }
                rows.append(PanelRow(id: "switch", icon: "list.bullet.rectangle", title: "Switch playlist", press: { tv.push(playlists(tv)) }))
            } else {
                rows.append(.header("Playlist"))
                rows.append(PanelRow(id: "add", icon: "plus", title: "Add playlist", press: { app.addPlaylist() }))
            }
            if app.provider?.kind != .emby {
                rows.append(.header("Channels"))
                rows.append(PanelRow(id: "edit", icon: "list.star", title: "Edit channels", press: { tv.push(editChannels(tv)) }))
                rows.append(sortRow(tv))
                rows.append(.fact("Favorites", "\(app.favorites.count)"))
                rows.append(.fact("Hidden", "\(app.hiddenChannels.count) channels · \(app.hiddenGroups.count) groups"))
                rows.append(.header("TV guide"))
                rows.append(pick(tv, "clock", "clock", "Clock", [("12", "12-hour"), ("24", "24-hour")], { app.clock24 ? "24" : "12" }) { app.clock24 = $0 == "24" })
                rows.append(pick(tv, "rows", "rectangle.split.1x2", "Row size", [("c", "Compact"), ("n", "Comfortable")], { app.compactRows ? "c" : "n" }) { app.compactRows = $0 == "c" })
                if app.provider?.kind == .xtream || app.provider?.kind == .m3u {
                    rows.append(PanelRow(id: "reload", icon: "arrow.clockwise", title: "Reload guide", press: { app.reloadGuide(); app.showToast("Loading the guide again…", seconds: 2) }))
                }
            }
            rows.append(.header("Playback"))
            if app.provider?.kind != .emby {
                rows.append(aspectRow(tv))
                rows.append(PanelRow(id: "full", icon: "arrow.up.left.and.arrow.down.right", title: "Open in full screen", on: app.startFullScreen, press: { app.startFullScreen.toggle() }))
                if PlayerController.hasVLC { rows.append(PanelRow(id: "vlc", icon: "play.rectangle", title: "Play every channel with VLC", on: app.vlcForAll, press: { app.vlcForAll.toggle() })) }
            }
            rows.append(pick(tv, "player", "arrow.up.forward.app", "Video player", ExternalPlayer.available.map { ($0.rawValue, $0.name) }, { app.externalPlayer.rawValue }) { app.externalPlayer = ExternalPlayer(rawValue: $0) ?? .builtin })
            rows.append(.note("Channels Apple's player can't show (often 24/7 channels) play in the built-in VLC engine by themselves. With Infuse as the video player, full screen opens there."))
            rows.append(.header("VPN"))
            rows.append(.fact("Status", VPNStatus.isOn ? "On" : "Off"))
            rows.append(PanelRow(id: "vpn", icon: "lock.shield", title: "Only play when a VPN is on", on: app.vpnRequired, press: { app.vpnRequired.toggle() }))
            rows.append(.note("Turn on a VPN app on this Apple TV (WireGuard, or your VPN provider's) and Nightdial plays through it."))
            rows.append(.header("Look"))
            rows.append(PanelRow(id: "themes", icon: "paintpalette", title: "Themes & look", value: look.theme.name + (look.autoSeason ? " · auto" : ""), press: { tv.push(themes(tv)) }))
            rows.append(.header("Remote"))
            for (k, v) in [("Up, down", "Channels"), ("Left, right", "Earlier and later programs"), ("Center", "Watch, or program details"), ("Hold center", "Channel options"),
                           ("Back", "Playing channel, then the menu"), ("Center in full screen", "Player panel"), ("Left in full screen", "Channel list"), ("Play/Pause", "Pause live TV")] {
                rows.append(.fact(k, v))
            }
            rows.append(PanelRow(id: "done", icon: "xmark", title: "Close", press: { me.close() }))
            return rows
        }
    }

    private static func sortRow(_ tv: TVModel) -> PanelRow {
        pick(tv, "sort", "arrow.up.arrow.down", "Sort channels", [("provider", "Provider order"), ("number", "Number"), ("name", "A–Z")], { tv.app.sortMode }) { tv.app.sortMode = $0 }
    }

    static func playlists(_ tv: TVModel) -> PanelState {
        let app = tv.app
        return PanelState(tv, .drawer, "Playlists") { me in
            var rows = app.savedPlaylists.map { pl -> PanelRow in
                let host = pl.host ?? URL(string: pl.server)?.host ?? pl.server, on = app.provider?.id == pl.id
                return PanelRow(id: pl.id, title: pl.name, sub: (pl.kind == "m3u" ? "M3U playlist" : pl.kind == "emby" ? "Emby" : "Xtream Codes") + " · " + host, checked: on, press: {
                    tv.closeAll()
                    if app.showLogin || !on { me.close(); app.switchTo(pl) }
                })
            }
            if rows.isEmpty { rows.append(.note("No saved playlists yet.")) }
            rows.append(PanelRow(id: "add", icon: "plus", title: "Add playlist", press: { me.close(); if !app.showLogin { app.addPlaylist() } }))
            if app.provider != nil, app.provider?.kind != .demo { rows.append(PanelRow(id: "opts", icon: "gearshape", title: "Playlist options", press: { tv.push(playlistOptions(tv)) })) }
            return rows
        }
    }

    static func playlistOptions(_ tv: TVModel) -> PanelState {
        let app = tv.app
        func update(_ change: (inout PlaylistOptions) -> Void) { var o = app.options; change(&o); app.setOptions(o) }
        return PanelState(tv, .drawer, "Playlist options") { me in
            guard let p = app.provider else { return [.note("No playlist is open.")] }
            var rows: [PanelRow] = [.header("Playlist")]
            rows.append(PanelRow(id: "name", icon: "pencil", title: "Name", value: p.name, press: { TextEntry.shared.ask("Playlist name", value: p.name) { app.renamePlaylist($0) } }))
            if app.canEditOptions {
                rows.append(.header("TV guide"))
                let shifts = (-12...12).map { h in (String(h), h == 0 ? "None" : h > 0 ? "+\(h) h" : "−\(-h) h") }
                rows.append(pick(tv, "shift", "clock.arrow.2.circlepath", "Guide time shift", shifts, { String(app.options.epgShift) }) { v in update { $0.epgShift = Int(v) ?? 0 } })
                if p.kind == .xtream {
                    rows.append(PanelRow(id: "xmltv", icon: "doc.text", title: "Use XMLTV file", on: app.useXMLTV, press: { app.useXMLTV.toggle() }))
                    if app.useXMLTV {
                        rows.append(PanelRow(id: "xmlurl", icon: "link", title: "XMLTV address", value: app.xmltvURL.isEmpty ? "Your provider's" : app.xmltvURL, press: {
                            TextEntry.shared.ask("XMLTV address (empty: your provider's)", value: app.xmltvURL, keyboard: .URL) { app.xmltvURL = $0.trimmed; app.reloadGuide() }
                        }))
                    }
                } else if p.kind == .m3u {
                    rows.append(PanelRow(id: "epg", icon: "link", title: "TV guide link", value: p.epgUrl.isEmpty ? "None" : p.epgUrl, press: {
                        TextEntry.shared.ask("TV guide link (XMLTV)", value: p.epgUrl, keyboard: .URL) { app.setM3UGuide($0) }
                    }))
                }
                rows.append(.note("If every show starts too early or too late, move the whole guide by a few hours."))
                rows.append(.header("Channels"))
                rows.append(pick(tv, "numbers", "number", "Channel numbers", [("provider", "From the provider"), ("seq", "1, 2, 3… in order")], { app.options.numbers }) { v in update { $0.numbers = v } })
                rows.append(pick(tv, "start", "play.circle", "Open on", [("last", "Last channel"), ("fav", "Favorites"), ("all", "All channels")], { app.options.startOn }) { v in update { $0.startOn = v } })
                rows.append(PanelRow(id: "adult", icon: "eye.slash", title: "Hide adult groups", on: app.options.hideAdult, press: { update { $0.hideAdult.toggle() } }))
                if p.kind == .xtream { rows.append(PanelRow(id: "vod", icon: "film", title: "Show Movies & Series", on: app.options.showVOD, press: { update { $0.showVOD.toggle() } })) }
                rows.append(.header("Connection"))
                rows.append(PanelRow(id: "ua", icon: "antenna.radiowaves.left.and.right", title: "User-Agent", value: app.options.userAgent.isEmpty ? "Default" : app.options.userAgent, press: {
                    TextEntry.shared.ask("User-Agent (empty: default)", value: app.options.userAgent) { v in update { $0.userAgent = v.trimmed } }
                }))
                rows.append(.note("The app name sent to your provider. Only change it if your provider asks for a particular one."))
            }
            rows.append(.header("Remove"))
            rows.append(PanelRow(id: "remove", icon: "trash", title: "Remove playlist", warning: true, press: {
                tv.push(confirm(tv, "Remove \(p.name)?", "Its sign-in, favorites and channel edits are deleted from this Apple TV.", "Remove playlist") { tv.closeAll(); app.removeCurrentPlaylist() })
            }))
            return rows
        }
    }

    // MARK: Edit channels

    static func editChannels(_ tv: TVModel) -> PanelState {
        let app = tv.app
        return PanelState(tv, .drawer, "Edit channels") { me in
            var rows: [PanelRow] = [
                PanelRow(id: "favs", icon: "star", title: "Order favorites", value: "\(app.favorites.count)", press: { tv.push(favorites(tv)) }),
                sortRow(tv),
                .header("Groups")
            ]
            for g in app.groups {
                let hidden = app.hiddenGroups.contains(g.id)
                rows.append(PanelRow(id: "g-" + g.id, title: g.name, sub: "\(g.count) channels" + (hidden ? " · hidden from the guide" : ""), dim: hidden,
                                     buttons: [eye("e-" + g.id, hidden) { app.setGroupHidden(g.id, !hidden) }],
                                     press: { tv.push(group(tv, g)) }))
            }
            return rows
        }
    }

    private static func eye(_ id: String, _ hidden: Bool, _ press: @escaping () -> Void) -> PanelTile {
        PanelTile(id: id, look: .icon(hidden ? "eye.slash" : "eye", on: hidden, tint: 0xFF5A6E), press: press)
    }

    private static func group(_ tv: TVModel, _ g: ChannelGroup) -> PanelState {
        let app = tv.app
        return PanelState(tv, .drawer, g.name) { _ in
            app.channels(inGroup: g.id).map { ch in
                let fav = app.favorites.contains(ch.id), hidden = app.hiddenChannels.contains(ch.id)
                return PanelRow(id: ch.id, title: "\(ch.num)  \(ch.name)", sub: hidden ? "Hidden" : nil, channel: ch, dim: hidden,
                                buttons: [PanelTile(id: "s-" + ch.id, look: .icon(fav ? "star.fill" : "star", on: fav, tint: 0xF6C453), press: { app.toggleFavorite(ch, quiet: true) }),
                                          eye("e-" + ch.id, hidden) { app.setHidden(ch, !hidden) }],
                                press: { app.toggleFavorite(ch, quiet: true) }, hold: { tv.push(channel(tv, ch, nil)) })
            }
        }
    }

    /// Press a favorite to pick it up, move it with up and down, and press again to put it down.
    private static func favorites(_ tv: TVModel) -> PanelState {
        let app = tv.app, held = Box<String?>(nil)
        let state = PanelState(tv, .drawer, "Favorites") { me in
            let list = app.favoriteChannels
            guard !list.isEmpty else { return [.note("No favorites yet. Hold the center button on a channel in the guide to add it.")] }
            return list.enumerated().map { i, ch in
                PanelRow(id: ch.id, title: "\(ch.num)  \(ch.name)", sub: app.groupLabel(ch.groupId) + (app.hiddenChannels.contains(ch.id) ? " · hidden" : ""), channel: ch,
                         buttons: [PanelTile(id: "r-" + ch.id, look: .icon("minus.circle", on: false, tint: nil), press: { app.removeFavorites(at: IndexSet(integer: i)) })],
                         grabbed: held.v == ch.id,
                         press: { held.v = held.v == ch.id ? nil : ch.id }, hold: { held.v = ch.id },
                         move: { d in
                             if d < 0, i > 0 { app.moveFavorites(from: IndexSet(integer: i), to: i - 1) }
                             if d > 0, i < list.count - 1 { app.moveFavorites(from: IndexSet(integer: i), to: i + 2) }
                         })
            }
        }
        state.onBack = { [weak state] in
            guard held.v != nil else { return false }
            held.v = nil
            state?.refresh()
            return true
        }
        return state
    }

    // MARK: Themes

    static func themes(_ tv: TVModel) -> PanelState {
        let look = Look.shared, app = tv.app
        func rowsOf<T>(_ list: [T], _ n: Int, _ id: String, _ h: CGFloat, _ tile: (T) -> PanelTile) -> [PanelRow] {
            stride(from: 0, to: list.count, by: n).map { a in
                PanelRow(id: "\(id)-\(a)", kind: .tiles, tiles: list[a..<min(list.count, a + n)].map(tile), tileHeight: h)
            }
        }
        let theme = { (t: ThemeDef) in
            PanelTile(id: t.id, look: .theme(t), selected: look.theme.id == t.id) {
                if look.autoSeason, let h = Holidays.active(), h.id != t.id {
                    look.autoSeason = false
                    app.showToast("Automatic holiday themes turned off")
                }
                look.themeId = t.id
            }
        }
        let state = PanelState(tv, .drawer, "Themes & look") { _ in
            var rows: [PanelRow] = [.header("Theme")]
            rows += rowsOf(Themes.all.filter { !$0.season }, 4, "theme", 158, theme)
            rows.append(.header("Holidays"))
            rows += rowsOf(Themes.all.filter { $0.season }, 4, "season", 158, theme)
            rows.append(PanelRow(id: "auto", icon: "calendar", title: "Holiday themes by themselves", on: look.autoSeason, press: { look.autoSeason.toggle() }))
            rows.append(.note(seasonNote, id: "season-note"))
            rows.append(.header("Size"))
            rows += rowsOf(Look.sizes.map { ($0.0, $0.1) }, 4, "size", 72) { s in PanelTile(id: s.0, look: .text(s.1, font: nil), selected: look.size == s.0) { look.size = s.0 } }
            rows.append(.header("Highlight color"))
            rows += rowsOf(Themes.highlightColors, 5, "hl", 62) { c in PanelTile(id: c.0, look: .color(c.1, Hex.parse(c.0)), selected: look.highlight == c.0) { look.highlight = c.0 } }
            rows.append(.header("Menu color"))
            rows += rowsOf(Themes.menuColors, 5, "menu", 62) { c in PanelTile(id: c.0, look: .color(c.1, Hex.parse(c.0)), selected: look.menu == c.0) { look.menu = c.0 } }
            rows.append(.header("Font"))
            rows += rowsOf(Fonts.all, 3, "font", 72) { f in PanelTile(id: f.id, look: .text(f.name, font: f.faces.count == 4 ? f.faces[2] : nil), selected: look.font == f.id) { look.font = f.id } }
            rows.append(.header("Effects"))
            rows.append(PanelRow(id: "deco", icon: "snowflake", title: "Holiday decorations", on: look.decorations, press: { look.decorations.toggle() }))
            rows.append(PanelRow(id: "glow", icon: "sparkles", title: "Background scenery and glow", on: look.glow, press: { look.glow.toggle() }))
            rows.append(PanelRow(id: "reset", icon: "arrow.counterclockwise", title: "Reset to the default look", press: { look.resetLook() }))
            return rows
        }
        return state
    }

    private static var seasonNote: String {
        if let h = Holidays.active() { return "\(Themes.find(h.id).name) is on until \(Fmt.shortDate(h.until)). Your own theme comes back after each holiday." }
        if let n = Holidays.next() { return "Next up: \(Themes.find(n.id).name) from \(Fmt.shortDate(n.from)). Your own theme comes back after each holiday." }
        return "Each holiday theme turns on in its season."
    }

    // MARK: Sign in

    private final class LoginForm {
        var kind = "xtream", name = "", server = "", user = "", pass = "", m3u = "", epg = ""
        var error: String?
        var busy = false
        var step = ""
    }

    static func login(_ tv: TVModel) -> PanelState {
        let app = tv.app, f = LoginForm()
        if let p = app.loginPrefill {
            f.kind = p.kind; f.name = p.name; f.server = p.server; f.user = p.user; f.pass = p.pass; f.m3u = p.m3u; f.epg = p.epg; f.error = p.error
        }
        let run = { (me: PanelState) in
            guard !f.busy else { return }
            f.error = nil
            f.busy = true
            f.step = f.kind == "m3u" ? "Loading playlist…" : f.kind == "emby" ? "Finding your server…" : "Checking account…"
            me.refresh()
            Task { @MainActor in
                let step: @MainActor (String) -> Void = { t in f.step = t; me.refresh() }
                do {
                    switch f.kind {
                    case "m3u": try await app.signInM3U(name: f.name.trimmed, url: f.m3u.trimmed, epg: f.epg.trimmed, remember: true, step: step)
                    case "emby": try await app.signInEmby(name: f.name.trimmed, server: f.server.trimmed, user: f.user.trimmed, pass: f.pass, remember: true, step: step)
                    default: try await app.signIn(name: f.name.trimmed, server: f.server.trimmed, user: f.user.trimmed, pass: f.pass, remember: true, step: step)
                    }
                } catch { f.error = error.localizedDescription }
                f.busy = false
                me.refresh()
            }
        }
        /// Typing one field after another: Done on the keyboard goes on to the next row.
        func field(_ me: PanelState, _ id: String, _ title: String, _ hint: String, _ value: String, next: String, keyboard: UIKeyboardType = .default, secure: Bool = false,
                   content: UITextContentType? = nil, set: @escaping (String) -> Void) -> PanelRow {
            PanelRow(id: id, kind: .field, title: title, sub: hint, value: secure ? String(repeating: "•", count: value.count) : value, press: {
                TextEntry.shared.ask(title, value: value, secure: secure, keyboard: keyboard, content: content) { t in set(t); me.refresh(); me.select(next) }
            })
        }
        let state = PanelState(tv, .card, "Add a playlist") { me in
            var rows: [PanelRow] = [PanelRow(id: "kind", kind: .tiles, tiles: [("xtream", "Xtream Codes"), ("m3u", "M3U playlist"), ("emby", "Emby")].map { k in
                PanelTile(id: k.0, look: .text(k.1, font: nil), selected: f.kind == k.0) { f.kind = k.0; f.error = nil }
            }, tileHeight: 70)]
            if let e = f.error { rows.append(.note(e, id: "error", warning: true)) }
            switch f.kind {
            case "m3u":
                rows.append(field(me, "m3u", "M3U playlist link", "http://provider.example.com/playlist.m3u", f.m3u, next: "epg", keyboard: .URL, content: .URL) { f.m3u = $0 })
                rows.append(field(me, "epg", "TV guide link (XMLTV, optional)", "Leave empty to use the playlist's guide", f.epg, next: "go", keyboard: .URL, content: .URL) { f.epg = $0 })
            default:
                let emby = f.kind == "emby"
                rows.append(field(me, "server", emby ? "Emby server address" : "Server URL", emby ? "http://192.168.1.20:8096" : "http://line.example.com:8080", f.server, next: "user", keyboard: .URL, content: .URL) { t in
                    f.server = t
                    // a whole M3U link was entered: take the username and password out of it
                    if !emby { let n = XtreamClient.normalize(t); if let u = n.user, let p = n.pass { f.server = n.server; f.user = u; f.pass = p } }
                })
                rows.append(field(me, "user", "Username", "", f.user, next: "pass", content: .username) { f.user = $0 })
                rows.append(field(me, "pass", "Password", "", f.pass, next: "go", secure: true, content: .password) { f.pass = $0 })
            }
            rows.append(field(me, "name", "Playlist name (optional)", f.kind == "emby" ? "Uses your server's name" : "My provider", f.name, next: "go") { f.name = $0 })
            rows.append(PanelRow(id: "go", kind: .button, icon: f.busy ? nil : "arrow.right", title: f.busy ? f.step : "Sign in", dim: f.busy, primary: true, press: { run(me) }))
            if !app.savedPlaylists.isEmpty { rows.append(PanelRow(id: "saved", kind: .button, icon: "list.bullet.rectangle", title: "Saved playlists", press: { tv.push(playlists(tv)) })) }
            if app.canCancelLogin { rows.append(PanelRow(id: "cancel", kind: .button, title: "Cancel", press: { app.showLogin = false })) }
            rows.append(.note("Your details stay on this Apple TV and are only sent to your provider."))
            return rows
        }
        state.isLogin = true
        state.onBack = { app.showLogin = false; return true }
        return state
    }
}
