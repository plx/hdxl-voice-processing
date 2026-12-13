#if os(iOS) && targetEnvironment(simulator)
    import XCTest

    /// Run via script/test_denied_input.sh on a fresh English simulator. The
    /// precondition prevents an unexpected prompt or mic start on other devices.
    final class DeniedInputJourney: XCTestCase {
        @MainActor func testDeniedThenSaveAndReopenDemo() throws {
            let app = XCUIApplication()
            continueAfterFailure = false
            app.launch()
            defer { app.terminate() }

            func button(_ text: String) -> XCUIElement {
                app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
            }
            func displays(_ text: String) -> Bool {
                app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", text))
                    .firstMatch.waitForExistence(timeout: 10)
            }

            XCTAssertTrue(app.tabBars.buttons["Live"].waitForExistence(timeout: 15))
            app.tabBars.buttons["Live"].tap()
            guard displays("Microphone access denied") else {
                XCTFail("Use the dedicated denied-input simulator journey.")
                return
            }
            let enable = app.switches.matching(
                NSPredicate(format: "label CONTAINS[c] 'Enable microphone'")
            )
            .firstMatch
            XCTAssertTrue(enable.waitForExistence(timeout: 4))
            enable.tap()
            XCTAssertTrue(app.buttons["Start microphone"].isEnabled)
            app.buttons["Start microphone"].tap()
            let denial = app.staticTexts.matching(
                NSPredicate(
                    format: "identifier == 'input-status' AND label CONTAINS 'start denied'")
            ).firstMatch
            XCTAssertTrue(denial.waitForExistence(timeout: 6))
            XCTAssertTrue(app.buttons["Start microphone"].waitForExistence(timeout: 6))

            app.tabBars.buttons["Sessions"].tap()
            XCTAssertTrue(button("Export without audio").waitForExistence(timeout: 30))
            button("Export without audio").tap()
            XCTAssertTrue(app.buttons["Save"].waitForExistence(timeout: 12))
            app.buttons["Save"].tap()
            XCTAssertTrue(displays("Export saved"))
            button("Open session").tap()
            let pick = app.descendants(matching: .any).matching(
                NSPredicate(
                    format:
                        "label BEGINSWITH 'Session,' OR label BEGINSWITH 'Session.hvps' OR label == 'Session'"
                )
            ).firstMatch
            // A new Files installation can report an empty Recents list.
            if !pick.waitForExistence(timeout: 3) {
                let browse = app.tabBars.buttons["Browse"]
                XCTAssertTrue(browse.waitForExistence(timeout: 8))
                browse.tap()
                if !pick.waitForExistence(timeout: 2) {
                    let local = app.descendants(matching: .any)
                        .matching(NSPredicate(format: "label == 'On My iPhone'")).firstMatch
                    XCTAssertTrue(local.waitForExistence(timeout: 8))
                    local.tap()
                }
            }
            XCTAssertTrue(pick.waitForExistence(timeout: 12))
            pick.tap()
            let counts = app.staticTexts["archive-measurements"]
            let media = app.staticTexts["archive-media"]
            XCTAssertTrue(counts.waitForExistence(timeout: 12))
            XCTAssertTrue(media.waitForExistence(timeout: 12))
            XCTAssertEqual(counts.label, "1 series · 191 measurements · 0 unavailable · 0 gaps")
            XCTAssertEqual(media.label, "Media policy · omit · 0 embedded bytes")
        }
    }
#endif
