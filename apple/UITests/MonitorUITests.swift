//
//  MonitorUITests.swift
//  QuireUITests
//
//  Monitor Mode in every theme, driven from a hardware keyboard in a simulator:
//  ↑/↓ move through the Inbox and the monitor follows, ↩ opens the draft, and
//  the page read keeps the editor's line spacing. The monitor is
//  drawn over the app with QUIRE_DESK=live (simulators have no second screen).
//
//  Every theme has the same keys, hidden mode (VS Code) too: testOneKeyMapInEveryTheme.
//
//  Needs a journal with at least three drafts in the Inbox, the newest a
//  paragraph long enough to wrap (the repository's sample/ journal, copied into
//  the app's Documents/Quire, will do). Nothing is written.
//
//  Screenshots go to the folder named by QUIRE_SHOTS (pass
//  TEST_RUNNER_QUIRE_SHOTS to xcodebuild); without it they are only attached.
//  QUIRE_THEMES (TEST_RUNNER_QUIRE_THEMES), comma-separated, picks the themes.
//

import XCTest

final class MonitorUITests: XCTestCase {
    private var app: XCUIApplication!

    private static let allThemes = ["almanac", "broadsheet", "linen", "cinema", "night", "marathon", "marathon-day",
                                    "press", "press-night", "stipple", "stipple-night"]
    private var themes: [String] {
        guard let list = ProcessInfo.processInfo.environment["QUIRE_THEMES"], !list.isEmpty else { return Self.allThemes }
        return list.split(separator: ",").map(String.init)
    }

    override func setUp() { continueAfterFailure = true }

    func testArrowsMoveTheInboxInEveryTheme() {
        for theme in themes {
            launch(theme: theme)
            // The Inbox starts on its first draft with a monitor connected.
            XCTAssertTrue(position(1).waitForExistence(timeout: 30), "\(theme): the monitor shows the first draft")
            shot("\(theme)-1-browse")
            press(.downArrow)
            XCTAssertTrue(position(2).waitForExistence(timeout: 12), "\(theme): ↓ moves to the second draft")
            press(.downArrow)
            XCTAssertTrue(position(3).waitForExistence(timeout: 12), "\(theme): ↓ again, the third")
            shot("\(theme)-2-down")
            press(.upArrow)
            XCTAssertTrue(position(2).waitForExistence(timeout: 12), "\(theme): ↑ goes back to the second")
            app.terminate()
        }
    }

    /// The draft read on the monitor, its wrapped lines spaced as the editor
    /// spaces them; then the same entry in the monitor's editor (QUIRE_DESK=entry).
    func testReadAndEditPagesInEveryTheme() {
        for theme in themes {
            launch(theme: theme)
            XCTAssertTrue(position(1).waitForExistence(timeout: 30), "\(theme): the monitor shows the first draft")
            press(.return)
            sleep(2)
            shot("\(theme)-3-read")
            app.terminate()
            launch(theme: theme, desk: "entry")
            sleep(2)
            shot("\(theme)-4-edit")
            app.terminate()
        }
    }

