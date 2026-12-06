//
//  QuireComponents.swift
//  Quire
//
//  The parts every phone screen is made of: masthead, text tab bar, entry row,
//  rendered markdown. No boxes — type, hairlines and margins.
//

import SwiftUI

// MARK: - Dates and excerpts

enum QDate {
    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.dateFormat = format
        return f
    }
    private static let long = formatter("EEEE d MMMM")
    private static let short = formatter("EEE d MMM")
    private static let full = formatter("EEE d MMM yyyy")
    private static let month = formatter("MMMM yyyy")
    private static let weekdayName = formatter("EEEE")
    private static let weekdayAndDay = formatter("EEEE d")
    private static let dayMonthYear = formatter("d MMM yyyy")

    private static let parser: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()
    /// A jnl timestamp, or a bare "YYYY-MM-DD" (read as noon, clear of any DST edge).
    static func date(_ iso: String) -> Date? { parser.date(from: iso.count == 10 ? iso + " 12:00:00" : iso) }
    static func longDay(_ d: Date = Date()) -> String { long.string(from: d) }
    static func shortDay(_ iso: String) -> String { date(iso).map { short.string(from: $0) } ?? iso }
    static func fullDay(_ iso: String) -> String { date(iso).map { full.string(from: $0) } ?? iso }
    static func monthYear(_ iso: String) -> String { date(iso).map { month.string(from: $0) } ?? iso }
    /// "Sunday"
    static func weekday(_ iso: String) -> String { date(iso).map { weekdayName.string(from: $0) } ?? iso }
    /// "Sunday 6"
    static func weekdayDay(_ iso: String) -> String { date(iso).map { weekdayAndDay.string(from: $0) } ?? iso }
    /// "6 Dec 2026"
    static func dayYear(_ iso: String) -> String { date(iso).map { dayMonthYear.string(from: $0) } ?? iso }
    /// "08:12" from a jnl timestamp.
    static func time(_ ts: String) -> String { String(ts.dropFirst(11).prefix(5)) }
}

extension String {
    /// At most `limit` characters, ending in an ellipsis if cut. A single enormous
    /// paragraph (an import, a pasted page) can't be wrapped by SwiftUI's Text,
    /// which then measures it as one very wide line and shoves the whole screen
    /// sideways, so anything shown as a preview is clamped first.
    func qClamped(_ limit: Int) -> String {
        count <= limit ? self : String(prefix(limit)).trimmingCharacters(in: .whitespaces) + "…"
    }

    /// Splits long text into pieces of at most `limit` characters, at spaces
    /// where it can, so each piece is a paragraph Text can lay out.
    func qChunks(_ limit: Int) -> [String] {
        guard count > limit else { return [self] }
        var out: [String] = []
        var rest = Substring(self)
        while rest.count > limit {
            let window = rest.prefix(limit)
            let cut = window.lastIndex(of: " ").map { window.distance(from: window.startIndex, to: $0) } ?? limit
            let n = max(cut, 1)
            out.append(String(rest.prefix(n)))
            rest = rest.dropFirst(n).drop { $0 == " " }
        }
        if !rest.isEmpty { out.append(String(rest)) }
        return out
    }
}

extension Entry {
    /// The line used as a title: the header title, else the first body line.
    var qTitle: String { preview.trimmingCharacters(in: .whitespaces).qClamped(200) }
    var qHasTitle: Bool { !displayTitle.isEmpty }
    /// The next line of body worth showing under the title.
    var qExcerpt: String {
        var lines = body.split(separator: "\n", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.hasPrefix("![") }
        if !qHasTitle, !lines.isEmpty { lines.removeFirst() }
        return (lines.first ?? "").qClamped(300)
    }
    /// "@work  @walk": the entry's tags, for a line under its title.
    var qTagLine: String {
        tags.map { $0.hasPrefix("@") ? $0 : "@" + $0 }.joined(separator: "  ")
    }
}

/// An entry together with where it lives, so every edit can route.
struct EntryRef: Hashable, Identifiable {
    let entry: Entry
    let source: EntrySource
    var id: String { entry.id }
}

// MARK: - Masthead

