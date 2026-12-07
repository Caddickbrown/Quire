//
//  DeskViews.swift
//  Quire
//
//  The monitor, in Quire's own design. A plugged-in display is a desk mode: it
//  follows the phone's theme, sets everything in the same type and rules, and is
//  driven from the keyboard alone: Today when nothing is open, the list and a
//  preview while browsing, the page itself when reading or writing, a
//  settings list on `,`, and a calendar over the page while a date is changed. Sizes come from `ExternalDisplayMetrics`, so a desk
//  monitor and a TV across the room both read.
//

#if os(iOS)

import SwiftUI

/// The caret beside typed text: drawn, one line high in the field's font, never
/// a "|" typed into the string, which takes a letter's width and leaves a gap
/// (App Kit 0.9.1, `text-caret`). As the Sample App's.
struct Caret: View {
    let font: Font
    let color: Color
    var width: CGFloat = 2

    var body: some View {
        Text("Ag").font(font).hidden()
            .frame(width: width)
            .overlay(Rectangle().fill(color))
            .accessibilityHidden(true)
    }
}

// MARK: - The window shown on the monitor

struct ExternalDisplayRoot: View {
    @ObservedObject private var model = ExternalDisplayModel.shared
    @ObservedObject private var appLock = AppLockManager.shared
    @ObservedObject private var settings = ExternalSettingsModel.shared
    @ObservedObject private var datePicker = DeskDatePicker.shared
    @ObservedObject private var confirm = DeskConfirm.shared
    @ObservedObject private var commands = QuireCommandMenu.host
    @ObservedObject private var playback = MediaPlayback.shared
    @AppStorage(QuireTheme.storageKey) private var themeID = QuireTheme.auto
    // Auto's looks, read by `resolve`: here so a change redraws the monitor.
    @AppStorage(QuireTheme.autoLightKey, store: QuireTheme.sharedDefaults) private var autoLight = QuireTheme.defaultAutoLight
    @AppStorage(QuireTheme.autoDarkKey, store: QuireTheme.sharedDefaults) private var autoDark = QuireTheme.defaultAutoDark
    @AppStorage(ExternalTheme.key) private var monitorTheme = ExternalTheme.followPhone
    @AppStorage(ExternalTextSize.key) private var textSizeRaw = ExternalTextSize.regular.rawValue

    var body: some View {
        if monitorTheme == ExternalTheme.vsCode {
            DeskCode(store: model.store, hints: hints,
                     scale: (ExternalTextSize(rawValue: textSizeRaw) ?? .regular).scale)
        } else {
            desk
        }
    }

