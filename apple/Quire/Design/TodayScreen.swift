//
//  TodayScreen.swift
//  Quire
//
//  The home face: the date, a sentence about the day, a way to begin, today's
//  entries and what you wrote on this day in earlier years.
//

#if os(iOS)

import SwiftUI

struct TodayScreen: View {
    @EnvironmentObject private var store: JournalStore
    @EnvironmentObject private var nav: NavigationModel
    @Environment(\.quire) private var q
    @Environment(\.qFaceReselect) private var faceReselect
    @AppStorage("wordGoalEnabled") private var goalOn = false
    @AppStorage("wordGoal") private var goal = 750

    var open: (EntryRef) -> Void
    var compose: () -> Void
    var showInbox: () -> Void
    var search: () -> Void
    var settings: () -> Void
    var media: () -> Void

    /// "Write a line", held by PhoneRoot with the other faces' state: the face
    /// is built in a different place when an iPad turns, and a line half
    /// written went with the old one.
    @Binding var line: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var lineFocused: Bool
    /// A row tapped while the page was still drawn from last time's snapshot.
    /// It has no entry behind it to open yet, so the tap is kept and answered
    /// when the journal has been read (if that is soon).
    @State private var pendingOpen: (id: String, at: Date)?
    /// Bumped when a line is saved to the inbox: a light land.
    @State private var savedLines = 0
    /// The day the goal stamp last landed, so it lands once a day.
    @AppStorage("goalStampedOn") private var goalStampedOn = ""
    @State private var stampBeat = 0