/// "Quire" in italic, with Search and Settings (and, where given, Random and
/// the Media Library) as quiet icons. In Marathon the mark sits in a signal
/// block, and the actions are cells ruled off from it. Beside the sidebar, which
/// has the mark and those actions itself, Calendar and Random stay.
struct QMasthead: View {
    @Environment(\.quire) private var q
    @Environment(\.qBesideSidebar) private var besideSidebar
    var calendarEntries: (() -> [EntryRef])? = nil
    var onCalendarOpen: ((EntryRef) -> Void)? = nil
    @State private var showingCalendar = false
    var onRandom: (() -> Void)? = nil
    var randomLabel = "Random entry"
    var onMedia: (() -> Void)? = nil
    var onSearch: () -> Void
    var onSettings: () -> Void

    var body: some View {
        masthead
            .sheet(isPresented: $showingCalendar) {
                #if os(iOS)
                QBrowseCalendar(entries: calendarEntries?() ?? []) { ref in
                    showingCalendar = false
                    onCalendarOpen?(ref)
                }
                .environment(\.quire, q)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(q.pageColor)
                #endif
            }
    }

    @ViewBuilder private var masthead: some View {
        if besideSidebar {
            HStack {
                Spacer()
                // The variable one first, so the Calendar never moves.
                if let onRandom { icon(randomLabel, "dice", onRandom) }
                if calendarEntries != nil { icon("Calendar", "calendar") { showingCalendar = true } }
                // Everything Quire can do, without a keyboard (⌘K with one).
                #if os(iOS)
                icon("Commands", "command") { QuireCommandMenu.host.present() }
                #endif
            }
        } else if q.isMarathon {
            HStack(spacing: 0) {
                HStack(spacing: 10) {
                    QMark().stroke(q.onSignalColor, style: StrokeStyle(lineWidth: 7, lineCap: .square))
                        .frame(width: 19, height: 21)
                    Text("QUIRE").font(q.display(17)).tracking(0.4)
                }
                .padding(.horizontal, 8).frame(height: 48)
                .background(q.signalColor, ignoresSafeAreaEdges: []).foregroundStyle(q.onSignalColor)
                .accessibilityElement(children: .combine).accessibilityLabel("Quire")
                Spacer(minLength: 0)
                // The buttons that come and go (Media Library, Random) on the
                // left, so the Calendar beside Search never moves, on any page.
                if let onMedia { cell("Media Library", "photo.on.rectangle", onMedia) }
                if let onRandom { cell(randomLabel, "dice", onRandom) }
                if calendarEntries != nil { cell("Calendar", "calendar") { showingCalendar = true } }
                cell("Search", "magnifyingglass", onSearch)
                cell("Settings", "gearshape", onSettings)
                #if os(iOS)
                cell("Commands", "command") { QuireCommandMenu.host.present() }
                #endif
            }
            .overlay(alignment: .bottom) { QRule() }
        } else {
            HStack(alignment: .center, spacing: 4) {
                HStack(spacing: 8) {
                    QMastheadMark()
                    Text("Quire").font(q.wordmark(22)).foregroundStyle(q.inkColor)
                }
                Spacer()
                HStack(spacing: 0) {
                    // As above: what comes and goes on the left of the Calendar.
                    if let onMedia { icon("Media Library", "photo.on.rectangle", onMedia) }
                    if let onRandom { icon(randomLabel, "dice", onRandom) }
                    if calendarEntries != nil { icon("Calendar", "calendar") { showingCalendar = true } }
                    icon("Search", "magnifyingglass", onSearch)
                    icon("Settings", "gearshape", onSettings)
                    #if os(iOS)
                icon("Commands", "command") { QuireCommandMenu.host.present() }
                #endif
                }
            }
            .foregroundStyle(q.mutedColor)
        }
    }

