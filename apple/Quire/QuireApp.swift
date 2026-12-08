//
//  QuireApp.swift
//  Quire
//
//  App entry point. Registers bundled fonts, owns the single JournalStore, and
//  drives the light/dark/auto theme (persisted). Runs on iOS + macOS.
//
//  iOS additions:
//  - UIApplicationDelegateAdaptor to handle home screen quick actions
//  - onOpenURL handler for quire://write deep links from the widget
//  - NotificationRouter taps (the daily reminder, the weekly resurfacing
//    note, and OpenNewDraftIntent)
//

import SwiftUI
import CoreText
#if canImport(CoreSpotlight)
import CoreSpotlight
#endif
#if canImport(UIKit)
import UIKit
#endif
#if canImport(AppKit)
import AppKit
#endif

enum AppColorScheme: String, CaseIterable, Identifiable {
    case auto, light, dark
    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .auto:  return "Auto"
        case .light: return "Light"
        case .dark:  return "Dark"
        }
    }
    var systemImage: String {
        switch self {
        case .auto:  return "circle.lefthalf.filled"
        case .light: return "sun.max.fill"
        case .dark:  return "moon.fill"
        }
    }
    var resolved: ColorScheme? {
        switch self {
        case .auto:  return nil
        case .light: return .light
        case .dark:  return .dark
        }
    }
}

// MARK: - App delegate (iOS only — quick actions + launch handling)

#if canImport(UIKit)
/// A `UIResponder` (not merely `NSObject`) so it joins the responder chain: the
/// hardware-keyboard commands below are declared here precisely because the app
/// delegate sits at the *end* of that chain, which means they fire for keys
/// nothing else wanted — and a focused text field, being earlier in the chain,
/// keeps its arrows and `?` to itself.
final class QuireAppDelegate: UIResponder, UIApplicationDelegate {
    /// Stashed on launch so we can handle quick actions before nav is ready.
    /// Static: under SwiftUI the app's delegate object is SwiftUI's wrapper,
    /// so the scene delegate can't reach this one through UIApplication.
    static var pendingShortcut: UIApplicationShortcutItem?

    // MARK: Hardware keyboard

    override var canBecomeFirstResponder: Bool { true }

