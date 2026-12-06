//
//  ReaderScreen.swift
//  Quire
//
//  One entry, set as a page. Actions are icons along the top; the text gets the
//  measure and the leading it deserves.
//

#if os(iOS)

import SwiftUI
import UIKit

struct ReaderScreen: View {
    @EnvironmentObject private var store: JournalStore
    @Environment(\.quire) private var q
    @Environment(\.dismiss) private var dismiss
    /// Settings → Text size (16–26); the body is set two points above it.
    @AppStorage("fontSize") private var fontSize: Double = Double(Theme.defaultFontSize)

    let ref: EntryRef
    var onEdit: (EntryRef) -> Void
    var onRetime: (EntryRef) -> Void
    /// `t` from the keyboard, which may change the date on the monitor instead.
    var onRetimeKey: ((EntryRef) -> Void)?
    /// Set when the page sits beside the list (regular width) rather than pushed
    /// over it: leaving clears the selection instead of popping the stack.
    var onClose: (() -> Void)?

    @State private var entry: Entry
    @State private var confirmDelete = false
    /// A File, Return to Inbox or Delete that didn't happen: said under the
    /// actions, on the page, which stays open.
    @State private var failure: String?
    @State private var routerID = UUID()
    @State private var visible = false
    @State private var scroller = QScrollHandle()
    /// The body as blocks, kept until the body changes (see `Parsed`).
    @State private var parsed = Parsed()

    init(ref: EntryRef, onEdit: @escaping (EntryRef) -> Void, onRetime: @escaping (EntryRef) -> Void,
         onRetimeKey: ((EntryRef) -> Void)? = nil, onClose: (() -> Void)? = nil) {
        self.ref = ref
        self.onEdit = onEdit
        self.onRetime = onRetime
        self.onRetimeKey = onRetimeKey
        self.onClose = onClose
        _entry = State(initialValue: ref.entry)
    }

    private var current: EntryRef { EntryRef(entry: entry, source: ref.source) }

    private var titleFont: Font {
        if q.isMarathon { return q.display(30) }
        if q.isPress { return q.heading(31, weight: q.headFontWeight, italic: !entry.qHasTitle) }
        if q.isStipple { return q.ui(24, weight: .medium) }
        return q.writing(34, weight: .medium, italic: !entry.qHasTitle)
    }

    /// The first picture in the body (Stipple's band is made from it).
    private var firstPicture: URL? {
        for block in parsed.blocks(of: entry.shownBody) {
            if case .media(let path, _) = block, MediaKind(path: path) == .image {
                return store.assetURL(forRelative: path)
            }
        }
        return nil
    }
    private var isDraft: Bool { ref.source == .inbox }

