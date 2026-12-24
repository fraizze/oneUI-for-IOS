// SPDX-License-Identifier: GPL-2.0-or-later
//
// Added for oneUI for iOS (2026-12-24); not part of Andarium.
import XCTest

/// This version's own screens in the Simulator preview, in French: each is there, works at a touch, and leaves a
/// picture for a person to look at (ios/build/ci.sh takes the pictures out of the result).
final class OwnScreensUITests: XCTestCase {
    override func setUp() {
        // A screen that fails keeps none of the others from being seen.
        continueAfterFailure = true
    }

    @MainActor
    private func launch(_ screen: String, _ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR", "-screen", screen] + extra
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20), "\(screen) did not open")
        // The preview puts its state in place in the first moments, and a touch is lost until then.
        Thread.sleep(forTimeInterval: 3)
        return app
    }

    @MainActor
    private func picture(_ name: String) {
        Thread.sleep(forTimeInterval: 1)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Scrolls up until the element can be touched.
    @MainActor
    private func reach(_ element: XCUIElement, in app: XCUIApplication, _ what: String) {
        for _ in 0..<8 where !(element.exists && element.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(element.exists && element.isHittable, "\(what) is not on the screen")
    }

    /// Touches a row's switch where it stands, at the row's end: a row is one element here, and its middle is the
    /// words, which do nothing (`BluetoothRowUITests` touches it the same way).
    @MainActor
    private func flip(_ row: XCUIElement) {
        let width = max(row.frame.width, 1)
        row.coordinate(withNormalizedOffset: CGVector(dx: max(0.88, 1 - 42 / width), dy: 0.5)).tap()
    }

    @MainActor
    private func expect(_ row: XCUIElement, _ value: String, _ what: String) {
        let deadline = Date().addingTimeInterval(5)
        while row.value as? String != value, Date() < deadline { Thread.sleep(forTimeInterval: 0.2) }
        XCTAssertEqual(row.value as? String, value, what)
    }

    @MainActor
    func testHomeWithItsProfilesAndTheSettingsToCheck() {
        let app = launch("home", ["-memoryMiB", "1024", "-preparedCode", "YES"])
        XCTAssertTrue(
            app.descendants(matching: .any)["home-settings-caution"].waitForExistence(timeout: 10),
            "1 GiB of memory is not said to be little")
        picture("1-accueil")
        let save = app.buttons["home-preset-own-save"]
        reach(save, in: app, "My profile")
        picture("2-profils")
        save.tap()
        XCTAssertTrue(app.buttons["home-preset-own"].waitForExistence(timeout: 10), "the profile was not saved")
        // The three that come with the application change the settings, and mine brings them back.
        app.buttons["home-preset-performance"].tap()
        XCTAssertTrue(app.buttons["home-preset-performance"].isSelected, "Performance is not in force")
        app.buttons["home-preset-own"].tap()
        XCTAssertTrue(app.buttons["home-preset-own"].isSelected, "my profile is not in force")
        picture("3-mon-profil")
        // A switch is there twice for the test: the row's and the control in it.
        let prepared = app.switches.matching(identifier: "prepared-code").firstMatch
        reach(prepared, in: app, "Prepared code")
        expect(prepared, "1", "the prepared code is not on")
        picture("4-code-prepare")
        flip(prepared)
        expect(prepared, "0", "the switch did not turn off")
        picture("5-code-prepare-coupe")
        flip(prepared)
        expect(prepared, "1", "the switch did not turn on again")
    }

    @MainActor
    func testTheDisplaySheetWithItsDensitiesAndOrientations() {
        let app = launch("display-sheet")
        picture("6-affichage")
        let large = app.buttons["density-choice-large"]
        reach(large, in: app, "the densities")
        large.tap()
        XCTAssertTrue(large.isSelected, "Large was not ticked")
        let landscape = app.buttons["orientation-choice-landscape"]
        reach(landscape, in: app, "the orientations")
        landscape.tap()
        XCTAssertTrue(landscape.isSelected, "Landscape was not ticked")
        picture("7-taille-et-orientation")
        app.buttons["display-save"].tap()
        XCTAssertTrue(app.buttons["home-display-change"].waitForExistence(timeout: 10), "Save did not go back to Home")
        picture("8-accueil-apres")
    }

    @MainActor
    func testThePerformanceReport() throws {
        let app = launch("settings-stats", ["-orbe.performanceReports", try Self.reports()])
        let row = app.buttons["settings-performance-report"]
        reach(row, in: app, "the report's row")
        picture("9-reglages")
        row.tap()
        XCTAssertTrue(app.buttons["performance-measure"].waitForExistence(timeout: 10), "the report did not open")
        picture("10-bilan")
    }

    /// Two made-up measurements, as the application keeps them: they are there to see the page, and say nothing of
    /// any device.
    private static func reports() throws -> String {
        func report(_ median: Int, _ slow: Int, _ smooth: Double, ago: Double, preset: String) -> [String: Any] {
            [
                "id": UUID().uuidString, "date": Date().addingTimeInterval(-ago).timeIntervalSinceReferenceDate,
                "version": "1.3 (23)", "release": "20261224-oneuiforios-r40",
                "settings": [
                    "cores": 6, "memoryMiB": 3072, "width": 590, "height": 1278, "dotsPerInch": 240, "rate": 60,
                    "preset": preset, "jit": false,
                ] as [String: Any],
                "figures": [
                    "seconds": 30.0, "motionSeconds": 21.0, "medianRate": median, "slowRate": slow, "smoothShare": smooth,
                    "offeredFrames": 1200, "unshownFrames": 14, "processorShare": 0.34, "processorPeak": 0.81,
                    "ramHeldBytes": 2_100_000_000, "graphicsBytes": 410_000_000, "graphicsRefusals": 0,
                ] as [String: Any],
                "memoryInUseBytes": 1_500_000_000, "startSeconds": 48, "heatBefore": 0, "heatAfter": 1,
            ]
        }
        let data = try JSONSerialization.data(withJSONObject: [
            report(11, 7, 0.22, ago: 60, preset: "performance"), report(10, 6, 0.18, ago: 4000, preset: "balanced"),
        ])
        return "<" + data.map { String(format: "%02x", $0) }.joined() + ">"
    }
}
