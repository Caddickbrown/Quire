//
//  MediaUITests.swift
//  QuireUITests
//
//  Images pasted into the writing page, in a simulator: a PNG and an animated
//  GIF (the GIF offered beside a still of its first frame, as an app's Copy
//  may), then ink-only ones. Each is put on the clipboard by the test, pasted
//  with ⌘V, and must land as a link of its own type; the page is then filed,
//  then closed, so it stays in the Inbox.
//
//  These leave drafts behind: run them only against a fresh simulator, never a
//  journal anyone keeps. The fixture images are read from the folder named by
//  QUIRE_FIXTURES (pass TEST_RUNNER_QUIRE_FIXTURES to xcodebuild):
//  still.png, anim.gif, ink-still.png, ink-anim.gif. Without it they skip.
//

import XCTest
import UIKit
import UniformTypeIdentifiers
import ImageIO

final class MediaUITests: XCTestCase {
    private var app: XCUIApplication!
    private var titleField: XCUIElement { app.textFields["composer.title"] }
    private var body: XCUIElement { app.textViews["composer.body"] }
    private var closeButton: XCUIElement { app.buttons["composer.close"] }
    private var bodyText: String { body.value as? String ?? "" }

    override func setUp() { continueAfterFailure = false }

    private func fixture(_ name: String) throws -> Data {
        guard let dir = ProcessInfo.processInfo.environment["QUIRE_FIXTURES"] else {
            throw XCTSkip("QUIRE_FIXTURES is not set: these tests leave drafts, so run them on a fresh simulator only")
        }
        return try Data(contentsOf: URL(fileURLWithPath: dir).appendingPathComponent(name))
    }

    /// A still of a GIF's first frame, as PNG, to offer beside it.
    private func firstFrame(_ gif: Data) -> Data {
        let src = CGImageSourceCreateWithData(gif as CFData, nil)!
        return UIImage(cgImage: CGImageSourceCreateImageAtIndex(src, 0, nil)!).pngData()!
    }

    func test1PasteInkOnlyImages() throws {
        let still = try fixture("ink-still.png"), anim = try fixture("ink-anim.gif")
        launch(title: "Ink only")
        paste([[UTType.png.identifier: still]], expecting: ".ink.png)")
        paste([[UTType.png.identifier: firstFrame(anim), UTType.gif.identifier: anim]], expecting: ".ink.gif)")
        close()
    }

    func test2PastePNGAndAnimatedGIF() throws {
        let still = try fixture("still.png"), anim = try fixture("anim.gif")
        launch(title: "Looks from BestShot")
        paste([[UTType.png.identifier: still]], expecting: ".png)")
        // Offered as a GIF and a PNG: the GIF must win, bytes and all.
        paste([[UTType.png.identifier: firstFrame(anim), UTType.gif.identifier: anim]], expecting: ".gif)")
        XCTAssertEqual(bodyText.components(separatedBy: "](assets/").count - 1, 2, "two links: \(bodyText)")
        close()
    }

    // MARK: Steps

    private func launch(title: String) {
        app = XCUIApplication()
        app.launchEnvironment["QUIRE_OPEN"] = "write"
        app.launch()
        XCTAssertTrue(body.waitForExistence(timeout: 120), "the writing page opens")
        let tip = app.buttons["Continue"]
        if tip.waitForExistence(timeout: 2) { tip.tap() }
        titleField.tap()
        app.typeText(title)
        body.tap()
    }

    private func paste(_ items: [[String: Any]], expecting suffix: String) {
        UIPasteboard.general.setItems(items)
        let before = bodyText
        // An "Allow Paste" question, if iOS asks one, is answered yes.
        let monitor = addUIInterruptionMonitor(withDescription: "Allow Paste") { alert in
            let allow = alert.buttons["Allow Paste"]
            guard allow.exists else { return false }
            allow.tap(); return true
        }
        defer { removeUIInterruptionMonitor(monitor) }
        if !hasFocus(body) { body.tap() }
        // The first hardware key after the software keyboard can be lost while
        // the simulator changes over: asked again.
        for _ in 1...3 where bodyText == before {
            app.typeKey("v", modifierFlags: .command)
            let deadline = Date().addingTimeInterval(6)
            while bodyText == before, Date() < deadline {
                let allow = app.buttons["Allow Paste"]
                if allow.exists { allow.tap() }
                Thread.sleep(forTimeInterval: 0.3)
            }
        }
        print("MEDIA-UI body after paste: \(bodyText.debugDescription)")
        let added = String(bodyText.dropFirst(before.count))
        XCTAssertTrue(added.contains("](assets/") && added.contains(suffix), "pasted as \(suffix): \(added.debugDescription)")
    }

    /// Closes the page; it stays a draft in the Inbox, with its pictures.
    private func close() {
        closeButton.tap()
        XCTAssertTrue(body.waitForNonExistence(timeout: 20), "saved and closed")
    }

    private func hasFocus(_ element: XCUIElement) -> Bool {
        element.exists && ((element.value(forKey: "hasKeyboardFocus") as? Bool) ?? false)
    }
}