    private var today: String { JournalStore.nowDate() }
    /// What this page showed when the journal was last read, while it is being
    /// read again at launch. Only ever today's: the store empties one saved on
    /// an earlier day, and this checks the day once more.
    private var snapshot: JournalStore.TodaySnapshot? {
        guard !store.indexed, let snap = store.todaySnapshot, snap.day == today else { return nil }
        return snap
    }
    private var filedToday: [Entry] {
        if let snapshot { return snapshot.entries.map(\.entry).reversed() }
        return (store.archiveEntries.first { $0.date == today }?.entries ?? []).reversed()
    }
    private var wordsToday: Int { snapshot?.wordsToday ?? store.stats().wordsToday }
    /// The drafts are read as soon as the folder is open, before the rest.
    private var draftCount: Int {
        if let snapshot, store.inboxDrafts.isEmpty { return snapshot.inboxDrafts }
        return store.inboxDrafts.count
    }
    /// `p` asks for another prompt (the offset is bumped by the key handler).
    /// Kept in the App Group, so the widgets show the same prompt.
    @AppStorage(QuirePrompts.offsetKey, store: QuirePrompts.defaults) private var promptOffset = 0
    private var prompt: String { QuirePrompts.prompt(offset: promptOffset) }
    /// The earlier years shown here. All of them are in Look back.
    private static let yearsShown = 3
    /// A line under "On this day": from the journal, or from the snapshot
    /// (which has no entry to open, only its id).
    private struct Memory {
        let id: String
        let title: String
        let tagLine: String
        let ref: EntryRef?
    }
    private var onThisDay: [OnThisDayYears.Year<Memory>] {
        let year = String(today.prefix(4))
        if let snapshot {
            let days = Dictionary(grouping: snapshot.onThisDay, by: \.date).map { date, rows in
                (date: date, entries: rows.map { row in
                    Memory(id: row.id, title: row.title.qClamped(200),
                           tagLine: row.tags.map { $0.hasPrefix("@") ? $0 : "@" + $0 }.joined(separator: "  "), ref: nil)
                })
            }
            return OnThisDayYears.group(days, thisYear: year, perYear: 2)
        }
        let days = store.qOnThisDay().map { day in
            (date: day.date, entries: day.entries.map { entry in
                Memory(id: entry.id, title: entry.qTitle, tagLine: entry.qTagLine,
                       ref: EntryRef(entry: entry, source: .archive(date: day.date)))
            })
        }
        return OnThisDayYears.group(days, thisYear: year, perYear: 2)
    }

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                QMasthead(calendarEntries: { store.archiveEntries.flatMap { day in day.entries.map { EntryRef(entry: $0, source: .archive(date: day.date)) } } }, onCalendarOpen: open, onMedia: media, onSearch: search, onSettings: settings)
                if q.isMarathon {
                    // In a timeline, like the header below it, so the date
                    // moves on at midnight with the page left open.
                    TimelineView(.everyMinute) { t in marathonHeader(t.date) }
                    readouts
                } else {
                    TimelineView(.everyMinute) { t in
                        QTitle(kicker: QDate.longDay(t.date) + " · " + QTimeOfDay.phrase(t.date), title: "Today")
                    }
                    summary
                }
                begin
                capture
                if !filedToday.isEmpty { entries }
                if !onThisDay.isEmpty { onThisDaySection(onThisDay) }
                if q.isMarathon { marathonFooter }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 26)
            .padding(.top, 14)
            .padding(.bottom, 24)
            .id(QFaceTop.id)
        }
        .scrollsToTopOnReselect(proxy, signal: faceReselect, target: QFaceTop.id)
        }
        .scrollDismissesKeyboard(.interactively)
        // The "Write a line" control (quire://capture) lands on this field.
        .onAppear(perform: takeCapture)
        .onChange(of: nav.phoneRequest) { _, _ in takeCapture() }
        .background(alignment: .topTrailing) {
            if q.isMarathon { QDotField(color: q.markColor).opacity(0.55).frame(width: 170, height: 120).padding(.top, 150).padding(.trailing, 14) }
        }
        .onChange(of: store.indexed) { _, indexed in if indexed { openPending() } }
    }

    /// A row's tap. From the journal it opens; from the snapshot it waits.
    private func open(id: String, ref: EntryRef?) {
        if let ref { open(ref) } else { pendingOpen = (id, Date()) }
    }

    /// The journal has been read: open what was tapped while it wasn't, found
    /// by its id among the real entries. Not if that was a while ago.
    private func openPending() {
        guard let wanted = pendingOpen else { return }
        pendingOpen = nil
        guard Date().timeIntervalSince(wanted.at) < 5 else { return }
        for day in store.archiveEntries {
            if let entry = day.entries.first(where: { $0.id == wanted.id }) {
                open(EntryRef(entry: entry, source: .archive(date: day.date)))
                return
            }
        }
    }

    // "Three entries filed, 145 of 250 words so far. Three drafts are waiting."
    private var summary: some View {
        let words = wordsToday
        let drafts = draftCount
        return (Text(entriesPhrase)
            + (goalOn ? Text(", ") + Text("\(words) of \(max(goal, 1))").foregroundColor(q.accentColor) + Text(" words so far.")
                      : Text(words > 0 ? ", \(words) words so far." : "."))
            + (drafts > 0 ? Text(" ") + Text(draftsPhrase(drafts)).foregroundColor(q.accentColor) + Text(" waiting.") : Text("")))
            .font(q.writing(18))
            .foregroundStyle(q.inkColor)
            .lineSpacing(5)
            .onTapGesture { if drafts > 0 { showInbox() } }
            .accessibilityElement(children: .combine)
            // With drafts waiting the sentence is a way into the Inbox: said so.
            .accessibilityAddTraits(drafts > 0 ? .isButton : [])
            .accessibilityHint(drafts > 0 ? "Opens the Inbox" : "")
            .overlay(alignment: .bottomTrailing) { goalStamp(words: words) }
            .qArrive()
    }

    /// The day's goal met: a small stamp lands in the margin -- once a day
    /// with a flourish and a buzz, quietly in place after that.
    @ViewBuilder private func goalStamp(words: Int) -> some View {
        if goalOn, words >= max(goal, 1) {
            Text("Goal met")
                .font(q.writing(13, italic: true))
                .foregroundStyle(q.accentColor)
                .padding(.horizontal, 8).padding(.vertical, 2)
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(q.accentColor, lineWidth: 1.2))
                .qStamp(trigger: stampBeat)
                .offset(y: 26)
                .accessibilityLabel("Word goal met")
                .qHaptic(.success, trigger: stampBeat)
                .onAppear {
                    guard goalStampedOn != today else { return }
                    goalStampedOn = today
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { stampBeat += 1 }
                }
        }
    }

    private var entriesPhrase: String {
        let n = filedToday.count
        if n == 0 {
            if store.indexed || snapshot != nil { return "Nothing filed yet" }
            // A jnl or Nook journal, opened for the first time.
            return store.qReadingLine
        }
        return n == 1 ? "One entry filed" : "\(Self.word(n)) entries filed"
    }
    private func draftsPhrase(_ n: Int) -> String { n == 1 ? "One draft is" : "\(Self.word(n)) drafts are" }
    private static func word(_ n: Int) -> String {
        let names = ["Zero", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "Ten"]
        return n < names.count ? names[n] : "\(n)"
    }

    private var begin: some View {
        Button(action: compose) {
            if q.isMarathon {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("BEGIN A NEW ENTRY").font(q.display(19)).tracking(-0.2)
                        Spacer(minLength: 8)
                        Text("→").font(q.mono(20, weight: .medium))
                    }
                    Text(prompt).font(q.ui(14)).italic().opacity(0.7).multilineTextAlignment(.leading)
                }
                .foregroundStyle(q.pageColor)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
                .background(q.inkColor)
                .clipShape(QChamfer(cut: 22))
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Begin a new entry").font(q.writing(24))
                        Text("→").foregroundStyle(q.accentColor)
                    }
                    Text(prompt).font(q.writing(16, italic: true)).foregroundStyle(q.mutedColor)
                        .multilineTextAlignment(.leading)
                        // Another prompt (`p`) rolls up into place; with Reduce
                        // Motion it changes where it is.
                        .id(promptOffset)
                        .transition(reduceMotion ? .opacity : .push(from: .bottom).combined(with: .opacity))
                }
                .foregroundStyle(q.inkColor)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 16)
                .overlay(alignment: .top) { QRule() }
                .overlay(alignment: .bottom) { QRule() }
                .contentShape(Rectangle())
                .clipped()
            }
        }
        .buttonStyle(.plain)
        .animation(reduceMotion ? QMotion.micro : QMotion.settle, value: promptOffset)
        .qHaptic(.land, trigger: promptOffset)
        .qArrive()
    }

    // MARK: Marathon

    private func marathonHeader(_ now: Date) -> some View {
        let cal = Calendar.current
        let day = cal.ordinality(of: .day, in: .year, for: now) ?? 1
        let days = cal.range(of: .day, in: .year, for: now)?.count ?? 365
        let year = cal.component(.year, from: now)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text(String(format: "LOG %d.%03d", year, day)).tracking(1.4)
                    .font(q.label(11, weight: .medium))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(q.signalColor).foregroundStyle(q.onSignalColor)
                Text("DAY \(day) / \(days)").tracking(1.4).font(q.label(11)).foregroundStyle(q.mutedColor)
            }
            Text(QDate.longDay(now).uppercased() + " " + String(year)).tracking(1.6)
                .font(q.label(11)).foregroundStyle(q.mutedColor)
            Text("TODAY").font(q.display(60)).tracking(-1.2).foregroundStyle(q.inkColor)
                .minimumScaleFactor(0.5).lineLimit(1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// Words and goal, the streak, the inbox: figures in cells, ruled off.
    private var readouts: some View {
        let stats = store.stats()
        let words = wordsToday
        let drafts = draftCount
        let streak = snapshot?.streak ?? stats.currentStreak
        let best = snapshot?.bestStreak ?? stats.bestStreak
        let fill = goalOn ? min(1, Double(words) / Double(max(goal, 1))) : 0
        return HStack(alignment: .top, spacing: 0) {
            cell("Words" + (goalOn ? " / goal" : ""), spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(String(format: "%03d", words)).foregroundStyle(q.accentColor)
                        .contentTransition(.numericText(value: Double(words)))
                        .animation(reduceMotion ? nil : QMotion.standard, value: words)
                    if goalOn { Text("/\(goal)").foregroundStyle(q.faintColor) }
                }
                .font(q.display(24)).lineLimit(1).minimumScaleFactor(0.5)
                if goalOn {
                    Rectangle().fill(q.line2Color).frame(height: 4)
                        .overlay(alignment: .leading) {
                            // A mark, not a fill: Marathon Day's lime on its pale paper
                            // could not be seen (see `markColor`).
                            GeometryReader { g in Rectangle().fill(q.markColor).frame(width: g.size.width * fill) }
                        }
                }
            }
            cell("Streak", leading: true) {
                Text("\(streak)").font(q.display(24)).lineLimit(1).minimumScaleFactor(0.5)
                Text("DAYS").font(q.label(10)).foregroundStyle(q.mutedColor)
                if streak > 0 && streak >= best {
                    Text("▲ RECORD").font(q.label(9.5)).tracking(1).foregroundStyle(q.accentColor)
                        .qBreathe(true)
                }
            }
            cell("Inbox", leading: true) {
                Text(String(format: "%02d", drafts)).font(q.display(24)).lineLimit(1).minimumScaleFactor(0.5)
                Text("UNFILED").font(q.label(10)).foregroundStyle(q.mutedColor)
            }
        }
        .overlay(alignment: .top) { QRule() }
        .overlay(alignment: .bottom) { QRule() }
        .onTapGesture { if drafts > 0 { showInbox() } }
        .accessibilityAction(named: "Open the Inbox") { if drafts > 0 { showInbox() } }
        .qArrive()
    }

    private func cell<Content: View>(_ label: String, leading: Bool = false, spacing: CGFloat = 6,
                                     @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: spacing) {
            Text(label.uppercased()).tracking(1.2).font(q.label(9.5)).foregroundStyle(q.mutedColor)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 12).padding(.leading, leading ? 12 : 0).padding(.trailing, 8)
        .overlay(alignment: .leading) { if leading { Rectangle().fill(q.lineColor).frame(width: 1) } }
        .accessibilityElement(children: .combine)
    }

    private var marathonFooter: some View {
        let stats = store.stats()
        let entries = snapshot?.totalEntries ?? stats.entries
        let words = snapshot?.totalWords ?? stats.words
        return VStack(spacing: 8) {
            QHazard(color: q.markColor).opacity(0.9)
            HStack {
                Text("~/JOURNAL")
                Spacer()
                Text("\(entries) ENTRIES · \(words >= 1000 ? String(format: "%.1fK", Double(words) / 1000) : "\(words)") WORDS")
            }
            .font(q.label(9.5)).tracking(1.2).foregroundStyle(q.mutedColor)
        }
        .padding(.top, 14)
        .accessibilityHidden(true)
    }

    // One line, straight to the inbox, without opening the page.
    private var capture: some View {
        HStack {
            TextField("", text: $line, prompt: Text("Write a line…").font(q.writing(18, italic: true))
                .foregroundColor(q.faintColor))
                .font(q.writing(18))
                .focused($lineFocused)
                .submitLabel(.done)
                .onSubmit(saveLine)
                .frame(minHeight: 44)
            if !line.trimmingCharacters(in: .whitespaces).isEmpty {
                QLink(title: "Save to Inbox", emphasised: true, action: saveLine)
                    .transition(.opacity.combined(with: .offset(x: 8)))
            }
        }
        .animation(QMotion.micro, value: line.trimmingCharacters(in: .whitespaces).isEmpty)
        .overlay(alignment: .bottom) { QRule() }
        .qHaptic(.land, trigger: savedLines)
        .qArrive()
    }

    private func takeCapture() {
        guard nav.phoneRequest == .capture else { return }
        nav.phoneRequest = nil
        // After the page (and a cold launch) has settled, or focus is lost.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { lineFocused = true }
    }

    private func saveLine() {
        let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        // Nil is a write that didn't happen (the store says why): the line
        // stays in the field to be saved again, not cleared as if it had.
        guard store.upsertDraft(previous: nil, timestamp: JournalStore.nowTS(), title: "", body: text) != nil else { return }
        line = ""
        lineFocused = false
        savedLines += 1
    }

    private var entries: some View {
        VStack(alignment: .leading, spacing: 14) {
            QLabel("Filed today", trailing: "\(filedToday.count)")
            // From the snapshot a row is a picture of the entry, not the entry:
            // nothing to delete, and a tap waits for the journal.
            let live = snapshot == nil
            ForEach(filedToday) { entry in
                let ref = live ? EntryRef(entry: entry, source: .archive(date: today)) : nil
                QEntryRow(entry: entry, onOpen: { open(id: entry.id, ref: ref) },
                          onDelete: live ? { _ = store.deleteFiledEntry(date: entry.date, entry: entry) } : nil)
                    // A just-filed entry is set down on the page; with Reduce Motion
                    // it is simply there.
                    .transition(reduceMotion ? .opacity
                                : .asymmetric(insertion: .scale(scale: 0.96, anchor: .topLeading).combined(with: .opacity),
                                              removal: .opacity))
            }
        }
        .animation(reduceMotion ? nil : QMotion.settle, value: filedToday.map(\.id))
    }

    /// Stipple: On this day as a timeline, today's newest entry on a filled dot
    /// and each earlier year on a hollow one.
    private func onThisDayTimeline(_ years: [OnThisDayYears.Year<Memory>]) -> some View {
        let shown = Array(years.prefix(Self.yearsShown))
        let latest = filedToday.first
        return VStack(alignment: .leading, spacing: 12) {
            QLabel("On this day")
            VStack(alignment: .leading, spacing: 0) {
                if let latest {
                    QTimelineStop(filled: true, first: true, last: shown.isEmpty) {
                        Button { open(id: latest.id, ref: EntryRef(entry: latest, source: .archive(date: today))) } label: {
                            stopText("Today", date: today, titles: [latest.qTitle])
                        }
                        .buttonStyle(.plain)
                    }
                }
                ForEach(Array(shown.enumerated()), id: \.element.id) { i, year in
                    QTimelineStop(first: latest == nil && i == 0, last: i == shown.count - 1) {
                        Button {
                            if let first = year.items.first { open(id: first.item.id, ref: first.item.ref) }
                        } label: {
                            stopText(year.ago.prefix(1).uppercased() + year.ago.dropFirst(),
                                     date: year.items.first?.date ?? year.year, titles: year.items.map(\.item.title))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if years.count > Self.yearsShown {
                let more = years.count - Self.yearsShown
                Text("\(more) more year\(more == 1 ? "" : "s") in Look back").font(q.ui(13)).foregroundStyle(q.mutedColor)
            }
        }
    }

    private func stopText(_ heading: String, date: String, titles: [String]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(heading).font(q.ui(13, weight: .medium)).foregroundStyle(q.inkColor)
                Spacer()
                Text(QDate.dayYear(date)).font(q.label(11)).foregroundStyle(q.mutedColor)
            }
            ForEach(Array(titles.enumerated()), id: \.offset) { _, title in
                Text(title.isEmpty ? "Untitled" : title).font(q.writing(17)).foregroundStyle(q.mutedColor)
                    .multilineTextAlignment(.leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).frame(minHeight: 44, alignment: .top)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func onThisDaySection(_ years: [OnThisDayYears.Year<Memory>]) -> some View {
        if q.isStipple { return AnyView(onThisDayTimeline(years)) }
        return AnyView(VStack(alignment: .leading, spacing: 18) {
            QLabel("On this day")
            ForEach(years.prefix(Self.yearsShown)) { year in
                VStack(alignment: .leading, spacing: 8) {
                    QYearHeading(year: year.year, ago: year.ago)
                    ForEach(Array(year.items.enumerated()), id: \.element.item.id) { i, dated in
                        Button { open(id: dated.item.id, ref: dated.item.ref) } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(dated.item.title.isEmpty ? "Untitled" : dated.item.title)
                                    .font(q.writing(18)).foregroundStyle(q.inkColor)
                                    .multilineTextAlignment(.leading)
                                if !dated.item.tagLine.isEmpty {
                                    Text(dated.item.tagLine).font(q.ui(13)).foregroundStyle(q.accentColor)
                                        .lineLimit(2).multilineTextAlignment(.leading)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .qFanIn(i)
                    }
                    if year.hidden > 0 {
                        Text("\(year.hidden) more in Look back").font(q.ui(13)).foregroundStyle(q.mutedColor)
                    }
                }
            }
            if years.count > Self.yearsShown {
                let more = years.count - Self.yearsShown
                Text("\(more) more year\(more == 1 ? "" : "s") in Look back").font(q.ui(13)).foregroundStyle(q.mutedColor)
            }
        })
    }
}

#endif