    @ViewBuilder private var desk: some View {
        // The phone's theme unless the monitor was given its own.
        // `QUIRE_THEME` forces the phone's look for screenshots, here as on the phone.
        let phone = ProcessInfo.processInfo.environment["QUIRE_THEME"] ?? themeID
        let id = monitorTheme == ExternalTheme.followPhone ? phone : monitorTheme
        let q = QuireTheme.resolve(id, scheme: model.colorScheme)
        GeometryReader { geo in
            let metrics = ExternalDisplayMetrics(size: geo.size, scale: (ExternalTextSize(rawValue: textSizeRaw) ?? .regular).scale)
            ZStack {
                q.pageColor.ignoresSafeArea()
                if model.isPaused || appLock.showsVeil {
                    DeskNotice(title: appLock.showsVeil ? "Journal locked" : "Display paused",
                               line: appLock.showsVeil ? "Unlock Quire on your phone to continue." : "⌥⌘P to resume",
                               metrics: metrics)
                } else if let store = model.store {
                    VStack(spacing: 0) {
                        page(metrics: metrics, look: q.desk).frame(maxWidth: .infinity, maxHeight: .infinity)
                            .overlay { DeskDateOverlay(metrics: metrics) }
                            .overlay { DeskConfirmOverlay(metrics: metrics) }
                            .overlay { DeskCommandOverlay(metrics: metrics) }
                            // What a command did, or why it didn't: the phone may be face down.
                            .overlay(alignment: .bottom) {
                                CommandNoticeStack(z: metrics.caption / 14) { DeskNoticeCard(notice: $0, metrics: metrics) }
                                    .padding(.horizontal, metrics.padding).padding(.bottom, metrics.caption)
                            }
                        DeskHintBar(hints: hints, metrics: metrics)
                    }
                    .environmentObject(store)
                } else {
                    DeskNotice(title: "Quire", line: "Loading your journal…", metrics: metrics)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            // Press's paper over the whole monitor, footer and all.
            .overlay { QPaper() }
        }
        .ignoresSafeArea()
        .environment(\.quire, q)
        .tint(q.accentColor)
        .foregroundStyle(q.inkColor)
        .environment(\.colorScheme, q.colorScheme)
        .preferredColorScheme(q.colorScheme)
    }

    @ViewBuilder private func page(metrics: ExternalDisplayMetrics, look: String?) -> some View {
        if settings.isOpen {
            ExternalSettingsView(metrics: metrics)
        } else if look == "broadsheet" {
            // Press: a printed page (Design/DeskLooks.swift).
            DeskBroadsheet(content: model.content, metrics: metrics)
        } else if look == "columns" {
            // Stipple: the tree, the reading column and the rail.
            DeskColumns(content: model.content, metrics: metrics)
        } else {
            switch model.content {
            case .idle:
                DeskToday(metrics: metrics)
            case .browsing(let listTitle, let rows, let selected, let offset, let total):
                DeskBrowse(listTitle: listTitle, rows: rows, selected: selected, offset: offset, total: total ?? rows.count, metrics: metrics)
            case .composing(let title, let date, let text, let caret, let inTitle):
                DeskEntry(title: title, date: date, text: text, isStarred: false, live: true, caret: caret,
                          inTitle: inTitle, metrics: metrics)
            case .editing(let title, let date, let text, let caret, let isStarred, _, let inTitle):
                DeskEntry(title: title, date: date, text: text, isStarred: isStarred, live: true, caret: caret,
                          inTitle: inTitle, metrics: metrics)
            case .reading(let title, let date, let text, let isStarred, _):
                DeskEntry(title: title, date: date, text: text, isStarred: isStarred, live: false, caret: nil, metrics: metrics)
            }
        }
    }

    /// Which keys are live right now. Shown on the monitor because the phone is
    /// dimmed; the same keys as the terminal app. The rule: exactly the keys that
    /// work, so the monitor's own (⌥⌘…) are on every page, `?` wherever a letter
    /// isn't typed into something, and j/k beside the arrows they double.
    /// The Journal's own keys: starred only, and the split journals either side.
    private var journalKeys: [ShortcutHint] {
        [.init(key: "s", label: "Starred")]
            + ((model.store?.splitJournals.isEmpty ?? true) ? [] : [.init(key: "[ ]", label: "Journals")])
    }

    private var hints: [ShortcutHint] {
        // ⌥⌘ with + or -, T, P, H: declared by whatever holds the keyboard
        // (`DisplayKeys`), the composer's text and ⌘K's field included.
        let display = ShortcutHint(key: "⌥⌘ ± T P H", label: "Size Theme Pause Hints")
        // `?` reaches the key catcher, not a field: not while writing or typing a query.
        let help = ShortcutHint(key: "?", label: "Hints")
        // The menu takes every key while it's up, the monitor's chords too (they are commands in it).
        if commands.onMonitor, let menu = commands.menu { return menu.hints.map { ShortcutHint(key: $0.key, label: $0.label) } }
        // A question on the monitor takes every letter.
        if let question = confirm.request {
            let answer: [ShortcutHint] = [.init(key: "↩", label: question.action), .init(key: "⎋", label: "Cancel")]
            return answer + [help, display]
        }
        if datePicker.isOpen {
            let move: [ShortcutHint] = [.init(key: "←→", label: "Day"), .init(key: "↑↓ j k", label: "Week"), .init(key: "[ ]", label: "Month"),
                    .init(key: "t", label: "Today"), .init(key: "- =", label: "15 min"), .init(key: "0-9", label: "Type time")]
            let digit: [ShortcutHint] = datePicker.typed.isEmpty ? [] : [.init(key: "⌫", label: "A digit")]
            let finish: [ShortcutHint] = [.init(key: "↩", label: "Set"), .init(key: "⎋", label: "Cancel"), help, display]
            return move + digit + finish
        }
        // A sheet opened by touch on the phone (Settings, the Media Library, a
        // calendar, a date): it shows nothing here and keeps every letter from the
        // page beneath, so only these work until it is closed.
        if model.isCovered {
            // The phone's Settings page scrolls from the keyboard.
            let scroll: [ShortcutHint] = model.scrollPages.isEmpty ? [] : [.init(key: "↑↓ j k", label: "Scroll")]
            return scroll + [DeskEscape.sheet.hint, help, display]
        }
        let menu = ShortcutHint(key: "⌘K", label: "Menu")
        if settings.isOpen {
            let rows: [ShortcutHint] = [.init(key: "↑↓ j k", label: "Move"), .init(key: "↩", label: "Change"), .init(key: ",", label: "Close"),
                                        .init(key: "⎋", label: "Close")]
            return rows + [help, menu, display]
        }
        // `r` picks from what is filed: with nothing filed it does nothing, so
        // it isn't listed (the Inbox's own `r`, a random draft, is its list's).
        let random: [ShortcutHint] = (model.store?.archiveEntries.isEmpty ?? true) ? [] : [.init(key: "r", label: "Random")]
        // The root's letters work from lists and open entries too.
        let go = ShortcutHint(key: "n i l /", label: "New Inbox Look Search")
        let tail: [ShortcutHint] = [.init(key: ",", label: "Settings"), help, menu, display]
        switch model.content {
        case .idle:
            // ↑/↓ from here go to the Journal's first or last entry.
            let first: [ShortcutHint] = [.init(key: "n", label: "New"), .init(key: "↩", label: "Write"), .init(key: "↑↓", label: "Journal"),
                                         .init(key: "i", label: "Inbox"), .init(key: "j", label: "Journal"),
                                         .init(key: "l", label: "Look back"), .init(key: "/", label: "Search")]
            let rest: [ShortcutHint] = [.init(key: "p", label: "Prompt")] + tail
            return first + random + rest
        case .browsing(let listTitle, let rows, _, _, _):
            // An empty list has nothing for the row keys to act on, and leaves
            // its letters to the root: `j` is the Journal again, not "down".
            if rows.isEmpty, listTitle != "Search" {
                let go: ShortcutHint = .init(key: "n i j l /", label: "New Inbox Journal Look Search")
                return [DeskEscape.list.hint] + random + (listTitle == "Journal" ? journalKeys : []) + [go] + tail
            }
            // Esc goes home from any list; Search is a sheet, so it closes that first.
            let base: [ShortcutHint] = [.init(key: "↑↓ j k", label: "Move"), .init(key: "↩", label: "Open"),
                                        (listTitle == "Search" ? DeskEscape.sheet : DeskEscape.list).hint]
            switch listTitle {
            case "Inbox":
                // A random draft, as the Inbox's own Random does.
                let keys: [ShortcutHint] = [.init(key: "r", label: "Random"), .init(key: "f", label: "File"), .init(key: "e", label: "Edit"), .init(key: "*", label: "Star"),
                               .init(key: "t", label: "Time"), .init(key: "d", label: "Delete"), go]
                return base + keys + tail
            case "Journal":
                let keys: [ShortcutHint] = [.init(key: "e", label: "Edit"), .init(key: "u", label: "Inbox"), .init(key: "*", label: "Star"),
                               .init(key: "t", label: "Time"), .init(key: "d", label: "Delete")] + journalKeys + [go]
                return base + random + keys + tail
            case "Search":
                // The search sheet keeps the app's letters away (they type).
                if model.search?.typing ?? true {
                    // ↩ goes to the results, when there are any.
                    let results: [ShortcutHint] = rows.isEmpty ? [] : [.init(key: "↩", label: "Results")]
                    let close: [ShortcutHint] = [.init(key: "⎋", label: "Close"), menu, display]
                    return [ShortcutHint(key: "Type", label: "To search")] + results + close
                }
                let query: [ShortcutHint] = [.init(key: "/", label: "Query")]
                // Out of the field with nothing found: back to the query, or out.
                if rows.isEmpty { return query + [DeskEscape.sheet.hint, help, menu, display] }
                return base + query + [help, menu, display]
            default:
                return base + random + [go] + tail
            }
        case .composing(_, _, _, _, let inTitle):
            // No `?` or `,` here: with the editor focused they type.
            let chords: [ShortcutHint] = [.init(key: "^J", label: "File"), .init(key: "^S", label: "Save"), .init(key: "^T", label: "Date"),
                    .init(key: "^F", label: "Focus"), .init(key: "^P", label: "Prompt"),
                    .init(key: "^U", label: inTitle ? "Text" : "Title"), .init(key: "^D", label: "Discard"),
                    .init(key: "⎋", label: "Done")]
            return chords + [menu, display]
        case .editing(_, _, _, _, _, let isDraft, let inTitle):
            let file: [ShortcutHint] = isDraft ? [.init(key: "^J", label: "File")] : []
            let chords: [ShortcutHint] = [.init(key: "^S", label: "Save"), .init(key: "^T", label: "Date"),
                                          .init(key: "^F", label: "Focus"), .init(key: "^P", label: "Prompt"),
                                          .init(key: "^U", label: inTitle ? "Text" : "Title")]
            let discard: [ShortcutHint] = isDraft ? [.init(key: "^D", label: "Discard")] : []
            return file + chords + discard + [ShortcutHint(key: "⎋", label: "Back"), menu, display]
        case .reading(_, _, let text, _, let isDraft):
            let move: ShortcutHint = isDraft ? .init(key: "f", label: "File") : .init(key: "u", label: "Inbox")
            let plays = MediaLinks.paths(in: text).contains { MediaKind(path: $0) != .image }
            let first: [ShortcutHint] = [.init(key: "↑↓ j k", label: "Scroll"), .init(key: "e", label: "Edit")]
                + (plays ? [.init(key: "space", label: playback.current == nil ? "Play" : "Stop")] : [])
            let rest: [ShortcutHint] = [move, .init(key: "*", label: "Star"),
                    .init(key: "t", label: "Time"), .init(key: "d", label: "Delete"), DeskEscape.entry.hint, go]
            return first + random + rest + tail
        }
    }
}

// MARK: - Confirmations

/// A question the keyboard answers on the monitor: "Delete this draft?" over the
/// page, ↵ to go ahead, Esc to cancel. The phone's confirmation dialogs sit on the
/// dimmed phone in desk mode, where the hardware keyboard can't answer them, so
/// while the monitor is available (`isAvailable`, as the date picker) every
/// confirmation asks here instead; without one the phone's dialogs are untouched.
/// While it is up it takes every key, so nothing beneath acts behind it.
/// Unplugging, pausing or locking cancels it. A singleton, like `DeskDatePicker`,
/// because the monitor's window can't reach the app scene's views.
@MainActor final class DeskConfirm: ObservableObject {
    static let shared = DeskConfirm()

    struct Request: Equatable {
        /// The page it was asked from ("Inbox"), over the question.
        var kicker: String
        var question: String
        /// What it is about: the entry's title or first line.
        var detail: String = ""
        /// When that entry is, beside the kicker.
        var when: String = ""
        /// What happens, when the question doesn't say.
        var note: String = ""
        /// ↵'s word: "Delete", "Discard".
        var action: String
    }

    @Published private(set) var request: Request?
    /// A write that failed: said on the panel, which stays up.
    @Published private(set) var error: String?
    var isOpen: Bool { request != nil }

    private var onConfirm: (() -> String?)?
    private var onClose: (() -> Void)?
    private var owner: UUID?
    private let routerID = UUID()

    /// The monitor is showing things: connected, not paused, not behind App Lock.
    var isAvailable: Bool { DeskDatePicker.shared.isAvailable }

    /// Ask on the monitor if it is available, and say whether it did: false
    /// leaves the caller to ask on the phone as before. `onConfirm` does the
    /// thing and returns an error to show, or nil to close; `onClose` runs
    /// however it closes. `owner` lets a page cancel only its own question.
    @discardableResult
    func ask(_ request: Request, owner: UUID? = nil, onConfirm: @escaping () -> String?,
             onClose: (() -> Void)? = nil) -> Bool {
        guard isAvailable else { return false }
        open(request, owner: owner, onConfirm: onConfirm, onClose: onClose)
        return true
    }

    func open(_ request: Request, owner: UUID? = nil, onConfirm: @escaping () -> String?,
              onClose: (() -> Void)? = nil) {
        DeskDatePicker.shared.cancel()
        ExternalSettingsModel.shared.close()
        close()
        self.request = request
        error = nil
        self.owner = owner
        self.onConfirm = onConfirm
        self.onClose = onClose
        KeyCommandRouter.shared.register(routerID, QuireKeyHandlers(
            moveUp: {}, moveDown: {},
            open: { [weak self] in self?.confirm() },
            clear: { [weak self] in self?.cancel() },
            // Every letter is the panel's while it is up: a second `d`, `f` or
            // `n` beneath it never fires.
            key: { _ in true }))
    }

    func cancel() { close() }

    /// Cancel only if `owner` asked it (a page going away).
    func cancel(owner: UUID) { if self.owner == owner { close() } }

    private func confirm() {
        guard isOpen, let run = onConfirm else { return }
        if let failed = run() { error = failed; return }
        close()
    }

    private func close() {
        guard isOpen else { return }
        request = nil
        error = nil
        owner = nil
        KeyCommandRouter.shared.unregister(routerID)
        onConfirm = nil
        let done = onClose
        onClose = nil
        done?()
    }

    /// An entry as the panel names it: its title, else its first line.
    static func describe(_ entry: Entry) -> String {
        entry.qTitle.isEmpty ? "Untitled" : entry.qTitle
    }

    static func when(_ entry: Entry) -> String {
        "\(QDate.shortDay(entry.date)) · \(QDate.time(entry.ts))"
    }
}

/// `DeskConfirm`'s question over the page, in Quire's design: the question, the
/// entry it is about, and the two keys that answer it.
private struct DeskConfirmOverlay: View {
    let metrics: ExternalDisplayMetrics
    @ObservedObject private var confirm = DeskConfirm.shared
    @ObservedObject private var model = ExternalDisplayModel.shared
    @ObservedObject private var appLock = AppLockManager.shared
    @Environment(\.quire) private var q

    var body: some View {
        if let request = confirm.request, !model.isPaused, !appLock.showsVeil {
            ZStack {
                q.pageColor.opacity(0.82)
                card(request)
            }
            .transition(.opacity)
        }
    }

    @ViewBuilder private func card(_ r: DeskConfirm.Request) -> some View {
        if q.desk == "broadsheet" { pressCard(r) } else { plainCard(r) }
    }

    /// Press: a card ruled in ink under a heavy rule of dots; ↩ fills with the
    /// dot screen, its label on a knock-out.
    private func pressCard(_ r: DeskConfirm.Request) -> some View {
        let u = metrics.text / 34.56
        return VStack(alignment: .leading, spacing: 0) {
            QDotScreen(size: .l).frame(height: 12)
            VStack(alignment: .leading, spacing: 14 * u) {
                HStack(alignment: .firstTextBaseline) {
                    Text(r.kicker.uppercased()).font(q.ui(13 * u, weight: .semibold)).tracking(3 * u).foregroundStyle(q.mutedColor)
                    Spacer()
                    Text(r.when).font(q.mono(15 * u)).foregroundStyle(q.mutedColor)
                }
                Text(r.question).font(QuireFont.zilla(56 * u, weight: .bold)).lineLimit(2).minimumScaleFactor(0.6)
                if !r.detail.isEmpty {
                    Text(r.detail).font(q.writing(24 * u, italic: true)).lineLimit(2)
                }
                if !r.note.isEmpty {
                    Text(r.note).font(q.ui(16 * u)).foregroundStyle(q.mutedColor).lineLimit(2)
                }
                if let error = confirm.error {
                    Text(error).font(q.ui(16 * u)).foregroundStyle(q.spotColor).lineLimit(3)
                }
            }
            .padding(.horizontal, 40 * u).padding(.top, 30 * u)
            QDotRule().padding(.horizontal, 40 * u).padding(.top, 26 * u)
            HStack(spacing: 18 * u) {
                HStack(spacing: 8 * u) {
                    Text("↩").font(q.mono(17 * u))
                    Text(r.action).font(q.ui(17 * u, weight: .semibold))
                }
                .padding(.horizontal, 8 * u).padding(.vertical, 2 * u)
                .background(Color(hex: q.card))
                .padding(.horizontal, 14 * u).frame(minHeight: 52 * u)
                .background(QDotScreen(size: .l))
                .overlay(Rectangle().strokeBorder(q.inkColor, lineWidth: 1.5))
                HStack(spacing: 8 * u) {
                    Text("⎋").font(q.mono(17 * u))
                    Text("Cancel").font(q.ui(17 * u))
                }
                .padding(.horizontal, 22 * u).frame(minHeight: 52 * u)
                .overlay(Rectangle().strokeBorder(q.lineColor, lineWidth: 1.5))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 40 * u).padding(.top, 22 * u).padding(.bottom, 30 * u)
        }
        .foregroundStyle(q.inkColor)
        .frame(width: 820 * u)
        .background(Color(hex: q.card))
        .overlay(Rectangle().strokeBorder(q.inkColor, lineWidth: 1.5))
    }

    private func plainCard(_ r: DeskConfirm.Request) -> some View {
        VStack(alignment: .leading, spacing: metrics.gap * 0.7) {
            DeskHeader(kicker: r.kicker, title: r.question, trailing: r.when, metrics: metrics)
            if !r.detail.isEmpty {
                Text(r.detail).font(q.writing(metrics.text * 0.9, italic: true)).foregroundStyle(q.inkColor)
                    .lineLimit(2)
            }
            if !r.note.isEmpty {
                Text(r.note).font(q.ui(metrics.caption)).foregroundStyle(q.mutedColor).lineLimit(2)
            }
            if let error = confirm.error {
                Text(error).font(q.ui(metrics.caption)).foregroundStyle(q.accentColor).lineLimit(3)
            }
            Rectangle().fill(q.lineColor).frame(height: 1)
            HStack(spacing: metrics.gap) {
                key("↩", r.action, emphasised: true)
                key("⎋", "Cancel", emphasised: false)
                Spacer(minLength: 0)
            }
        }
        .padding(metrics.padding * 0.6)
        .frame(width: min(metrics.text * 20, 900))
        .background(q.pageColor)
        .overlay(Rectangle().strokeBorder(q.lineColor, lineWidth: 1))
        .shadow(color: .black.opacity(0.16), radius: metrics.gap, y: metrics.gap * 0.3)
    }

    private func key(_ glyph: String, _ label: String, emphasised: Bool) -> some View {
        HStack(spacing: metrics.caption * 0.5) {
            Text(glyph).font(q.mono(metrics.caption, weight: .medium))
            Text(q.caps(label)).font(q.ui(metrics.text * 0.7, weight: emphasised ? .semibold : .regular))
        }
        .foregroundStyle(emphasised ? q.onSignalColor : q.inkColor)
        .padding(.horizontal, metrics.caption * 0.9).padding(.vertical, metrics.caption * 0.45)
        .background(emphasised ? q.signalColor : Color.clear)
        .overlay(Rectangle().strokeBorder(emphasised ? Color.clear : q.lineColor, lineWidth: 1))
    }
}

// MARK: - Pieces

/// The date picker of desk mode (`DeskDatePicker`), over whatever page is up:
/// a month on the day ↵ would set, today ringed, the entry's day dotted, and
/// the time with how to change it. On Quire's pages only, in the monitor's
/// theme: hidden mode has `VSDatePicker`, and the phone shows nothing of it.
private struct DeskDateOverlay: View {
    let metrics: ExternalDisplayMetrics
    @ObservedObject private var picker = DeskDatePicker.shared
    @ObservedObject private var model = ExternalDisplayModel.shared
    @ObservedObject private var appLock = AppLockManager.shared
    @Environment(\.quire) private var q

    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_GB"); f.dateFormat = format; return f
    }
    private static let day = formatter("EEEE d MMMM yyyy")
    private static let month = formatter("MMMM yyyy")

    var body: some View {
        if picker.isOpen, !model.isPaused, !appLock.showsVeil {
            ZStack {
                q.pageColor.opacity(0.82)
                card
            }
            .transition(.opacity)
        }
    }

    private var card: some View {
        let calendar = Calendar.current
        let chosen = picker.date
        let days = DeskDatePicker.grid(for: chosen, calendar: calendar)
        let month = calendar.component(.month, from: chosen)
        let cell = metrics.text * 1.9
        return VStack(alignment: .leading, spacing: metrics.gap * 0.7) {
            DeskHeader(kicker: "Change date and time", title: "When", metrics: metrics)
            Text(picker.title.isEmpty ? "Untitled" : picker.title)
                .font(q.writing(metrics.text * 0.8, italic: true)).foregroundStyle(q.mutedColor).lineLimit(1)
            HStack(alignment: .firstTextBaseline) {
                Text(q.caps(Self.month.string(from: chosen))).font(q.display(metrics.text * 1.05))
                Spacer(minLength: metrics.caption)
                Text(picker.timeText + (picker.typed.isEmpty ? "" : "|"))
                    .font(q.mono(metrics.text * 1.05, weight: .medium))
                    .foregroundStyle(q.accentColor)
            }
            VStack(spacing: metrics.caption * 0.2) {
                HStack(spacing: 0) {
                    ForEach(Array(DeskDatePicker.weekdayInitials(calendar).enumerated()), id: \.offset) { _, initial in
                        Text(initial).frame(width: cell)
                    }
                }
                .font(q.label(metrics.caption, weight: .medium)).foregroundStyle(q.mutedColor)
                ForEach(0..<6, id: \.self) { week in
                    HStack(spacing: 0) {
                        ForEach(days[(week * 7)..<(week * 7 + 7)], id: \.self) { date in
                            dayCell(date, size: cell,
                                    selected: calendar.isDate(date, inSameDayAs: chosen),
                                    isToday: calendar.isDateInToday(date),
                                    isOriginal: calendar.isDate(date, inSameDayAs: picker.original),
                                    inMonth: calendar.component(.month, from: date) == month)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            Rectangle().fill(q.lineColor).frame(height: 1)
            Text(Self.day.string(from: chosen) + " · " + picker.timeText)
                .font(q.writing(metrics.text * 0.8))
            Text(DeskDatePicker.timePrompt)
                .font(q.ui(metrics.caption)).foregroundStyle(q.mutedColor).lineLimit(1).minimumScaleFactor(0.7)
            Text("Now \(JournalStore.ts(from: picker.original))  →  \(JournalStore.ts(from: chosen))")
                .font(q.mono(metrics.caption)).foregroundStyle(q.mutedColor).lineLimit(1).minimumScaleFactor(0.7)
            if let error = picker.error {
                Text(error).font(q.ui(metrics.caption)).foregroundStyle(q.accentColor).lineLimit(2)
            }
        }
        .padding(metrics.padding * 0.6)
        .frame(width: cell * 7 + metrics.padding * 1.2)
        .background(q.pageColor)
        .overlay(Rectangle().strokeBorder(q.lineColor, lineWidth: 1))
        .shadow(color: .black.opacity(0.16), radius: metrics.gap, y: metrics.gap * 0.3)
    }

    private func dayCell(_ date: Date, size: CGFloat, selected: Bool, isToday: Bool,
                         isOriginal: Bool, inMonth: Bool) -> some View {
        ZStack {
            if selected {
                Circle().fill(q.accentColor)
            } else if isToday {
                Circle().strokeBorder(q.accentColor, lineWidth: max(2, metrics.caption * 0.12))
            }
            Text("\(Calendar.current.component(.day, from: date))")
                .font(q.mono(metrics.text * 0.75, weight: selected || isToday ? .medium : .regular))
                .foregroundStyle(selected ? q.onAccentColor : inMonth ? q.inkColor : q.faintColor)
            if isOriginal && !selected {
                Circle().fill(q.accentColor).frame(width: size * 0.12, height: size * 0.12).offset(y: size * 0.3)
            }
        }
        .frame(width: size * 0.9, height: size * 0.9)
        .frame(width: size, height: size)
    }
}

/// ⌘K on Quire's pages: the menu over the page, in the monitor's theme.
private struct DeskCommandOverlay: View {
    let metrics: ExternalDisplayMetrics
    @ObservedObject private var commands = QuireCommandMenu.host
    @ObservedObject private var model = ExternalDisplayModel.shared
    @ObservedObject private var appLock = AppLockManager.shared
    @Environment(\.quire) private var q

    var body: some View {
        if let menu = commands.menu, commands.onMonitor, !model.isPaused, !appLock.showsVeil {
            ZStack(alignment: .top) {
                q.pageColor.opacity(0.82)
                CommandMenuPanel(menu: menu, z: metrics.text / 24).padding(.top, metrics.padding)
            }
        }
    }
}

/// A notice from ⌘K on the monitor, in Quire's own dress: the page's colour
/// over a hairline, failures in the accent. "Finish on the phone" says what to do there.
struct DeskNoticeCard: View {
    let notice: CommandNotice
    let metrics: ExternalDisplayMetrics
    @Environment(\.quire) private var q

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: metrics.caption * 0.8) {
            Image(systemName: notice.symbol).font(.system(size: metrics.caption, weight: .medium))
                .foregroundStyle(q.accentColor).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: metrics.caption * 0.2) {
                Text(notice.text).font(q.ui(metrics.caption * 1.1, weight: .medium))
                    .foregroundStyle(notice.kind == .failure ? q.accentColor : q.inkColor)
                if let detail = notice.detail {
                    Text(detail).font(q.ui(metrics.caption * 0.95)).foregroundStyle(q.mutedColor)
                }
            }
        }
        .padding(.horizontal, metrics.caption * 1.2).padding(.vertical, metrics.caption * 0.8)
        .frame(maxWidth: metrics.caption * 40, alignment: .leading)
        .background(q.pageColor)
        .overlay(Rectangle().strokeBorder(notice.kind == .failure ? q.accentColor : q.lineColor, lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: metrics.caption * 0.8, y: metrics.caption * 0.2)
        .accessibilityElement(children: .combine)
    }
}

/// The keys along the bottom, over a hairline. Hidden with `?`.
private struct DeskHintBar: View {
    let hints: [ShortcutHint]
    let metrics: ExternalDisplayMetrics
    @Environment(\.quire) private var q
    @AppStorage(ShortcutHints.key) private var showHints = true

    var body: some View {
        if showHints && !hints.isEmpty && q.desk == "broadsheet" {
            // Press: a printed footer, centred under a rule of dots.
            VStack(spacing: metrics.caption * 0.6) {
                QDotRule().padding(.horizontal, metrics.padding)
                ViewThatFits(in: .horizontal) {
                    pressRow(size: metrics.caption * 0.78)
                    pressRow(size: metrics.caption * 0.66)
                    pressRow(size: metrics.caption * 0.56)
                }
                .padding(.horizontal, metrics.padding)
                .padding(.bottom, metrics.caption * 0.9)
            }
        } else if showHints && !hints.isEmpty {
            VStack(spacing: 0) {
                Rectangle().fill(q.lineColor).frame(height: 1)
                // Every key must show: a long list at a large size steps down
                // rather than running off the edge.
                ViewThatFits(in: .horizontal) {
                    row(size: metrics.caption, gap: 1.7)
                    row(size: metrics.caption * 0.85, gap: 1.1)
                    row(size: metrics.caption * 0.72, gap: 0.8)
                }
                .padding(.horizontal, metrics.padding)
                .padding(.vertical, metrics.caption * 0.9)
            }
        }
    }
}

extension DeskHintBar {
    fileprivate func pressRow(size: CGFloat) -> some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            ForEach(Array(hints.enumerated()), id: \.element.id) { i, hint in
                if i > 0 { Text("·").font(q.mono(size)).foregroundStyle(q.lineColor).padding(.horizontal, size * 0.85) }
                HStack(spacing: size * 0.43) {
                    Text(hint.key).font(q.mono(size, weight: .medium)).foregroundStyle(q.inkColor)
                    Text(hint.label).font(q.mono(size)).foregroundStyle(q.mutedColor)
                }
                .tracking(size * 0.04)
                .fixedSize()
            }
            Spacer(minLength: 0)
        }
        .lineLimit(1)
    }

    fileprivate func row(size: CGFloat, gap: CGFloat) -> some View {
        HStack(spacing: size * gap) {
            ForEach(hints) { hint in
                HStack(spacing: size * 0.45) {
                    if q.desk == "columns" {
                        // Stipple: each key in a hairline box.
                        Text(hint.key).font(q.ui(size, weight: .semibold)).foregroundStyle(q.inkColor)
                            .padding(.horizontal, size * 0.43).padding(.vertical, size * 0.07)
                            .overlay(RoundedRectangle(cornerRadius: size * 0.28).stroke(q.lineColor, lineWidth: 1))
                    } else {
                        Text(hint.key).font(q.mono(size, weight: .medium)).foregroundStyle(q.accentColor)
                    }
                    Text(q.caps(hint.label)).font(q.label(size * 0.9)).tracking(q.isMarathon ? 1.2 : 0)
                        .foregroundStyle(q.mutedColor)
                }
                .fixedSize()
            }
            Spacer(minLength: 0)
        }
        .lineLimit(1)
    }
}

private struct DeskNotice: View {
    let title: String
    let line: String
    let metrics: ExternalDisplayMetrics
    @Environment(\.quire) private var q

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.gap * 0.5) {
            Spacer()
            Text(q.caps(title)).font(q.display(metrics.title * 1.4)).foregroundStyle(q.inkColor)
            Rectangle().fill(q.accentColor).frame(width: metrics.text * 3, height: max(2, q.ruleH))
            Text(line).font(q.writing(metrics.text * 0.8, italic: true)).foregroundStyle(q.mutedColor)
            Spacer()
        }
        .padding(metrics.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The eyebrow, the title and the short accent rule every desk page starts with.
struct DeskHeader: View {
    let kicker: String
    let title: String
    var trailing: String = ""
    let metrics: ExternalDisplayMetrics
    @Environment(\.quire) private var q

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.caption * 0.6) {
            HStack(alignment: .firstTextBaseline) {
                Text(q.caps(kicker)).font(q.label(metrics.caption, weight: .medium))
                    .tracking(metrics.caption * 0.16).foregroundStyle(q.mutedColor)
                Spacer(minLength: metrics.caption)
                if !trailing.isEmpty {
                    Text(trailing).font(q.mono(metrics.caption)).foregroundStyle(q.mutedColor)
                }
            }
            .lineLimit(1)
            if !title.isEmpty {
                Text(q.caps(title)).font(q.display(metrics.title * 1.25)).foregroundStyle(q.inkColor)
                    .lineLimit(2).minimumScaleFactor(0.6)
            }
            Rectangle().fill(q.accentColor).frame(width: metrics.text * 2.4, height: max(2, q.ruleH))
                .padding(.top, metrics.caption * 0.3)
        }
    }
}

