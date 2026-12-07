//
//  QuireKeys.swift
//  Quire
//
//  The keyboard, as in the terminal app: ↑/↓ or j/k move through a list, Return
//  opens, Esc lets go, and letters act on the selected row (f file, e edit,
//  s star, u return to the inbox, d delete). The selection is mirrored to a
//  connected monitor as a browse list with a preview. Letters sit at the end of
//  the responder chain (see KeyboardNavigation.swift), so typing is never touched.
//

#if os(iOS)

import SwiftUI

extension View {
    /// Arrow-key selection over `entries` with a per-row letter handler.
    /// `index` is the host's selection, so the list can highlight and scroll to it.
    /// `autoSelect` adopts the first row only while a monitor is connected.
    /// `publishesEmpty` false: with no rows the monitor is left alone rather than
    /// shown an empty list (Look back's "On this day", which is one part of a page).
    /// `emptyLetter`: letters that still act with no rows (Search's `/`); without
    /// it an empty list hands every key to the screen beneath.
    func qKeyList(entries: [Entry],
                  index: Binding<Int?>,
                  listTitle: String,
                  autoSelect: Bool = false,
                  publishesEmpty: Bool = true,
                  onOpen: @escaping (Entry) -> Void,
                  letter: @escaping (Entry, String) -> Bool = { _, _ in false },
                  emptyLetter: ((String) -> Bool)? = nil,
                  listKeys: [String] = [],
                  listLetter: ((String) -> Bool)? = nil,
                  focus: ((Entry) -> EntryRef?)? = nil) -> some View {
        modifier(QKeyList(entries: entries, index: index, listTitle: listTitle, autoSelect: autoSelect,
                          publishesEmpty: publishesEmpty, onOpen: onOpen, letter: letter, emptyLetter: emptyLetter,
                          listKeys: listKeys, listLetter: listLetter, focus: focus))
    }

    /// While a sheet or full-screen page is up, keep every key away from the list
    /// beneath it. `onEscape` closes it: a page with no Esc of its own must never
    /// be a dead end on the monitor, where it may be the only way out.
    /// `coversMonitor`: the sheet shows nothing of its own on the monitor (Settings,
    /// the Media Library, a calendar or date sheet opened by touch), so the monitor
    /// is told and its hint bar lists Esc rather than the keys of the page beneath.
    func qKeyBlocker(active: Bool, onEscape: @escaping () -> Void = {}, coversMonitor: Bool = false) -> some View {
        modifier(QKeyBlocker(active: active, onEscape: onEscape, coversMonitor: coversMonitor))
    }

    /// ↑/↓ and j/k scroll the page this sits in, for a page with no rows to
    /// select. Goes on the scroll view's content. Esc runs `onEscape`, or backs
    /// out as a list does.
    func qKeyScroll(onEscape: (() -> Void)? = nil) -> some View {
        modifier(QKeyScroll(onEscape: onEscape))
    }
}

/// Moves a SwiftUI `ScrollView` by a fraction of a page. iOS 17 has no way to
/// scroll by a distance, and a page of text has no rows to scroll to, so the
/// handle holds on to the `UIScrollView` underneath (see `QScrollAttach`).
@MainActor final class QScrollHandle {
    fileprivate weak var scroll: UIScrollView?

    /// -1 up, 1 down: a third of the page, so the eye keeps its place.
    func step(_ direction: Int) {
        guard let scroll else { return }
        let inset = scroll.adjustedContentInset
        let top = -inset.top
        let bottom = max(top, scroll.contentSize.height + inset.bottom - scroll.bounds.height)
        let y = min(bottom, max(top, scroll.contentOffset.y + CGFloat(direction) * scroll.bounds.height / 3))
        // At once with Reduce Motion on.
        guard !UIAccessibility.isReduceMotionEnabled else { scroll.contentOffset.y = y; return }
        UIView.animate(withDuration: 0.12, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            scroll.contentOffset.y = y
        }
    }
}

/// Goes on a `ScrollView`'s content and tells `handle` which scroll view that is.
struct QScrollAttach: UIViewRepresentable {
    let handle: QScrollHandle

    final class Probe: UIView {
        var handle: QScrollHandle?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            find()
        }

