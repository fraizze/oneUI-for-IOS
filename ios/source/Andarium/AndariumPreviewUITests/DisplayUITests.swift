// SPDX-License-Identifier: GPL-2.0-or-later
// Modified for Orbe, 2026-12-22: the refresh rates in place of the 120 Hz switch.
import XCTest

/// Home's Display row and sheet in the Simulator preview, whose own probe reads the window: what the sheet lists
/// for a screen area is checked against what Home states once the area is saved (the application's own target
/// checks the accessibility tree too, in `DisplaySheetTests`). The screen area is on every device that has a
/// housing, a strip or corners to gain from, whether or not the mock system carries the display edges helper
/// (`-displayEdges 1`); only an iPhone with a home button has none. The refresh rates stand right below the screen
/// area, with 120 Hz where the screen offers it, and the rate in force ends the row's words.
final class DisplayUITests: XCTestCase {
    private static let homeButtonPhone = "iPhone14,6"

    override func setUp() {
        continueAfterFailure = false
    }

    private var model: String {
        ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? ""
    }

    private var hasHousing: Bool {
        // An iPhone, and the Duo's cover (the sheet of the Duo's inner display is the one without): the Duo is on
        // its inner display in any pose the harness states but the cover, and a Duo starts on its cover.
        let pose = ProcessInfo.processInfo.environment["ANDARIUM_FOLD_POSE"] ?? "cover"
        return model.hasPrefix("iPhone") && (model != "iPhone19,4" || pose == "cover")
    }