// MARK: - Today (idle)

private struct DeskToday: View {
    let metrics: ExternalDisplayMetrics
    @EnvironmentObject private var store: JournalStore
    @Environment(\.quire) private var q
    @AppStorage(QuirePrompts.offsetKey, store: QuirePrompts.defaults) private var promptOffset = 0

    private var prompt: String { QuirePrompts.prompt(offset: promptOffset) }

    private var readouts: [(value: String, label: String, accent: Bool)] {
        let s = store.stats()
        return [("\(s.currentStreak)", "day streak", true),
                ("\(s.entries)", "entries", false),
                ("\(Self.short(s.words))", "words", false),
                ("\(store.inboxDrafts.count)", store.inboxDrafts.count == 1 ? "draft waiting" : "drafts waiting", store.inboxDrafts.count > 0)]
    }

    private static func short(_ n: Int) -> String {
        if n >= 1_000_000 { return String(format: "%.1fm", Double(n) / 1_000_000) }
        if n >= 10_000 { return "\(n / 1000)k" }
        if n >= 1_000 { return String(format: "%.1fk", Double(n) / 1000) }
        return "\(n)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.gap) {
            HStack(alignment: .firstTextBaseline) {
                Text("Quire").font(q.writing(metrics.text * 0.95, italic: true))
                Spacer()
            }
            DeskHeader(kicker: QDate.longDay(), title: "Today", metrics: metrics)
            HStack(alignment: .top, spacing: 0) {
                ForEach(Array(readouts.enumerated()), id: \.offset) { _, r in
                    VStack(alignment: .leading, spacing: metrics.caption * 0.4) {
                        Text(r.value).font(q.display(metrics.title * 1.15))
                            .foregroundStyle(r.accent ? q.accentColor : q.inkColor)
                        Text(q.caps(r.label)).font(q.label(metrics.caption)).tracking(metrics.caption * 0.12)
                            .foregroundStyle(q.mutedColor)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            VStack(alignment: .leading, spacing: metrics.caption * 0.6) {
                Rectangle().fill(q.lineColor).frame(height: 1)
                HStack(alignment: .firstTextBaseline, spacing: metrics.caption) {
                    Text("Begin a new entry").font(q.writing(metrics.text * 1.1))
                    Text("n").font(q.mono(metrics.caption, weight: .medium)).foregroundStyle(q.accentColor)
                }
                Text(prompt).font(q.writing(metrics.text * 0.8, italic: true)).foregroundStyle(q.mutedColor)
                    .lineLimit(2)
                Rectangle().fill(q.lineColor).frame(height: 1)
            }
            if let past = store.qOnThisDay().first {
                VStack(alignment: .leading, spacing: metrics.caption * 0.4) {
                    Text(q.caps("On this day · " + String(past.date.prefix(4))))
                        .font(q.label(metrics.caption, weight: .medium)).foregroundStyle(q.mutedColor)
                    ForEach(past.entries.prefix(2)) { entry in
                        Text(entry.qTitle.isEmpty ? "Untitled" : entry.qTitle)
                            .font(q.writing(metrics.text * 0.85)).lineLimit(2)
                        if !entry.tags.isEmpty {
                            Text(entry.qTagLine).font(q.mono(metrics.caption)).foregroundStyle(q.accentColor).lineLimit(1)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(metrics.padding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

    }
}

// MARK: - Browsing

/// The list as arrowed through on the keyboard, with the selected entry beside it.
private struct DeskBrowse: View {
    let listTitle: String
    let rows: [ExternalRow]
    let selected: Int
    let offset: Int
    let total: Int
    let metrics: ExternalDisplayMetrics
    @Environment(\.quire) private var q
    @ObservedObject private var model = ExternalDisplayModel.shared

    private var current: ExternalRow? { rows.indices.contains(selected) ? rows[selected] : nil }
    /// Search's own field, on the phone: what's being typed is shown here.
    private var search: DeskSearch? { listTitle == "Search" ? model.search : nil }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > 1000
            HStack(alignment: .top, spacing: metrics.padding) {
                list.frame(width: wide ? geo.size.width * 0.46 : geo.size.width - metrics.padding * 2)
                if wide, let row = current { preview(row) }
            }
            .padding(metrics.padding)
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: metrics.caption) {
            DeskHeader(kicker: rows.isEmpty ? "No entries" : "\(offset + selected + 1) of \(total)", title: listTitle, metrics: metrics)
            if let search { searchLine(search) }
            if rows.isEmpty {
                Text(search.map { $0.query.isEmpty ? "Type to search everything." : "Nothing matches that." } ?? "No entries here yet.")
                    .font(q.writing(metrics.text)).foregroundStyle(q.mutedColor)
            }
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in
                            if i == 0 || rows[i - 1].date.prefix(7) != row.date.prefix(7) {
                                Text(q.caps(QDate.monthYear(row.date))).font(q.label(metrics.caption, weight: .medium))
                                    .tracking(metrics.caption * 0.16).foregroundStyle(q.mutedColor)
                                    .padding(.top, i == 0 ? 0 : metrics.gap * 0.6).padding(.bottom, metrics.caption * 0.4)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .overlay(alignment: .bottom) { Rectangle().fill(q.lineColor).frame(height: 1) }
                            }
                            rowView(row, on: i == selected).id(row.id)
                        }
                    }
                }
                // The row, not its place: the rows sent are a window on a long list,
                // so the selection can move with its place in the window unchanged.
                .onChange(of: current?.id) { _, id in
                    if let id {
                        withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : .easeOut(duration: 0.12)) {
                            proxy.scrollTo(id, anchor: .center)
                        }
                    }
                }
                .onAppear { if rows.indices.contains(selected) { proxy.scrollTo(rows[selected].id, anchor: .center) } }
            }
        }
    }

    private func searchLine(_ search: DeskSearch) -> some View {
        HStack(spacing: 1) {
            Text(search.query).font(q.writing(metrics.text * 0.9)).foregroundStyle(q.inkColor)
                .lineLimit(1).truncationMode(.head)
            if search.typing { Caret(font: q.writing(metrics.text * 0.9), color: q.accentColor) }
        }
            .padding(.bottom, metrics.caption * 0.4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) { Rectangle().fill(q.lineColor).frame(height: 1) }
    }

    private func rowView(_ row: ExternalRow, on: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: metrics.caption) {
            Text(QDate.fullDay(row.date).uppercased()).font(q.label(metrics.caption * 0.85)).tracking(metrics.caption * 0.1)
                .foregroundStyle(on ? q.accentColor : q.mutedColor)
                .frame(width: metrics.text * 4.6, alignment: .leading)
            Text(row.title.isEmpty ? AttributedString("Untitled") : QMarkdown.emphasis(row.title))
                .font(q.writing(metrics.text * 0.78, italic: row.title.isEmpty))
                .foregroundStyle(row.title.isEmpty ? q.mutedColor : q.inkColor).lineLimit(1)
            Spacer(minLength: 0)
            if row.starred { Text("★").font(q.ui(metrics.caption)).foregroundStyle(q.spotColor) }
        }
        .padding(.vertical, metrics.caption * 0.55).padding(.horizontal, metrics.caption * 0.6)
        .background(on ? q.accentSoftColor : Color.clear)
        .overlay(alignment: .leading) { if on { Rectangle().fill(q.accentColor).frame(width: max(3, metrics.caption * 0.2)) } }
    }