    private func icon(_ label: String, _ symbol: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: symbol).font(.system(size: 18, weight: .regular)).foregroundStyle(q.inkColor)
                .frame(width: 40, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.quire)
        .accessibilityLabel(label)
    }

    private func cell(_ label: String, _ symbol: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(q.inkColor)
                .frame(width: 40, height: 48).contentShape(Rectangle())
                .overlay(alignment: .leading) { Rectangle().fill(q.lineColor).frame(width: 1) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// The mark beside "Quire" in the masthead and sidebar: the stroke, Press's
/// crisp one (18 × 20) or Stipple's dithered one (30 × 34).
struct QMastheadMark: View {
    @Environment(\.quire) private var q
    var body: some View {
        if q.isStipple {
            QLogo(width: 30, height: 34)
        } else if q.isPress {
            QLogo(width: 18, height: 20)
        } else {
            QLogo(width: 16, height: 18)
        }
    }
}

/// A screen title: the small-caps kicker over a large word. Marathon: mono
/// readout over wide, heavy capitals.
struct QTitle: View {
    @Environment(\.quire) private var q
    let kicker: String
    let title: String
    var size: CGFloat = 44

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(kicker.uppercased()).tracking(q.tracking(11))
                .font(q.label(11, weight: q.isMarathon ? .regular : .semibold)).foregroundStyle(q.mutedColor)
            if q.isMarathon {
                Text(title.uppercased()).font(q.display(size * 0.92)).tracking(-size * 0.02)
                    .foregroundStyle(q.inkColor).minimumScaleFactor(0.5).lineLimit(1)
            } else {
                Text(title).font(q.display(size)).foregroundStyle(q.inkColor)
                    .minimumScaleFactor(0.7).lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .qArrive()
    }
}

// MARK: - Tab bar

enum PhoneTab: Hashable { case today, inbox, journal, lookBack }

/// Words, not icons. The page you are on is accent and heavier; only the inbox
/// carries a count, because only the inbox is a queue. Marathon: ruled square
/// cells in tracked caps, the current one inverted, "+" as a signal block.
struct QTabBar: View {
    @Environment(\.quire) private var q
    @Binding var tab: PhoneTab
    let inboxCount: Int
    var onNew: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            QRule()
            if q.isMarathon { marathon } else { classic }
        }
        .background(q.pageColor)
    }

    // MARK: Classic

    private var classic: some View {
        HStack {
            item("Today", .today)
            Spacer(minLength: 0)
            inbox
            Spacer(minLength: 0)
            Button(action: onNew) {
                if q.isStipple {
                    // Stipple's + sits in a hairline box, in ink: there is no spot colour.
                    Text("+").font(q.ui(18)).foregroundStyle(q.inkColor)
                        .frame(minWidth: 44, minHeight: 36)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(q.lineColor, lineWidth: 1))
                        .frame(minHeight: 44)
                } else {
                    Text("+").font(q.isPress ? QuireFont.serif(32) : q.writing(30)).foregroundStyle(q.spotColor)
                        .frame(minWidth: 44, minHeight: 44)
                }
            }
            .buttonStyle(.quire)
            .accessibilityLabel("New entry")
            Spacer(minLength: 0)
            item("Journal", .journal)
            Spacer(minLength: 0)
            item("Look back", .lookBack)
        }
        .padding(.horizontal, 24)
        .padding(.top, 4)
        .animation(QMotion.micro, value: tab)
    }

    private func item(_ title: String, _ target: PhoneTab) -> some View {
        Button { tab = target } label: {
            Text(title)
                .font(q.ui(13, weight: tab == target ? (q.isStipple ? .medium : .semibold) : .regular))
                .foregroundStyle(tab == target ? q.emphasisColor : q.inkColor)
                .qSelectedFace(tab == target)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(tab == target ? .isSelected : [])
    }

    private var inbox: some View {
        Button { tab = .inbox } label: {
            HStack(spacing: 4) {
                Text("Inbox")
                if inboxCount > 0 {
                    Text("\(inboxCount)")
                        .foregroundStyle(q.isStipple ? q.mutedColor : q.emphasisColor)
                        .fontWeight(q.isStipple ? .regular : .semibold)
                }
            }
            .font(q.ui(13, weight: tab == .inbox ? (q.isStipple ? .medium : .semibold) : .regular))
            .foregroundStyle(tab == .inbox ? q.emphasisColor : q.inkColor)
            .qSelectedFace(tab == .inbox)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(tab == .inbox ? .isSelected : [])
    }

    // MARK: Marathon

    private var marathon: some View {
        HStack(spacing: 0) {
            cell("Today", .today)
            cell("Inbox", .inbox, badge: inboxCount)
            Button(action: onNew) {
                Text("+").font(q.mono(22, weight: .medium)).foregroundStyle(q.onSignalColor)
                    .frame(width: 52, height: 52).background(q.signalColor, ignoresSafeAreaEdges: [])
            }
            .buttonStyle(.plain).accessibilityLabel("New entry")
            cell("Journal", .journal)
            cell("Look back", .lookBack)
        }
        .frame(height: 52)
    }

    private func cell(_ title: String, _ target: PhoneTab, badge: Int = 0) -> some View {
        let on = tab == target
        return Button { tab = target } label: {
            HStack(spacing: 5) {
                Text(title.uppercased()).tracking(0.9)
                if badge > 0 {
                    Text(badge > 99 ? "99+" : String(format: "%02d", badge)).font(q.label(9.5, weight: .medium))
                        .padding(.horizontal, 4).padding(.vertical, 1)
                        .background(q.signalColor).foregroundStyle(q.onSignalColor)
                }
            }
            .font(q.label(10.5, weight: .medium))
            .lineLimit(1).minimumScaleFactor(0.7)
            .foregroundStyle(on ? q.pageColor : q.inkColor)
            .frame(maxWidth: .infinity).frame(height: 52)
            .background(on ? q.inkColor : Color.clear, ignoresSafeAreaEdges: [])
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .trailing) { if target != .lookBack { Rectangle().fill(q.lineColor).frame(width: 1) } }
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - Sidebar

/// The tab bar's words stacked down a narrow column, for regular width (iPad,
/// and an iPhone that opens out). Same words, same states, "+ New entry" under
/// them, and the Media Library, Search and Settings at the foot, there on every
/// face. The faces drop their masthead beside it, so the mark shows once.
struct QSideBar: View {
    @Environment(\.quire) private var q
    @Binding var tab: PhoneTab
    let inboxCount: Int
    var onNew: () -> Void
    /// Folds the sidebar down to `QSideRail`.
    var onCollapse: () -> Void
    var onMedia: () -> Void
    var onSearch: () -> Void
    var onSettings: () -> Void

    static let width: CGFloat = 180

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 0) {
                HStack(spacing: 8) {
                    QMastheadMark()
                    Text(q.caps("Quire"))
                        .font(q.isMarathon ? q.display(17) : q.wordmark(22))
                        .foregroundStyle(q.inkColor)
                }
                .accessibilityElement(children: .combine).accessibilityLabel("Quire")
                Spacer(minLength: 0)
                QSidebarToggle(label: "Hide sidebar", action: onCollapse)
            }
            .padding(.bottom, 16)
            item("Today", .today)
            item("Inbox", .inbox, count: inboxCount)
            item("Journal", .journal)
            item("Look back", .lookBack)
            Button(action: onNew) {
                Text(q.caps("+ New entry"))
                    .font(q.isMarathon ? q.label(11, weight: .medium) : q.isPress ? q.heading(19, weight: .semibold)
                          : q.isStipple ? q.ui(14, weight: .medium) : q.writing(18))
                    .foregroundStyle(q.isStipple ? q.inkColor : q.spotColor)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 8)
            .accessibilityLabel("New entry")
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                QSideAction(label: "Media Library", symbol: "photo.on.rectangle", action: onMedia)
                QSideAction(label: "Search", symbol: "magnifyingglass", action: onSearch)
                QSideAction(label: "Settings", symbol: "gearshape", action: onSettings)
            }
            .padding(.leading, -13)
            .padding(.bottom, 10)
        }
        .padding(.horizontal, 22).padding(.top, 18)
        .frame(width: Self.width, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(q.chromeColor)
    }

    private func item(_ title: String, _ target: PhoneTab, count: Int = 0) -> some View {
        let on = tab == target
        return Button { tab = target } label: {
            HStack(spacing: 4) {
                Text(q.caps(title))
                if count > 0 {
                    Text("\(count)").foregroundStyle(q.isStipple ? q.mutedColor : q.emphasisColor)
                        .fontWeight(q.isStipple ? .regular : .semibold)
                }
            }
            .font(q.ui(14, weight: on ? (q.isStipple ? .medium : .semibold) : .regular))
            .foregroundStyle(on ? q.emphasisColor : q.inkColor)
            .qSelectedFace(on, stretch: true)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// One of the quiet icons at the foot of the sidebar or the rail.
struct QSideAction: View {
    @Environment(\.quire) private var q
    let label: String
    let symbol: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 18, weight: .regular)).foregroundStyle(q.inkColor)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Re-taps of the face you're on with no page open over it (App Kit TabReselect,
/// GUIDE 19 Nov): each one scrolls that face back to its top, animated.
private struct QFaceReselectKey: EnvironmentKey {
    static let defaultValue = 0
}

extension EnvironmentValues {
    var qFaceReselect: Int {
        get { self[QFaceReselectKey.self] }
        set { self[QFaceReselectKey.self] = newValue }
    }
}

/// The head of a face's scroll content, what a re-tap scrolls back to.
enum QFaceTop {
    static let id = "quire.face.top"
}

/// True beside the sidebar or the rail, which hold the mark and the actions.
private struct QBesideSidebarKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var qBesideSidebar: Bool {
        get { self[QBesideSidebarKey.self] }
        set { self[QBesideSidebarKey.self] = newValue }
    }
}

/// The sidebar folded away: a narrow strip that keeps the way back, "+" and the
/// actions at the foot.
struct QSideRail: View {
    @Environment(\.quire) private var q
    var onNew: () -> Void
    var onExpand: () -> Void
    var onMedia: () -> Void
    var onSearch: () -> Void
    var onSettings: () -> Void

    static let width: CGFloat = 52

    var body: some View {
        VStack(spacing: 6) {
            QSidebarToggle(label: "Show sidebar", action: onExpand)
            Button(action: onNew) {
                Text("+").font(q.writing(28)).foregroundStyle(q.isStipple ? q.inkColor : q.spotColor)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("New entry")
            Spacer(minLength: 0)
            QSideAction(label: "Media Library", symbol: "photo.on.rectangle", action: onMedia)
            QSideAction(label: "Search", symbol: "magnifyingglass", action: onSearch)
            QSideAction(label: "Settings", symbol: "gearshape", action: onSettings)
                .padding(.bottom, 10)
        }
        .padding(.top, 14)
        .frame(width: Self.width)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(q.chromeColor)
    }
}

/// The system's sidebar glyph, so it reads as the toggle it is everywhere else
/// on iPad; ⌃⌘S, the standard Toggle Sidebar keys, works from a keyboard.
struct QSidebarToggle: View {
    @Environment(\.quire) private var q
    let label: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "sidebar.left")
                .font(.system(size: 17, weight: .regular))
                .foregroundStyle(q.mutedColor)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut("s", modifiers: [.command, .control])
        .accessibilityLabel(label)
    }
}

