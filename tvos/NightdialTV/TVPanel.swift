import Combine
import SwiftUI
import UIKit

/// One line of a menu, a settings screen or a card.
struct PanelRow: Identifiable {
    enum Kind { case item, header, note, fact, field, button, tiles, title }

    var id: String
    var kind = Kind.item
    var icon: String? = nil
    var title = ""
    /// A smaller second line.
    var sub: String? = nil
    /// At the right: the current choice, a count, a time.
    var value: String? = nil
    /// A switch.
    var on: Bool? = nil
    /// A check mark in front (nil: no room for one).
    var checked: Bool? = nil
    var channel: Channel? = nil
    var warning = false
    var dim = false
    var primary = false
    var tiles: [PanelTile] = []
    var tileHeight: CGFloat = 0
    /// Small buttons at the end of the row, reached with the right arrow.
    var buttons: [PanelTile] = []
    /// Being moved with up and down.
    var grabbed = false
    var press: (() -> Void)? = nil
    var hold: (() -> Void)? = nil
    /// Left and right change the value.
    var side: ((Int) -> Void)? = nil
    /// Up and down move this row while it's grabbed.
    var move: ((Int) -> Void)? = nil

    var selectable: Bool { press != nil || !tiles.isEmpty }

    static func header(_ t: String) -> PanelRow { PanelRow(id: "h-" + t, kind: .header, title: t) }
    static func note(_ t: String, id: String? = nil, warning: Bool = false) -> PanelRow { PanelRow(id: id ?? "n-" + String(t.prefix(24)), kind: .note, title: t, warning: warning) }
    static func fact(_ t: String, _ v: String) -> PanelRow { PanelRow(id: "f-" + t, kind: .fact, title: t, value: v) }
}

struct PanelTile: Identifiable {
    enum Look { case text(String, font: String?), theme(ThemeDef), color(String, UInt32?), icon(String, on: Bool, tint: UInt32?) }
    let id: String
    let look: Look
    var selected = false
    let press: () -> Void
}

/// A list the remote moves through: a drawer at the right (settings), or a card in the middle (channel options).
/// Its rows are made again from the app's state whenever something changes, so they are never out of date.
@MainActor
final class PanelState: ObservableObject, RemoteLayer {
    enum Place { case drawer, card, wide }

    let id = UUID()
    let tv: TVModel
    let place: Place
    let title: String
    /// Shown above the rows: the channel and its program.
    let channel: Channel?
    let program: Program?
    var isLogin = false
    private let make: (PanelState) -> [PanelRow]
    /// Back when the panel has something of its own to undo first. Returns true when it did.
    var onBack: (() -> Bool)?
    var onClose: (() -> Void)?

    @Published private(set) var rows: [PanelRow] = []
    @Published private(set) var index = 0
    /// The tile in a row of tiles, or 1, 2… for a row's own buttons.
    @Published private(set) var column = 0
    let spot = ScrollSpot()
    private var watching: AnyCancellable?

    init(_ tv: TVModel, _ place: Place, _ title: String, channel: Channel? = nil, program: Program? = nil, rows make: @escaping (PanelState) -> [PanelRow]) {
        self.tv = tv
        self.place = place
        self.title = title
        self.channel = channel
        self.program = program
        self.make = make
        rows = make(self)
        index = rows.firstIndex { $0.selectable } ?? 0
        let app = tv.app
        watching = Publishers.MergeMany([app.objectWillChange.map { _ in }.eraseToAnyPublisher(),
                                         app.player.objectWillChange.map { _ in }.eraseToAnyPublisher(),
                                         app.vod.objectWillChange.map { _ in }.eraseToAnyPublisher(),
                                         Look.shared.objectWillChange.map { _ in }.eraseToAnyPublisher()])
            .throttle(for: .milliseconds(80), scheduler: RunLoop.main, latest: true)
            .sink { [weak self] _ in self?.refresh() }
    }