    private func preview(_ row: ExternalRow) -> some View {
        VStack(alignment: .leading, spacing: metrics.caption) {
            Text(q.caps(QDate.fullDay(row.date) + (row.time.isEmpty ? "" : " · " + row.time)))
                .font(q.label(metrics.caption, weight: .medium)).tracking(metrics.caption * 0.16).foregroundStyle(q.mutedColor)
            Text(row.title.isEmpty ? AttributedString("Untitled") : QMarkdown.emphasis(row.title))
                .font(q.display(metrics.title * 0.9)).lineLimit(3)
            Rectangle().fill(q.accentColor).frame(width: metrics.text * 2, height: max(2, q.ruleH))
            Text(row.body).font(q.writing(metrics.text * 0.8)).foregroundStyle(q.inkColor.opacity(0.9))
                .lineSpacing(metrics.text * 0.25).lineLimit(14)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.leading, metrics.padding * 0.5)
        .overlay(alignment: .leading) { Rectangle().fill(q.lineColor).frame(width: 1) }
    }
}

// MARK: - An entry (reading and writing share one page)

private struct DeskEntry: View {
    let title: String
    let date: Date
    let text: String
    let isStarred: Bool
    /// Writing: the body is the editor's live text with a caret. Reading: the
    /// rendered entry, media inline.
    let live: Bool
    let caret: Int?
    /// The phone's cursor is in the title field: the caret is drawn there.
    var inTitle = false
    let metrics: ExternalDisplayMetrics
    @Environment(\.quire) private var q