    var body: some View {
        VStack(spacing: 0) {
            actionBar
            ScrollView {
                VStack(spacing: 0) {
                    // Stipple: the entry's first picture, dithered, across the column.
                    if q.isStipple, let url = firstPicture { QStippleBand(url: url) }
                    VStack(alignment: .leading, spacing: q.isStipple ? 12 : q.isPress ? 14 : 20) {
                        Text(QMarkdown.emphasis(q.caps(entry.qHasTitle ? entry.displayTitle : "Untitled")))
                            .font(titleFont)
                            .foregroundStyle(entry.qHasTitle ? q.inkColor : q.mutedColor)
                            .fixedSize(horizontal: false, vertical: true)
                        if q.isStipple {
                            QDetailsRow(entry: entry, isDraft: isDraft) { onRetime(current) }
                        }
                        QTitleRule().qDrawIn()
                        ForEach(Array(parsed.blocks(of: entry.shownBody).enumerated()), id: \.offset) { _, block in blockView(block) }
                        footer
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, q.isStipple ? 20 : 26).padding(.top, q.isStipple ? 4 : 12).padding(.bottom, 40)
                }
                .background(QScrollAttach(handle: scroller))
            }
        }
        .background(q.pageColor)
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: ref) { _, new in entry = new.entry; mirror() }
        .onChange(of: store.revision) { _, _ in refresh(); mirror() }
        .onAppear { visible = true; mirror(); registerKeys(); focus() }
        // ⌘K's commands act on the entry as it is now: starred, retimed, edited.
        .onChange(of: entry) { _, _ in focus() }
        .onDisappear {
            visible = false
            CommandFocus.shared.set(routerID, nil)
            DeskConfirm.shared.cancel(owner: routerID)
            ExternalDisplayModel.shared.releasePage(owner: routerID)
            KeyCommandRouter.shared.unregister(routerID)
        }
        .confirmationDialog("Delete this entry?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { delete() }
        }
        .qKeyBlocker(active: confirmDelete, onEscape: { confirmDelete = false })
    }

    // MARK: Actions

    private var actionBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                // Beside the list there is nothing to go back to.
                if onClose == nil { QLink(title: "‹ Back") { close() } }
                Spacer()
                action(entry.isStarred ? "star.fill" : "star", entry.isStarred ? "Starred" : "Star",
                       color: entry.isStarred ? (q.isStipple ? q.inkColor : q.spotColor) : (q.isPress || q.isStipple ? q.inkColor : q.mutedColor)) {
                    store.toggleStar(entry, source: ref.source); refresh()
                }
                if isDraft {
                    action("archivebox", "File", color: q.accentColor, bold: true) { file() }
                } else {
                    action("tray.and.arrow.up", "Return to Inbox", color: q.mutedColor) { unfile() }
                }
                action("trash", "Delete", color: q.isPress || q.isStipple ? q.inkColor : .red) { askDelete() }
                action("pencil", "Edit", color: q.inkColor, bold: true) { onEdit(current) }
                CommandMenuButton()
            }
            .padding(.horizontal, 20)
            // Stipple says when in its details row, under the title.
            if !q.isStipple {
            Button { onRetime(current) } label: {
                Text("\(QDate.fullDay(entry.date)), \(QDate.time(entry.ts))")
                    .font(q.ui(13)).foregroundStyle(q.inkColor)
                    .underline(pattern: .dot)
                    .frame(maxWidth: .infinity, alignment: .leading).frame(minHeight: 44)
                    .padding(.horizontal, 26).contentShape(Rectangle())
            }
            .buttonStyle(.quire)
            .accessibilityHint("Changes the date and time")
            }
            if let failure {
                Text(failure).font(q.ui(13)).foregroundStyle(q.accentColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 26).padding(.bottom, 10)
            }
            QRule()
        }
    }

    /// A plain icon, as in the masthead: no bubble, a 44pt target, the word as
    /// its accessibility label. Accent still marks File; Edit is the heavier one.
    private func action(_ symbol: String, _ label: String, color: Color, bold: Bool = false,
                        _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: symbol).font(.system(size: 18, weight: bold ? .semibold : .regular))
                .foregroundStyle(color)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.quire)
        .accessibilityLabel(label)
    }

    /// This page's entry is what ⌘K's commands act on while it is open.
    private func focus() {
        guard visible else { return }
        CommandFocus.shared.set(routerID, .init(ref: current, isPage: true))
    }

    /// Show the entry on a connected monitor while it is open.
    private func mirror() {
        guard visible else { return }
        ExternalDisplayModel.shared.present(.reading(
            title: entry.displayTitle, date: QDate.date(entry.ts) ?? Date(), text: entry.shownBody, isStarred: entry.isStarred,
            isDraft: isDraft), owner: routerID)
    }

    /// The page here and its twin on the monitor, together.
    private func scroll(_ direction: Int) {
        scroller.step(direction)
        ExternalDisplayModel.shared.pageScroll.step(direction)
    }

    /// The terminal app's keys for an open entry: ↑/↓ or j/k scroll, e edit, * star,
    /// f file, u return to the inbox, t date and time, d delete, Esc back to the list
    /// it came from, with or without a monitor. The list keeps its selection, and its
    /// own Esc goes on to Today.
    private func registerKeys() {
        KeyCommandRouter.shared.register(routerID, QuireKeyHandlers(
            moveUp: { scroll(-1) }, moveDown: { scroll(1) }, open: {},
            clear: { close() },
            key: { k in
                switch k {
                case "j": scroll(1); return true
                case "k": scroll(-1); return true
                case "e": onEdit(current); return true
                case "*": store.toggleStar(entry, source: ref.source); refresh(); return true
                case "f": if isDraft { file() }; return isDraft
                case "u": if !isDraft { unfile() }; return !isDraft
                case "t": (onRetimeKey ?? onRetime)(current); return true
                case "d": askDelete(); return true
                // Space plays the entry's first voice note or video where the monitor shows the page; again stops it.
                case " ":
                    guard DeskDatePicker.shared.isAvailable, let first = QuireCommandMenu.playable(entry).first else { return false }
                    if MediaPlayback.shared.current == first { MediaPlayback.shared.stop() }
                    else { QuireCommandMenu.run(.play(first)) }
                    return true
                default: return false
                }
            },
            letters: [" "]))
    }

    /// On the monitor in desk mode, where the keyboard can answer; the phone's
    /// dialog otherwise.
    private func askDelete() {
        let asked = DeskConfirm.shared.ask(.init(kicker: isDraft ? "Draft" : "Entry",
                                                 question: isDraft ? "Delete this draft?" : "Delete this entry?",
                                                 detail: DeskConfirm.describe(entry), when: DeskConfirm.when(entry),
                                                 action: "Delete"), owner: routerID) {
            // A delete that failed is said on the panel, which stays up.
            delete() ? nil : (store.lastWriteError ?? "The entry could not be deleted.")
        }
        if !asked { confirmDelete = true }
    }

    /// The three actions that take the entry off this page close it only when
    /// they happened. They used to close it whatever the store said, so a write
    /// that failed looked the same as one that landed.
    private func file() {
        finish(store.fileDraft(entry) != nil, or: "The draft could not be filed.")
    }

    private func unfile() {
        finish(store.returnToInbox(entry, source: ref.source), or: "The entry could not be returned to the Inbox.")
    }

    @discardableResult private func delete() -> Bool {
        let done: Bool
        switch ref.source {
        case .inbox: done = store.deleteEditorDraft(entry)
        case .archive(let d): done = store.deleteFiledEntry(date: d, entry: entry)
        case .journal(let n): done = store.deleteJournalEntry(name: n, entry: entry)
        }
        return finish(done, or: "The entry could not be deleted.")
    }

    @discardableResult private func finish(_ done: Bool, or message: String) -> Bool {
        if done { failure = nil; close() } else { failure = store.lastWriteError ?? message }
        return done
    }

    private func close() {
        if let onClose { onClose() } else { dismiss() }
    }

    /// Re-read the entry after an edit, a retime or a star (an edit that moved
    /// it to another day pops back instead).
    private func refresh() {
        let pool: [Entry]
        switch ref.source {
        case .inbox: pool = store.inboxDrafts
        case .archive: pool = store.archiveEntries.first { $0.date == entry.date }?.entries ?? []
        case .journal(let n): pool = store.entries(inJournal: n)
        }
        if let found = Self.locate(entry, in: pool) { entry = found }
    }

    /// The entry on this page, among those now in its file. Two entries can
    /// share a second (imports make these), so the timestamp alone found the
    /// first of them and Star, Delete and Edit then acted on that one. Its id
    /// first (the file, the second, and which of that second's entries it is);
    /// then its text, for an entry that came without a place in a file; a
    /// timestamp only when a single entry has it.
    static func locate(_ entry: Entry, in pool: [Entry]) -> Entry? {
        if let same = pool.first(where: { $0.id == entry.id }) { return same }
        let sameText = pool.filter { $0.raw == entry.raw }
        if sameText.count == 1 { return sameText[0] }
        let sameTime = pool.filter { $0.ts == entry.ts }
        return sameTime.count == 1 ? sameTime[0] : nil
    }

    // MARK: Body

    fileprivate enum Block { case heading(String, Int), quote(String), media(String, caption: String), text(String) }

    /// The blocks of the body last drawn. The page is redrawn for every change
    /// the store announces (each autosave, under the composer too), and parsing
    /// the body again each time, links and all, was done for nothing.
    private final class Parsed {
        private var body: String?
        private var blocks: [Block] = []
        func blocks(of body: String) -> [Block] {
            if self.body == body { return blocks }
            blocks = ReaderScreen.blocks(of: body)
            self.body = body
            return blocks
        }
    }

    private static func blocks(of body: String) -> [Block] {
        body.components(separatedBy: "\n\n").flatMap { raw -> [Block] in
            let part = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !part.isEmpty else { return [] }
            // Only the first line of a block is its heading. `## Morning` with
            // its paragraph straight under it, no blank line between, was set
            // whole in heading type and cut off at 300 characters; what follows
            // the line now reads as any other text does (a quote, a photo).
            let hashes = part.prefix { $0 == "#" }.count
            let line = part.prefix { $0 != "\n" }
            // (A heading line that carries a photo is left to the photo's path, as before.)
            if hashes > 0, hashes <= 3, part.dropFirst(hashes).first == " ", !line.contains("![") {
                let rest = part.dropFirst(line.count).trimmingCharacters(in: .whitespacesAndNewlines)
                let heading = Block.heading(String(line.dropFirst(hashes + 1)).qClamped(300), hashes)
                return [heading] + (rest.isEmpty ? [] : prose(rest))
            }
            return prose(part)
        }
    }

    /// A block that isn't a heading: media and the text around it, a quote, or text.
    private static func prose(_ part: String) -> [Block] {
        // Media links are found with the same parser the Journal page uses,
        // so a photo that shows there shows here: wherever it sits in the
        // paragraph, and with a caption, a title or spaces round it. Text
        // around it, a voice memo's transcript say, reads as text.
        let segments = parseMediaSegments(part)
        if segments.contains(where: { if case .image = $0 { true } else { false } }) {
            return segments.flatMap { seg -> [Block] in
                switch seg {
                case .image(let path, let caption): return [.media(path, caption: caption)]
                case .text(let t):
                    let text = t.trimmingCharacters(in: .whitespacesAndNewlines)
                    return text.isEmpty ? [] : text.qChunks(1500).map { Block.text($0) }
                }
            }
        }
        if part.hasPrefix(">") {
            return part.split(separator: "\n").map { $0.drop { $0 == ">" || $0 == " " } }.joined(separator: "\n")
                .qChunks(1500).map { Block.quote($0) }
        }
        return part.qChunks(1500).map { Block.text($0) }
    }

    @ViewBuilder private func blockView(_ block: Block) -> some View {
        switch block {
        case .heading(let text, let level):
            Text(QMarkdown.inline(text, accent: q.accentColor))
                .font(q.isStipple ? q.ui(level == 1 ? 20 : 17, weight: .medium)
                      : q.heading(level == 1 ? 28 : 23, weight: q.isPress ? .semibold : .medium)).foregroundStyle(q.inkColor)
                .padding(.top, 8)
        case .quote(let text):
            if q.isPress {
                // A bar of the dot screen at its heaviest, the quote in muted italic.
                HStack(alignment: .top, spacing: 14) {
                    QDotScreen(size: .l).frame(width: 9)
                    Text(QMarkdown.inline(text, accent: q.accentColor))
                        .font(q.writing(fontSize, italic: true)).foregroundStyle(q.mutedColor).lineSpacing(fontSize * 0.45)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .fixedSize(horizontal: false, vertical: true)
            } else if q.isStipple {
                Text(QMarkdown.inline(text, accent: q.accentColor))
                    .font(q.writing(fontSize - 3, italic: true)).foregroundStyle(q.mutedColor).lineSpacing((fontSize - 3) * 0.6)
                    .padding(.leading, 16)
                    .overlay(alignment: .topLeading) {
                        Text("\u{201C}").font(q.ui(20)).foregroundStyle(q.mutedColor).offset(y: -4).accessibilityHidden(true)
                    }
            } else {
                Text(QMarkdown.inline(text, accent: q.accentColor))
                    .font(q.writing(19, italic: true)).foregroundStyle(q.mutedColor).lineSpacing(6)
                    .padding(.leading, 16)
            }
        case .media(let path, let caption):
            VStack(spacing: 8) {
                mediaView(path, caption: caption)
                if !caption.isEmpty {
                    Text(caption)
                        .font(q.writing(15, italic: true)).foregroundStyle(q.mutedColor)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                }
            }
        case .text(let text):
            // Stipple's Inter reads smaller: 15/1.65 at the default size.
            let size = q.isStipple ? fontSize - 3 : q.isPress ? fontSize : fontSize + 2
            Text(QMarkdown.inline(text, accent: q.accentColor))
                .font(q.writing(size)).foregroundStyle(q.inkColor)
                .lineSpacing(q.isStipple ? size * 0.65 : q.isPress ? size * 0.55 : 8)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func mediaView(_ path: String, caption: String) -> some View {
        let url = store.assetURL(forRelative: path)
        switch MediaKind(path: path) {
        // A player belongs to its file: blocks are told apart by their place on
        // the page, so without this another file arriving in the same place
        // kept the last one's player, still playing.
        case .video where url != nil:
            VideoView(url: url!)
                .aspectRatio(16 / 9, contentMode: .fit).frame(maxWidth: .infinity)
                .accessibilityLabel(caption.isEmpty ? "Attached video" : caption)
                .id(url!)
        case .audio where url != nil:
            AudioPlayerView(url: url!)
                .id(url!)
        default:
            if let url {
                ReaderImage(url: url, path: path, caption: caption).id(url)
            } else {
                Text(path).font(q.mono(12)).foregroundStyle(q.mutedColor)
            }
        }
    }

    private var footer: some View {
        HStack {
            Text("\(entry.wordCount) words · \(isDraft ? "draft" : "filed")")
            Spacer()
            if let file = entry.file { Text(file).lineLimit(1).truncationMode(.head) }
        }
        .font(q.isStipple ? q.ui(11.5) : q.mono(11)).foregroundStyle(q.mutedColor)
        .padding(.top, q.isStipple ? 8 : 10)
        .overlay(alignment: .top) { if q.isStipple { QRule() } }
        .padding(.top, q.isStipple ? 4 : 0)
    }
}

/// A photo on the page. Decoded off the main thread, and no larger than the
/// screen can show: a full-size photo read while the page was being drawn held
/// the page up, and held tens of megabytes for each one.
private struct ReaderImage: View {
    @Environment(\.quire) private var q
    @Environment(\.displayScale) private var displayScale
    let url: URL
    let path: String
    let caption: String

    private enum Loaded { case waiting, image(Image), animated(AnimatedFrames), missing }
    @State private var loaded = Loaded.waiting

    /// The screen's longer side, in pixels: enough for either way up.
    private var side: Int {
        let bounds = UIScreen.main.bounds.size
        return Int(max(bounds.width, bounds.height) * displayScale)
    }

    var body: some View {
        Group {
            switch loaded {
            case .image(let image):
                // An ink-only image takes the page's ink, and its red plate the accent.
                let ink = MediaTraits.of(url).ink
                (ink ? image.renderingMode(.original) : image).resizable().scaledToFit().frame(maxWidth: .infinity)
                    .foregroundStyle(q.inkColor)
                    .qTwoInk(ink, ink: q.inkColor, spot: q.spotColor)
                    .accessibilityLabel(caption.isEmpty ? "Attached photo" : caption)
            case .animated(let frames):
                AnimatedFramesView(frames: frames,
                                   label: caption.isEmpty ? "Attached animation" : caption,
                                   ink: MediaTraits.of(url).ink, tint: q.inkColor, spot: q.spotColor,
                                   buttonFont: q.ui(14, weight: .semibold))
                    .frame(maxWidth: .infinity)
            case .missing:
                Text(path).font(q.mono(12)).foregroundStyle(q.mutedColor)
            case .waiting:
                // Room for it, so the page moves little when it arrives.
                Color.clear.aspectRatio(4 / 3, contentMode: .fit).frame(maxWidth: .infinity)
                    .accessibilityHidden(true)
            }
        }
        .task(id: url) {
            let side = side
            if let hit = RowThumbnail.cached(url, side: side) { loaded = .image(hit); return }
            // A GIF that moves is played (decoded to the screen's size, or
            // smaller if long); anything else is a still, as before.
            let decoded: Loaded = await Task.detached(priority: .userInitiated) {
                if MediaTraits.of(url).animated, let frames = AnimatedImage.decode(url: url, maxPixel: side) {
                    return .animated(frames)
                }
                return RowThumbnail.load(url, side: side).map(Loaded.image) ?? .missing
            }.value
            guard !Task.isCancelled else { return }
            loaded = decoded
        }
    }
}

#endif
