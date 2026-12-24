// SPDX-License-Identifier: GPL-2.0-or-later
// Modified for oneUI for iOS, 2026-12-23: the refresh rates in place of the 120 Hz switch; the density and the orientation.

import AndariumCore
import AndariumCoreTestSupport
import SwiftUI
import Testing
import UIKit
@testable import Andarium

/// Home's Display row and the sheet its Change opens, as the application draws them and VoiceOver reads them: the
/// row states the pixels, where the device offers the choice the screen area, and the refresh rate of the next
/// start; the sheet lists the display's areas, right below them the refresh rates, with 120 Hz where the screen is
/// offered it, every resolution, the densities and the orientations, and one Save keeps what was changed (`FoldSessionHostingTests` has the layout in
/// every pose and the row following the choice, `SheetPresentationTests` the heights, `EdgesRuntimeTests` what
/// Android is told, `ScreenAreaPreferenceTests` the rules of what is ticked and what saving stores). SwiftUI
/// publishes its accessibility elements only while application accessibility is on (the Simulator preference
/// `ApplicationAccessibilityEnabled`, as `Kernarium/scripts/run-ios-simulator-tests.sh` sets it).
@MainActor
@Suite(.serialized)
struct DisplaySheetTests {
    private static let title = "Display"
    private static let change = "Change display settings"
    private static let footer = "Takes effect at the next start."
    private nonisolated static let phone = CGSize(width: 402, height: 778)

    private let host = HostDevice(
        name: "iPhone", processorCount: 6, memory: MemoryPolicy(maximumsMiB: [4096]), freeStorageBytes: 40_000_000_000
    )

    /// Home with a machine to start, on a display that reads as `fold` (nil: one that does not fold), with the
    /// window's own reading and the helper's version in the release, where a test says so, and the native scale of
    /// that screen (3 where it gives none). Nothing reads the window, so the display has no size until a test gives
    /// it one (`measured`).
    private func model(fold: FoldReading? = nil, screen: ScreenReading? = nil, displayEdges: Int = 0) -> AppModel {
        let model = AppModel(
            guest: Guest.fresh(on: host), host: host,
            system: SystemInfo(
                version: "17", release: "r2", kernel: "Linux 6.18", architecture: "arm64, 4 KiB pages",
                displayEdges: displayEdges, appVersion: "1"),
            capabilities: .device, createRequirementBytes: 1
        )
        model.launchApplied = true
        model.driver = StubDriver(plan: .normal)
        model.phase = .home
        model.fold = fold
        model.screen = screen
        model.screenDidChange(nativeScale: screen?.nativeScale ?? 3)
        return model
    }

    /// A model that states its screen and display, which offers no choice of screen area.
    private func stated(
        native: Double, chosen: GuestDisplayScale? = nil, points: CGSize = Self.phone, limit: UInt64 = 0
    ) -> AppModel {
        let model = model()
        model.statedNativeScale = native
        model.statedDisplayPoints = points
        model.screenDidChange(nativeScale: native)
        model.displayPointsDidChange(points)
        model.chosenScale = chosen
        model.memoryLimitBytes = limit
        return model
    }

    /// A model whose screen shows `rate` frames a second, on a display of 804 by 1556 pixels (a phone's default):
    /// at 120 the next start can be asked for 120 Hz.
    private func showing(_ rate: Int, native: Double = 3) -> AppModel {
        let model = stated(native: native, limit: UInt64(8) << 30)
        model.screenDidChange(nativeScale: native, maximumFramesPerSecond: rate)
        return model
    }

    /// A 13-inch iPad Pro that shows 120 frames a second: native scale 2 on a display of 1032 by 1376 points, so
    /// native is 2064 by 2752 pixels, which the EDID cannot state at 120 Hz, and 1.5 is 1548 by 2064, which it can.
    private func thirteenInch(chosen: GuestDisplayScale? = nil, on: Bool = false) -> AppModel {
        let model = stated(
            native: 2, chosen: chosen, points: CGSize(width: 1032, height: 1376), limit: UInt64(8) << 30)
        model.screenDidChange(nativeScale: 2, maximumFramesPerSecond: 120)
        if on { model.setHighRefresh(true) }
        return model
    }

    /// A refresh rate's row, "120 Hz, " and its line; the rates of the list; and the one that is ticked.
    private static func refresh(_ elements: [Element], _ rate: Int = 120) -> Element? {
        elements.first { $0.label.hasPrefix("\(rate) Hz, ") }
    }
    private static func rates(_ elements: [Element]) -> [Int] {
        elements.compactMap { element in
            guard let end = element.label.range(of: " Hz, ") else { return nil }
            return Int(element.label[..<end.lowerBound])
        }
    }
    private static func ticked(_ elements: [Element]) -> [Int] {
        rates(elements.filter { $0.traits.contains(.selected) })
    }

    /// Gives the model the size Home's probe reads: the size stated for the area in force, `window` where
    /// nothing states one. A point of the display is a pixel, so the rows read in points.
    private func measured(_ model: AppModel, window: CGSize = Self.phone) {
        model.chooseResolution(.points)
        model.displayPointsDidChange(model.statedGuestSize ?? window)
    }

    // MARK: Reading what is drawn

    /// An accessibility element as it is drawn.
    private struct Element {
        var label: String
        var traits: UIAccessibilityTraits
        var node: NSObject
    }

    private static func elements(in root: UIView) -> [Element] {
        var found: [Element] = []
        for node in ScreenTree.distinctNodes(in: root) {
            if let label = node.accessibilityLabel, !label.isEmpty {
                found.append(Element(label: label, traits: node.accessibilityTraits, node: node))
            }
        }
        return found
    }

    /// Home hosted in a view tall enough to draw every section, which a test reads the accessibility tree of and
    /// acts on. The model's readings stay as the test gave them: nothing here reads the scene's.
    private final class HomeHost {
        let lease: HostWindow.Lease
        let container = UIViewController()
        let controller: UIHostingController<AnyView>

        init(_ model: AppModel) async throws {
            lease = try await HostWindow.take()
            lease.window.rootViewController = container
            controller = UIHostingController(
                rootView: AnyView(HomeView(hints: ScreenHints()).environment(model)))
            container.addChild(controller)
            controller.view.frame = CGRect(x: 0, y: 0, width: 390, height: 2600)
            container.view.addSubview(controller.view)
            controller.didMove(toParent: container)
        }

        func end() {
            controller.willMove(toParent: nil)
            controller.view.removeFromSuperview()
            controller.removeFromParent()
            lease.give()
        }

        var presented: UIViewController? { container.presentedViewController ?? controller.presentedViewController }

        /// The elements of `view` in the order VoiceOver reads them, once it has drawn the same ones four times
        /// running.
        func settled(_ view: () -> UIView?) async throws -> [Element] {
            var found: [Element] = []
            var steady = 0
            let deadline = ContinuousClock.now + .seconds(10)
            while ContinuousClock.now < deadline, steady < 4 {
                try await Task.sleep(for: .milliseconds(250))
                guard let view = view() else { continue }
                view.setNeedsLayout()
                view.layoutIfNeeded()
                let elements = DisplaySheetTests.elements(in: view)
                steady = !elements.isEmpty && elements.map(\.label) == found.map(\.label) ? steady + 1 : 0
                found = elements
            }
            return found
        }

        func home() async throws -> [Element] { try await settled { controller.view } }
    }

    /// The Display sheet over Home.
    private final class SheetHost {
        let home: HomeHost

        init(_ model: AppModel) async throws {
            home = try await HomeHost(model)
            model.sheet = .display
        }

        func end() { home.end() }

        func settled() async throws -> [Element] { try await home.settled { home.presented?.view } }