    /// One key map in every theme, hidden mode (the monitor dressed as VS Code)
    /// included: there is no per-theme map. ↑/↓ and j/k step through the Inbox
    /// and back, the hint bar lists them, and the first ↑/↓ from Today lands on
    /// the Journal's first or last entry (it used to land on the second, or stay
    /// on the first, in every theme). Hidden mode has no "1 of 3" to read, so
    /// there the Explorer's selected file is followed instead.
    func testOneKeyMapInEveryTheme() {
        for theme in themes + ["vscode"] {
            launch(theme: theme)
            let first = place(theme)
            XCTAssertNotNil(first, "\(theme): the monitor shows the Inbox's first draft")
            if theme != "vscode" { XCTAssertTrue(position(1).exists, "\(theme): the Inbox starts on 1") }
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'Move'")).firstMatch.waitForExistence(timeout: 5), "\(theme): the hint bar lists the arrows' Move")
            press(.downArrow)
            let second = place(theme)
            XCTAssertNotEqual(second, first, "\(theme): ↓ moves")
            if theme != "vscode" { XCTAssertTrue(position(2).exists, "\(theme): ↓ goes to 2") }
            press(.upArrow)
            XCTAssertEqual(place(theme), first, "\(theme): ↑ comes back")
            type("j")
            XCTAssertEqual(place(theme), second, "\(theme): j is ↓, as everywhere")
            type("k")
            XCTAssertEqual(place(theme), first, "\(theme): k is ↑")
            app.terminate()

            launch(theme: theme, tab: "today")
            press(.downArrow); sleep(1)
            let top = place(theme)
            XCTAssertNotNil(top, "\(theme): ↓ from Today opens the Journal")
            if theme != "vscode" { XCTAssertTrue(position(1).exists, "\(theme): ↓ from Today selects the Journal's first entry") }
            press(.downArrow)
            XCTAssertNotEqual(place(theme), top, "\(theme): ↓ again moves on")
            app.terminate()
            launch(theme: theme, tab: "today")
            press(.upArrow); sleep(1)
            let bottom = place(theme)
            XCTAssertNotNil(bottom, "\(theme): ↑ from Today opens the Journal")
            XCTAssertNotEqual(bottom, top, "\(theme): ↑ from Today is the other end")
            if theme != "vscode", let bottom {
                // "395 of 395".
                let n = bottom.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }.suffix(2)
                XCTAssertTrue(n.count == 2 && n.first == n.last && n.last! > 2,
                              "\(theme): ↑ from Today selects the Journal's last entry (\(bottom))")
            }
            app.terminate()
        }
    }

    func testExploreEdit() {
        for theme in ["stipple-night"] {
            launch(theme: theme)
            _ = position(1).waitForExistence(timeout: 30)
            type("e"); sleep(3)
            let caret = app.otherElements["monitorCaret"]
            func where_() -> String {
                let st = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Ln '")).firstMatch
                return (caret.exists ? "\(caret.frame)" : "nocaret") + (st.exists ? " " + st.label : "")
            }
            print("EXPLORE \(theme) start \(where_())")
            press(.upArrow); sleep(1); print("EXPLORE \(theme) up1 \(where_())")
            press(.upArrow); sleep(1); print("EXPLORE \(theme) up2 \(where_())")
            shot("f-\(theme)-up2")
            press(.leftArrow); press(.leftArrow); sleep(1); print("EXPLORE \(theme) left2 \(where_())")
            press(.downArrow); sleep(1); print("EXPLORE \(theme) down1 \(where_())")
            app.typeText("Q"); sleep(1); print("EXPLORE \(theme) typed \(where_())")
            let t = app.textViews["monitorText"]
            if t.exists, let v = t.value as? String, let r = v.range(of: "Q") { print("EXPLORE \(theme) Q at \(v.distance(from: v.startIndex, to: r.lowerBound)) of \(v.count)") }
            shot("f-\(theme)-typed")
            app.typeKey(.delete, modifierFlags: []); sleep(1)
            app.terminate()
        }
    }

    // MARK: Helpers

    /// `theme` "vscode" is hidden mode: a monitor theme over the phone's Night.
    private func launch(theme: String, desk: String = "live", tab: String = "inbox") {
        app = XCUIApplication()
        app.launchEnvironment["QUIRE_THEME"] = theme == "vscode" ? "night" : theme
        app.launchEnvironment["QUIRE_DESK"] = desk
        app.launchEnvironment["QUIRE_START_TAB"] = tab
        app.launchArguments += ["-deskMonitorTheme", theme == "vscode" ? "vscode" : "phone"]
        app.launch()
        sleep(4)
    }

    /// The monitor's place in the Inbox: "Inbox · 2 of 1154" (Stipple, Press) or
    /// the browse list's "2 of 1154".
    private func position(_ n: Int) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "\(n) of ")).firstMatch
    }

    /// Where the monitor's selection is: its "2 of 3", or in hidden mode the
    /// Explorer's selected file.
    private func place(_ theme: String) -> String? {
        let found = theme == "vscode"
            ? app.descendants(matching: .any).matching(NSPredicate(format: "selected == true AND label ENDSWITH '.md'")).firstMatch
            : app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "(?i).*\\b[0-9]+ of [0-9]+.*")).firstMatch
        return found.waitForExistence(timeout: 12) ? found.label : nil
    }

    private func type(_ letter: String) {
        app.typeKey(letter, modifierFlags: [])
        usleep(500_000)
    }

    private func press(_ key: XCUIKeyboardKey) {
        app.typeKey(key, modifierFlags: [])
        usleep(500_000)
    }

    private func shot(_ name: String) {
        let png = app.screenshot().pngRepresentation
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["QUIRE_SHOTS"] {
            try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
        }
    }
}