// MARK: - Entry row

/// Mono time, serif title, one muted line. The time is only text here: changing
/// an entry's time is a deliberate act inside the entry, never a tap in a list.
/// Press and hold offers Delete where the list gives `onDelete`. Choosing it
/// deletes: holding and then tapping a red Delete is the asking (Dan, 9 Nov:
/// a second question after it was one too many).
struct QEntryRow: View {
    @Environment(\.quire) private var q
    let entry: Entry
    var showTime = true
    /// The row the keyboard is on.
    var selected = false
    var onOpen: () -> Void
    var onDelete: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if showTime {
                // Set on its side, reading upwards, so the title gets the width.
                Text(QDate.time(entry.ts))
                    .font(q.mono(12)).foregroundStyle(q.mutedColor)
                    .fixedSize()
                    .rotationEffect(.degrees(-90))
                    .frame(width: 14, height: 40)
                    .padding(.top, 2)
                    .accessibilityLabel("Time \(QDate.time(entry.ts))")
            }
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(entry.qTitle.isEmpty ? AttributedString("Untitled") : QMarkdown.emphasis(entry.qTitle))
                            .font(q.isStipple ? q.ui(15, weight: .medium)
                                  : q.writing(19, weight: q.isMarathon ? .medium : .regular, italic: entry.qTitle.isEmpty))
                            .foregroundStyle(entry.qTitle.isEmpty ? q.mutedColor : q.inkColor)
                            .lineLimit(2).multilineTextAlignment(.leading)
                        if entry.isStarred {
                            Text("★").font(q.ui(q.isStipple ? 12 : 13))
                                .foregroundStyle(q.isStipple ? q.mutedColor : q.spotColor)
                                .accessibilityLabel("Starred")
                        }
                    }
                    if !entry.qExcerpt.isEmpty {
                        Text(QMarkdown.emphasis(entry.qExcerpt)).font(q.ui(13)).foregroundStyle(q.mutedColor)
                            .lineLimit(2).multilineTextAlignment(.leading)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .qDeleteMenu(onDelete)
        }
        .padding(.leading, 8)
        .padding(.vertical, q.isStipple ? 7 : 4)
        .qSelectedRow(selected)
        .id(entry.id)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .qArrive()
    }
}

