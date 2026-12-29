import SwiftUI

/// The side menu: Nightdial's screens on the left, channel groups on the right. Holding the center button on a
/// category picks it up; up and down move it, and pressing puts it down.
@MainActor
final class MenuState: ObservableObject, RemoteLayer {
    enum Item: Hashable { case guide, library, search, favorites, channels, themes, playlists, settings }

    let id = UUID()
    let tv: TVModel
    @Published private(set) var inGroups: Bool
    @Published private(set) var item: Item
    @Published private(set) var group: Int
    /// The category being moved.
    @Published private(set) var grabbed: String?

    init(_ tv: TVModel, groups: Bool) {
        self.tv = tv
        inGroups = groups && tv.app.provider != nil && !tv.isEmby
        item = tv.library != nil ? .library : tv.app.groupId == "fav" ? .favorites : .guide
        let ids = Self.groupIds(tv.app)
        group = ids.firstIndex(of: tv.app.groupId) ?? 0
    }

    static func groupIds(_ app: AppModel) -> [String] { ["all", "fav"] + app.visibleGroups.map(\.id) }

    var items: [Item] {
        if tv.isEmby { return [.library, .themes, .playlists, .settings] }
        if tv.app.provider == nil { return [.guide, .themes, .playlists, .settings] }
        return [.guide] + (tv.app.vod.available ? [.library] : []) + [.search, .favorites, .channels, .themes, .playlists, .settings]
    }

    func handle(_ e: RemoteEvent) -> Bool {
        let app = tv.app
        if e.key == .back {
            if grabbed != nil { grabbed = nil; return true }
            if tv.isLeaving { return false }        // Back twice: leave Nightdial
            tv.close(self)
            return true
        }
        if inGroups { groupsKey(e, app) } else { itemsKey(e, app) }
        return true
    }

    private func itemsKey(_ e: RemoteEvent, _ app: AppModel) {
        let all = items, i = all.firstIndex(of: item) ?? 0
        switch e.key {
        case .up, .pageUp: item = all[clampStep(i, -1, all.count)]
        case .down, .pageDown: item = all[clampStep(i, 1, all.count)]
        case .right: if app.provider != nil && !tv.isEmby { inGroups = true } else { tv.close(self) }
        case .select, .play: choose(item, app)
        default: break
        }
    }

    private func choose(_ i: Item, _ app: AppModel) {
        switch i {
        case .guide:
            tv.close(self)
            if tv.library != nil { tv.closeLibrary() }
            if app.provider == nil { app.addPlaylist() } else { app.showGuide() }
        case .library:
            tv.close(self)
            if tv.library == nil { tv.openLibrary() }
        case .favorites:
            tv.close(self)
            if tv.library != nil { tv.closeLibrary() }
            app.applyGroup("fav")
            app.jumpToNow()
        case .search: tv.push(TVPanels.search(tv))
        case .channels: tv.push(TVPanels.editChannels(tv))
        case .themes: tv.push(TVPanels.themes(tv))
        case .playlists: tv.push(TVPanels.playlists(tv))
        case .settings: tv.push(TVPanels.settings(tv))
        }
    }

    private func groupsKey(_ e: RemoteEvent, _ app: AppModel) {
        let ids = Self.groupIds(app)
        group = max(0, min(ids.count - 1, group))
        if let g = grabbed {
            let list = app.visibleGroups.map(\.id)
            guard let i = list.firstIndex(of: g) else { grabbed = nil; return }
            switch e.key {
            case .up where i > 0: app.moveGroups(from: IndexSet(integer: i), to: i - 1); group -= 1
            case .down where i < list.count - 1: app.moveGroups(from: IndexSet(integer: i), to: i + 2); group += 1
            case .select where !e.hold: grabbed = nil
            default: break
            }
            return
        }
        switch e.key {
        case .up: group = clampStep(group, -1, ids.count)
        case .down: group = clampStep(group, 1, ids.count)
        case .pageUp: group = clampStep(group, -8, ids.count)
        case .pageDown: group = clampStep(group, 8, ids.count)
        case .left: inGroups = false
        case .right: tv.close(self)
        case .select:
            if e.hold {
                if group >= 2 && ids.count > 3 { grabbed = ids[group] }
            } else {
                tv.close(self)
                if tv.library != nil { tv.closeLibrary() }
                app.selectGroup(ids[group])
            }
        default: break
        }
    }
}