        func find() {
            var view = superview
            while let here = view {
                if let scroll = here as? UIScrollView { handle?.scroll = scroll; return }
                view = here.superview
            }
        }
    }

    func makeUIView(context: Context) -> Probe {
        let probe = Probe()
        probe.isUserInteractionEnabled = false
        probe.handle = handle
        return probe
    }

    func updateUIView(_ probe: Probe, context: Context) {
        probe.handle = handle
        probe.find()
    }
}

private struct QKeyScroll: ViewModifier {
    let onEscape: (() -> Void)?
    @State private var id = UUID()
    @State private var handle = QScrollHandle()

    func body(content: Content) -> some View {
        content
            .background(QScrollAttach(handle: handle))
            .onAppear {
                let handle = handle
                KeyCommandRouter.shared.register(id, QuireKeyHandlers(
                    moveUp: { handle.step(-1) },
                    moveDown: { handle.step(1) },
                    open: {},
                    clear: { (onEscape ?? { KeyCommandRouter.shared.onBack?() })() },
                    key: { k in
                        if k == "j" { handle.step(1); return true }
                        if k == "k" { handle.step(-1); return true }
                        return false
                    }))
                ExternalDisplayModel.shared.setScrollPage(true, by: id)
            }
            .onDisappear {
                KeyCommandRouter.shared.unregister(id)
                ExternalDisplayModel.shared.setScrollPage(false, by: id)
            }
    }
}

private struct QKeyList: ViewModifier {
    let entries: [Entry]
    @Binding var index: Int?
    let listTitle: String
    let autoSelect: Bool
    let publishesEmpty: Bool
    let onOpen: (Entry) -> Void
    let letter: (Entry, String) -> Bool
    let emptyLetter: ((String) -> Bool)?
    /// Keys for the list itself, with or without a row selected or any rows at all (the Journal's `s` and `[ ]`):
    /// declared while the list is on top, and tried before the row's letters.
    let listKeys: [String]
    let listLetter: ((String) -> Bool)?
    /// Where the selected row's entry lives, for ⌘K's commands on it.
    let focus: ((Entry) -> EntryRef?)?

    @ObservedObject private var monitor = ExternalDisplayModel.shared

    private var selectsAutomatically: Bool { autoSelect && monitor.isConnected }

    @State private var routerID = UUID()
    @State private var visible = false
    @State private var published: ExternalDisplayContent?
    /// The entry the selection is on. The host's selection is a row number, and
    /// rows move: a sync or a widget capture puts one in above, and the same
    /// number is then another entry, which `f`, `u` and `*` would act on unasked.
    /// So the entry is remembered, and the number follows it when the rows change.
    @State private var selectedID: String?

    func body(content: Content) -> some View {
        content
            .background(KeyCommandCatcher().frame(width: 0, height: 0).allowsHitTesting(false))
            .onAppear {
                visible = true
                if !monitor.isConnected { index = nil }
                adopt(); remember(); register(); publish()
            }
            .task { adopt(); remember(); register(); publish() }
            .onChange(of: monitor.isConnected) { _, connected in
                if !connected { index = nil }
                adopt(); register(); publish()
            }
            .onChange(of: index) { _, _ in remember(); register(); publish() }
            .onChange(of: monitor.relistSignal) { _, _ in publish() }
            .onChange(of: entries) { _, _ in
                adopt()
                if let id = selectedID, let i = entries.firstIndex(where: { $0.id == id }) {
                    // Still here, perhaps on another row: the selection goes with it.
                    if index != nil, index != i { index = i }
                } else if let i = index, i >= entries.count {
                    // Gone (filed, deleted): the selection keeps its place, on
                    // the next entry, or the one before if this was the last.
                    index = entries.isEmpty ? nil : entries.count - 1
                }
                remember(); register(); publish()
            }
            .onDisappear {
                visible = false
                KeyCommandRouter.shared.unregister(routerID)
                CommandFocus.shared.set(routerID, nil)
                if let published { ExternalDisplayModel.shared.clear(ifShowing: published) }
            }
    }

    /// Desk mode starts ready for ↵; phone-only lists wait for keyboard movement.
    private func adopt() {
        if visible, selectsAutomatically, index == nil, !entries.isEmpty { index = 0 }
    }

    /// Note which entry the selection is on now.
    private func remember() {
        selectedID = selected?.id
        let ref = visible ? selected.flatMap { focus?($0) } : nil
        CommandFocus.shared.set(routerID, ref.map { .init(ref: $0, isPage: false) })
    }

