import Combine
import SwiftUI

/// Movies & Series from the provider, or an Emby playlist's own library: categories on the left, posters on the right.
@MainActor
final class LibraryState: ObservableObject {
    enum Zone { case tabs, search, categories, grid }

    let tv: TVModel
    let providerId: String?
    static let columns = 6
    @Published private(set) var zone = Zone.categories
    @Published private(set) var tab = 0
    @Published private(set) var category = 0
    @Published private(set) var index = 0
    @Published private(set) var items: [VodItem] = []
    @Published private(set) var categories: [VodCategory] = []
    private var watching: AnyCancellable?
    private var pickTask: Task<Void, Never>?

    var vod: OnDemandModel { tv.app.vod }
    var kinds: [VodKind] { vod.kinds.isEmpty ? [.movies] : vod.kinds }

    init(_ tv: TVModel) {
        self.tv = tv
        providerId = tv.app.provider?.id
        tab = kinds.firstIndex(of: vod.kind) ?? 0
        vod.query = ""
        vod.ensureLoaded(vod.kind)
        refresh()
        watching = vod.objectWillChange.throttle(for: .milliseconds(120), scheduler: RunLoop.main, latest: true).sink { [weak self] _ in self?.refresh() }
    }

    func refresh() {
        let k = vod.kind
        let chips = vod.chips(k)
        if chips != categories { categories = chips }
        let list = vod.visible(k)
        if list != items { items = list }
        // the highlight stays with the chosen category unless you're moving through them
        if zone != .categories || !categories.indices.contains(category) { category = categories.firstIndex { $0.id == vod.category(k) } ?? 0 }
        index = max(0, min(index, items.count - 1))
        if zone == .grid && items.isEmpty { zone = .categories }
        tab = kinds.firstIndex(of: k) ?? 0
    }

    func handle(_ e: RemoteEvent) -> Bool {
        switch e.key {
        case .back: return back()
        case .play: if zone == .grid { open() }; return true
        default: break
        }
        switch zone {
        case .tabs: tabsKey(e)
        case .search: searchKey(e)
        case .categories: categoriesKey(e)
        case .grid: gridKey(e)
        }
        return true
    }

    private func back() -> Bool {
        if !vod.query.isEmpty { vod.query = ""; index = 0; zone = .categories; refresh(); return true }
        if zone == .grid || zone == .search || zone == .tabs { zone = .categories; return true }
        if tv.isEmby { return tv.backAtTop() }
        tv.closeLibrary()
        return true
    }

    private func tabsKey(_ e: RemoteEvent) {
        switch e.key {
        case .left: if tab > 0 { choose(tab - 1) } else { tv.openMenu(groups: false) }
        case .right: if tab < kinds.count - 1 { choose(tab + 1) } else { zone = .search }
        case .down: zone = .categories
        case .select: choose(tab)
        default: break
        }
    }

    private func choose(_ t: Int) {
        tab = t
        vod.kind = kinds[t]
        vod.ensureLoaded(kinds[t])
        index = 0
        refresh()
    }

    private func searchKey(_ e: RemoteEvent) {
        switch e.key {
        case .left: zone = .tabs
        case .down: zone = items.isEmpty ? .categories : .grid
        case .select:
            TextEntry.shared.ask("Search \(vod.title(vod.kind).lowercased())", value: vod.query) { [weak self] q in
                guard let self else { return }
                self.vod.query = q
                self.index = 0
                self.refresh()
                self.zone = self.items.isEmpty ? .search : .grid
            }
        default: break
        }
    }

    private func categoriesKey(_ e: RemoteEvent) {
        let n = categories.count
        switch e.key {
        case .up: if category == 0 { zone = .tabs } else { move(to: category - 1) }
        case .down: move(to: clampStep(category, 1, n))
        case .pageUp: move(to: clampStep(category, -8, n))
        case .pageDown: move(to: clampStep(category, 8, n))
        case .right, .select:
            pick()
            if !items.isEmpty { zone = .grid }
        case .left: tv.openMenu(groups: false)
        default: break
        }
    }

