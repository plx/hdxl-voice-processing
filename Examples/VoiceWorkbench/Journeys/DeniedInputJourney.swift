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
            XCTAssertTrue(app.staticTexts["input-status"].waitForExistence(timeout: 6))
            XCTAssertTrue(app.staticTexts["input-status"].label.contains("denied"))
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
            XCTAssertTrue(displays("191 measurements"))
            XCTAssertTrue(displays("0 embedded bytes"))
        }
    }
#endif
