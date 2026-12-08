//
//  KeysWalkthroughUITests.swift
//  QuireUITests
//
//  A walk through the screens the keyboard changes touch, for the screenshots
//  checked before an install (8 Dec: j/k no longer move). With a monitor drawn
//  over the app (QUIRE_DESK=live): the Inbox and its hint bar, ↑/↓ moving and
//  k not, an entry open from the Journal, j going back to the Journal, the monitor's Settings (`,`),
//  and the date sheet's hints; then the phone's Settings with its key list.
//
//  QUIRE_WALK_THEME (TEST_RUNNER_QUIRE_WALK_THEME) picks the theme (default
//  linen); QUIRE_WALK_AX=1 runs at the largest accessibility text size.
//  Screenshots go to QUIRE_SHOTS, named with QUIRE_WALK_NAME. Needs the sample
//  journal in the app's Documents/Quire, as MonitorUITests does. Nothing is written.
//

import XCTest

final class KeysWalkthroughUITests: XCTestCase {
    private var app: XCUIApplication!
    private var env: [String: String] { ProcessInfo.processInfo.environment }
    private var theme: String { env["QUIRE_WALK_THEME"].flatMap { $0.isEmpty ? nil : $0 } ?? "linen" }
    private var prefix: String { env["QUIRE_WALK_NAME"].flatMap { $0.isEmpty ? nil : $0 } ?? theme }

    override func setUp() { continueAfterFailure = true }

    func testMonitorKeys() {
        launch(["QUIRE_DESK": "live", "QUIRE_START_TAB": "inbox"])
        XCTAssertTrue(position(1).waitForExistence(timeout: 30), "the monitor shows the Inbox's first draft")
        XCTAssertTrue(label("Move").waitForExistence(timeout: 5), "the hint bar lists ↑↓ Move")
        XCTAssertFalse(label("↑↓ j k").exists, "no hint lists j k")
        shot("1-inbox")
        type("k")
        XCTAssertTrue(position(1).exists, "k does not move")
        press(.downArrow)
        XCTAssertTrue(position(2).waitForExistence(timeout: 12), "↓ moves")
        app.terminate()

        // An entry read from the Journal (with a monitor, ↩ on a draft edits it).
        // XCUITest's ↩ doesn't reach the key catcher here (on main too), so the
        // app presses ↓ ↩ itself (QUIRE_DESK_KEYS); the letters below are typed.
        launch(["QUIRE_DESK": "live", "QUIRE_START_TAB": "journal", "QUIRE_DESK_KEYS": "v↩"])
        if !label("Scroll").waitForExistence(timeout: 20) {
            add(XCTAttachment(string: app.debugDescription))
            XCTFail("an open entry's hint bar lists ↑↓ Scroll")
        }
        shot("2-read")
        type("k")
        XCTAssertTrue(label("Scroll").exists, "k leaves the entry open")
        type("j"); sleep(2)
        XCTAssertTrue(label("of 395").waitForExistence(timeout: 10), "j from an open entry goes to the Journal list")
        XCTAssertFalse(label("Scroll").exists, "and the entry is closed")
        shot("3-journal")
        type(","); sleep(2)
        XCTAssertTrue(label("Change").waitForExistence(timeout: 10), "`,` opens Settings on the monitor")
        shot("4-monitor-settings")
        press(.downArrow)
        type("j"); type("k")
        XCTAssertTrue(label("Change").exists, "j and k leave the monitor's Settings open")
        shot("5-monitor-settings-down")
        press(.escape)
        app.terminate()

        launch(["QUIRE_DESK": "date"]); sleep(2)
        XCTAssertTrue(label("Week").waitForExistence(timeout: 15), "the date sheet's hints list ↑↓ Week")
        shot("6-date")
        app.terminate()
    }

    func testPhoneSettings() {
        launch(["QUIRE_OPEN": "settings"]); sleep(2)
        shot("7-settings")
        // Help (Shortcuts, how to, what's new) holds the key list.
        let help = app.staticTexts["Help"]
        for _ in 0..<15 where !(help.exists && help.isHittable) { app.swipeUp() }
        help.tap(); sleep(2)
        shot("8-help")
        let keys = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Move, open'")).firstMatch
        for _ in 0..<40 where !(keys.exists && keys.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(keys.exists, "Settings lists the keys")
        let move = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '↑↓  ↩'")).firstMatch
        XCTAssertTrue(move.exists, "Move, open is ↑↓ ↩, without j k")
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'j k'")).firstMatch.exists, "no j k in Settings")
        if !keys.exists { add(XCTAttachment(string: app.debugDescription)) }
        shot("9-help-keys")
        app.terminate()
    }

    // MARK: Helpers

    private func launch(_ extra: [String: String]) {
        app = XCUIApplication()
        app.launchEnvironment["QUIRE_THEME"] = theme
        for (k, v) in extra { app.launchEnvironment[k] = v }
        app.launchArguments += ["-deskMonitorTheme", "phone"]
        if env["QUIRE_WALK_AX"] == "1" {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        app.launch()
        sleep(4)
    }

    private func position(_ n: Int) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "\(n) of ")).firstMatch
    }

    private func label(_ text: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    }

    private func type(_ letter: String) {
        app.typeKey(letter, modifierFlags: [])
        usleep(500_000)
    }

    private func press(_ key: XCUIKeyboardKey) {
        app.typeKey(key, modifierFlags: [])
        usleep(500_000)
    }

    private func shot(_ step: String) {
        let png = app.screenshot().pngRepresentation
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = "\(prefix)-\(step)"
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = env["QUIRE_SHOTS"] {
            try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(prefix)-\(step).png"))
        }
    }
}