    /// The posters follow the highlighted category a moment later, so running down the list stays quick.
    private func move(to i: Int) {
        guard categories.indices.contains(i) else { return }
        category = i
        pickTask?.cancel()
        pickTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 220_000_000)
            if !Task.isCancelled { self?.pick() }
        }
    }

    private func pick() {
        pickTask?.cancel()
        guard categories.indices.contains(category) else { return }
        let id = categories[category].id
        guard vod.category(vod.kind) != id || !vod.query.isEmpty else { return }
        vod.query = ""
        vod.setCategory(id, for: vod.kind)
        index = 0
        items = vod.visible(vod.kind)
    }

    private func gridKey(_ e: RemoteEvent) {
        let c = Self.columns, n = items.count
        switch e.key {
        case .left: if index % c == 0 { zone = .categories } else { index -= 1 }
        case .right: if index % c < c - 1, index + 1 < n { index += 1 }
        case .up: if index < c { zone = .search } else { index -= c }
        case .down: if index / c < (n - 1) / c { index = min(n - 1, index + c) }
        case .pageUp: index = max(index % c, index - c * 2)
        case .pageDown: index = min(n - 1, index + c * 2)
        case .select: open()
        default: break
        }
    }

    private func open() {
        guard items.indices.contains(index) else { return }
        tv.push(TitleState(tv, items[index]))
    }
}