    /// Makes the rows again and stays on the same one.
    func refresh() {
        let current = rows.indices.contains(index) ? rows[index].id : nil
        rows = make(self)
        if let current, let i = rows.firstIndex(where: { $0.id == current }), rows[i].selectable {
            index = i
        } else {
            index = min(index, max(0, rows.count - 1))
            if !rows.isEmpty, !rows[index].selectable {
                index = rows[index...].firstIndex { $0.selectable } ?? rows[..<index].lastIndex { $0.selectable } ?? 0
            }
        }
        if rows.indices.contains(index) { column = min(column, columns(rows[index]) - 1) }
    }

    /// Puts the highlight on a row.
    func select(_ id: String, column c: Int = 0) {
        if let i = rows.firstIndex(where: { $0.id == id }) { index = i; column = c }
    }

    func close() {
        tv.close(self)
        onClose?()
    }

    private func columns(_ r: PanelRow) -> Int { r.kind == .tiles ? max(1, r.tiles.count) : 1 + r.buttons.count }

    var firstSelectable: Int { rows.firstIndex { $0.selectable } ?? 0 }
    var lastSelectable: Int { rows.lastIndex { $0.selectable } ?? max(0, rows.count - 1) }

    func handle(_ e: RemoteEvent) -> Bool {
        if e.key == .back {
            if isLogin && !tv.app.canCancelLogin { return false }      // nothing behind it: leave Nightdial
            if onBack?() != true { close() }
            return true
        }
        guard rows.indices.contains(index) else { return true }
        let r = rows[index]
        if r.grabbed, let move = r.move {
            switch e.key {
            case .up: move(-1); refresh()
            case .down: move(1); refresh()
            case .select, .play: if !e.hold { r.press?(); refresh() }
            default: break
            }
            return true
        }
        switch e.key {
        case .up: step(-1)
        case .down: step(1)
        case .pageUp: for _ in 0..<7 { step(-1) }
        case .pageDown: for _ in 0..<7 { step(1) }
        case .left, .right:
            let d = e.key == .left ? -1 : 1
            if let side = r.side, e.count == 0 { side(d); refresh() } else if r.side == nil { column = clampStep(column, d, columns(r)) }
        case .select, .play:
            if e.hold, let hold = r.hold { hold() }
            else if r.kind == .tiles { if r.tiles.indices.contains(column) { r.tiles[column].press() } }
            else if column > 0, r.buttons.indices.contains(column - 1) { r.buttons[column - 1].press() }
            else { r.press?() }
            refresh()
        case .back: break
        }
        return true
    }

    private func step(_ d: Int) {
        var i = index + d
        while rows.indices.contains(i), !rows[i].selectable { i += d }
        guard rows.indices.contains(i) else { return }
        // between rows of tiles the highlight keeps its place; a row's own buttons line up too
        let keep = rows[i].kind == rows[index].kind
        index = i
        column = keep ? min(column, columns(rows[i]) - 1) : 0
    }
}

// MARK: - Drawing