@MainActor
struct SideMenu: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var state: MenuState

    var body: some View {
        HStack(spacing: 0) {
            screens
            if app.provider != nil && !state.tv.isEmby { groups }
        }
        .frame(height: 1040)
        .background(CardBack(color: Theme.panel))
        .clipShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityIdentifier("menu")
    }

    private var screens: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 18) {
                BrandMark(size: 60)
                Text("Nightdial").font(.cond(20.5, .semibold)).foregroundStyle(Theme.fg)
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 24)
            ForEach(state.items, id: \.self) { i in
                let on = !state.inGroups && state.item == i, here = state.inGroups && state.item == i
                HStack(spacing: 20) {
                    Image(systemName: Self.icon(i)).font(.system(size: 25, weight: .medium)).frame(width: 34)
                        .foregroundStyle(on ? Theme.hlInk : here ? Theme.accent : Theme.fg2)
                    Text(Self.title(i, state.tv)).font(.cond(14.5, .medium)).foregroundStyle(on ? Theme.hlInk : here ? Theme.fg : Theme.fg2)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 18)
                .frame(height: 60)
                .selectedPill(on, radius: 20, idle: here ? Theme.cellNow : .clear)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(width: 400, height: 1040)
        .background(Theme.cell.opacity(0.35))
    }

    static func icon(_ i: MenuState.Item) -> String {
        switch i {
        case .guide: return "rectangle.grid.1x2"
        case .library: return "film"
        case .search: return "magnifyingglass"
        case .favorites: return "star"
        case .channels: return "list.star"
        case .themes: return "paintpalette"
        case .playlists: return "list.bullet.rectangle"
        case .settings: return "slider.horizontal.3"
        }
    }

    static func title(_ i: MenuState.Item, _ tv: TVModel) -> String {
        switch i {
        case .guide: return tv.app.provider == nil ? "Add playlist" : "TV guide"
        case .library: return tv.isEmby ? "Library" : "Movies & Series"
        case .search: return "Search"
        case .favorites: return "Favorites"
        case .channels: return "Edit channels"
        case .themes: return "Themes"
        case .playlists: return "Playlists"
        case .settings: return "Settings"
        }
    }

    /// The rows: All channels, Favorites, a heading, then the categories.
    private var groups: some View {
        let cats = app.visibleGroups
        let heights: [CGFloat] = [72, 72, 72] + cats.map { _ in CGFloat(72) }
        let sel = state.group < 2 ? state.group : state.group + 1
        return VStack(alignment: .leading, spacing: 20) {
            Text("Groups").font(.cond(24, .semibold)).foregroundStyle(Theme.fg).padding(.horizontal, 14).padding(.top, 8)
            RemoteList(layout: RowLayout(heights), selected: sel) { i in
                if i == 0 { row("all", "All channels", app.visibleChannelCount, sel == 0) }
                else if i == 1 { row("fav", "Favorites", app.favorites.count, sel == 1) }
                else if i == 2 {
                    Text("CATEGORIES").font(.cond(11, .semibold)).tracking(2).foregroundStyle(Theme.fg3).padding(.leading, 20).padding(.bottom, 12)
                        .frame(height: 72, alignment: .bottom)
                } else if cats.indices.contains(i - 3) { row(cats[i - 3].id, cats[i - 3].name, cats[i - 3].count, sel == i) }
            }
        }
        .padding(20)
        .frame(width: 560, height: 1040)
    }

    private func row(_ id: String, _ name: String, _ count: Int, _ selected: Bool) -> some View {
        let on = selected && state.inGroups, moving = state.grabbed == id
        return HStack(spacing: 16) {
            Image(systemName: moving ? "arrow.up.arrow.down" : "checkmark").font(.system(size: 22, weight: .semibold)).frame(width: 30)
                .opacity(moving || app.groupId == id ? 1 : 0)
            Text(name).font(.cond(14.5, .medium)).lineLimit(1)
            Spacer(minLength: 12)
            Text("\(count)").font(.cond(13, .medium)).monospacedDigit().opacity(0.75)
        }
        .foregroundStyle(moving ? Theme.accentInk : on ? Theme.hlInk : Theme.fg2)
        .padding(.horizontal, 20)
        .frame(height: 66)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(moving ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(on ? Theme.hl : .clear)))
        .scaleEffect(moving ? 1.02 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