@MainActor
struct LibraryScreen: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var vod: OnDemandModel
    @ObservedObject var state: LibraryState

    private let gridW: CGFloat = 1348
    private let posterW: CGFloat = 190
    private let rowH: CGFloat = 418

    var body: some View {
        ZStack(alignment: .topLeading) {
            Rail(current: .library).frame(width: 70, height: 1008).offset(x: 28, y: 36)
            top.frame(width: Stage.right - Stage.left, height: 74).offset(x: Stage.left, y: 36)
            categories.offset(x: Stage.left, y: 130)
            grid.offset(x: Stage.right - gridW, y: 130)
        }
        .frame(width: 1920, height: 1080, alignment: .topLeading)
        .accessibilityIdentifier("library")
    }

    private var top: some View {
        HStack(spacing: 24) {
            HStack(spacing: 6) {
                ForEach(Array(state.kinds.enumerated()), id: \.element) { i, k in
                    let on = state.tab == i, focus = on && state.zone == .tabs
                    Text(vod.title(k)).font(.cond(14.5, .semibold))
                        .foregroundStyle(focus ? Theme.hlInk : on ? Theme.accent : Theme.fg2)
                        .padding(.horizontal, 28).frame(height: 60)
                        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(focus ? Theme.hl : on ? Theme.accentSoft : .clear))
                }
            }
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Theme.panel))
            Text(vod.title(vod.kind)).font(.cond(25, .semibold)).foregroundStyle(Theme.fg)
            Text(state.items.isEmpty ? "" : "\(state.items.count) titles").font(.ui(14)).foregroundStyle(Theme.fg3)
            Spacer(minLength: 0)
            let focus = state.zone == .search
            HStack(spacing: 14) {
                Image(systemName: "magnifyingglass").font(.system(size: 24, weight: .medium))
                Text(vod.query.isEmpty ? "Search \(vod.title(vod.kind).lowercased())" : vod.query).font(.ui(14.5)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(focus ? Theme.hlInk : vod.query.isEmpty ? Theme.fg3 : Theme.fg)
            .padding(.horizontal, 24)
            .frame(width: 440, height: 70)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(focus ? Theme.hl : Theme.panel))
        }
    }

    private var categories: some View {
        let chosen = vod.category(vod.kind)
        return RemoteList(layout: RowLayout(count: state.categories.count, height: 72), selected: state.category) { i in
            if state.categories.indices.contains(i) {
                let c = state.categories[i], on = state.zone == .categories && state.category == i
                HStack(spacing: 14) {
                    Image(systemName: "checkmark").font(.system(size: 21, weight: .semibold)).frame(width: 26).opacity(c.id == chosen && vod.query.isEmpty ? 1 : 0)
                    Text(c.name).font(.cond(14.5, .medium)).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(on ? Theme.hlInk : c.id == chosen ? Theme.fg : Theme.fg2)
                .padding(.horizontal, 16)
                .frame(height: 66)
                .selectedPill(on, radius: 20)
            }
        }
        .padding(12)
        .frame(width: 374, height: 918)
        .background(RoundedRectangle(cornerRadius: 34, style: .continuous).fill(Theme.panel))
    }

    private var grid: some View {
        let c = LibraryState.columns, n = state.items.count, gap = (gridW - 52 - posterW * CGFloat(c)) / CGFloat(c - 1)
        return ZStack {
            if n == 0 { empty } else {
                RemoteList(layout: RowLayout(count: (n + c - 1) / c, height: rowH), selected: state.index / c) { r in
                    HStack(alignment: .top, spacing: gap) {
                        ForEach(0..<c, id: \.self) { k in
                            let i = r * c + k
                            if i < n { poster(state.items[i], focused: state.zone == .grid && state.index == i) } else { Color.clear.frame(width: posterW) }
                        }
                    }
                    .padding(.top, 18)
                    .frame(height: rowH, alignment: .top)
                    .padding(.horizontal, 26)
                }
            }
        }
        .frame(width: gridW, height: 918)
        .background(RoundedRectangle(cornerRadius: 34, style: .continuous).fill(Theme.panel))
        .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
    }

    @ViewBuilder private var empty: some View {
        if let e = vod.errors[vod.kind] {
            Text(e).font(.ui(16)).foregroundStyle(Theme.fg2).multilineTextAlignment(.center).padding(80)
        } else if vod.loading.contains(vod.kind) || vod.items[vod.kind] == nil {
            VStack(spacing: 24) {
                ProgressView().controlSize(.large).tint(Theme.accent)
                Text("Loading \(vod.title(vod.kind).lowercased())…").font(.ui(15)).foregroundStyle(Theme.fg2)
            }
        } else {
            Text(vod.query.isEmpty ? "Nothing here yet." : "No titles match \u{201C}\(vod.query)\u{201D}.").font(.ui(16)).foregroundStyle(Theme.fg2)
        }
    }

    private func poster(_ it: VodItem, focused: Bool) -> some View {
        let h = posterW * 1.5, seen = vod.progress(it)
        return VStack(alignment: .leading, spacing: 6) {
            TVPoster(name: it.name, url: it.poster, hue: it.hue, size: CGSize(width: posterW, height: h))
                .overlay(alignment: .bottom) {
                    if seen > 0.01 { TVProgress(value: seen, height: 7).padding(10) }
                }
                .overlay(alignment: .topTrailing) {
                    if it.played { Image(systemName: "checkmark.circle.fill").font(.system(size: 30)).symbolRenderingMode(.palette).foregroundStyle(Theme.accentInk, Theme.accent).padding(8) }
                }
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(focused ? Theme.hl : .clear, lineWidth: 6).padding(-8))
                .scaleEffect(focused ? 1.03 : 1)
                .padding(.bottom, 6)
            Text(it.name).font(.cond(13.5, .medium)).foregroundStyle(focused ? Theme.fg : Theme.fg2).lineLimit(1)
            let facts = [it.rating > 0 ? "★ " + String(format: "%.1f", it.rating) : "", it.year].filter { !$0.isEmpty }.joined(separator: " · ")
            Text(facts.isEmpty ? " " : facts).font(.ui(12)).foregroundStyle(Theme.fg3).lineLimit(1)
        }
        .frame(width: posterW)
        .animation(.easeOut(duration: 0.12), value: focused)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(focused ? .isSelected : [])
    }
}