    private func register() {
        guard visible else { return }
        // An empty list leaves the keys to the screen beneath (↓ from Look back
        // still goes to the Journal).
        // It keeps its place in the stack (see `deactivate`), so its first row
        // doesn't lift it above the composer.
        guard !entries.isEmpty else {
            // Unless the page has a letter of its own that needs no row: it keeps
            // that one and Esc, and the arrows and ↩ have nothing to act on.
            if emptyLetter != nil || listLetter != nil {
                let listLetter = listLetter, emptyLetter = emptyLetter
                KeyCommandRouter.shared.register(routerID, QuireKeyHandlers(
                    moveUp: {}, moveDown: {}, open: {},
                    clear: { KeyCommandRouter.shared.onBack?() },
                    key: { k in listLetter?(k) == true || emptyLetter?(k) == true },
                    letters: listKeys))
            } else {
                KeyCommandRouter.shared.deactivate(routerID)
            }
            return
        }
        KeyCommandRouter.shared.register(routerID, QuireKeyHandlers(
            moveUp: { move(-1) },
            moveDown: { move(1) },
            open: { if let e = selected { onOpen(e) } },
            clear: { if index != nil, !selectsAutomatically { index = nil } else { KeyCommandRouter.shared.onBack?() } },
            key: { k in
                // The terminal's j/k: down and up, as the arrows.
                if k == "j" { move(1); return true }
                if k == "k" { move(-1); return true }
                if listLetter?(k) == true { return true }
                guard let e = selected else { return false }
                return letter(e, k)
            },
            letters: listKeys,
            edge: { last in index = last ? entries.count - 1 : 0 }
        ))
    }

    /// The row the keys act on: the host's selection, or, with a monitor showing
    /// the list, the first row, which `publish` puts on the monitor as selected
    /// before the selection has been adopted. Without this the monitor said
    /// "1 of 5" while nothing was selected, so the first ↓ only adopted that row
    /// and seemed to do nothing, and ↩ and the letters did nothing at all.
    private var current: Int? {
        if let index { return index }
        return selectsAutomatically && !entries.isEmpty ? 0 : nil
    }

    private var selected: Entry? {
        guard let i = current, entries.indices.contains(i) else { return nil }
        return entries[i]
    }

    private func move(_ delta: Int) {
        guard !entries.isEmpty else { return }
        // On a phone with no monitor, the first press adopts the top (or bottom)
        // rather than jumping to row 2.
        guard let current else { index = delta > 0 ? 0 : entries.count - 1; return }
        index = min(max(current + delta, 0), entries.count - 1)
    }

    private func publish() {
        guard visible else { return }
        let i = index.flatMap { entries.indices.contains($0) ? $0 : nil }
        guard (selectsAutomatically && (publishesEmpty || !entries.isEmpty)) || i != nil else {
            if let published { ExternalDisplayModel.shared.clear(ifShowing: published) }
            return
        }
        // Bound the mirror's payload while keeping the selected row visible
        // in journals larger than the monitor's 300-row window.
        let selected = i ?? 0
        let start = min(max(0, selected - ExternalRow.maxRows / 2), max(0, entries.count - ExternalRow.maxRows))
        let end = min(entries.count, start + ExternalRow.maxRows)
        let content = ExternalDisplayContent.browsing(listTitle: listTitle,
            rows: ExternalRow.rows(from: Array(entries[start..<end])), selected: selected - start,
            offset: start, total: entries.count)
        published = content
        ExternalDisplayModel.shared.present(content)
    }

}

private struct QKeyBlocker: ViewModifier {
    let active: Bool
    let onEscape: () -> Void
    let coversMonitor: Bool
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onChange(of: active) { _, on in apply(on) }
            .onAppear { apply(active) }
            .onDisappear {
                KeyCommandRouter.shared.unregister(id)
                if coversMonitor { ExternalDisplayModel.shared.setCovered(false, by: id) }
            }
    }

    private func apply(_ on: Bool) {
        if on {
            KeyCommandRouter.shared.register(id, QuireKeyHandlers(
                moveUp: {}, moveDown: {}, open: {}, clear: onEscape, key: { _ in true }))
        } else {
            KeyCommandRouter.shared.unregister(id)
        }
        if coversMonitor { ExternalDisplayModel.shared.setCovered(on, by: id) }
    }
}

#endif