        /// What VoiceOver's double tap does on the element a label begins, and the sheet as it then draws.
        @discardableResult
        func tap(_ prefix: String) async throws -> [Element] {
            let elements = try await settled()
            let element = try #require(
                prefix == "Save" || prefix == "Cancel"
                    ? DisplaySheetTests.button(prefix, in: elements)
                    : elements.first { $0.label.hasPrefix(prefix) },
                "nothing is labelled \(prefix): \(elements.map(\.label))")
            // A UIKit control of an iPad app on a Mac declines the double tap, so there it is tapped.
            if !element.node.accessibilityActivate() {
                let control = try #require(element.node as? UIControl, "\(prefix) declined the double tap")
                try #require(ProcessInfo.processInfo.isiOSAppOnMac, "\(prefix) declined the double tap")
                control.sendActions(for: .touchUpInside)
            }
            try await Task.sleep(for: .milliseconds(400))
            return elements
        }
    }

    /// A bar's button, the node VoiceOver reaches. Before iOS 27 the bar hosts a button in a view that has the
    /// label too and is no accessibility element, ahead of the button itself; that view never says Save is dimmed.
    private static func button(_ name: String, in elements: [Element]) -> Element? {
        elements.first { $0.label == name && ($0.node.isAccessibilityElement || $0.node is UIControl) }
    }

    private static func save(in elements: [Element]) throws -> Element {
        try #require(
            button("Save", in: elements),
            "no accessibility element is labelled Save: \(elements.map { "\(type(of: $0.node)) \($0.label)" })")
    }

    private static func choice(_ elements: [Element], _ name: String) -> Element? {
        elements.first { $0.label.hasPrefix("\(name), ") }
    }

    /// The resolution rows, which are the elements that state a density.
    private static func resolutions(_ elements: [Element]) -> [Element] {
        elements.filter { $0.label.contains(" dpi") }
    }

    /// What Voice Control answers to for an element.
    private static func inputLabels(_ element: Element) -> [String] {
        element.node.accessibilityUserInputLabels ?? element.node.accessibilityAttributedUserInputLabels?.map(\.string) ?? []
    }

    /// The darkest grey, 0 black to 255 white, of the words drawn in a part of a screen area's row, `part` of its
    /// height from the top: the words stand between the picture and the tick.
    private static func darkest(_ element: Element, in view: UIView, _ part: ClosedRange<Double>) throws -> Int {
        let screen = try #require(view.window?.screen)
        let row = view.convert(element.node.accessibilityFrame, from: screen.coordinateSpace)
        let words = CGRect(
            x: row.minX + 76, y: row.minY + row.height * part.lowerBound,
            width: row.width - 124, height: row.height * (part.upperBound - part.lowerBound))
        let image = UIGraphicsImageRenderer(bounds: words).image { _ in
            _ = view.drawHierarchy(in: view.bounds, afterScreenUpdates: true)
        }
        let drawn = try #require(image.cgImage)
        var greys = [UInt8](repeating: 0, count: drawn.width * drawn.height)
        let read = greys.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: drawn.width, height: drawn.height, bitsPerComponent: 8,
                bytesPerRow: drawn.width, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return false }
            context.draw(drawn, in: CGRect(x: 0, y: 0, width: drawn.width, height: drawn.height))
            return true
        }
        try #require(read)
        return Int(try #require(greys.min()))
    }

    private func eventually(_ condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(10)
        while !condition(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
        return condition()
    }

    private func row(_ elements: [Element]) -> String? {
        elements.first { $0.label.hasPrefix("\(Self.title), ") }?.label
    }

    // MARK: The row

    @Test func theRowsLineIsThePixelsTheScreenAreaAndTheRate() throws {
        let layout = try #require(GuestDisplayLayout(scale: .factor(2), points: CGSize(width: 402, height: 874), nativeScale: 3))
        let nbsp = "\u{00A0}"
        func summary(_ layout: GuestDisplayLayout?, _ area: ScreenArea?, _ rate: RefreshRate? = nil) -> String {
            DisplayWords.summary(layout: layout, area: area, rate: rate)
        }
        #expect(summary(layout, .whole) == "804\(nbsp)\u{00D7}\(nbsp)1748\(nbsp)\u{00B7} Whole\(nbsp)screen")
        #expect(summary(layout, nil) == "804\(nbsp)\u{00D7}\(nbsp)1748")
        #expect(summary(nil, .bottom) == "Extend\(nbsp)to\(nbsp)bottom")
        #expect(summary(nil, nil) == "\(nbsp)", "a blank holds the line's height")
        // The rate comes last, joined as the others are and held together as one word.
        #expect(summary(layout, .whole, .oneTwenty) == "804\(nbsp)\u{00D7}\(nbsp)1748\(nbsp)\u{00B7} Whole\(nbsp)screen\(nbsp)\u{00B7} 120\(nbsp)Hz")
        #expect(summary(layout, nil, .oneTwenty) == "804\(nbsp)\u{00D7}\(nbsp)1748\(nbsp)\u{00B7} 120\(nbsp)Hz")
        #expect(summary(layout, nil, .thirty) == "804\(nbsp)\u{00D7}\(nbsp)1748\(nbsp)\u{00B7} 30\(nbsp)Hz")
        #expect(summary(nil, nil, .sixty) == "60\(nbsp)Hz")
        #expect(DisplayWords.spokenSummary(layout: layout, area: .safeArea, rate: nil) == "Display, 804 by 1748, Safe area")
        #expect(DisplayWords.spokenSummary(layout: layout, area: .safeArea, rate: .oneTwenty) == "Display, 804 by 1748, Safe area, 120 Hz")
        #expect(DisplayWords.spokenSummary(layout: layout, area: nil, rate: .thirty) == "Display, 804 by 1748, 30 Hz")
        // The density and the orientation are said only where they are not a new installation's.
        #expect(
            DisplayWords.summary(layout: layout, area: nil, rate: .sixty, density: .large, orientation: .landscape)
                == "804\(nbsp)\u{00D7}\(nbsp)1748\(nbsp)\u{00B7} 60\(nbsp)Hz\(nbsp)\u{00B7} Density:\(nbsp)Large\(nbsp)\u{00B7} Landscape")
        #expect(
            DisplayWords.spokenSummary(layout: layout, area: nil, rate: .sixty, density: .small, orientation: .portrait)
                == "Display, 804 by 1748, 60 Hz, Density: Small, Portrait")
    }

    /// The row says the rate the next start has: 60 to begin with, the one chosen, and 60 again for a 120 Hz the
    /// screen no longer shows.
    @Test func theRowSaysTheRefreshRateOfTheNextStart() async throws {
        func said(_ model: AppModel) async throws -> String? {
            let home = try await HomeHost(model)
            defer { home.end() }
            return row(try await home.home())
        }
        let offered = showing(120)
        #expect(try await said(offered) == "Display, 804 by 1556, 60 Hz", "nothing chosen")
        offered.setRefreshRate(.oneTwenty)
        #expect(try await said(offered) == "Display, 804 by 1556, 120 Hz", "120 chosen")
        offered.setRefreshRate(.thirty)
        #expect(try await said(offered) == "Display, 804 by 1556, 30 Hz", "30 chosen")
        #expect(!offered.asksForHighRefresh, "30 asks for the 120 Hz display")
        // The setting is kept, and the screen no longer shows the rate: the start asks for nothing.
        let moved = showing(120)
        moved.setRefreshRate(.oneTwenty)
        moved.screenDidChange(nativeScale: 3, maximumFramesPerSecond: 60)
        #expect(moved.highRefreshOn && !moved.asksForHighRefresh)
        #expect(try await said(moved) == "Display, 804 by 1556, 60 Hz", "120 chosen, not offered")
    }

    @Test func theRowStatesThePixelsTheGuestWillGet() async throws {
        let ipad = CGSize(width: 600, height: 800)
        let low = UInt64(2867) << 20
        for (name, model, label) in [
            ("native", stated(native: 3, chosen: .native), "Display, 1206 by 2334, 60 Hz"),
            ("between the ends", stated(native: 3, chosen: .factor(1.5)), "Display, 603 by 1167, 60 Hz"),
            ("fastest", stated(native: 3, chosen: .factor(1)), "Display, 402 by 778, 60 Hz"),
            // 402 x 778 points at 2.61: each side rounded down.
            ("another scale", stated(native: 2.61, chosen: .native), "Display, 1049 by 2030, 60 Hz"),
            // Someone who never chose: 320 dpi on a device with more than 4 GiB (and a Mac), 240 dpi on one held
            // to 4 GiB or less.
            ("default", stated(native: 3, limit: UInt64(8) << 30), "Display, 804 by 1556, 60 Hz"),
            ("default, held", stated(native: 3, limit: low), "Display, 603 by 1167, 60 Hz"),
            ("default, an iPad mini held", stated(native: 2, points: ipad, limit: low), "Display, 900 by 1200, 60 Hz"),
        ] {
            let home = try await HomeHost(model)
            let said = row(try await home.home())
            home.end()
            #expect(said == label, "\(name): \(String(describing: said))")
        }
    }

    private static let poses: [(String, FoldReading?)] = [
        ("cover", FoldSessionHostingTests.Pose.cover.reading),
        ("cover, turned", FoldSessionHostingTests.Pose.coverTurned.reading),
        ("upright, book", FoldSessionHostingTests.Pose.uprightBook.reading),
        ("upright, flat", FoldSessionHostingTests.Pose.uprightFlat.reading),
        ("turned, book (standing)", FoldSessionHostingTests.Pose.turnedBook.reading),
        ("turned, flat", FoldSessionHostingTests.Pose.turnedFlat.reading),
    ]

    /// The row names a screen area on every display that folds, in any pose and on any release, and, where the
    /// display does not fold, only once the window has been read.
    @Test(arguments: poses.indices)
    func theRowNamesAScreenAreaOnADisplayThatFolds(_ index: Int) async throws {
        let (name, fold) = Self.poses[index]
        for displayEdges in [1, 0] {
            let model = model(fold: fold, displayEdges: displayEdges)
            measured(model)
            let home = try await HomeHost(model)
            let said = row(try await home.home())
            home.end()
            #expect(said?.split(separator: ", ").count == 4, "\(name), release \(displayEdges): \(String(describing: said))")
        }
        let unread = self.model()
        measured(unread)
        let home = try await HomeHost(unread)
        defer { home.end() }
        #expect(row(try await home.home()) == "Display, 402 by 778, 60 Hz", "before the window was read")
    }

    /// An island, a notch and an iPad name a screen area on any release; a Mac, a Vision Pro and a phone with a
    /// home button have the row, with the pixels alone.
    @Test func theRowNamesAScreenAreaOnEveryOfferedDeviceOnAnyRelease() async throws {
        var mac = ScreenFixtures.pad()
        mac.device = .mac
        var vision = ScreenFixtures.pad()
        vision.device = .vision
        let cases: [(String, ScreenReading, Bool)] = [
            ("an island iPhone", ScreenFixtures.island(), true),
            ("an iPad", ScreenFixtures.pad(), true),
            ("a Mac", mac, false),
            ("a Vision Pro", vision, false),
            ("an iPhone with a home button", ScreenFixtures.homeButtonPhone(), false),
        ]
        for (name, screen, offered) in cases {
            for edges in [1, 0] {
                let model = model(screen: screen, displayEdges: edges)
                measured(model)
                let home = try await HomeHost(model)
                let said = row(try await home.home())
                home.end()
                #expect(
                    said?.split(separator: ", ").count == (offered ? 4 : 3),
                    "\(name), release \(edges): \(String(describing: said))")
            }
        }
    }

    /// The row names the choice the display will get, and VoiceOver reads it with the pixels and then reaches
    /// Change as its own button.
    @Test func theRowNamesTheChoiceTheDisplayWillGetAndChangeIsAButton() async throws {
        let cases: [(String, FoldReading?, ScreenReading?, Int, ScreenArea, String)] = [
            ("cover", FoldSessionHostingTests.Pose.cover.reading, nil, 1, .bottom, "Extend to bottom"),
            ("cover, whole", FoldSessionHostingTests.Pose.cover.reading, nil, 1, .whole, "Whole screen"),
            ("cover, whole, no helper", FoldSessionHostingTests.Pose.cover.reading, nil, 0, .whole, "Extend to bottom"),
            ("inner, bottom", FoldSessionHostingTests.Pose.uprightFlat.reading, nil, 0, .bottom, "Whole screen"),
            ("inner, safe", FoldSessionHostingTests.Pose.uprightFlat.reading, nil, 0, .safeArea, "Safe area"),
            ("island", nil, ScreenFixtures.island(), 1, .bottom, "Extend to bottom"),
            ("island, default", nil, ScreenFixtures.island(), 1, ScreenAreaPreference.defaultArea, "Whole screen"),
            ("island, default, no helper", nil, ScreenFixtures.island(), 0, ScreenAreaPreference.defaultArea, "Extend to bottom"),
            ("cover, default", FoldSessionHostingTests.Pose.cover.reading, nil, 1, ScreenAreaPreference.defaultArea, "Whole screen"),
            ("iPad", nil, ScreenFixtures.pad(), 0, .bottom, "Whole screen"),
            ("iPad, default", nil, ScreenFixtures.pad(), 0, ScreenAreaPreference.defaultArea, "Whole screen"),
        ]
        for (name, fold, screen, edges, area, choice) in cases {
            let model = model(fold: fold, screen: screen, displayEdges: edges)
            model.screenArea = area
            measured(model)
            let size = try #require(model.displayPoints)
            let home = try await HomeHost(model)
            let elements = try await home.home()
            home.end()
            #expect(
                row(elements) == "Display, \(Int(size.width)) by \(Int(size.height)), \(choice), 60 Hz",
                "\(name): \(String(describing: row(elements)))")
            let change = try #require(elements.first { $0.label == Self.change }, "\(name): \(elements.map(\.label))")
            #expect(change.traits.contains(.button), "\(name): \(change.traits)")
            #expect(elements.filter { $0.label.hasPrefix("\(Self.title), ") }.count == 1, "\(name)")
        }
    }

    /// Voice Control answers to what is drawn: Change by its title as well as by its name, and a screen area's row
    /// by the area's name, whether or not it can be picked.
    @Test func voiceControlFindsChangeAndTheAreaRowsByWhatIsDrawn() async throws {
        let model = model(screen: ScreenFixtures.island(), displayEdges: 0)
        let home = try await HomeHost(model)
        let row = try await home.home()
        let change = try #require(row.first { $0.label == Self.change }, "\(row.map(\.label))")
        #expect(Self.inputLabels(change) == ["Change", Self.change])
        home.end()
        let sheet = try await SheetHost(model)
        defer { sheet.end() }
        let elements = try await sheet.settled()
        for name in ["Safe area", "Extend to bottom", "Whole screen"] {
            let area = try #require(Self.choice(elements, name), "\(elements.map(\.label))")
            #expect(Self.inputLabels(area) == [name], "\(name)")
        }
    }

    /// The row stands between CPU and memory and Storage, and needs a machine.
    @Test(arguments: [FoldSessionHostingTests.Pose.cover, .uprightFlat])
    func theRowStandsBeforeStorageAndNeedsAMachine(_ pose: FoldSessionHostingTests.Pose) async throws {
        let home = try await HomeHost(model(fold: pose.reading))
        let labels = try await home.home().map(\.label)
        home.end()
        let at = { (prefix: String) in labels.firstIndex { $0.hasPrefix(prefix) } ?? Int.max }
        #expect(at("CPU and memory") < at("\(Self.title), "), "\(pose): the order is \(labels)")
        #expect(at("\(Self.title), ") < at("Storage"), "\(pose): the order is \(labels)")
        let without = model(fold: pose.reading)
        without.guest = nil
        let welcome = try await HomeHost(without)
        defer { welcome.end() }
        let before = try await welcome.home().map(\.label)
        #expect(!before.contains(Self.change), "\(pose): \(before)")
    }

    /// Change is never dimmed: a screen with one resolution and no choice of screen area has refresh rates.
    @Test func changeAlwaysHasTheRatesToOpen() async throws {
        let oneResolution = model(screen: ScreenFixtures.island(), displayEdges: 1)
        oneResolution.statedNativeScale = 1
        oneResolution.screenDidChange(nativeScale: 1)
        for (name, model) in [
            ("one resolution, no area", stated(native: 1)),
            ("many resolutions, no area", stated(native: 3)),
            ("one resolution, an area", oneResolution),
            ("both", model(screen: ScreenFixtures.island(), displayEdges: 1)),
        ] {
            let home = try await HomeHost(model)
            let elements = try await home.home()
            home.end()
            let change = try #require(elements.first { $0.label == Self.change }, "\(name): \(elements.map(\.label))")
            #expect(!change.traits.contains(.notEnabled), "\(name)")
        }
    }

    @Test func changeOpensTheSheet() async throws {
        let model = stated(native: 3)
        let home = try await HomeHost(model)
        defer { home.end() }
        let change = try #require(try await home.home().first { $0.label == Self.change })
        #expect(change.node.accessibilityActivate())
        #expect(await eventually { model.sheet == .display })
        #expect(await eventually { home.presented != nil })
    }

    // MARK: The sheet

    /// VoiceOver reads the screen area's heading and rows, then the refresh rate's right below, then the
    /// resolution's, the density's and the orientation's, then the footer once.
    @Test func theSheetReadsAreaThenRateThenResolutionThenTheFooter() async throws {
        let model = model(screen: ScreenFixtures.island(), displayEdges: 1)
        measured(model)
        let sheet = try await SheetHost(model)
        defer { sheet.end() }
        let elements = try await sheet.settled()
        let labels = elements.map(\.label)
        let at = { (label: String) in labels.firstIndex { $0.hasPrefix(label) } ?? Int.max }
        let order = [
            "Screen area", "Safe area, ", "Extend to bottom, ", "Whole screen, ", "Refresh rate", "30 Hz, ", "60 Hz, ",
            "This screen shows at most 60 frames a second.", "Resolution", "1206 by 2622, ",
            "402 by 874, ", "Display density", "Small, ", "Standard, ", "Large, ", "Largest, ",
            "Screen orientation", "Automatic, ", "Portrait, ", "Landscape, ", Self.footer,
        ]
        // The area in force is the whole screen, 402 by 874 points, at a native scale of 3.
        let positions = order.map(at)
        #expect(positions.allSatisfy { $0 != Int.max }, "\(labels)")
        #expect(positions == positions.sorted(), "\(labels)")
        #expect(labels.filter { $0 == Self.footer }.count == 1, "\(labels)")
        for heading in ["Screen area", "Refresh rate", "Resolution", "Display density", "Screen orientation"] {
            let element = try #require(elements.first { $0.label == heading }, "\(labels)")
            #expect(element.traits.contains(.header), "\(heading)")
        }
        #expect(Self.button("Save", in: elements) != nil && Self.button("Cancel", in: elements) != nil, "\(labels)")
    }

    /// The rates stand above the resolutions, 60 Hz ticked to begin with: 30 and 60 on every screen, 120 Hz where the
    /// screen is offered it, and where the reason is the screen a note says why the list ends at 60.
    @Test func theRatesAreAboveTheResolutionsWithHundredAndTwentyOnlyWhereOffered() async throws {
        for screen in [120, 60] {
            let model = showing(screen)
            let sheet = try await SheetHost(model)
            let elements = try await sheet.settled()
            sheet.end()
            let labels = elements.map(\.label)
            #expect(model.highRefreshOffered == (screen == 120))
            #expect(Self.rates(elements) == (screen == 120 ? [30, 60, 120] : [30, 60]), "\(labels)")
            #expect(Self.ticked(elements) == [60], "\(labels)")
            #expect(labels.contains("This screen shows at most 60 frames a second.") == (screen == 60), "\(labels)")
            let last = try #require(labels.lastIndex { $0.contains(" Hz, ") })
            let firstResolution = try #require(labels.firstIndex { $0.contains(" dpi") }, "\(labels)")
            #expect(last < firstResolution, "\(labels)")
            // Voice Control matches the name as it is on the screen.
            let row = try #require(Self.refresh(elements, 60))
            #expect(Self.inputLabels(row) == ["60 Hz"], "\(Self.inputLabels(row))")
        }
    }

    /// A rate is a pick like the others: touching it keeps nothing, Save keeps it, Cancel and a swipe down drop it,
    /// and the tick put back where it was leaves Save dimmed.
    @Test(arguments: [(60, 30), (120, 30), (120, 120)])
    func aRateIsADraftThatSaveKeepsAndCancelDrops(_ screen: Int, _ picked: Int) async throws {
        let model = showing(screen)
        let rate = try #require(RefreshRate(rawValue: picked))
        let sheet = try await SheetHost(model)
        defer { sheet.end() }
        var elements = try await sheet.settled()
        let presented = try #require(sheet.home.presented)
        #expect(try Self.save(in: elements).traits.contains(.notEnabled), "nothing is picked")
        #expect(!presented.isModalInPresentation)

        try await sheet.tap("\(picked) Hz, ")
        elements = try await sheet.settled()
        #expect(Self.ticked(elements) == [picked], "the tick did not move")
        #expect(model.refreshRate == .sixty, "touching keeps nothing")
        #expect(!(try Self.save(in: elements).traits.contains(.notEnabled)), "Save is dimmed after the pick")
        #expect(await eventually { presented.isModalInPresentation }, "a swipe would drop the pick")

        try await sheet.tap("60 Hz, ")
        elements = try await sheet.settled()
        #expect(Self.ticked(elements) == [60])
        #expect(try Self.save(in: elements).traits.contains(.notEnabled), "the tick is back")
        #expect(await eventually { !presented.isModalInPresentation })

        // Cancel keeps nothing.
        try await sheet.tap("\(picked) Hz, ")
        try await sheet.tap("Cancel")
        #expect(await eventually { model.sheet == nil })
        #expect(model.refreshRate == .sixty)

        // Save keeps it, and the sheet opened again shows it with nothing to save.
        #expect(await eventually { sheet.home.presented == nil })
        model.sheet = .display
        try await sheet.tap("\(picked) Hz, ")
        try await sheet.tap("Save")
        #expect(await eventually { model.sheet == nil })
        #expect(model.refreshRate == rate)
        #expect(model.asksForHighRefresh == (rate == .oneTwenty))
        #expect(await eventually { sheet.home.presented == nil })
        model.sheet = .display
        elements = try await sheet.settled()
        #expect(Self.ticked(elements) == [picked], "the sheet does not show what is stored")
        #expect(try Self.save(in: elements).traits.contains(.notEnabled), "nothing to save")
    }

    /// The density and the orientation are picks like the others: touching one keeps nothing, Cancel drops it, and one
    /// Save keeps both and nothing else.
    @Test func theDensityAndTheOrientationAreDraftsThatSaveKeepsAndCancelDrops() async throws {
        let model = stated(native: 3, limit: UInt64(8) << 30)
        let sheet = try await SheetHost(model)
        defer { sheet.end() }
        var elements = try await sheet.settled()
        #expect(elements.first { $0.label.hasPrefix("Standard, ") }?.traits.contains(.selected) == true)
        #expect(elements.first { $0.label.hasPrefix("Automatic, ") }?.traits.contains(.selected) == true)
        try await sheet.tap("Large, ")
        try await sheet.tap("Landscape, ")
        elements = try await sheet.settled()
        #expect(elements.first { $0.label.hasPrefix("Large, ") }?.traits.contains(.selected) == true)
        #expect(model.density == .standard && model.guestOrientation == .auto, "kept without Save")
        try await sheet.tap("Cancel")
        #expect(await eventually { model.sheet == nil })
        #expect(model.density == .standard && model.guestOrientation == .auto, "Cancel kept a pick")

        #expect(await eventually { sheet.home.presented == nil })
        model.sheet = .display
        _ = try await sheet.settled()
        try await sheet.tap("Large, ")
        try await sheet.tap("Landscape, ")
        try await sheet.tap("Save")
        #expect(await eventually { model.sheet == nil })
        #expect(model.density == .large && model.guestOrientation == .landscape)
        #expect(model.chosenScale == nil && model.chosenRefreshRate == .sixty, "a Save changed what was not picked")
        #expect(await eventually { sheet.home.presented == nil })
        #expect(row(try await sheet.home.home()) == "Display, 804 by 1556, 60 Hz, Density: Large, Landscape")
    }

    /// A display too narrow for a density does not list it, and a stored one it does not list stays stored.
    @Test func aNarrowDisplayDoesNotListTheDensitiesThatLeaveAndroidNoRoom() async throws {
        let model = stated(native: 2, points: CGSize(width: 320, height: 480), limit: UInt64(8) << 30)
        model.density = .largest
        #expect(model.shownDensity == .standard)
        let sheet = try await SheetHost(model)
        defer { sheet.end() }
        let elements = try await sheet.settled()
        let labels = elements.map(\.label)
        #expect(labels.contains { $0.hasPrefix("Small, ") } && labels.contains { $0.hasPrefix("Standard, ") }, "\(labels)")
        #expect(!labels.contains { $0.hasPrefix("Large, ") || $0.hasPrefix("Largest, ") }, "\(labels)")
        #expect(try Self.save(in: elements).traits.contains(.notEnabled), "nothing was picked")
        #expect(model.density == .largest)
    }

    /// One Save keeps the resolution and the rate together, and a Save of the resolution alone leaves the rate as it
    /// was, whichever it was.
    @Test func oneSaveKeepsTheResolutionAndTheRateAndEitherAloneLeavesTheOther() async throws {
        let model = showing(120)
        let sheet = try await SheetHost(model)
        defer { sheet.end() }
        var elements = try await sheet.settled()
        let other = try #require(Self.resolutions(elements).first { !$0.traits.contains(.selected) })
        try await sheet.tap(other.label)
        try await sheet.tap("Save")
        #expect(await eventually { model.sheet == nil })
        #expect(model.chosenScale != nil, "the resolution was not kept")
        #expect(model.chosenRefreshRate == .sixty, "a Save of the resolution alone changed the rate")

        for picked in [RefreshRate.oneTwenty, .thirty] {
            #expect(await eventually { sheet.home.presented == nil })
            model.sheet = .display
            elements = try await sheet.settled()
            let another = try #require(Self.resolutions(elements).first { !$0.traits.contains(.selected) })
            try await sheet.tap(another.label)
            try await sheet.tap("\(picked.rawValue) Hz, ")
            try await sheet.tap("Save")
            #expect(await eventually { model.sheet == nil })
            #expect(model.chosenRefreshRate == picked, "the rate was not kept")

            // A Save of the resolution alone: still that rate.
            #expect(await eventually { sheet.home.presented == nil })
            model.sheet = .display
            elements = try await sheet.settled()
            let last = try #require(Self.resolutions(elements).first { !$0.traits.contains(.selected) })
            try await sheet.tap(last.label)
            try await sheet.tap("Save")
            #expect(await eventually { model.sheet == nil })
            #expect(model.chosenRefreshRate == picked, "a Save of the resolution alone changed the rate")
        }
    }

    /// The 120 Hz row follows the resolution ticked, as the pixels do, and not the one saved: on a 12.9- or 13-inch
    /// iPad Pro, native is no display for 120 Hz and 1.5 is. Home keeps asking about what is saved.
    @Test func theRowFollowsTheResolutionTickedAndNotTheOneSaved() async throws {
        let model = thirteenInch()
        try #require(model.resolutionLayout?.width == 2064 && model.resolutionLayout?.height == 2752)
        #expect(!model.highRefreshOffered, "native is saved")
        let sheet = try await SheetHost(model)
        defer { sheet.end() }
        var elements = try await sheet.settled()
        #expect(Self.rates(elements) == [30, 60], "native is ticked: \(elements.map(\.label))")
        // The screen shows 120 frames a second: it is not the reason, so nothing says it is.
        #expect(!elements.contains { $0.label == "This screen shows at most 60 frames a second." })
        #expect(try Self.save(in: elements).traits.contains(.notEnabled), "nothing is picked")

        // 1.5 ticked: the row is there, not ticked, with nothing saved yet.
        try await sheet.tap("1548 by 2064")
        elements = try await sheet.settled()
        #expect(Self.rates(elements) == [30, 60, 120], "1.5 is ticked: \(elements.map(\.label))")
        #expect(Self.ticked(elements) == [60])
        #expect(!model.highRefreshOffered && model.chosenScale == nil, "ticking saves nothing")

        // 120 picked, then native again: the row goes, 60 is ticked, and there is nothing to save.
        try await sheet.tap("120 Hz, ")
        #expect(Self.ticked(try await sheet.settled()) == [120])
        try await sheet.tap("2064 by 2752")
        elements = try await sheet.settled()
        #expect(Self.rates(elements) == [30, 60], "native is ticked again: \(elements.map(\.label))")
        #expect(Self.ticked(elements) == [60])
        #expect(try Self.save(in: elements).traits.contains(.notEnabled), "a row that is not drawn is no pick")
        let presented = try #require(sheet.home.presented)
        #expect(await eventually { !presented.isModalInPresentation }, "a swipe would drop nothing")

        // The smallest ticked: the row is back as it was left.
        try await sheet.tap("1032 by 1376")
        elements = try await sheet.settled()
        #expect(Self.ticked(elements) == [120], "\(elements.map(\.label))")
        #expect(!(try Self.save(in: elements).traits.contains(.notEnabled)))
        #expect(!model.highRefreshOn)
    }

    /// A Save with the 120 Hz row gone for the choice ticked writes no rate: what was picked before the row went is
    /// not kept, and the setting that was stored stays, off or on.
    @Test(arguments: [false, true])
    func aSaveWithNoRowLeavesTheStoredSetting(_ stored: Bool) async throws {
        let model = thirteenInch(chosen: .factor(1.5), on: stored)
        try #require(model.highRefreshOffered, "1.5 is saved")
        let sheet = try await SheetHost(model)
        defer { sheet.end() }
        var elements = try await sheet.settled()
        try #require(Self.refresh(elements) != nil, "\(elements.map(\.label))")
        // The other one picked, then native ticked (the row goes), then Save for the resolution alone.
        try await sheet.tap(stored ? "60 Hz, " : "120 Hz, ")
        #expect(Self.ticked(try await sheet.settled()) == [stored ? 60 : 120])
        try await sheet.tap("2064 by 2752")
        elements = try await sheet.settled()
        #expect(Self.refresh(elements) == nil, "\(elements.map(\.label))")
        try await sheet.tap("Save")
        #expect(await eventually { model.sheet == nil })
        #expect(model.chosenScale == .native, "the resolution was not kept")
        #expect(model.highRefreshOn == stored, "the pick of a row that was gone was written")
        #expect(!model.asksForHighRefresh, "native asks for no 120 Hz")
    }

    /// A display with a housing lists three choices, each with its line; the one in force is ticked (a never-stored
    /// install: the whole screen with the helper, Extend to bottom without it); the whole screen is dimmed with
    /// its own line where the release carries no helper.
    @Test func aDisplayWithAHousingListsThreeChoicesAndDimsTheWholeScreenWithoutTheHelper() async throws {
        for edges in [1, 0] {
            let model = model(screen: ScreenFixtures.island(), displayEdges: edges)
            let sheet = try await SheetHost(model)
            defer { sheet.end() }
            let elements = try await sheet.settled()
            let labels = elements.map(\.label)
            let safe = try #require(Self.choice(elements, "Safe area"), "\(labels)")
            let extend = try #require(Self.choice(elements, "Extend to bottom"), "\(labels)")
            let whole = try #require(Self.choice(elements, "Whole screen"), "\(labels)")
            #expect(safe.label == "Safe area, Android stays clear of the camera and the bar at the bottom.")
            #expect(extend.label == "Extend to bottom, Android\u{2019}s status bar stays below the camera.")
            #expect(model.screenArea == ScreenAreaPreference.defaultArea)
            #expect(!safe.traits.contains(.selected))
            #expect(whole.traits.contains(.selected) == (edges >= 1) && extend.traits.contains(.selected) == (edges < 1))
            if edges >= 1 {
                #expect(whole.label == "Whole screen, Android takes every edge and is told where the camera is.")
                #expect(!whole.traits.contains(.notEnabled))
            } else {
                #expect(whole.label == "Whole screen, Needs a newer Android version.", "\(whole.label)")
                #expect(whole.traits.contains(.notEnabled))
            }
        }
    }

    /// The line saying why a screen area cannot be picked is drawn as dark as the other rows' lines, and the
    /// row's name stays dimmed.
    @Test func theReasonAnAreaCannotBePickedIsNotDimmed() async throws {
        let sheet = try await SheetHost(model(screen: ScreenFixtures.island(), displayEdges: 0))
        defer { sheet.end() }
        _ = try await sheet.settled()
        let presented = try #require(sheet.home.presented)
        presented.overrideUserInterfaceStyle = .light
        let elements = try await sheet.settled()
        let safe = try #require(Self.choice(elements, "Safe area"), "\(elements.map(\.label))")
        let whole = try #require(Self.choice(elements, "Whole screen"), "\(elements.map(\.label))")
        try #require(whole.traits.contains(.notEnabled))
        let name = try Self.darkest(safe, in: presented.view, 0...0.45)
        let dimmedName = try Self.darkest(whole, in: presented.view, 0...0.45)
        let line = try Self.darkest(safe, in: presented.view, 0.55...1)
        let reason = try Self.darkest(whole, in: presented.view, 0.55...1)
        #expect(abs(reason - line) <= 24, "the reason is \(reason), another row's line \(line)")
        #expect(dimmedName - name >= 100, "the name is \(dimmedName), another row's \(name)")
    }

    /// A display without a housing lists two, with lines that name no camera, whatever the release.
    @Test func aDisplayWithoutAHousingListsTwoChoicesAndNeverDimsTheWholeScreen() async throws {
        for (name, fold, screen) in [
            ("iPad", FoldReading?.none, Optional(ScreenFixtures.pad())),
            ("inner", FoldSessionHostingTests.Pose.uprightFlat.reading, nil),
        ] {
            // The default is the whole screen; a stored `bottom` is shown as the whole screen too.
            for (edges, stored) in [(1, ScreenAreaPreference.defaultArea), (0, ScreenAreaPreference.defaultArea), (1, .bottom)] {
                let model = model(fold: fold, screen: screen, displayEdges: edges)
                #expect(model.screenArea == ScreenAreaPreference.defaultArea)
                model.screenArea = stored
                let sheet = try await SheetHost(model)
                defer { sheet.end() }
                let elements = try await sheet.settled()
                let labels = elements.map(\.label)
                #expect(Self.choice(elements, "Extend to bottom") == nil, "\(name): \(labels)")
                let safe = try #require(Self.choice(elements, "Safe area"), "\(name): \(labels)")
                let whole = try #require(Self.choice(elements, "Whole screen"), "\(name): \(labels)")
                #expect(safe.label == "Safe area, Android stays clear of the bar at the bottom.")
                #expect(whole.label == "Whole screen, Android reaches every edge of the screen.")
                #expect(whole.traits.contains(.selected) && !whole.traits.contains(.notEnabled), "\(name), \(stored)")
            }
        }
    }

    /// Where the device offers no screen area the sheet is the resolutions and the footer.
    @Test func aDisplayWithNoScreenAreaHasNoSuchGroup() async throws {
        var mac = ScreenFixtures.pad()
        mac.device = .mac
        for (name, screen) in [("home button", ScreenFixtures.homeButtonPhone()), ("Mac", mac)] {
            let model = model(screen: screen, displayEdges: 1)
            measured(model)
            let sheet = try await SheetHost(model)
            defer { sheet.end() }
            let elements = try await sheet.settled()
            let labels = elements.map(\.label)
            #expect(!labels.contains { $0.hasPrefix("Screen area") }, "\(name): \(labels)")
            for area in ["Safe area", "Extend to bottom", "Whole screen"] {
                #expect(Self.choice(elements, area) == nil, "\(name): \(labels)")
            }
            #expect(labels.contains("Resolution") && labels.contains(Self.footer), "\(name): \(labels)")
            #expect(!Self.resolutions(elements).isEmpty, "\(name): \(labels)")
        }
    }

    /// A screen with one resolution shows its row, ticked.
    @Test func aScreenWithOneResolutionShowsItsRowTicked() async throws {
        let model = model(screen: ScreenFixtures.island(), displayEdges: 1)
        model.statedNativeScale = 1
        model.screenDidChange(nativeScale: 1)
        measured(model)
        let sheet = try await SheetHost(model)
        defer { sheet.end() }
        let elements = try await sheet.settled()
        let rows = Self.resolutions(elements)
        #expect(rows.count == 1, "\(elements.map(\.label))")
        #expect(rows.first?.traits.contains(.selected) == true)
        #expect(try Self.save(in: elements).traits.contains(.notEnabled))
    }

    @Test func theSheetListsEveryResolutionSharpestFirstWithItsDensity() async throws {
        let model = stated(native: 3)
        let sheet = try await SheetHost(model)
        defer { sheet.end() }
        // The current choice (320 dpi, by default on a Mac or a device with more than 4 GiB) is selected.
        let rows = Self.resolutions(try await sheet.settled())
        #expect(
            rows.map(\.label) == [
                "1206 by 2334, 480 dpi, Native", "1005 by 1945, 400 dpi", "804 by 1556, 320 dpi",
                "603 by 1167, 240 dpi", "402 by 778, 160 dpi, Fastest",
            ], "the sharpest is first")
        #expect(rows.map { $0.traits.contains(.selected) } == [false, false, true, false, false])
        // Nothing is chosen until Save.
        #expect(model.chosenScale == nil)
    }

    @Test func theSheetTicksTheLowerDefaultOnADeviceHeldToFourGiBOrLess() async throws {
        let model = stated(native: 3, limit: UInt64(2867) << 20)
        let sheet = try await SheetHost(model)
        defer { sheet.end() }
        let rows = Self.resolutions(try await sheet.settled())
        #expect(rows.first { $0.traits.contains(.selected) }?.label == "603 by 1167, 240 dpi", "\(rows.map(\.label))")
        #expect(rows.filter { $0.traits.contains(.selected) }.count == 1)
        #expect(model.chosenScale == nil)
    }

    /// The pixels the list states are the ones the area ticked in the sheet gives, before anything is saved, on a
    /// display that folds and on one that does not.
    @Test func theListedPixelsFollowTheAreaBeingPicked() async throws {
        let cover = FoldSessionHostingTests.Pose.cover
        let folded = model(fold: cover.reading, displayEdges: 1)
        folded.screenArea = .bottom
        measured(folded)
        // An island iPhone with the helper: the whole screen is the window, 402 by 874 points, and the safe area is
        // 402 by 778.
        let island = model(screen: ScreenFixtures.island(), displayEdges: 1)
        measured(island)
        for (name, model, first, safe, back) in [
            ("cover", folded, cover.guest(whole: true).size, cover.guest(whole: false).size, "Extend to bottom, "),
            ("island", island, CGSize(width: 402, height: 874), Self.phone, "Whole screen, "),
        ] {
            let stored = model.screenArea
            let sheet = try await SheetHost(model)
            defer { sheet.end() }
            func fastest() async throws -> String? {
                Self.resolutions(try await sheet.settled()).last?.label
            }
            func words(_ size: CGSize) -> String { "\(Int(size.width)) by \(Int(size.height)), 160 dpi, Fastest" }
            #expect(try await fastest() == words(first), "\(name), as opened")
            try await sheet.tap("Safe area, ")
            #expect(try await fastest() == words(safe), "\(name), the safe area picked")
            #expect(model.screenArea == stored, "\(name): nothing is kept until Save")
            try await sheet.tap(back)
            #expect(try await fastest() == words(first), "\(name), picked back")
        }
    }

    /// One Save keeps the area and the resolution that were picked, and Cancel keeps neither.
    @Test func oneSaveKeepsBothAndCancelKeepsNeither() async throws {
        let model = model(screen: ScreenFixtures.island(), displayEdges: 1)
        model.displayPointsDidChange(try #require(model.statedGuestSize))
        let sheet = try await SheetHost(model)
        defer { sheet.end() }
        var elements = try await sheet.settled()
        #expect(try Self.save(in: elements).traits.contains(.notEnabled), "nothing is picked")
        try await sheet.tap("Safe area, ")
        try await sheet.tap("402 by 778, 160 dpi")
        #expect(model.screenArea == ScreenAreaPreference.defaultArea && model.chosenScale == nil, "ticking keeps nothing")
        try await sheet.tap("Save")
        #expect(await eventually { model.sheet == nil })
        #expect(model.screenArea == .safeArea)
        #expect(model.chosenScale == .factor(1))

        #expect(await eventually { sheet.home.presented == nil })
        model.displayPointsDidChange(Self.phone)
        model.sheet = .display
        try await sheet.tap("Whole screen, ")
        elements = try await sheet.settled()
        try await sheet.tap(try #require(Self.resolutions(elements).first).label)
        try await sheet.tap("Cancel")
        #expect(await eventually { model.sheet == nil })
        #expect(model.screenArea == .safeArea)
        #expect(model.chosenScale == .factor(1))

        // Opened again, the sheet shows what is stored and not what was picked and left.
        #expect(await eventually { sheet.home.presented == nil })
        model.sheet = .display
        elements = try await sheet.settled()
        let area = try #require(Self.choice(elements, "Safe area"), "\(elements.map(\.label))")
        #expect(area.traits.contains(.selected))
        let ticked = Self.resolutions(elements).filter { $0.traits.contains(.selected) }.map(\.label)
        #expect(ticked.count == 1 && ticked.first?.hasPrefix("402 by 778, 160 dpi") == true, "\(ticked)")
    }

    /// A swipe down is refused while there is a pick to lose, of the resolution or of the screen area, and taken
    /// again once the tick is back where it was.
    @Test func aSwipeDownDropsNoPick() async throws {
        let model = model(screen: ScreenFixtures.island(), displayEdges: 1)
        model.displayPointsDidChange(try #require(model.statedGuestSize))
        let sheet = try await SheetHost(model)
        defer { sheet.end() }
        let elements = try await sheet.settled()
        let presented = try #require(sheet.home.presented)
        #expect(!presented.isModalInPresentation, "nothing is picked")
        let rows = Self.resolutions(elements)
        let ticked = try #require(rows.first { $0.traits.contains(.selected) })
        let other = try #require(rows.first { !$0.traits.contains(.selected) })
        try await sheet.tap(other.label)
        #expect(await eventually { presented.isModalInPresentation }, "a swipe would drop the resolution")
        try await sheet.tap(ticked.label)
        #expect(await eventually { !presented.isModalInPresentation }, "the resolution is back")
        try await sheet.tap("Safe area, ")
        #expect(await eventually { presented.isModalInPresentation }, "a swipe would drop the screen area")
        try await sheet.tap("Whole screen, ")
        #expect(await eventually { !presented.isModalInPresentation }, "the screen area is back")
    }

    /// Save keeps what was changed and nothing else: an area alone leaves the resolution to its default, which a
    /// later change of the device's memory still moves, and a resolution alone leaves the stored area.
    @Test func saveKeepsOnlyWhatWasChanged() async throws {
        let area = model(screen: ScreenFixtures.island(), displayEdges: 1)
        area.displayPointsDidChange(try #require(area.statedGuestSize))
        let areaSheet = try await SheetHost(area)
        try await areaSheet.tap("Safe area, ")
        try await areaSheet.tap("Save")
        #expect(await eventually { area.sheet == nil })
        areaSheet.end()
        #expect(area.screenArea == .safeArea)
        #expect(area.chosenScale == nil, "no resolution was picked")

        // A stored whole screen that the release cannot tell stays stored through a Save of the resolution.
        let resolution = model(screen: ScreenFixtures.island(), displayEdges: 0)
        resolution.screenArea = .whole
        resolution.displayPointsDidChange(Self.phone)
        let sheet = try await SheetHost(resolution)
        defer { sheet.end() }
        try await sheet.tap("402 by 778, 160 dpi")
        try await sheet.tap("Save")
        #expect(await eventually { resolution.sheet == nil })
        #expect(resolution.chosenScale == .factor(1))
        #expect(resolution.screenArea == .whole)
    }

    @Test func nativeIsKeptAsTheSymbol() async throws {
        let model = stated(native: 2.3, chosen: .points)
        let sheet = try await SheetHost(model)
        defer { sheet.end() }
        try await sheet.tap("924 by 1789, 368 dpi, Native")
        try await sheet.tap("Save")
        #expect(await eventually { model.chosenScale == .native })
        #expect(model.displayOptions == DisplayOptions(chosenScale: .native))
    }

    /// The resolution picked is a scale, not a row: the screen's choices can change under the sheet, and the
    /// nearest of them is ticked and saved.
    @Test func aPickedResolutionSurvivesTheScreensChoicesChanging() async throws {
        let model = stated(native: 3)
        let sheet = try await SheetHost(model)
        defer { sheet.end() }
        try await sheet.tap("1005 by 1945, 400 dpi")
        model.statedNativeScale = 2
        model.screenDidChange(nativeScale: 2)
        let rows = Self.resolutions(try await sheet.settled())
        #expect(rows.first { $0.traits.contains(.selected) }?.label.hasSuffix("Native") == true, "\(rows.map(\.label))")
        try await sheet.tap("Cancel")
    }

    /// Save keeps the row picked, writes nothing where the tick did not change, and is available only once a
    /// row other than the ticked one is picked.
    @Test func savingKeepsThePickedAreaAndNothingWhereTheTickDidNotChange() async throws {
        // An iPad ticks the whole screen for the stored default; picking it again changes nothing.
        let pad = model(screen: ScreenFixtures.pad(), displayEdges: 1)
        let padSheet = try await SheetHost(pad)
        try await padSheet.tap("Whole screen, ")
        var save = try Self.save(in: await padSheet.settled())
        #expect(save.traits.contains(.notEnabled), "nothing to save: the tick did not change")
        // Picking the safe area saves it.
        try await padSheet.tap("Safe area, ")
        save = try Self.save(in: await padSheet.settled())
        #expect(!save.traits.contains(.notEnabled))
        try await padSheet.tap("Save")
        #expect(await eventually { pad.screenArea == .safeArea })
        padSheet.end()

        // A display with a housing and the helper, Extend to bottom stored: the whole screen is stored as the whole
        // screen.
        let island = model(screen: ScreenFixtures.island(), displayEdges: 1)
        island.screenArea = .bottom
        let islandSheet = try await SheetHost(island)
        defer { islandSheet.end() }
        try await islandSheet.tap("Whole screen, ")
        try await islandSheet.tap("Save")
        #expect(await eventually { island.screenArea == .whole })
    }

    /// The tick the sheet compares a pick with is the one it opened with. Opened on the cover with Extend to
    /// bottom stored, the whole screen picked, and the phone unfolded before Save: the inner display ticks the
    /// whole screen for the same stored value, and the pick is still a change, which Save keeps.
    @Test func aPickSurvivesTheDisplayChangingWhileTheSheetIsOpen() async throws {
        let model = model(fold: FoldSessionHostingTests.Pose.cover.reading, displayEdges: 1)
        model.screenArea = .bottom
        let sheet = try await SheetHost(model)
        defer { sheet.end() }
        var elements = try await sheet.settled()
        #expect(try #require(Self.choice(elements, "Extend to bottom")).traits.contains(.selected))
        try await sheet.tap("Whole screen, ")
        // The phone unfolds before the pick is saved.
        model.fold = FoldSessionHostingTests.Pose.uprightFlat.reading
        elements = try await sheet.settled()
        let whole = try #require(Self.choice(elements, "Whole screen"), "\(elements.map(\.label))")
        #expect(whole.traits.contains(.selected), "the pick stays ticked")
        let save = try Self.save(in: elements)
        #expect(!save.traits.contains(.notEnabled), "it is a change from what the sheet opened with")
        try await sheet.tap("Save")
        #expect(await eventually { model.screenArea == .whole })
    }

    /// A pick the display in use does not list shows as the row that stands for it there, and a tap on that row
    /// leaves the pick as it is: Extend to bottom picked on the cover, and the phone unfolded.
    @Test func aPickTheDisplayDoesNotListShowsTheRowThatStandsForIt() async throws {
        let model = model(fold: FoldSessionHostingTests.Pose.cover.reading, displayEdges: 1)
        model.screenArea = .whole
        let sheet = try await SheetHost(model)
        defer { sheet.end() }
        try await sheet.tap("Extend to bottom, ")
        model.fold = FoldSessionHostingTests.Pose.uprightFlat.reading
        let elements = try await sheet.settled()
        let whole = try #require(Self.choice(elements, "Whole screen"), "\(elements.map(\.label))")
        #expect(whole.traits.contains(.selected), "the row that stands for the pick")
        try await sheet.tap("Whole screen, ")
        let save = try Self.save(in: await sheet.settled())
        #expect(!save.traits.contains(.notEnabled), "Extend to bottom is still the pick")
        try await sheet.tap("Save")
        #expect(await eventually { model.screenArea == .bottom })
    }

    /// The pixels for the area in force are the ones Home states, which can differ from the window's own safe area,
    /// and a size a preview states is the size for every area.
    @Test func theSizeForAnAreaIsHomesWhereThePickChangesNothing() {
        let window = CGSize(width: 400, height: 700)
        let island = model(screen: ScreenFixtures.island(), displayEdges: 1)
        island.screenArea = .safeArea
        measured(island, window: window)
        #expect(island.displayPoints(for: .safeArea) == window)
        let preview = stated(native: 3, points: window)
        preview.screen = ScreenFixtures.island()
        #expect(preview.displayPoints(for: .safeArea) == window)
    }

    /// N4: a tap on the row that is already ticked for the display now shown is no pick. Opened on the cover with
    /// Extend to bottom stored, the phone unfolds with no pick made: the inner display ticks the whole screen for
    /// the same stored value, and tapping that row changes nothing.
    @Test func aTapOnTheRowTickedForTheDisplayNowShownIsNoPick() async throws {
        let model = model(fold: FoldSessionHostingTests.Pose.cover.reading, displayEdges: 1)
        model.screenArea = .bottom
        let sheet = try await SheetHost(model)
        defer { sheet.end() }
        var elements = try await sheet.settled()
        #expect(try #require(Self.choice(elements, "Extend to bottom")).traits.contains(.selected))
        model.fold = FoldSessionHostingTests.Pose.uprightFlat.reading
        elements = try await sheet.settled()
        let whole = try #require(Self.choice(elements, "Whole screen"), "\(elements.map(\.label))")
        #expect(whole.traits.contains(.selected), "the inner display ticks it for the stored value")
        try await sheet.tap("Whole screen, ")
        let save = try Self.save(in: await sheet.settled())
        #expect(save.traits.contains(.notEnabled), "nothing was picked, so there is nothing to save")
        #expect(model.screenArea == .bottom)
    }

    /// N4: a pick that comes back to the tick the display showed when the picking began saves nothing, whichever
    /// rows were tapped between: the same sheet, unfolded, the safe area tapped and then the whole screen.
    @Test func aPickThatReturnsToTheTickTheDisplayShowedWhenPickingBeganSavesNothing() async throws {
        let model = model(fold: FoldSessionHostingTests.Pose.cover.reading, displayEdges: 1)
        model.screenArea = .bottom
        let sheet = try await SheetHost(model)
        defer { sheet.end() }
        _ = try await sheet.settled()
        model.fold = FoldSessionHostingTests.Pose.uprightFlat.reading
        try await sheet.tap("Safe area, ")
        var elements = try await sheet.settled()
        #expect(!(try Self.save(in: elements)).traits.contains(.notEnabled), "the safe area is a pick")
        try await sheet.tap("Whole screen, ")
        elements = try await sheet.settled()
        let save = try Self.save(in: elements)
        #expect(save.traits.contains(.notEnabled), "back at what the inner display showed: nothing to save")
        #expect(model.screenArea == .bottom)
    }

    /// A stored whole screen the release cannot tell shows as Extend to bottom, the choice in force, and the sheet
    /// has nothing to save as it opens.
    @Test func aWholeScreenTheReleaseCannotTellIsNotRewrittenByOpeningTheSheet() async throws {
        let model = model(screen: ScreenFixtures.island(), displayEdges: 0)
        model.screenArea = .whole
        let sheet = try await SheetHost(model)
        defer { sheet.end() }
        let elements = try await sheet.settled()
        #expect(try #require(Self.choice(elements, "Extend to bottom")).traits.contains(.selected))
        #expect(try Self.save(in: elements).traits.contains(.notEnabled))
        #expect(model.screenArea == .whole)
    }
}