extension View {
    /// Press and hold for Delete, only where there is something to delete.
    @ViewBuilder func qDeleteMenu(_ onDelete: (() -> Void)?) -> some View {
        if let onDelete {
            contextMenu {
                Button(role: .destructive, action: onDelete) { Label("Delete", systemImage: "trash") }
            }
        } else {
            self
        }
    }
}

// MARK: - On this day

/// The year over its entries, on Today and Look back.
struct QYearHeading: View {
    @Environment(\.quire) private var q
    let year: String
    let ago: String
    /// The day it fell on, for Stipple's timeline ("6 Dec 2025").
    var date: String? = nil

    var body: some View {
        if q.isStipple {
            HStack(alignment: .firstTextBaseline) {
                Text(ago.prefix(1).uppercased() + ago.dropFirst()).font(q.ui(13, weight: .medium)).foregroundStyle(q.inkColor)
                Spacer()
                Text(date.map(QDate.dayYear) ?? year).font(q.label(11)).foregroundStyle(q.mutedColor)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(year).font(q.mono(13)).foregroundStyle(q.emphasisColor)
                Text(ago).font(q.ui(12)).foregroundStyle(q.mutedColor)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
        }
    }
}

/// One stop on Stipple's On this day timeline: a 7pt dot (filled for today,
/// hollow for earlier years) on a 1pt rule in the line colour that joins it to
/// the stops above and below.
struct QTimelineStop<Content: View>: View {
    @Environment(\.quire) private var q
    var filled = false
    var first = false
    var last = false
    @ViewBuilder var content: Content

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle().fill(filled ? q.inkColor : q.pageColor)
                if !filled { Circle().strokeBorder(q.mutedColor, lineWidth: 1) }
            }
            .frame(width: 7, height: 7)
            .padding(.top, 6)
            content.frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.bottom, last ? 0 : 12)
        .background(alignment: .topLeading) {
            VStack(spacing: 0) {
                Rectangle().fill(first ? Color.clear : q.lineColor).frame(width: 1, height: 9.5)
                Rectangle().fill(last ? Color.clear : q.lineColor).frame(width: 1)
            }
            .padding(.leading, 3)
        }
        .accessibilityElement(children: .contain)
    }
}

