import XCTest

/// Captures App Store-style screenshots of CnG Collection in --screenshot-demo mode.
final class ScreenshotTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        var args = ["--screenshot-demo"]
        if let base = ProcessInfo.processInfo.environment["CNG_SCREENSHOT_API_BASE_URL"], !base.isEmpty {
            args += ["--screenshot-api-base-url", base]
        }
        app.launchArguments = args
    }

    private var outputDirectory: URL {
        let env = ProcessInfo.processInfo.environment
        let path = env["SCREENSHOT_DIR"] ?? env["SIMCTL_CHILD_SCREENSHOT_DIR"] ?? "/tmp/cng-screenshots"
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    private func capture(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)

        let dir = outputDirectory
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try screenshot.pngRepresentation.write(to: dir.appendingPathComponent("\(name).png"))
        } catch {
            // Direct write can fail inside the simulator sandbox; the XCTAttachment
            // in the .xcresult bundle is the fallback the workflow extracts from.
            NSLog("Direct screenshot write failed for \(name): \(error)")
        }
    }

    private func settle(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    private func tapTab(_ label: String) {
        let tab = app.tabBars.buttons[label]
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "Tab \(label) not found")
        tab.tap()
    }

    func testCaptureScreens() throws {
        app.launch()

        // 1. Portfolio
        XCTAssertTrue(app.navigationBars["Portfolio"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Umbreon VMAX (Alternate Art)"].waitForExistence(timeout: 10))
        settle(4) // let card thumbnails download
        capture("01-portfolio")

        // 2. Search (live results)
        tapTab("Search")
        let chip = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Charizard ex")).firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 10), "Charizard ex quick search chip not found")
        chip.tap()
        let resultPredicate = NSPredicate(format: "label CONTAINS %@", "Scarlet & Violet: 151")
        let firstResult = app.buttons.matching(resultPredicate).firstMatch
        let loaded = firstResult.waitForExistence(timeout: 15)
        if !loaded {
            // Fall back to any result row that mentions Charizard below the search field.
            settle(8)
        }
        settle(4) // let result thumbnails download
        capture("02-search")

        // 3. Item detail
        let target = firstResult.exists ? firstResult : app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Charizard ex")).firstMatch
        XCTAssertTrue(target.exists, "No search result to open")
        target.tap()
        let ebayButton = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "View live eBay sold comps")).firstMatch
        XCTAssertTrue(ebayButton.waitForExistence(timeout: 15), "Item detail did not open")
        settle(4) // let artwork and pricing load
        capture("03-item-detail")

        // 4. Scan
        tapTab("Scan")
        settle(2)
        capture("04-scan")

        // 5. Movers
        tapTab("Movers")
        XCTAssertTrue(app.navigationBars["Movers"].waitForExistence(timeout: 10))
        settle(6)
        capture("05-movers")
    }
}
