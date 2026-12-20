#if os(iOS) && targetEnvironment(simulator)
    import XCTest

    /// Run via script/test_denied_input.sh on a fresh English simulator. The
    /// precondition prevents an unexpected prompt or mic start on other devices.
    final class DeniedInputJourney: XCTestCase {
        @MainActor func testDeniedThenSaveAndReopenDemo() {
            let app = XCUIApplication()
            continueAfterFailure = false
            app.launch()
            defer { app.terminate() }

            func button(_ text: String) -> XCUIElement {
                app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
            }
            func displays(_ text: String, timeout: TimeInterval = 10) -> Bool {
                app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", text))
                    .firstMatch.waitForExistence(timeout: timeout)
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

            func exportAndInspect(includeDemo: Bool) {
                app.tabBars.buttons["Sessions"].tap()
                let export = button(includeDemo ? "Export with audio" : "Export without audio")
                XCTAssertTrue(export.waitForExistence(timeout: 30))
                guard displays("PVQD · BL01 · CPPS · 191 observations") else {
                    return XCTFail("Only the bundled BL01 demo can be exported in this test.")
                }
                export.tap()
                if includeDemo {
                    XCTAssertTrue(displays("complete original file"))
                    XCTAssertTrue(displays("all audio and metadata"))
                    XCTAssertFalse(app.buttons["Save"].exists)
                    button("Include original audio").tap()
                }
                // Files starts cold on the fresh device. Wait for the picker
                // to accept input and then for the app's export completion.
                let save = app.buttons["Save"]
                XCTAssertTrue(save.waitForExistence(timeout: 60))
                XCTAssertTrue(save.wait(for: \.isEnabled, toEqual: true, timeout: 10))
                XCTAssertTrue(save.wait(for: \.isHittable, toEqual: true, timeout: 10))
                save.tap()
                XCTAssertTrue(displays("Export saved", timeout: 60))
                button("Open session").tap()
                let name = includeDemo ? "Session with audio" : "Session"
                let pick = app.descendants(matching: .any).matching(
                    NSPredicate(
                        format: "label BEGINSWITH %@ OR label BEGINSWITH %@ OR label == %@",
                        name + ",", name + ".hvps", name)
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
                let policy = includeDemo ? "explicitlyInclude" : "omit"
                let bytes = includeDemo ? 176_444 : 0
                XCTAssertEqual(
                    media.label, "Media policy · \(policy) · \(bytes.formatted()) embedded bytes")
            }

            exportAndInspect(includeDemo: false)
            // Use a new window state for the second assertion so neither
            // a stale inspection nor an earlier success message can satisfy it.
            app.terminate()
            app.launch()
            XCTAssertTrue(app.tabBars.buttons["Sessions"].waitForExistence(timeout: 15))
            exportAndInspect(includeDemo: true)
        }
    }
#endif