extension View {
    /// This as a stop on Stipple's timeline (`on`), or as it is.
    @ViewBuilder func qTimelineStop(_ on: Bool, filled: Bool = false, first: Bool, last: Bool) -> some View {
        if on {
            QTimelineStop(filled: filled, first: first, last: last) { self }
        } else {
            self
        }
    }
}

/// A month over its days: a small label over a rule; a slab heading over a
/// dotted rule in Press; a semibold line with its count in Stipple.
struct QMonthHeading: View {
    @Environment(\.quire) private var q
    let title: String
    let count: Int

    var body: some View {
        if q.isPress {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(q.heading(22, weight: .semibold)).foregroundStyle(q.inkColor)
                QRule()
            }
            .accessibilityAddTraits(.isHeader)
        } else if q.isStipple {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(q.ui(13, weight: .semibold)).foregroundStyle(q.inkColor)
                Spacer()
                Text("\(count) \(count == 1 ? "entry" : "entries")").font(q.ui(12)).foregroundStyle(q.mutedColor)
            }
            .padding(.bottom, 6)
            .overlay(alignment: .bottom) { QRule() }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
        } else {
            QLabel(title, trailing: "\(count)")
                .padding(.bottom, 4).overlay(alignment: .bottom) { QRule() }
        }
    }
}

/// A day over its entries. Press puts today on a dotted disc; Stipple sets the
/// day in sentence case, today in ink.
struct QDayHeading: View {
    @Environment(\.quire) private var q
    let date: String

    var body: some View {
        let isToday = date == JournalStore.nowDate()
        if q.isPress && isToday {
            HStack(spacing: 8) {
                QDotDisc(text: String(Int(date.suffix(2)) ?? 0))
                Text((QDate.weekday(date) + " · today").uppercased()).tracking(1.4)
                    .font(q.label(12, weight: .semibold)).foregroundStyle(q.inkColor)
            }
            .accessibilityElement(children: .combine)
        } else if q.isStipple {
            Text(QDate.weekdayDay(date) + (isToday ? " · today" : ""))
                .font(q.ui(12, weight: isToday ? .medium : .regular))
                .foregroundStyle(isToday ? q.inkColor : q.mutedColor)
        } else {
            Text((q.isPress ? QDate.weekdayDay(date) : QDate.fullDay(date)).uppercased()).tracking(1.4)
                .font(q.label(q.isPress ? 12 : 11, weight: q.isPress ? .semibold : .regular)).foregroundStyle(q.mutedColor)
        }
    }
}

extension View {
    /// The selected row: Press's `dot_s` field with a `dot_l` edge, Stipple's
    /// accent_soft with rounded corners, the accent_soft and accent edge elsewhere.
    func qSelectedRow(_ on: Bool) -> some View { modifier(QSelectedRow(on: on)) }
    /// The face, filter or tab you're on: Press underlines it with a row of dots,
    /// Stipple puts it on a soft pill; the others say it with colour and weight.
    func qSelectedFace(_ on: Bool, stretch: Bool = false) -> some View { modifier(QSelectedFace(on: on, stretch: stretch)) }
}