    /// Home, once it is up: the Display row's Change button is on the screen.
    @MainActor
    private func launchHome(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = previewTestLanguage + ["-screen", "home"] + extra
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20), "Home did not open")
        XCTAssertTrue(app.buttons["home-display-change"].waitForExistence(timeout: 20), "Home has no Display row")
        return app
    }

    /// The sheet as a screen of the preview opens it, over Home.
    @MainActor
    private func launchSheet(_ screen: String, _ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = previewTestLanguage + ["-screen", screen] + extra
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20), "\(screen) did not open")
        XCTAssertTrue(app.buttons["display-save"].waitForExistence(timeout: 20), "\(screen) has no sheet")
        return app
    }

    @MainActor
    private func openSheet(_ app: XCUIApplication) {
        // A touch in the first moments after the launch is lost: the preview is still putting its state in place.
        Thread.sleep(forTimeInterval: 2)
        app.buttons["home-display-change"].tap()
        XCTAssertTrue(app.buttons["display-save"].waitForExistence(timeout: 10), "Change did not open the sheet")
    }

    /// The pixels of the resolution ticked in the sheet, "804 by 1748".
    @MainActor
    private func tickedPixels(in app: XCUIApplication) -> String {
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "resolution-choice-"))
        let ticked = rows.allElementsBoundByIndex.first { $0.isSelected }
        XCTAssertNotNil(ticked, "no resolution is ticked")
        return String(ticked?.label.prefix { $0 != "," } ?? "")
    }

    @MainActor
    private func assertRowSays(_ words: String, in app: XCUIApplication) {
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", words)).firstMatch
        let said = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Display, "))
        XCTAssertTrue(
            row.waitForExistence(timeout: 10),
            "the row does not say \(words): \(said.allElementsBoundByIndex.map(\.label))")
    }

    @MainActor
    func testTheRowStandsBetweenSystemAndStorageWithAndWithoutTheHelper() {
        for extra in [[], ["-displayEdges", "1"]] {
            let app = launchHome(extra)
            let button = app.buttons["home-display-change"]
            XCTAssertEqual(button.label, "Change display settings")
            XCTAssertTrue(button.isHittable, "Change is not on the screen")
            XCTAssertGreaterThan(button.frame.minY, app.buttons["home-system-edit"].frame.minY, "the row is above CPU")
            let storage = app.buttons["home-storage-resize"]
            if storage.exists { XCTAssertLessThan(button.frame.minY, storage.frame.minY, "the row is below Storage") }
            app.terminate()
        }
    }

    @MainActor
    func testAPhoneWithAHomeButtonHasNoScreenAreaInTheSheet() throws {
        try XCTSkipUnless(model == Self.homeButtonPhone, "only a phone without a strip has no screen area")
        let app = launchHome(["-displayEdges", "1"])
        openSheet(app)
        XCTAssertFalse(app.buttons["screen-area-choice-safeArea"].exists, "a home-button phone has the choice")
        XCTAssertTrue(app.buttons["resolution-choice-0"].exists, "the sheet lists no resolution")
    }

    /// The default is "Whole screen"; the sheet picks the safe area, lists other pixels for it, and Save states in
    /// the row the area with the very pixels the sheet listed.
    @MainActor
    func testSaveStatesTheAreaWithThePixelsTheSheetListedForIt() throws {
        try XCTSkipIf(model == Self.homeButtonPhone || model.isEmpty, "a phone with a home button has no screen area")
        let app = launchHome(["-displayEdges", "1"])
        openSheet(app)
        let safe = app.buttons["screen-area-choice-safeArea"]
        XCTAssertTrue(safe.waitForExistence(timeout: 10), "the sheet lists no safe area")
        let whole = app.buttons["screen-area-choice-whole"]
        XCTAssertTrue(whole.exists, "the sheet lists no whole screen")
        XCTAssertEqual(app.buttons["screen-area-choice-bottom"].exists, hasHousing, "the middle choice is for a housing")
        // Nothing to save until something is picked.
        let save = app.buttons["display-save"]
        XCTAssertFalse(save.isEnabled, "Save is on before a choice")
        let wholePixels = tickedPixels(in: app)
        safe.tap()
        XCTAssertTrue(save.isEnabled, "Save is off after a choice")
        let safePixels = tickedPixels(in: app)
        XCTAssertNotEqual(safePixels, wholePixels, "the safe area is another size")
        save.tap()
        assertRowSays("Display, \(safePixels), Safe area, 60 Hz", in: app)
        // And back to the whole screen.
        openSheet(app)
        XCTAssertEqual(tickedPixels(in: app), safePixels, "the sheet opens on the pixels the row states")
        whole.tap()
        XCTAssertEqual(tickedPixels(in: app), wholePixels, "the whole screen's pixels again")
        save.tap()
        assertRowSays("Display, \(wholePixels), Whole screen, 60 Hz", in: app)
    }

    /// A release without the helper dims the whole screen of a display with a housing and says why.
    @MainActor
    func testTheWholeScreenOfADisplayWithAHousingNeedsTheHelper() throws {
        try XCTSkipUnless(hasHousing && model != Self.homeButtonPhone, "only a display with a housing dims it")
        let app = launchHome()
        openSheet(app)
        let whole = app.buttons["screen-area-choice-whole"]
        XCTAssertTrue(whole.waitForExistence(timeout: 10))
        XCTAssertFalse(whole.isEnabled, "the whole screen can be picked without the helper")
        XCTAssertTrue(whole.label.contains("Needs a newer Android version."), whole.label)
        app.terminate()
        let withHelper = launchHome(["-displayEdges", "1"])
        openSheet(withHelper)
        XCTAssertTrue(withHelper.buttons["screen-area-choice-whole"].waitForExistence(timeout: 10))
        XCTAssertTrue(withHelper.buttons["screen-area-choice-whole"].isEnabled)
    }

    /// A refresh rate's row.
    @MainActor
    private func rate(_ hertz: Int, in app: XCUIApplication) -> XCUIElement {
        app.buttons["refresh-rate-choice-\(hertz)"].firstMatch
    }

    /// Touches a rate's row. On a short window (a folding iPhone's cover, or the popover on its inner display in a
    /// book) it starts below the sheet's fold: the sheet is scrolled by its own frame until the row is in it, and
    /// back until its bar with Cancel and Save, which scrolls away on the cover, is there again.
    @MainActor
    private func pick(_ hertz: Int, in app: XCUIApplication) {
        let row = rate(hertz, in: app)
        let list = app.scrollViews.containing(.button, identifier: "refresh-rate-choice-60").firstMatch
        for _ in 0..<3 where row.frame.maxY > list.frame.maxY { list.swipeUp() }
        // By its middle's coordinate: XCUITest computes no hit point for a control in the popover of a folding
        // iPhone's inner display in a book, where a touch reaches it.
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let save = app.buttons["display-save"]
        for _ in 0..<4 where !save.exists { list.swipeDown() }
    }

    /// Home's row ends with `hertz`.
    @MainActor
    private func homeSays(_ hertz: Int, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(
            NSPredicate(format: "label BEGINSWITH %@ AND label ENDSWITH %@", "Display, ", ", \(hertz) Hz")).firstMatch
    }

    /// A screen that shows 120 frames a second lists 30, 60 and 120 Hz right below the screen area and above the
    /// resolutions, 60 ticked, with Save waiting for a change; picking 120 and Save put it in Home's row.
    @MainActor
    func testTheRatesAreBelowTheScreenAreaAndSaveStatesTheOnePickedInTheRow() {
        let app = launchSheet("display-sheet-120", ["-displayEdges", "1", "-displayScale", "1.5"])
        XCTAssertTrue(rate(120, in: app).waitForExistence(timeout: 10), "the sheet has no 120 Hz row")
        XCTAssertEqual(rate(120, in: app).label, "120 Hz, Smoother motion, more battery use.")
        XCTAssertTrue(rate(60, in: app).isSelected && !rate(120, in: app).isSelected, "60 Hz is not the default")
        let area = app.buttons["screen-area-choice-safeArea"]
        if area.exists { XCTAssertLessThan(area.frame.maxY, rate(30, in: app).frame.minY, "the rates are not below the area") }
        let resolutions = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "resolution-choice-"))
        if let first = resolutions.allElementsBoundByIndex.first {
            XCTAssertLessThan(rate(120, in: app).frame.maxY, first.frame.minY, "the rates are not above the resolutions")
        }
        let save = app.buttons["display-save"]
        XCTAssertFalse(save.isEnabled, "Save is on before a change")
        pick(120, in: app)
        XCTAssertTrue(rate(120, in: app).isSelected, "120 Hz is not ticked")
        XCTAssertTrue(save.isEnabled, "Save is off after the pick")
        save.tap()
        XCTAssertTrue(homeSays(120, in: app).waitForExistence(timeout: 10), "Home's row does not say 120 Hz")
    }

    /// Cancel drops the pick, like the sheet's other choices: the row stays as it was.
    @MainActor
    func testCancelDropsTheRate() {
        let app = launchSheet("display-sheet-120", ["-displayEdges", "1", "-displayScale", "1.5"])
        XCTAssertTrue(rate(120, in: app).waitForExistence(timeout: 10), "the sheet has no 120 Hz row")
        pick(120, in: app)
        XCTAssertTrue(rate(120, in: app).isSelected)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["home-display-change"].waitForExistence(timeout: 10), "Cancel did not close the sheet")
        XCTAssertTrue(homeSays(60, in: app).waitForExistence(timeout: 10), "Cancel kept 120 Hz")
    }

    /// With the preference already on, the sheet opens with 120 Hz ticked and Home's row says so.
    @MainActor
    func testWithItOnTheSheetOpensOnAndTheRowSaysIt() {
        let app = launchSheet("display-sheet-120-on", ["-displayEdges", "1", "-displayScale", "1.5"])
        XCTAssertTrue(rate(120, in: app).waitForExistence(timeout: 10), "the sheet has no 120 Hz row")
        XCTAssertTrue(rate(120, in: app).isSelected, "120 Hz is not ticked")
        XCTAssertFalse(app.buttons["display-save"].isEnabled, "Save is on before a change")
    }

    /// A 13-inch iPad Pro's display (native scale 2 on 1032 by 1376 points) cannot state a 120 Hz mode at its native
    /// size, so the row follows the resolution ticked and not the one saved: none at native, there at 1.5, and gone
    /// again at native, where Save has nothing to keep. The sheet is kept in the result for a look at how it moves.
    @MainActor
    func testTheRowFollowsTheResolutionTickedOnAThirteenInchIPadPro() {
        let app = launchSheet("display-sheet-120", ["-displayNative", "2", "-displayPoints", "1032x1376"])
        let fast = rate(120, in: app)
        let save = app.buttons["display-save"]
        XCTAssertEqual(tickedPixels(in: app), "2064 by 2752", "native is not ticked")
        XCTAssertFalse(fast.exists, "native has the 120 Hz row")
        keep(app, "native")

        app.buttons["resolution-choice-1"].tap()
        XCTAssertTrue(fast.waitForExistence(timeout: 10), "1.5 has no 120 Hz row")
        XCTAssertEqual(tickedPixels(in: app), "1548 by 2064")
        XCTAssertFalse(fast.isSelected)
        keep(app, "one-and-a-half")
        pick(120, in: app)
        XCTAssertTrue(fast.isSelected, "120 Hz is not ticked")
        keep(app, "one-and-a-half-on")

        app.buttons["resolution-choice-2"].tap()
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: fast)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 10), .completed, "native keeps the 120 Hz row")
        XCTAssertEqual(tickedPixels(in: app), "2064 by 2752")
        XCTAssertFalse(save.isEnabled, "Save keeps a pick whose row is gone")
        keep(app, "native-again")

        app.buttons["resolution-choice-1"].tap()
        XCTAssertTrue(fast.waitForExistence(timeout: 10), "1.5 has no 120 Hz row again")
        XCTAssertTrue(fast.isSelected, "the pick made before the row went was lost")
        XCTAssertTrue(save.isEnabled, "Save is off with 120 Hz ticked at 1.5")
    }

    /// The screen, kept in the test result.
    @MainActor
    private func keep(_ app: XCUIApplication, _ name: String) {
        Thread.sleep(forTimeInterval: 0.6)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// A screen that shows 60 frames a second, as an iPhone 15's, lists 30 and 60 Hz and says why it ends there.
    @MainActor
    func testAScreenThatShowsSixtyListsThirtyAndSixty() {
        let app = launchSheet("display-sheet", ["-displayEdges", "1"])
        XCTAssertTrue(rate(60, in: app).waitForExistence(timeout: 10), "the sheet has no 60 Hz row")
        XCTAssertTrue(rate(30, in: app).exists, "the sheet has no 30 Hz row")
        XCTAssertFalse(rate(120, in: app).exists, "the sheet has the 120 Hz row")
        XCTAssertTrue(
            app.staticTexts["This screen shows at most 60 frames a second."].exists, "the sheet does not say why")
        pick(30, in: app)
        app.buttons["display-save"].tap()
        XCTAssertTrue(homeSays(30, in: app).waitForExistence(timeout: 10), "Home's row does not say 30 Hz")
    }
}