@MainActor
struct PanelView: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var state: PanelState

    private var width: CGFloat {
        switch state.place {
        case .drawer: return 780
        case .card: return 1096
        case .wide: return 1240
        }
    }
    private var inset: CGFloat { state.place == .drawer ? 28 : 52 }

    var body: some View {
        let heights = state.rows.map { Self.height($0, width - inset * 2) }
        let layout = RowLayout(heights)
        let head = headHeight, full: CGFloat = 1040
        let h = state.place == .drawer ? full : min(state.place == .wide || state.isLogin ? 1000 : 880, head + layout.total + inset + 12)
        VStack(alignment: .leading, spacing: 0) {
            header.frame(height: head, alignment: .bottomLeading).padding(.horizontal, 14)
            RemoteList(layout: layout, selected: state.index, firstSelectable: state.firstSelectable, lastSelectable: state.lastSelectable, spot: state.spot) { i in
                if state.rows.indices.contains(i) {
                    PanelRowView(row: state.rows[i], selected: i == state.index, column: state.column, width: width - inset * 2)
                }
            }
        }
        .padding(.horizontal, inset)
        .padding(.bottom, state.place == .drawer ? 20 : inset - 16)
        .frame(width: width, height: h, alignment: .top)
        .background(CardBack())
        .clipShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
        .padding(20)
        .frame(width: 1920, height: 1080, alignment: state.place == .drawer ? .topTrailing : .center)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("panel-" + state.title)
    }

    private var headHeight: CGFloat {
        if let p = state.program, state.channel != nil, state.title == "Program" { return 236 + programText(p) }
        if state.channel != nil { return 150 }
        return state.title.isEmpty ? inset : state.place == .drawer ? 104 : 118
    }

    private func programText(_ p: Program) -> CGFloat {
        p.desc.isEmpty ? 0 : min(220, wrappedHeight(p.desc, TFont.ui(15), width - inset * 2 - 28) + 16)
    }

    @ViewBuilder private var header: some View {
        if let ch = state.channel.map({ app.channel($0.id) ?? $0 }) {
            if let p = state.program, state.title == "Program" {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 16) {
                        TVLogo(channel: ch, size: 50)
                        Text("\(ch.num)").font(.cond(14.5, .medium)).foregroundStyle(Theme.fg3).monospacedDigit()
                        Text(ch.name).font(.cond(14.5, .medium)).foregroundStyle(Theme.fg2).lineLimit(1)
                    }
                    Text(p.title).font(.cond(29, .semibold)).foregroundStyle(Theme.fg).lineLimit(1).minimumScaleFactor(0.6)
                    ProgramFacts(channel: ch, program: p)
                    if !p.desc.isEmpty {
                        Text(p.desc).font(.ui(15)).foregroundStyle(Theme.fg2).lineLimit(5)
                            .frame(height: programText(p) - 16, alignment: .topLeading).padding(.top, 4)
                    }
                }
                .padding(.bottom, 24)
            } else {
                HStack(spacing: 18) {
                    TVLogo(channel: ch, size: 62)
                    Text("\(ch.num)").font(.cond(16.5, .semibold)).foregroundStyle(Theme.accent).monospacedDigit()
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ch.name).font(.cond(19.5, .semibold)).foregroundStyle(Theme.fg).lineLimit(1)
                        Text(state.program.map { "\($0.title) · \(Fmt.time($0.start, app.clock24)) – \(Fmt.time($0.end, app.clock24))" } ?? app.groupLabel(ch.groupId))
                            .font(.ui(13)).foregroundStyle(Theme.fg2).lineLimit(1)
                    }
                }
                .padding(.bottom, 26)
            }
        } else if !state.title.isEmpty {
            HStack(spacing: 20) {
                if state.isLogin { BrandMark(size: 58) }
                Text(state.title).font(.cond(25, .semibold)).foregroundStyle(Theme.fg)
            }
            .padding(.bottom, 24)
        }
    }

    static func height(_ r: PanelRow, _ width: CGFloat) -> CGFloat {
        switch r.kind {
        case .header: return 70
        case .title: return 60
        case .fact: return 46
        case .note: return wrappedHeight(r.title, TFont.ui(13), width - 28) + 22
        case .field: return 128
        case .button: return 88
        case .tiles: return r.tileHeight + (r.id == "kind" ? 34 : 14)
        case .item: return r.sub == nil ? 74 : 92
        }
    }
}

@MainActor
struct PanelRowView: View {
    let row: PanelRow
    let selected: Bool
    let column: Int
    let width: CGFloat

