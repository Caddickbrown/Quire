//
//  DeskLooks.swift
//  Quire
//
//  The monitor in Press and Stipple (`desk` in themes.json): pages laid out for
//  the big screen in each theme's own way, over the same content, keys and
//  hint bar as the usual desk (DeskViews.swift). Other themes never come here.
//
//  Press ("broadsheet"): a printed page. A masthead line (the mark, the date,
//  where you are) over a heavy rule of the dot screen; an entry set wide in two
//  columns with a drop cap, its picture in the second; the Journal as an index
//  with a preview beside it.
//
//  Stipple ("columns"): three columns. A tree down the left (Today, Inbox, the
//  Journal by month, Look back), the reading column with the dithered band and
//  its drift, and a rail on the right with the details and On this day.
//
//  Sizes are the artboards' (1920 × 1080 at Regular) times `u`, which follows
//  the monitor's text size; the dot screen's dots stay in points.
//

#if os(iOS)

import SwiftUI

/// The artboards' pixel at this monitor's size: 1 on a 1080p panel at Regular.
private func unit(_ metrics: ExternalDisplayMetrics) -> CGFloat { metrics.text / 34.56 }

// MARK: - What a page holds

/// What the page is showing, reduced to what both looks need.
private struct DeskFocus {
    var title: String
    var date: Date
    var text: String
    var starred: Bool
    var isDraft: Bool
    var live: Bool
    var caret: Int?
    var inTitle: Bool

    init?(_ content: ExternalDisplayContent) {
        switch content {
        case .reading(let title, let date, let text, let isStarred, let isDraft):
            self.init(title: title, date: date, text: text, starred: isStarred, isDraft: isDraft, live: false, caret: nil, inTitle: false)
        case .editing(let title, let date, let text, let caret, let isStarred, let isDraft, let inTitle):
            self.init(title: title, date: date, text: text, starred: isStarred, isDraft: isDraft, live: true, caret: caret, inTitle: inTitle)
        case .composing(let title, let date, let text, let caret, let inTitle):
            self.init(title: title, date: date, text: text, starred: false, isDraft: true, live: true, caret: caret, inTitle: inTitle)
        case .browsing(let listTitle, let rows, let selected, _, _):
            guard rows.indices.contains(selected) else { return nil }
            let row = rows[selected]
            self.init(title: row.title, date: QDate.date(row.date + " " + (row.time.isEmpty ? "12:00" : row.time) + ":00") ?? Date(),
                      text: row.body, starred: row.starred, isDraft: listTitle == "Inbox", live: false, caret: nil, inTitle: false)
        case .idle:
            return nil
        }
    }

    init(title: String, date: Date, text: String, starred: Bool, isDraft: Bool, live: Bool, caret: Int?, inTitle: Bool) {
        self.title = Entry.strippingStarMarker(title)
        self.date = date
        self.text = text
        self.starred = starred || Entry.hasStarMarker(title)
        self.isDraft = isDraft
        self.live = live
        self.caret = caret
        self.inTitle = inTitle
    }

    var day: String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }
    var time: String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "HH:mm"
        return f.string(from: date)
    }
    var tags: [String] { JournalParser.splitTags(title + "\n" + text) }
    var words: Int { text.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" }).count }
    var firstPicture: String? { MediaLinks.paths(in: text).first { MediaKind(path: $0) == .image } }
}

/// A body as the broadsheet sets it: paragraphs, quotes, headings and pictures.
private enum DeskBlock {
    case text(String), quote(String), heading(String), picture(String, caption: String)

    static func parse(_ body: String) -> [DeskBlock] {
        body.components(separatedBy: "\n\n").flatMap { raw -> [DeskBlock] in
            let part = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !part.isEmpty else { return [] }
            let segments = parseMediaSegments(part)
            if segments.contains(where: { if case .image = $0 { true } else { false } }) {
                return segments.compactMap { seg in
                    switch seg {
                    case .image(let path, let caption): return .picture(path, caption: caption)
                    case .text(let t):
                        let text = t.trimmingCharacters(in: .whitespacesAndNewlines)
                        return text.isEmpty ? nil : .text(text)
                    }
                }
            }
            if part.hasPrefix(">") {
                return [.quote(part.split(separator: "\n").map { String($0.drop { $0 == ">" || $0 == " " }) }.joined(separator: "\n"))]
            }
            if part.hasPrefix("#") {
                let line = part.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
                return [.heading(line)]
            }
            return [.text(part)]
        }
    }
}

