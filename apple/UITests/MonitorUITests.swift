//
//  MonitorUITests.swift
//  QuireUITests
//
//  Monitor Mode in every theme, driven from a hardware keyboard in a simulator:
//  ↑/↓ move through the Inbox and the monitor follows, ↩ opens the draft, and
//  the page read keeps the editor's line spacing. The monitor is
//  drawn over the app with QUIRE_DESK=live (simulators have no second screen).
//
//  Needs a journal with at least three drafts in the Inbox, the newest a
//  paragraph long enough to wrap. Nothing is written.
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

    // MARK: Helpers

    private func launch(theme: String, desk: String = "live") {
        app = XCUIApplication()
        app.launchEnvironment["QUIRE_THEME"] = theme
        app.launchEnvironment["QUIRE_DESK"] = desk
        app.launchEnvironment["QUIRE_START_TAB"] = "inbox"
        app.launch()
        sleep(4)
    }

    /// The monitor's place in the Inbox: "Inbox · 2 of 1154" (Stipple, Press) or
    /// the browse list's "2 of 1154".
    private func position(_ n: Int) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "\(n) of ")).firstMatch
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