    var body: some View {
        Group {
            switch row.kind {
            case .header:
                Text(row.title.uppercased()).font(.cond(11.5, .semibold)).tracking(2).foregroundStyle(Theme.fg3)
                    .frame(maxHeight: .infinity, alignment: .bottomLeading).padding(.bottom, 12).padding(.horizontal, 14)
            case .title:
                Text(row.title).font(.cond(20, .semibold)).foregroundStyle(Theme.fg).lineLimit(1).padding(.horizontal, 14)
            case .note:
                Text(row.title).font(.ui(13)).foregroundStyle(row.warning ? Color(uiColor: UIColor(hex: 0xFFC0BA)) : Theme.fg3)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(.top, 4).padding(.horizontal, 14)
            case .fact:
                HStack(alignment: .firstTextBaseline, spacing: 24) {
                    Text(row.title).foregroundStyle(Theme.fg3)
                    Spacer(minLength: 0)
                    Text(row.value ?? "").foregroundStyle(Theme.fg).lineLimit(1).truncationMode(.middle)
                }
                .font(.ui(14)).padding(.horizontal, 14)
            case .field: field
            case .button: button
            case .tiles: tiles
            case .item: item
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var item: some View {
        let on = selected && column == 0
        let ink: Color = row.grabbed ? Theme.accentInk : on ? Theme.hlInk : row.warning ? Color(uiColor: UIColor(hex: 0xFF9C94)) : row.dim ? Theme.fg3 : Theme.fg
        return HStack(spacing: 10) {
            HStack(spacing: 18) {
                if let c = row.checked { Image(systemName: "checkmark").font(.system(size: 23, weight: .semibold)).frame(width: 30).opacity(c ? 1 : 0) }
                if row.grabbed { Image(systemName: "arrow.up.arrow.down").font(.system(size: 23, weight: .semibold)).frame(width: 32) }
                else if let i = row.icon { Image(systemName: i).font(.system(size: 24, weight: .medium)).frame(width: 32).opacity(0.9) }
                if let ch = row.channel { TVLogo(channel: ch, size: 54).opacity(row.dim ? 0.45 : 1) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.title).font(.cond(15, .medium)).lineLimit(1)
                    if let s = row.sub { Text(s).font(.ui(12.5)).lineLimit(1).opacity(0.68) }
                }
                Spacer(minLength: 16)
                if let v = row.value {
                    HStack(spacing: 12) {
                        if row.side != nil, on { Image(systemName: "chevron.left").font(.system(size: 18, weight: .bold)).opacity(0.6) }
                        Text(v).font(.ui(13.5)).lineLimit(1).opacity(on || row.grabbed ? 0.85 : 0.65).truncationMode(.middle)
                        if row.side != nil, on { Image(systemName: "chevron.right").font(.system(size: 18, weight: .bold)).opacity(0.6) }
                    }
                    .frame(maxWidth: width * 0.55, alignment: .trailing)
                    .fixedSize(horizontal: false, vertical: true)
                }
                if let o = row.on { toggle(o, selected: on) }
            }
            .foregroundStyle(ink)
            .padding(.horizontal, 18)
            .frame(height: row.sub == nil ? 68 : 86)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(row.grabbed ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(on ? Theme.hl : .clear)))
            ForEach(Array(row.buttons.enumerated()), id: \.element.id) { i, b in
                tile(b, focused: selected && column == i + 1).frame(width: 68, height: 68)
            }
        }
    }

    private func toggle(_ on: Bool, selected: Bool) -> some View {
        ZStack(alignment: on ? .trailing : .leading) {
            Capsule().fill(on ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(selected ? Color.black.opacity(0.22) : Theme.cellHover))
            Circle().fill(Color.white).padding(4).shadow(color: .black.opacity(0.3), radius: 2, y: 1)
        }
        .frame(width: 70, height: 38)
        .accessibilityLabel(on ? "On" : "Off")
    }

    private var field: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(row.title).font(.ui(13, .medium)).foregroundStyle(Theme.fg2).padding(.horizontal, 6)
            HStack(spacing: 16) {
                if let i = row.icon { Image(systemName: i).font(.system(size: 26, weight: .medium)).foregroundStyle(selected ? Theme.hlInk.opacity(0.7) : Theme.fg3) }
                let empty = (row.value ?? "").isEmpty
                Text(empty ? (row.sub ?? "") : row.value ?? "").font(.ui(15.5)).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(selected ? Theme.hlInk.opacity(empty ? 0.5 : 1) : empty ? Theme.fg3 : Theme.fg)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 24)
            .frame(height: 70)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(selected ? Theme.hl : Theme.bg))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(selected ? Color.clear : Theme.line, lineWidth: 2))
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(.horizontal, 8)
    }

    private var button: some View {
        HStack(spacing: 14) {
            if row.dim { ProgressView().tint(row.primary ? Theme.accentInk : Theme.fg) }
            if let i = row.icon { Image(systemName: i).font(.system(size: 24, weight: .semibold)) }
            Text(row.title).lineLimit(1)
        }
        .font(.cond(16, .semibold))
        .foregroundStyle(selected && !row.primary ? Theme.hlInk : row.primary ? Theme.accentInk : row.warning ? Color(uiColor: UIColor(hex: 0xFF9C94)) : Theme.fg)
        .frame(maxWidth: .infinity)
        .frame(height: 72)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(row.primary ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(selected ? Theme.hl : Theme.cell)))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(selected && row.primary ? Theme.hl : .clear, lineWidth: 5).padding(-8))
        .padding(.horizontal, 10)
    }

    private var tiles: some View {
        HStack(spacing: 12) {
            ForEach(Array(row.tiles.enumerated()), id: \.element.id) { i, t in
                tile(t, focused: selected && column == i).frame(maxWidth: isColor(t) ? 62 : .infinity).frame(height: row.tileHeight)
            }
            if row.tiles.contains(where: isColor) { Spacer(minLength: 0) }
        }
        .padding(.horizontal, 8)
    }

    private func isColor(_ t: PanelTile) -> Bool { if case .color = t.look { return true }; return false }

    @ViewBuilder private func tile(_ t: PanelTile, focused: Bool) -> some View {
        switch t.look {
        case .text(let s, let face):
            Text(s).font(face.flatMap { UIFont(name: $0, size: 27) }.map { Font($0 as CTFont) } ?? .cond(14, .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(focused ? Theme.hlInk : t.selected ? Theme.accent : Theme.fg)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(focused ? Theme.hl : t.selected ? Theme.accentSoft : Theme.cell))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(t.selected && !focused ? Theme.accent : .clear, lineWidth: 3))
        case .theme(let d):
            VStack(alignment: .leading, spacing: 10) {
                ThemePreview(theme: d)
                HStack(spacing: 6) {
                    if t.selected { Image(systemName: "checkmark").font(.system(size: 17, weight: .bold)) }
                    Text(d.name).font(.cond(12, .medium)).lineLimit(1).minimumScaleFactor(0.75)
                }
            }
            .foregroundStyle(focused ? Theme.hlInk : t.selected ? Theme.accent : Theme.fg2)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(focused ? Theme.hl : Theme.cell))
        case .color(_, let hex):
            ZStack {
                if let hex {
                    Circle().fill(Color(uiColor: UIColor(hex: hex)))
                    if t.selected { Image(systemName: "checkmark").font(.system(size: 22, weight: .bold)).foregroundStyle(Color(uiColor: UIColor(hex: Hex.ink(hex, dark: 0x151821)))) }
                } else {
                    Circle().fill(AngularGradient(colors: [Theme.accent, Theme.accent2, Theme.hl, Theme.accent], center: .center))
                    Text(t.selected ? "✓" : "A").font(.cond(14, .bold)).foregroundStyle(Color(uiColor: UIColor(hex: 0x151821)))
                }
            }
            .frame(width: 46, height: 46)
            .overlay(Circle().stroke(Color.white.opacity(0.2), lineWidth: 1.5))
            .padding(6)
            .overlay(Circle().stroke(focused ? Theme.fg : .clear, lineWidth: 4))
        case .icon(let name, let on, let tint):
            Image(systemName: name).font(.system(size: 25, weight: .semibold))
                .foregroundStyle(focused ? Theme.hlInk : on ? Color(uiColor: UIColor(hex: tint ?? Look.shared.colors.accent)) : Theme.fg2)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(focused ? Theme.hl : Theme.cell))
        }
    }
}