private struct QSelectedRow: ViewModifier {
    @Environment(\.quire) private var q
    let on: Bool
    func body(content: Content) -> some View {
        if q.isPress {
            content
                .background { if on { QDotScreen(size: .s) } }
                .overlay(alignment: .leading) { if on { QDotScreen(size: .l).frame(width: 3) } }
        } else if q.isStipple {
            content.background(on ? q.accentSoftColor : Color.clear, in: RoundedRectangle(cornerRadius: 6))
        } else {
            content
                .background(on ? q.accentSoftColor : Color.clear)
                .overlay(alignment: .leading) { if on { Rectangle().fill(q.accentColor).frame(width: 3) } }
        }
    }
}

private struct QSelectedFace: ViewModifier {
    @Environment(\.quire) private var q
    let on: Bool
    let stretch: Bool
    func body(content: Content) -> some View {
        if q.isPress {
            content
                .padding(.bottom, 5)
                .overlay(alignment: .bottomLeading) {
                    if on { QDotRule(height: 4).frame(width: stretch ? 56 : nil) }
                }
        } else if q.isStipple {
            content
                .padding(.horizontal, 8).frame(minHeight: 32)
                .background(on ? q.accentSoftColor : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                .padding(.horizontal, stretch ? -8 : 0)
        } else {
            content
        }
    }
}

extension JournalStore {
    /// What a page says while the journal is still being read: a jnl or Nook
    /// journal being folded into day files, files still coming from iCloud, or
    /// just the reading.
    var qReadingLine: String {
        if foldingLegacy { return "Moving your journal into day files" }
        if downloadsPending > 0 {
            return "Downloading \(downloadsPending) journal file\(downloadsPending == 1 ? "" : "s") from iCloud"
        }
        return "Loading your journal"
    }