/// A picture on a desk page: through the downsampling cache, an ink-only one
/// in the theme's ink and accent.
private struct DeskPicture: View {
    @EnvironmentObject private var store: JournalStore
    @Environment(\.quire) private var q
    let path: String
    @State private var image: Image?

    var body: some View {
        Group {
            if let image, let url = store.assetURL(forRelative: path) {
                let ink = MediaTraits.of(url).ink
                (ink ? image.renderingMode(.original) : image).resizable().scaledToFit()
                    .foregroundStyle(q.inkColor)
                    .qTwoInk(ink, ink: q.inkColor, spot: q.spotColor)
            } else {
                Color.clear.aspectRatio(3 / 2, contentMode: .fit)
            }
        }
        .task(id: path) {
            guard let url = store.assetURL(forRelative: path) else { return }
            image = await Task.detached(priority: .userInitiated) { RowThumbnail.load(url, side: 1600) }.value
        }
        .accessibilityLabel("Attached photo")
    }
}

/// Earlier years' entries from the focused day, newest first, the day's own year included.
@MainActor private func onThisDay(_ store: JournalStore, day: String) -> [(date: String, title: String)] {
    let monthDay = String(day.suffix(5))
    return store.archiveEntries
        .filter { $0.date.hasSuffix(monthDay) }
        .sorted { $0.date > $1.date }
        .compactMap { d in d.entries.last.map { (d.date, $0.qTitle.isEmpty ? "Untitled" : $0.qTitle) } }
}

// MARK: - Press: the broadsheet

struct DeskBroadsheet: View {
    let content: ExternalDisplayContent
    let metrics: ExternalDisplayMetrics
    @EnvironmentObject private var store: JournalStore
    @Environment(\.quire) private var q
    @AppStorage(QuirePrompts.offsetKey, store: QuirePrompts.defaults) private var promptOffset = 0