    override var keyCommands: [UIKeyCommand]? {
        let arrows = [
            UIKeyCommand(input: UIKeyCommand.inputUpArrow,   modifierFlags: [], action: #selector(quireMoveUp)),
            UIKeyCommand(input: UIKeyCommand.inputDownArrow, modifierFlags: [], action: #selector(quireMoveDown)),
        ] + (KeyCommandRouter.shared.wantsSideways ? [
            // ← → only while the monitor's date picker is up.
            UIKeyCommand(input: UIKeyCommand.inputLeftArrow,  modifierFlags: [], action: #selector(quireMoveLeft)),
            UIKeyCommand(input: UIKeyCommand.inputRightArrow, modifierFlags: [], action: #selector(quireMoveRight)),
        ] : [])
        // Arrows would otherwise be eaten by a scroll view's own key handling.
        // Deliberately not applied to Return or "?", which have no competing
        // system behaviour and are better left to ordinary chain order.
        for command in arrows { command.wantsPriorityOverSystemBehavior = true }
        let displayKeys: [UIKeyCommand] = ExternalDisplayModel.shared.isConnected ? [
            UIKeyCommand(title: "Larger display text", action: #selector(displayLarger), input: "=", modifierFlags: [.command, .alternate]),
            UIKeyCommand(title: "Larger display text", action: #selector(displayLarger), input: "+", modifierFlags: [.command, .alternate]),
            UIKeyCommand(title: "Smaller display text", action: #selector(displaySmaller), input: "-", modifierFlags: [.command, .alternate]),
            UIKeyCommand(title: "Next display theme", action: #selector(displayTheme), input: "t", modifierFlags: [.command, .alternate]),
            UIKeyCommand(title: "Pause / resume display", action: #selector(displayPause), input: "p", modifierFlags: [.command, .alternate]),
            UIKeyCommand(title: "Toggle key hints", action: #selector(quireToggleHints), input: "h", modifierFlags: [.command, .alternate]),
        ] : []
        // The terminal app's keys. The letters live here, at the end of the responder
        // chain, so a text field that has focus takes them for itself and typing is
        // never touched. `j` is the Journal; ↑/↓ move (no j/k since 8 Dec). `k` acts on
        // nothing but stays declared, so a press is caught here as before rather
        // than wandering the responder chain.
        let letters = (["n", "i", "j", "k", "l", "/", "r", "f", "e", "t", "d", "u", "p", ",", "*"] + KeyCommandRouter.shared.extraLetters)
            .map { UIKeyCommand(input: $0, modifierFlags: [], action: #selector(quireLetter(_:))) }
        // Control chords while writing, declared only then, and ahead of the text
        // system (which would otherwise read ^f, ^p, ^d, ^t as cursor edits).
        let chords: [UIKeyCommand] = KeyCommandRouter.shared.wantsChords
            ? KeyCommandRouter.chords.map {
                let c = UIKeyCommand(input: $0, modifierFlags: .control, action: #selector(quireChord(_:)))
                c.wantsPriorityOverSystemBehavior = true
                return c
            } : []
        return arrows + displayKeys + letters + chords + [
            CommandResponders.toggle,
            UIKeyCommand(input: "\r", modifierFlags: [], action: #selector(quireOpenSelection)),
            UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(quireClearSelection)),
            EscapeChord.commandPeriod.keyCommand(action: #selector(quireClearSelection)),
            UIKeyCommand(input: "?", modifierFlags: [], action: #selector(quireToggleHints)),
        ]
    }

    @objc private func displayLarger() { ExternalDisplayModel.shared.adjustTextSize(1) }
    @objc private func displaySmaller() { ExternalDisplayModel.shared.adjustTextSize(-1) }
    @objc private func displayTheme() { ExternalDisplayModel.shared.cycleTheme() }
    @objc private func displayPause() { ExternalDisplayModel.shared.togglePause() }
    @objc private func quireMoveLeft() { KeyCommandRouter.shared.sideways(-1) }
    @objc private func quireMoveRight() { KeyCommandRouter.shared.sideways(1) }
    @objc private func quireLetter(_ command: UIKeyCommand) {
        if let input = command.input { KeyCommandRouter.shared.key(input) }
    }
    @objc private func quireChord(_ command: UIKeyCommand) {
        if let input = command.input { KeyCommandRouter.shared.chord(input) }
    }
    @objc private func quireMoveUp()   { KeyCommandRouter.shared.moveUp() }
    @objc private func quireMoveDown() { KeyCommandRouter.shared.moveDown() }
    @objc private func quireOpenSelection()  { KeyCommandRouter.shared.open() }
    @objc private func quireClearSelection() { KeyCommandRouter.shared.clear() }
    @objc private func quireToggleHints()    { ShortcutHints.toggle() }

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // ⌘K: the menu's host, and what it watches.
        QuireCommandMenu.install()
        // Register home screen quick actions.
        QuireQuickAction.register()
        // If launched via a quick action, stash it — RootView picks it up.
        if let item = launchOptions?[.shortcutItem] as? UIApplicationShortcutItem {
            Self.pendingShortcut = item
            return false   // per Apple docs: return false when handling at launch
        }
        return true
    }

    /// Quire runs in scenes (the Info.plist's scene manifest), and then iOS
    /// gives a home screen quick action to the window's scene delegate, never
    /// to the app delegate: the launch option and `performActionFor` below
    /// stayed silent, so "New draft" only opened the app. The app's own
    /// windows get `QuireWindowSceneDelegate`; the external display keeps the
    /// configuration the manifest gives it.
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        if connectingSceneSession.role == .windowApplication {
            config.delegateClass = QuireWindowSceneDelegate.self
        } else if connectingSceneSession.role == .windowExternalDisplayNonInteractive {
            config.delegateClass = ExternalDisplaySceneDelegate.self
        }
        return config
    }

    func application(
        _ application: UIApplication,
        performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        // App was already running; post a notification so RootView handles it.
        NotificationCenter.default.post(
            name: .quireHandleShortcut,
            object: shortcutItem
        )
        completionHandler(true)
    }
}

/// Hands a quick action to the app the way the app delegate meant to: one
/// that launched the app is stashed for RootView's first task, one that
/// arrives while it's running is posted.
final class QuireWindowSceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let item = connectionOptions.shortcutItem else { return }
        QuireAppDelegate.pendingShortcut = item
        // In case the app's views were already up (a second window on iPad).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            guard QuireAppDelegate.pendingShortcut === item else { return }
            QuireAppDelegate.pendingShortcut = nil
            NotificationCenter.default.post(name: .quireHandleShortcut, object: item)
        }
    }

    func windowScene(_ windowScene: UIWindowScene,
                     performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        NotificationCenter.default.post(name: .quireHandleShortcut, object: shortcutItem)
        completionHandler(true)
    }
}

extension Notification.Name {
    static let quireHandleShortcut = Notification.Name("com.caddickbrown.quire.handleShortcut")
}
#endif

// MARK: - Root

/// iPhone and iPad get the Quire design, laid out by size class rather than by
/// device; the Mac keeps the earlier shell until its own pass.
struct AppRoot: View {
    var body: some View {
        #if os(iOS)
        QuireThemed { PhoneRoot() }
        #else
        RootView()
        #endif
    }
}

// MARK: - App

@main
struct QuireApp: App {
    @StateObject private var store = JournalStore()
    @StateObject private var nav   = NavigationModel()
    @ObservedObject private var router = NotificationRouter.shared
    @AppStorage("colorScheme") private var colorSchemeRaw: String = AppColorScheme.auto.rawValue
    @AppStorage("accentColor") private var accentRaw: String = AccentTheme.blue.rawValue
    @Environment(\.scenePhase) private var scenePhase
    #if canImport(UIKit)
    @UIApplicationDelegateAdaptor(QuireAppDelegate.self) private var delegate
    #endif

    init() {
        Self.registerBundledFonts()
        // Before any notification can arrive: the delegate handles the
        // reminder's inline "Write a line…" action and resurfacing taps.
        NotificationResponder.shared.install()
    }

    var body: some Scene {
        let accent = AccentTheme.color(forRaw: accentRaw)
        return WindowGroup {
            AppRoot()
                .environmentObject(store)
                .environmentObject(nav)
                .onChange(of: scenePhase) { _, phase in
                    switch phase {
                    case .active:
                        // Relock check first, so entry text isn't up while the
                        // Face ID sheet decides.
                        AppLockManager.shared.didBecomeActive()
                        // Pick up edits made while we were away — another device,
                        // the jnl CLI, a Siri quick-add — and take the scheduled
                        // backup if one came due while we were closed.
                        store.reloadIfChanged()
                        store.autoBackupIfDue()
                        // Plan the next weekly resurfacing note if none is pending.
                        Task { await ResurfacingScheduler.ensureScheduled(store: store) }
                    case .background:
                        AppLockManager.shared.didEnterBackground()
                        // The rebuild an open editor was holding back: nobody
                        // is typing now, and the widgets want today's words.
                        store.settlePendingRebuild()
                    case .inactive:
                        // The app-switcher snapshot is taken on the way out —
                        // the veil has to be up before .background arrives.
                        AppLockManager.shared.willResignActive()
                    @unknown default:
                        break
                    }
                }
                #if os(macOS)
                // scenePhase stays .active across app switches on macOS, so
                // returning from the jnl CLI or Finder never refreshed — this
                // notification is what actually fires there.
                .onReceive(NotificationCenter.default.publisher(
                    for: NSApplication.didBecomeActiveNotification)) { _ in
                    store.reloadIfChanged()
                    store.autoBackupIfDue()
                }
                #endif
                .tint(accent)
                .environment(\.accent, accent)
                // The setting can only be changed on the Mac; on iOS the theme decides.
                #if os(macOS)
                .preferredColorScheme(
                    AppColorScheme(rawValue: colorSchemeRaw)?.resolved
                )
                #endif
                // Deep links: quire://write (composer), quire://timer (start a
                // session), quire://entry?date=…&ts=… (open one entry — the
                // widget's On This Day line and notifications land here),
                // quire://today, quire://inbox and quire://capture (Today with
                // its one-line field focused) from the widgets and controls.
                .onOpenURL { url in
                    guard url.scheme == "quire" else { return }
                    switch url.host {
                    case "write":
                        nav.requestNewEntry()
                    case "today":
                        nav.request(.today)
                    case "inbox":
                        nav.request(.inbox)
                    case "capture":
                        nav.request(.capture)
                    case "timer":
                        if !nav.timerRunning {
                            if nav.timerRemaining <= 0 {
                                // `object(forKey:)`, not `integer(forKey:)`: an
                                // untouched setting reads as 0 there, and the
                                // link started a one-minute session.
                                let minutes = UserDefaults.standard
                                    .object(forKey: WritingTimer.minutesKey) as? Int
                                    ?? WritingTimer.defaultMinutes
                                nav.timerRemaining = max(minutes, 1) * 60
                            }
                            nav.timerRunning = true
                        }
                    case "entry":
                        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
                        openEntry(date: items?.first(where: { $0.name == "date" })?.value,
                                  ts: items?.first(where: { $0.name == "ts" })?.value)
                    default:
                        break
                    }
                }
                // Notification taps: the daily reminder opens the composer, the
                // weekly resurfacing note opens the entry it teased. These come
                // through NotificationRouter rather than a NotificationCenter
                // post so a tap that launched the app cold isn't missed.
                .onReceive(router.$pending.compactMap { $0 }) { action in
                    // Async so clearing doesn't publish inside a view update.
                    DispatchQueue.main.async { router.pending = nil }
                    switch action {
                    case .write:
                        nav.requestNewEntry()
                    case .entry(let date, let ts, let journal):
                        openEntry(date: date, ts: ts, journal: journal)
                    }
                }
                // A draft was added outside the UI (notification quick-write).
                .onReceive(NotificationCenter.default.publisher(for: .quireJournalChangedExternally)) { _ in
                    store.reloadIfChanged()
                }
                #if canImport(CoreSpotlight)
                // A tapped Spotlight result (Settings → Privacy → Spotlight).
                .onContinueUserActivity(CSSearchableItemActionType) { activity in
                    guard let id = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String else { return }
                    openSpotlight(id)
                }
                #endif
                #if canImport(UIKit)
                // Quick action notification (app foregrounded via shortcut)
                .onReceive(NotificationCenter.default.publisher(for: .quireHandleShortcut)) { note in
                    if let item = note.object as? UIApplicationShortcutItem {
                        _ = QuireQuickAction.handle(item, nav: nav)
                    }
                }
                // Pending quick action from cold launch
                .task {
                    if let item = QuireAppDelegate.pendingShortcut {
                        QuireAppDelegate.pendingShortcut = nil
                        _ = QuireQuickAction.handle(item, nav: nav)
                    }
                }
                #endif
        }
        #if os(macOS)
        .defaultSize(width: 1100, height: 680)
        #endif
        .commands { AppCommands(nav: nav) }
    }

    /// An entry reference from a deep link or a notification. The navigation
    /// model holds it until the journal's index is built (a cold launch), then
    /// looks in the named split journal, the day, every split journal and the
    /// inbox: `NavigationModel.openLink`.
    private func openEntry(date: String?, ts: String?, journal: String? = nil) {
        guard let ts, !ts.isEmpty else { return }
        nav.openLink(date: date, ts: ts, journal: journal)
    }

    /// A tapped Spotlight result, by its identifier; held the same way.
    private func openSpotlight(_ id: String) {
        #if canImport(CoreSpotlight)
        nav.openWhenIndexed { store in SpotlightIndexer.resolve(identifier: id, store: store) }
        #endif
    }

    private static func registerBundledFonts() {
        guard let urls = Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: "fonts")
                ?? Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil)
        else { return }
        for url in urls {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }
}

/// Menu commands + keyboard shortcuts (macOS menu bar; hardware keyboards on iPad).
struct AppCommands: Commands {
    @ObservedObject var nav: NavigationModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Entry") { nav.requestNewEntry() }
                .keyboardShortcut("n", modifiers: .command)
        }
        CommandGroup(after: .sidebar) {
            Button(nav.focusMode ? "Exit Focus Mode" : "Focus Mode") { nav.focusMode.toggle() }
                .keyboardShortcut("f", modifiers: [.command, .option])
        }
        // ⌘B/⌘I wrap the selection in **/_ in whichever editor is focused —
        // the editors listen for these (WritingTextEditor.Coordinator).
        CommandGroup(replacing: .textFormatting) {
            Button("Bold") { NotificationCenter.default.post(name: .quireFormatBold, object: nil) }
                .keyboardShortcut("b", modifiers: .command)
            Button("Italic") { NotificationCenter.default.post(name: .quireFormatItalic, object: nil) }
                .keyboardShortcut("i", modifiers: .command)
        }
        CommandMenu("Go") {
            Button("Write")    { nav.section = .write }.keyboardShortcut("1", modifiers: .command)
            Button("Inbox")    { nav.section = .inbox }.keyboardShortcut("2", modifiers: .command)
            Button("Journal")  { nav.section = .archive }.keyboardShortcut("3", modifiers: .command)
            Button("Tags")     { nav.section = .tags }.keyboardShortcut("4", modifiers: .command)
            Button("Search")   { nav.section = .search }.keyboardShortcut("f", modifiers: [.command, .shift])
            Divider()
            Button("Stats")    { nav.section = .stats }
            // No ⌘, here on iOS: UIKit already puts a Settings item carrying
            // that shortcut in the main menu, and registering a second one
            // makes the menu builder drop one of them as a duplicate
            // (_UIMenuBuilderError) — leaving the key undefined behaviour.
            #if os(macOS)
            Button("Settings") { nav.section = .settings }.keyboardShortcut(",", modifiers: .command)
            #else
            Button("Settings") { nav.section = .settings }
            #endif
        }
    }
}