    private static let stamp: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_GB"); f.dateFormat = "EEEE d MMMM yyyy · HH:mm"; return f
    }()

    private var displayTitle: String { Entry.strippingStarMarker(title) }
    private var starred: Bool { isStarred || Entry.hasStarMarker(title) }
    private var tags: [String] { JournalParser.splitTags(title + "\n" + text) }
    private var words: Int { text.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" }).count }

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.gap) {
            if live && inTitle {
                titleBeingWritten
            } else {
                DeskHeader(kicker: Self.stamp.string(from: date) + (starred ? "  ★" : ""),
                           title: displayTitle.isEmpty ? "" : displayTitle, metrics: metrics)
            }
            bodyText.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            HStack(alignment: .firstTextBaseline) {
                Text(tags.joined(separator: "  ")).foregroundStyle(q.accentColor).lineLimit(1)
                Spacer(minLength: metrics.caption)
                Text(words == 1 ? "1 word" : "\(words) words").foregroundStyle(q.mutedColor)
            }
            .font(q.mono(metrics.caption))
        }
        .padding(metrics.padding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// The header while the title is being typed: the title as it stands (or
    /// the field's "Title" placeholder) with a blinking caret after it, as the
    /// body has its own.
    private var titleBeingWritten: some View {
        VStack(alignment: .leading, spacing: metrics.caption * 0.6) {
            Text(q.caps(Self.stamp.string(from: date) + (starred ? "  ★" : "")))
                .font(q.label(metrics.caption, weight: .medium))
                .tracking(metrics.caption * 0.16).foregroundStyle(q.mutedColor).lineLimit(1)
            TimelineView(.periodic(from: .now, by: 0.55)) { context in
                let on = Int(context.date.timeIntervalSinceReferenceDate / 0.55) % 2 == 0
                if displayTitle.isEmpty {
                    // Before the placeholder, where the phone's cursor sits.
                    HStack(spacing: metrics.caption * 0.3) {
                        Rectangle().fill(q.accentColor)
                            .frame(width: max(2, metrics.title * 0.08), height: metrics.title * 1.25)
                            .opacity(on ? 1 : 0)
                        Text("Title").font(q.display(metrics.title * 1.25)).foregroundStyle(q.faintColor)
                    }
                } else {
                    // After the words, wrapping with them.
                    HStack(alignment: .lastTextBaseline, spacing: 1) {
                        Text(q.caps(displayTitle)).foregroundColor(q.inkColor)
                            .font(q.display(metrics.title * 1.25))
                        Caret(font: q.display(metrics.title * 1.25), color: q.accentColor,
                              width: max(2, metrics.title * 0.08))
                            .opacity(on ? 1 : 0)
                    }
                }
            }
            .lineLimit(2).minimumScaleFactor(0.6)
            Rectangle().fill(q.accentColor).frame(width: metrics.text * 2.4, height: max(2, q.ruleH))
                .padding(.top, metrics.caption * 0.3)
        }
    }

    /// Between the body's lines, the same written and read: a read page that
    /// set its lines tighter than the editor did made an edit look like it had
    /// lost the entry's spacing.
    private var lineGap: CGFloat { metrics.text * 0.3 }

    @ViewBuilder private var bodyText: some View {
        if live {
            WritingTextEditor(text: .constant(text), fontRaw: q.editorFontName,
                              size: metrics.text, textColor: q.inkColor,
                              lineSpacing: lineGap, accent: q.accentColor,
                              mirror: true, mirrorCaret: inTitle ? nil : caret)
        } else {
            ScrollView {
                // Photos through the downsampling cache, no larger than a monitor
                // shows: a full-size decode of each one, on the main thread and
                // again whenever the page was redrawn, held the monitor up.
                MediaBody(text: text, font: q.writing(metrics.text), textColor: q.inkColor, lineSpacing: lineGap, contentPadding: 0,
                          onUpdateText: nil, thumbnailSide: 2048, mediaScale: max(1, metrics.text / 20),
                          answersMenu: true)
                    .background(QScrollAttach(handle: ExternalDisplayModel.shared.pageScroll))
            }
        }
    }

}

#endif
