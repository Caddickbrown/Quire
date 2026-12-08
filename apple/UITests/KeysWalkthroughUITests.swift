//
//  KeysWalkthroughUITests.swift
//  QuireUITests
//
//  A walk through the screens the keyboard changes touch, for the screenshots
//  checked before an install (8 Dec: j/k no longer move). With a monitor drawn
//  over the app (QUIRE_DESK=live): the Inbox and its hint bar, ↑/↓ moving and
//  k not, an open draft, j going to the Journal, the monitor's Settings (`,`),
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
    private var name: String { env["QUIRE_WALK_NAME"].flatMap { $0.isEmpty ? nil : $0 } ?? theme }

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
        press(.return); sleep(2)
        XCTAssertTrue(label("Scroll").waitForExistence(timeout: 10), "an open draft's hint bar lists ↑↓ Scroll")
        shot("2-read")
        type("k")
        XCTAssertTrue(label("Scroll").exists, "k leaves the draft open")
        type("j"); sleep(2)
        XCTAssertTrue(label("Starred").waitForExistence(timeout: 10), "j from an open draft goes to the Journal")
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
        // Down to the keyboard section, a screenful at a time.
        let keys = app.staticTexts["Move, open"]
        for _ in 0..<25 where !(keys.exists && keys.isHittable) { app.swipeUp(velocity: .fast) }
        XCTAssertTrue(keys.exists, "Settings lists the keys")
        XCTAssertTrue(app.staticTexts["↑↓  ↩"].exists, "Move, open is ↑↓ ↩, without j k")
        shot("8-settings-keys")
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
        attachment.name = "\(name)-\(step)"
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = env["QUIRE_SHOTS"] {
            try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name)-\(step).png"))
        }
    }
}