    /// Filed entries from today's calendar day in earlier years, newest year
    /// first, read from the parsed archive already in memory. (`onThisDay()`
    /// re-reads and re-decodes the whole journal once per matching year, which
    /// is far too heavy to call while a screen is being drawn.)
    func qOnThisDay() -> [(date: String, entries: [Entry])] {
        let today = JournalStore.nowDate()
        let monthDay = String(today.suffix(5)), year = String(today.prefix(4))
        return archiveEntries.filter { $0.date.hasSuffix(monthDay) && String($0.date.prefix(4)) < year }
    }
}

// MARK: - Markdown

/// Inline markdown, with @tags in the accent.
enum QMarkdown {
    /// A title or a list's line with its emphasis set (`_x_`/`*x*` italic,
    /// `**x**`/`__x__` bold, `` `x` `` code) and the markers gone, in whatever
    /// font the Text has. CommonMark's rules, as the reader's: an underscore
    /// inside a word (snake_case) and a lone `*` stay as typed; links lose their
    /// link, so a row still opens its entry. Callers pass titles with the star
    /// marker already off (`displayTitle`, `qTitle`).
    static func emphasis(_ text: String) -> AttributedString {
        guard text.contains(where: { $0 == "_" || $0 == "*" || $0 == "`" }),
              var out = try? AttributedString(markdown: text,
                                              options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
        else { return AttributedString(text) }
        for run in out.runs where run.link != nil { out[run.range].link = nil }
        return out
    }

    /// An @tag, compiled once: `inline` runs for every paragraph of a page each
    /// time the page is drawn.
    private static let tag = try! NSRegularExpression(pattern: "(?<![\\w@])@[\\w][\\w-]*")

    static func inline(_ text: String, accent: Color) -> AttributedString {
        var out = (try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
        // No @, no tags: most paragraphs.
        guard text.contains("@") else { return out }
        let plain = String(out.characters)
        for match in tag.matches(in: plain, range: NSRange(plain.startIndex..., in: plain)) {
            guard let r = Range(match.range, in: plain),
                  let lower = AttributedString.Index(r.lowerBound, within: out),
                  let upper = AttributedString.Index(r.upperBound, within: out) else { continue }
            out[lower..<upper].foregroundColor = accent
        }
        return out
    }
}

#if os(iOS)
/// A quiet way into a day's entries, using the page's own type and palette.
private struct QBrowseCalendar: View {
    @Environment(\.quire) private var q
    @Environment(\.dismiss) private var dismiss
    let entries: [EntryRef]
    var open: (EntryRef) -> Void
    @State private var month = Date()
    @State private var selected = JournalStore.nowDate()
    @State private var pickingMonth = false
    /// The entries by day, grouped when the sheet opens and when they change,
    /// not on every tap of a day.
    @State private var byDay: [String: [EntryRef]] = [:]

    /// The week starts where the phone's region starts it, as the date pickers
    /// and the monitor's calendar do. It was a setting ("Start week on") that
    /// the iPhone and iPad never show, so it stayed on Sunday for everyone.
    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = Calendar.current.firstWeekday
        return c
    }
    private func key(_ date: Date) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    private var grid: [Date] {
        guard let first = cal.date(from: cal.dateComponents([.year, .month], from: month)),
              let start = cal.date(byAdding: .day, value: -(cal.component(.weekday, from: first) - cal.firstWeekday + 7) % 7, to: first) else { return [] }
        return (0..<42).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
    }

    var body: some View {
        let symbols = cal.veryShortWeekdaySymbols
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    QTitle(kicker: "Browse by date", title: "Calendar", size: 32)
                    Spacer()
                    Button("Done") { dismiss() }.font(q.ui(15)).foregroundStyle(q.accentColor)
                        .frame(minHeight: 44)
                }
                HStack {
                    Button { pickingMonth = true } label: {
                        HStack {
                            Text(QDate.monthYear(key(month))).font(q.writing(22))
                            Image(systemName: "chevron.down").font(q.ui(12))
                        }
                    }
                    .popover(isPresented: $pickingMonth) {
                        MonthYearPicker(month: $month).padding()
                            .tint(q.accentColor).foregroundStyle(q.inkColor)
                            .presentationBackground(q.pageColor)
                            .presentationCompactAdaptation(.popover)
                    }
                    Spacer(minLength: 0)
                    control("Previous month", "chevron.left") { shift(-1) }
                    control("This month", "smallcircle.filled.circle") { month = Date(); selected = key(Date()) }
                    control("Next month", "chevron.right") { shift(1) }
                }
                .foregroundStyle(q.inkColor).buttonStyle(.plain)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 0) {
                    ForEach(0..<7, id: \.self) { i in
                        Text(symbols[(i + cal.firstWeekday - 1) % 7])
                            .font(q.label(11)).foregroundStyle(q.mutedColor)
                            .frame(height: 28).accessibilityHidden(true)
                    }
                    ForEach(grid, id: \.self) { date in
                        let day = key(date)
                        let count = byDay[day]?.count ?? 0
                        let active = selected == day
                        Button { selected = day; month = date } label: {
                            VStack(spacing: 3) {
                                Text("\(cal.component(.day, from: date))").font(q.ui(16))
                                Circle().fill(count > 0 ? (active ? q.pageColor : q.accentColor) : .clear)
                                    .frame(width: 4, height: 4)
                            }
                            .frame(maxWidth: .infinity).frame(height: 44)
                            .foregroundStyle(active ? q.pageColor : cal.isDate(date, equalTo: month, toGranularity: .month) ? q.inkColor : q.faintColor)
                            .background(active ? q.inkColor : .clear)
                            .overlay(Rectangle().strokeBorder(cal.isDateInToday(date) ? q.accentColor : .clear, lineWidth: 1))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(QDate.fullDay(day)), \(count) entries")
                        .accessibilityAddTraits(active ? .isSelected : [])
                    }
                }
                QRule()
                QLabel(QDate.fullDay(selected), trailing: "\(byDay[selected]?.count ?? 0) entries")
                if let refs = byDay[selected], !refs.isEmpty {
                    ForEach(refs.sorted { $0.entry.ts > $1.entry.ts }) { ref in
                        QEntryRow(entry: ref.entry, onOpen: { open(ref) })
                    }
                } else {
                    Text("No entries on this day.").font(q.writing(18)).foregroundStyle(q.mutedColor)
                }
            }
            .padding(26)
        }
        .background(q.pageColor).foregroundStyle(q.inkColor)
        .onAppear { byDay = Dictionary(grouping: entries, by: { $0.entry.date }) }
        .onChange(of: entries) { _, now in byDay = Dictionary(grouping: now, by: { $0.entry.date }) }
        .qKeyBlocker(active: true, onEscape: { dismiss() }, coversMonitor: true)
    }

    private func control(_ label: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(q.ui(15)).frame(width: 44, height: 44)
        }.accessibilityLabel(label)
    }
    private func shift(_ offset: Int) {
        if let next = cal.date(byAdding: .month, value: offset, to: month) { month = next }
    }
}
#endif