    private var u: CGFloat { unit(metrics) }
    private var browsing: Bool { if case .browsing = content { true } else { false } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14 * u) {
            masthead
            QDotScreen(size: .l).frame(height: 12)
            page.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.top, 40 * u)
        .padding(.horizontal, (browsing ? 160 : 260) * u)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .environment(\.accent, q.accentColor)
    }

    /// The mark and "Quire", the date, and where you are.
    private var masthead: some View {
        let focus = DeskFocus(content)
        let when = focus?.date ?? Date()
        return HStack(alignment: .center) {
            HStack(spacing: 12 * u) {
                QLogo(width: 30 * u, height: 34 * u)
                Text("Quire").font(QuireFont.zilla(34 * u, weight: .semibold, italic: true))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(QDate.longDay(when).uppercased() + " " + Self.year(when))
                .font(q.ui(14 * u, weight: .semibold)).tracking(3 * u)
            Text(place).font(q.mono(15 * u)).foregroundStyle(q.mutedColor)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .lineLimit(1)
        .foregroundStyle(q.inkColor)
    }

    private static func year(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy"; return f.string(from: d)
    }

    private var place: String {
        switch content {
        case .idle: return "Today"
        case .browsing(let title, let rows, let selected, let offset, let total):
            return rows.isEmpty ? title : "\(title) · \(offset + selected + 1) of \(total ?? rows.count)"
        case .reading(_, _, _, _, let isDraft): return isDraft ? "Inbox" : "Journal"
        case .editing: return "Editing"
        case .composing: return "New entry"
        }
    }

    @ViewBuilder private var page: some View {
        switch content {
        case .idle: today
        case .browsing(let title, let rows, let selected, _, _): index(title: title, rows: rows, selected: selected)
        default:
            if let focus = DeskFocus(content) { entry(focus) }
        }
    }

    // MARK: Today

    private var today: some View {
        let s = store.stats()
        let figures: [(String, String)] = [("\(s.currentStreak)", "day streak"), ("\(s.entries)", "entries"),
                                           ("\(s.words)", "words"), ("\(store.inboxDrafts.count)", "in the inbox")]
        return VStack(alignment: .leading, spacing: 22 * u) {
            Text("Today").font(QuireFont.zilla(84 * u, weight: .bold)).padding(.top, 18 * u)
            QDotRule()
            HStack(alignment: .top, spacing: 0) {
                ForEach(Array(figures.enumerated()), id: \.offset) { _, f in
                    VStack(alignment: .leading, spacing: 4 * u) {
                        Text(f.0).font(QuireFont.zilla(56 * u, weight: .semibold))
                        Text(f.1.uppercased()).font(q.ui(13 * u, weight: .semibold)).tracking(3 * u).foregroundStyle(q.mutedColor)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            QDotRule()
            HStack(alignment: .firstTextBaseline, spacing: 14 * u) {
                Text("Begin a new entry").font(q.writing(30 * u))
                Text("n").font(q.mono(16 * u, weight: .medium)).foregroundStyle(q.spotColor)
            }
            Text(QuirePrompts.prompt(offset: promptOffset)).font(q.writing(24 * u, italic: true)).foregroundStyle(q.mutedColor)
            let past = onThisDay(store, day: JournalStore.nowDate()).filter { $0.date != JournalStore.nowDate() }.prefix(3)
            if !past.isEmpty {
                VStack(alignment: .leading, spacing: 8 * u) {
                    Text("ON THIS DAY").font(q.ui(13 * u, weight: .semibold)).tracking(3 * u).foregroundStyle(q.mutedColor)
                    ForEach(Array(past), id: \.date) { p in
                        HStack(alignment: .firstTextBaseline, spacing: 22 * u) {
                            Text(String(p.date.prefix(4))).font(q.mono(15 * u)).foregroundStyle(q.mutedColor)
                            Text(p.title).font(q.writing(24 * u)).lineLimit(1)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: An entry

    @ViewBuilder private func entry(_ f: DeskFocus) -> some View {
        VStack(alignment: .leading, spacing: 14 * u) {
            VStack(alignment: .leading, spacing: 6 * u) {
                if !f.tags.isEmpty {
                    Text(f.tags.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "@#")).uppercased() }.joined(separator: " · "))
                        .font(q.ui(14 * u, weight: .semibold)).tracking(3 * u).foregroundStyle(q.mutedColor).lineLimit(1)
                }
                HStack(alignment: .firstTextBaseline, spacing: 14 * u) {
                    Text(f.title.isEmpty ? (f.live ? "Title" : "Untitled") : f.title)
                        .font(QuireFont.zilla(84 * u, weight: .bold)).tracking(-1.5 * u)
                        .foregroundStyle(f.title.isEmpty ? q.faintColor : q.inkColor)
                        .lineLimit(2).minimumScaleFactor(0.5)
                    if f.starred { Text("★").font(q.ui(40 * u)).foregroundStyle(q.spotColor).accessibilityLabel("Starred") }
                }
                Text("\(QDate.fullDay(f.day).replacingOccurrences(of: "  ", with: " ")) · \(f.time) · \(f.words) words · \(f.isDraft ? "draft" : "filed")")
                    .font(q.mono(16 * u)).foregroundStyle(q.mutedColor).padding(.top, 10 * u)
            }
            .padding(.top, 18 * u)
            QDotRule()
            if f.live {
                WritingTextEditor(text: .constant(f.text), fontRaw: q.editorFontName,
                                  size: 27 * u, textColor: q.inkColor,
                                  lineSpacing: 27 * u * 0.6, accent: q.accentColor,
                                  mirror: true, mirrorCaret: f.inTitle ? nil : f.caret)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(showsIndicators: false) {
                    columns(DeskBlock.parse(f.text)).padding(.top, 14 * u)
                        .background(QScrollAttach(handle: ExternalDisplayModel.shared.pageScroll))
                }
            }
        }
    }

    /// Two columns: the text down the first, with a drop cap; the first picture
    /// in the second, or the rest of the text when there is none.
    private func columns(_ blocks: [DeskBlock]) -> some View {
        let pictureAt = blocks.firstIndex { if case .picture = $0 { true } else { false } }
        var left = blocks, right: [DeskBlock] = []
        if let i = pictureAt {
            right = [blocks[i]]
            left.remove(at: i)
        } else if blocks.count > 2 {
            let half = (blocks.count + 1) / 2
            left = Array(blocks[..<half]); right = Array(blocks[half...])
        }
        return HStack(alignment: .top, spacing: 64 * u) {
            column(left, dropCap: true)
            column(right, dropCap: false)
        }
    }

    private func column(_ blocks: [DeskBlock], dropCap: Bool) -> some View {
        let firstText = blocks.firstIndex { if case .text = $0 { true } else { false } }
        return VStack(alignment: .leading, spacing: 22 * u) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { i, block in
                switch block {
                case .text(let t) where dropCap && i == firstText && t.count > 1:
                    HStack(alignment: .top, spacing: 10 * u) {
                        Text(String(t.prefix(1))).font(QuireFont.zilla(92 * u, weight: .bold)).padding(.top, -2 * u)
                        prose(String(t.dropFirst()))
                    }
                case .text(let t):
                    prose(t)
                case .heading(let t):
                    Text(t).font(QuireFont.zilla(40 * u, weight: .semibold))
                case .quote(let t):
                    HStack(alignment: .top, spacing: 18 * u) {
                        QDotScreen(size: .l).frame(width: 9)
                        Text(QMarkdown.inline(t, accent: q.accentColor)).font(q.writing(27 * u, italic: true))
                            .foregroundStyle(q.mutedColor).lineSpacing(27 * u * 0.5)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                case .picture(let path, let caption):
                    VStack(spacing: 10 * u) {
                        DeskPicture(path: path)
                        if !caption.isEmpty {
                            Text(caption).font(q.writing(18 * u, italic: true)).foregroundStyle(q.mutedColor)
                                .multilineTextAlignment(.center).frame(maxWidth: .infinity)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func prose(_ t: String) -> some View {
        Text(QMarkdown.inline(t, accent: q.accentColor)).font(q.writing(27 * u)).lineSpacing(27 * u * 0.6)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: The index

    private func index(title: String, rows: [ExternalRow], selected: Int) -> some View {
        HStack(alignment: .top, spacing: 48 * u) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(QuireFont.zilla(76 * u, weight: .semibold))
                if rows.isEmpty {
                    Text("Nothing here yet.").font(q.writing(27 * u)).foregroundStyle(q.mutedColor).padding(.top, 22 * u)
                }
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in
                                if i == 0 || rows[i - 1].date.prefix(7) != row.date.prefix(7) {
                                    Text(QDate.monthYear(row.date).uppercased()).font(q.ui(13 * u, weight: .semibold))
                                        .tracking(3 * u).foregroundStyle(q.mutedColor)
                                        .padding(.top, 22 * u).padding(.bottom, 8 * u)
                                    QDotRule()
                                }
                                indexRow(row, on: i == selected).id(row.id)
                            }
                        }
                    }
                    .onChange(of: rows.indices.contains(selected) ? rows[selected].id : nil) { _, id in
                        if let id { proxy.scrollTo(id, anchor: .center) }
                    }
                    .onAppear { if rows.indices.contains(selected) { proxy.scrollTo(rows[selected].id, anchor: .center) } }
                }
            }
            .frame(width: 760 * u, alignment: .leading)
            QDotRule(vertical: true).frame(maxHeight: .infinity)
            if rows.indices.contains(selected) { preview(rows[selected], list: title) }
        }
    }

    private func indexRow(_ row: ExternalRow, on: Bool) -> some View {
        let excerpt = row.body.split(separator: "\n").first { !$0.trimmingCharacters(in: .whitespaces).isEmpty && !$0.hasPrefix("![") }
        return HStack(alignment: .top, spacing: 22 * u) {
            Text("\(String(row.date.suffix(2))) \(QDate.weekday(row.date).prefix(3))\n\(row.time)")
                .font(q.mono(15 * u)).foregroundStyle(on ? q.inkColor : q.mutedColor)
                .frame(width: 92 * u, alignment: .leading).padding(.top, 5 * u)
            VStack(alignment: .leading, spacing: 3 * u) {
                HStack(alignment: .firstTextBaseline, spacing: 8 * u) {
                    Text(row.title.isEmpty ? AttributedString("Untitled") : QMarkdown.emphasis(row.title))
                        .font(q.writing(27 * u, weight: on ? .medium : .regular)).lineLimit(1)
                    if row.starred { Text("★").font(q.ui(17 * u)).foregroundStyle(q.spotColor) }
                }
                if let excerpt {
                    Text(String(excerpt)).font(q.ui(16 * u)).foregroundStyle(on ? q.inkColor : q.mutedColor).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 12 * u).padding(.horizontal, 14 * u)
        .background { if on { QDotScreen(size: .s) } }
        .overlay(alignment: .leading) { if on { QDotScreen(size: .l).frame(width: 4) } }
    }

    private func preview(_ row: ExternalRow, list: String) -> some View {
        let blocks = DeskBlock.parse(row.body)
        let picture = blocks.first { if case .picture = $0 { true } else { false } }
        let text = blocks.first { if case .text = $0 { true } else { false } }
        let quote = blocks.first { if case .quote = $0 { true } else { false } }
        let tags = JournalParser.splitTags(row.title + "\n" + row.body)
        let words = row.body.split(whereSeparator: { $0 == " " || $0 == "\n" }).count
        return VStack(alignment: .leading, spacing: 16 * u) {
            Text((["PREVIEW"] + tags.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "@#")).uppercased() }).joined(separator: " · "))
                .font(q.ui(13 * u, weight: .semibold)).tracking(3 * u).foregroundStyle(q.mutedColor).lineLimit(1)
            Text(row.title.isEmpty ? "Untitled" : row.title).font(QuireFont.zilla(58 * u, weight: .semibold)).lineLimit(2)
            Text("\(QDate.fullDay(row.date)) · \(row.time) · \(words) words · \(list == "Inbox" ? "draft" : "filed")")
                .font(q.mono(15 * u)).foregroundStyle(q.mutedColor)
            if case .picture(let path, _) = picture { DeskPicture(path: path).frame(maxWidth: 640 * u, alignment: .leading) }
            if case .text(let t) = text {
                Text(QMarkdown.inline(t, accent: q.accentColor)).font(q.writing(24 * u)).lineSpacing(24 * u * 0.6)
                    .frame(maxWidth: 760 * u, alignment: .leading).lineLimit(8)
            }
            if case .quote(let t) = quote {
                HStack(alignment: .top, spacing: 16 * u) {
                    QDotScreen(size: .l).frame(width: 9)
                    Text(t).font(q.writing(24 * u, italic: true)).foregroundStyle(q.mutedColor).lineLimit(4)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 760 * u, alignment: .leading)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

// MARK: - Stipple: three columns

struct DeskColumns: View {
    let content: ExternalDisplayContent
    let metrics: ExternalDisplayMetrics
    @EnvironmentObject private var store: JournalStore
    @Environment(\.quire) private var q
    @AppStorage(QuirePrompts.offsetKey, store: QuirePrompts.defaults) private var promptOffset = 0

    private var u: CGFloat { unit(metrics) }
    private var focus: DeskFocus? { DeskFocus(content) }

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 300 * u)
            Rectangle().fill(q.lineColor).frame(width: 1)
            main.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            Rectangle().fill(q.lineColor).frame(width: 1)
            rail.frame(width: 380 * u)
        }
        .font(q.ui(17 * u))
        .foregroundStyle(q.inkColor)
        // Tags in the body take the theme's accent, not the old shell's.
        .environment(\.accent, q.accentColor)
    }

    // MARK: The tree

    private enum Place { case today, inbox, journal, lookBack }

    private var place: Place {
        switch content {
        case .idle: return .today
        case .browsing(let title, _, _, _, _): return title == "Inbox" ? .inbox : .journal
        case .reading(_, _, _, _, let isDraft): return isDraft ? .inbox : .journal
        case .editing(_, _, _, _, _, let isDraft, _): return isDraft ? .inbox : .journal
        case .composing: return .inbox
        }
    }

    private var sidebar: some View {
        let days = store.archiveEntries
        let count = days.reduce(0) { $0 + $1.entries.count }
        let since = days.last.map { QDate.monthYear($0.date) } ?? ""
        let focusMonth = String((focus?.day ?? days.first?.date ?? JournalStore.nowDate()).prefix(7))
        var months: [(id: String, days: [(date: String, entries: [Entry])])] = []
        for day in days {
            let key = String(day.date.prefix(7))
            if months.last?.id == key { months[months.count - 1].days.append(day) } else { months.append((key, [day])) }
        }
        let shownAt = months.firstIndex { $0.id == focusMonth } ?? 0
        let shown = Array(months.dropFirst(shownAt).prefix(3))
        return VStack(alignment: .leading, spacing: 2 * u) {
            HStack(spacing: 12 * u) {
                QLogo(width: 30 * u, height: 34 * u)
                Text("Quire").font(q.wordmark(22 * u))
            }
            .padding(.horizontal, 10 * u).padding(.bottom, 14 * u)
            if count > 0 {
                Text("\(count) entr\(count == 1 ? "y" : "ies") since \(since).").font(q.ui(15 * u)).foregroundStyle(q.mutedColor)
                    .padding(.horizontal, 10 * u).padding(.bottom, 18 * u)
            }
            node("Today", symbol: "sun.max", on: place == .today)
            node("Inbox", symbol: "tray", count: store.inboxDrafts.count, on: place == .inbox && focus == nil)
            if place == .inbox, let walk = browsed() {
                kids { walkNodes(walk) }
            } else if place == .inbox, let f = focus {
                kids { node(f.title.isEmpty ? "Untitled" : f.title, on: true) }
            }
            group("Journal", symbol: "book")
            kids {
                ForEach(Array(shown.enumerated()), id: \.element.id) { i, month in
                    if i == 0 {
                        group(QDate.monthYear(month.id + "-01"), strong: true)
                        if place == .journal, let walk = browsed(month: month.id) {
                            kids { walkNodes(walk) }
                        } else {
                        kids {
                            ForEach(month.days.flatMap { day in day.entries.reversed() }.prefix(8)) { entry in
                                node(entry.qTitle.isEmpty ? "Untitled" : entry.qTitle,
                                     on: place == .journal && focus.map { $0.day == entry.date && $0.title == entry.qTitle } == true)
                            }
                        }
                        }
                    } else {
                        group(QDate.monthYear(month.id + "-01"), count: month.days.reduce(0) { $0 + $1.entries.count })
                    }
                }
            }
            node("Look back", symbol: "clock.arrow.circlepath", on: false).padding(.top, 6 * u)
            Spacer(minLength: 0)
        }
        .lineLimit(1)
        .padding(.vertical, 36 * u).padding(.horizontal, 22 * u)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// The rows of the list being arrowed through, around the selection, for the
    /// tree: ↑/↓ walk down it as they do in the list, the selected row lit.
    /// Before, the tree showed the Inbox's selected draft alone and a fixed eight
    /// of the Journal's month, so the arrows seemed to do nothing there (Dan, 7 Dec).
    /// `month` keeps to the selected row's month (the Journal's tree is by month).
    private func browsed(month: String? = nil) -> (rows: [ExternalRow], selected: Int)? {
        guard case .browsing(_, let rows, let selected, _, _) = content, rows.indices.contains(selected) else { return nil }
        var indices = Array(rows.indices)
        if let month {
            guard rows[selected].date.hasPrefix(month) else { return nil }
            indices = indices.filter { rows[$0].date.hasPrefix(month) }
        }
        guard let at = indices.firstIndex(of: selected) else { return nil }
        // The Journal's month already lists eight; the Inbox's walk sits above it, so it is shorter.
        let shown = month == nil ? 5 : 8
        let start = max(0, min(at - shown / 2, indices.count - shown))
        let window = indices[start..<min(indices.count, start + shown)]
        return (window.map { rows[$0] }, window.firstIndex(of: selected).map { $0 - start } ?? 0)
    }

    @ViewBuilder private func walkNodes(_ walk: (rows: [ExternalRow], selected: Int)) -> some View {
        ForEach(Array(walk.rows.enumerated()), id: \.offset) { i, row in
            node(row.title.isEmpty ? "Untitled" : row.title, on: i == walk.selected)
        }
    }

    private func node(_ title: String, symbol: String? = nil, count: Int = 0, on: Bool) -> some View {
        HStack(spacing: 10 * u) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 16 * u)).foregroundStyle(q.mutedColor).frame(width: 18 * u)
            }
            Text(title).fontWeight(on ? .medium : .regular)
            Spacer(minLength: 0)
            if count > 0 { Text("\(count)").font(q.ui(14 * u)).foregroundStyle(q.mutedColor) }
        }
        .frame(minHeight: 36 * u)
        .padding(.horizontal, 10 * u)
        .background(on ? q.accentSoftColor : Color.clear, in: RoundedRectangle(cornerRadius: 6 * u))
    }

    private func group(_ title: String, symbol: String? = nil, count: Int = 0, strong: Bool = false) -> some View {
        HStack(spacing: 10 * u) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 16 * u)).frame(width: 18 * u)
            }
            Text(title)
            Spacer(minLength: 0)
            if count > 0 { Text("\(count)").font(q.ui(14 * u)) }
        }
        .foregroundStyle(strong ? q.inkColor : q.mutedColor)
        .frame(minHeight: 36 * u)
        .padding(.horizontal, 10 * u)
    }

    private func kids<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 0) { content() }
            .padding(.leading, 10 * u)
            .overlay(alignment: .leading) { Rectangle().fill(q.lineColor).frame(width: 1) }
            .padding(.leading, 18 * u)
    }

    // MARK: The reading column

    @ViewBuilder private var main: some View {
        if let f = focus {
            VStack(spacing: 0) {
                if let path = f.firstPicture, let url = store.assetURL(forRelative: path) {
                    QStippleBand(url: url, imageSize: CGSize(width: 960 * u, height: 450 * u), dot: 2 * u)
                        .id(path)
                }
                article(f)
            }
        } else {
            today
        }
    }

    private var label: String {
        switch content {
        case .browsing(let title, let rows, let selected, let offset, let total):
            return rows.isEmpty ? title : "\(title) · \(offset + selected + 1) of \(total ?? rows.count)"
        case .reading(_, _, _, _, let isDraft): return isDraft ? "Inbox" : "Journal"
        case .editing: return "Editing"
        case .composing: return "New entry"
        case .idle: return ""
        }
    }

    /// Between the body's lines: the artboards' 1.7 line height, written and read alike.
    private var lineGap: CGFloat { 21 * u * 0.7 }

    /// The band is the page's head when there is a picture; without one the
    /// label and title sat against the top edge (Dan, 7 Dec). They start where
    /// Today's do, so opening an entry from Today doesn't jump.
    private func article(_ f: DeskFocus) -> some View {
        let banded = f.firstPicture.flatMap { store.assetURL(forRelative: $0) } != nil
        return VStack(alignment: .leading, spacing: 16 * u) {
            Text(label).font(q.ui(15 * u)).foregroundStyle(q.mutedColor)
            Text(f.title.isEmpty ? (f.live ? "Title" : "Untitled") : f.title)
                .font(q.writing(40 * u))
                .foregroundStyle(f.title.isEmpty ? q.faintColor : q.inkColor)
                .lineLimit(2).minimumScaleFactor(0.6)
                .padding(.top, -8 * u)
            details(f)
            if f.live {
                WritingTextEditor(text: .constant(f.text), fontRaw: q.editorFontName,
                                  size: 21 * u, textColor: q.inkColor,
                                  lineSpacing: lineGap, accent: q.accentColor,
                                  mirror: true, mirrorCaret: f.inTitle ? nil : f.caret)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(showsIndicators: false) {
                    MediaBody(text: f.text, font: q.writing(21 * u), textColor: q.inkColor, lineSpacing: lineGap, contentPadding: 0,
                              onUpdateText: nil, thumbnailSide: 2048, mediaScale: max(1, metrics.text / 20),
                              answersMenu: true)
                        .background(QScrollAttach(handle: ExternalDisplayModel.shared.pageScroll))
                }
            }
        }
        .padding(.top, (banded ? 4 : 60) * u)
        .frame(width: 840 * u, alignment: .topLeading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func details(_ f: DeskFocus) -> some View {
        let cells: [(String, String)] = [("Date", QDate.longDay(f.date) + " " + String(f.day.prefix(4))), ("Time", f.time),
                                         ("Words", "\(f.words)"), ("Status", f.isDraft ? "Draft" : "Filed")]
        return HStack(alignment: .firstTextBaseline, spacing: 0) {
            ForEach(Array(cells.enumerated()), id: \.offset) { i, c in
                if i > 0 { Rectangle().fill(q.lineColor).frame(width: 1, height: 20 * u).padding(.horizontal, 16 * u) }
                HStack(alignment: .firstTextBaseline, spacing: 6 * u) {
                    Text(c.0).font(q.ui(14 * u)).foregroundStyle(q.mutedColor)
                    Text(c.1).font(c.0 == "Status" ? q.ui(16 * u) : q.mono(15 * u))
                }
            }
        }
        .lineLimit(1)
        .padding(.vertical, 8 * u)
    }

    private var today: some View {
        let s = store.stats()
        let figures: [(String, String)] = [("\(s.currentStreak)", "day streak"), ("\(s.entries)", "entries"),
                                           ("\(s.words)", "words"), ("\(store.inboxDrafts.count)", "in the inbox")]
        return VStack(alignment: .leading, spacing: 22 * u) {
            Text(QDate.longDay()).font(q.ui(15 * u)).foregroundStyle(q.mutedColor)
            Text("Today").font(q.writing(40 * u)).padding(.top, -10 * u)
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                ForEach(Array(figures.enumerated()), id: \.offset) { i, f in
                    if i > 0 { Rectangle().fill(q.lineColor).frame(width: 1, height: 20 * u).padding(.horizontal, 16 * u) }
                    HStack(alignment: .firstTextBaseline, spacing: 6 * u) {
                        Text(f.0).font(q.mono(24 * u, weight: .medium))
                        Text(f.1).font(q.ui(15 * u)).foregroundStyle(q.mutedColor)
                    }
                }
            }
            Rectangle().fill(q.lineColor).frame(height: 1)
            HStack(alignment: .firstTextBaseline, spacing: 12 * u) {
                Text("Begin a new entry").font(q.writing(24 * u))
                Text("n").font(q.ui(14 * u, weight: .semibold))
                    .padding(.horizontal, 6 * u).padding(.vertical, 1 * u)
                    .overlay(RoundedRectangle(cornerRadius: 4 * u).stroke(q.lineColor, lineWidth: 1))
            }
            Text(QuirePrompts.prompt(offset: promptOffset)).font(q.writing(21 * u, italic: true))
                .foregroundStyle(q.mutedColor)
            Spacer(minLength: 0)
        }
        .padding(.top, 60 * u)
        .frame(width: 840 * u, alignment: .topLeading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: The rail

    private var rail: some View {
        let f = focus
        let day = f?.day ?? JournalStore.nowDate()
        let years = onThisDay(store, day: day).prefix(4)
        return VStack(alignment: .leading, spacing: 28 * u) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Details").fontWeight(.medium).padding(.bottom, 8 * u)
                let rows = detailRows(f)
                ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                    HStack {
                        Text(r.0).foregroundStyle(q.mutedColor)
                        Spacer(minLength: 12 * u)
                        Text(r.1).lineLimit(1).truncationMode(.middle)
                    }
                    .font(q.ui(16 * u))
                    .padding(.vertical, 8 * u)
                    .overlay(alignment: .bottom) { if i < rows.count - 1 { Rectangle().fill(q.lineColor).frame(height: 1) } }
                }
            }
            if !years.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Text("On this day").fontWeight(.medium).padding(.bottom, 12 * u)
                    ForEach(Array(years.enumerated()), id: \.element.date) { i, y in
                        QTimelineStop(filled: y.date == day, first: i == 0, last: i == years.count - 1) {
                            VStack(alignment: .leading, spacing: 2 * u) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(String(y.date.prefix(4)))
                                    Spacer()
                                    Text(y.date == JournalStore.nowDate() ? "today" : QDate.dayYear(y.date).components(separatedBy: " ").prefix(2).joined(separator: " "))
                                        .font(q.ui(14 * u)).foregroundStyle(q.mutedColor)
                                }
                                Text(y.title).font(q.writing(17 * u)).foregroundStyle(q.mutedColor).lineLimit(1)
                            }
                        }
                    }
                }
            }
            Spacer(minLength: 0)
            QLogo(width: 112 * u, height: 128 * u).frame(maxWidth: .infinity)
            Spacer(minLength: 0)
        }
        .padding(.top, 36 * u).padding(.horizontal, 26 * u).padding(.bottom, 24 * u)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func detailRows(_ f: DeskFocus?) -> [(String, String)] {
        guard let f else {
            let s = store.stats()
            return [("Entries", "\(s.entries)"), ("Words", "\(s.words)"), ("Streak", "\(s.currentStreak) days"),
                    ("Drafts", "\(store.inboxDrafts.count)")]
        }
        var rows: [(String, String)] = [("Date", QDate.dayYear(f.day)), ("Time", f.time), ("Words", "\(f.words)")]
        if let p = f.firstPicture { rows.append(("Picture", (p as NSString).lastPathComponent + " · dithered")) }
        if !f.tags.isEmpty {
            rows.append(("Tags", f.tags.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "@#")) }.joined(separator: ", ")))
        }
        return rows
    }
}

#endif
