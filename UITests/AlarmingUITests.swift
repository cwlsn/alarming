import XCTest

@MainActor
final class AlarmingUITests: XCTestCase {
    private let app = XCUIApplication()
    /// Generous, because a busy Mac slows the simulator far beyond a phone. Passing waits return at once.
    private static let wait: TimeInterval = 20

    override func setUp() async throws {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String] = []) {
        app.launchArguments = ["-uiTesting"] + extra
        app.launch()
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func reveal(_ element: XCUIElement) {
        _ = element.waitForExistence(timeout: Self.wait)
        // Rows touching the bottom edge count as hittable, but taps there go to the home indicator.
        let limit = app.frame.maxY - 100
        var swipes = 0
        while !(element.exists && element.isHittable && element.frame.maxY < limit), swipes < 8 {
            app.swipeUp(velocity: .slow)
            swipes += 1
        }
        XCTAssertTrue(element.exists && element.isHittable, "not visible: \(element)")
    }

    /// A busy simulator, like CI's, sometimes drops a tap, so a tap whose effect never shows is made again.
    /// A slow one can also outlast a wait while the tap did land, and a second tap then undoes it (a switch)
    /// or lands on whatever now covers the target (a sheet over a row). So the effect is checked once more
    /// before each retry, and a target that can no longer be hit is waited on rather than tapped.
    private func tap(_ element: XCUIElement, until done: @escaping () -> Bool, _ failure: String) {
        // An expectation can be waited on only once.
        func shown(within timeout: TimeInterval) -> Bool {
            let expectation = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in done() }, object: nil)
            return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
        }
        for attempt in 0..<3 {
            if attempt > 0 {
                if done() { return }
                guard element.exists && element.isHittable else { break }
            }
            element.tap()
            if shown(within: Self.wait / 2) { return }
        }
        if !shown(within: Self.wait) { XCTFail(failure) }
    }

    private func focus(_ field: XCUIElement) {
        tap(field, until: { self.app.keyboards.firstMatch.exists }, "\(field) took no focus")
    }

    private func select(_ button: XCUIElement) {
        tap(button, until: { button.isSelected }, "\(button) was not selected")
    }

    private func tap(_ element: XCUIElement, untilWake prefix: String) {
        let wake = app.staticTexts["projected-wake"]
        tap(element, until: { wake.label.hasPrefix(prefix) }, "the wake time did not become \(prefix)")
    }

    /// Flips a switch and waits for it to show the new value.
    private func flip(_ toggle: XCUIElement, to value: String) {
        tap(toggle.switches.firstMatch, until: { toggle.value as? String == value }, "\(toggle) did not turn \(value)")
    }

    private func expectSelected(_ element: XCUIElement) {
        expectation(for: NSPredicate(format: "isSelected == true"), evaluatedWith: element)
        waitForExpectations(timeout: Self.wait)
    }

    private func chooseStyle(_ name: String) {
        let segment = app.segmentedControls.buttons[name]
        reveal(segment)
        tap(segment, until: { segment.isSelected }, "\(name) was not chosen")
    }

    private func setSeven() {
        app.pickerWheels.element(boundBy: 0).adjust(toPickerWheelValue: "7")
        app.pickerWheels.element(boundBy: 1).adjust(toPickerWheelValue: "00")
        app.pickerWheels.element(boundBy: 2).adjust(toPickerWheelValue: "AM")
    }

    private func openWheel() {
        let add = app.buttons["Add alarm"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: Self.wait))
        tap(add, until: { self.app.pickerWheels.firstMatch.exists }, "The time wheel did not open")
    }

    private func openRow(_ label: String) {
        let row = app.buttons.matching(NSPredicate(format: "identifier == 'alarm-row' AND label CONTAINS %@", label)).firstMatch
        tap(row, until: { self.app.pickerWheels.firstMatch.exists }, "\(label) did not open")
    }

    private func expectWake(_ prefix: String) {
        let wake = app.staticTexts["projected-wake"]
        expectation(for: NSPredicate(format: "label BEGINSWITH %@", prefix), evaluatedWith: wake)
        waitForExpectations(timeout: Self.wait)
    }

    private func expectNoSeconds() {
        for text in [app.staticTexts["projected-wake"].label, app.descendants(matching: .any)["wake-chart"].label] {
            XCTAssertNil(text.range(of: #"\d+:\d+:\d+"#, options: .regularExpression), text)
        }
    }

    func testCreateEditToggleDelete() {
        launch()
        XCTAssertTrue(app.staticTexts["No alarms yet"].waitForExistence(timeout: Self.wait))
        capture("1-empty")
        openWheel()
        setSeven()
        select(app.buttons["Weekdays"])
        app.buttons["Weekends"].swipeLeft()
        select(app.buttons["Mon, Tue, Thu"].firstMatch)
        capture("2-editor-new")
        let row = app.buttons["alarm-row"]
        tap(app.buttons["add-bottom"], until: { row.exists }, "the alarm was not added")
        XCTAssertTrue(row.label.contains("Alarm · Mon, Tue, Thu"), row.label)
        capture("3-list-one")
        flip(app.switches["Alarm on"], to: "0")
        // Renaming must not turn an alarm on.
        openRow("Alarm")
        let label = app.textFields["Label"]
        focus(label)
        label.typeText("Gym\n")
        // Until it has gone, the keyboard's own done key also matches "Done".
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: Self.wait))
        tap(app.buttons["Done"].firstMatch, until: { row.label.contains("Gym") }, "the rename was not saved")
        XCTAssertEqual(app.switches["Gym on"].value as? String, "0")
        // Choosing new days does, and swiping the sheet away saves.
        openRow("Gym")
        select(app.buttons["Weekdays"])
        let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95))
        app.navigationBars.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02))
            .press(forDuration: 0.05, thenDragTo: bottom, withVelocity: .fast, thenHoldForDuration: 0)
        expectation(for: NSPredicate(format: "label CONTAINS 'Weekdays'"), evaluatedWith: row)
        waitForExpectations(timeout: Self.wait)
        XCTAssertEqual(app.switches["Gym on"].value as? String, "1")
        row.swipeLeft()
        let empty = app.staticTexts["No alarms yet"]
        tap(app.buttons["Delete"], until: { empty.exists }, "the alarm was not deleted")
    }

    func testQuickEntry() {
        launch()
        let field = app.textFields["Quick add"]
        XCTAssertTrue(field.waitForExistence(timeout: Self.wait))
        focus(field)
        field.typeText("gym")
        XCTAssertTrue(app.staticTexts["Add a time, like 7:30 or in 20m"].exists)
        field.typeText(" 7:30am weekdays")
        let summary = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'gym · Weekdays'")).firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: Self.wait))
        capture("4-quick")
        // On the empty screen the preview hangs below the field, and a tap anywhere else puts the keyboard away.
        XCTAssertGreaterThan(summary.frame.minY, field.frame.maxY)
        app.staticTexts["No alarms yet"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: Self.wait))
        focus(field)
        field.typeText("\n")
        let row = app.buttons["alarm-row"]
        XCTAssertTrue(row.waitForExistence(timeout: Self.wait))
        XCTAssertTrue(row.label.contains("gym · Weekdays") && row.label.contains("7:30"), row.label)
        XCTAssertEqual(app.switches["gym on"].value as? String, "1")
    }

    func testSnoozeControlsAndRevert() {
        launch(["-seed"])
        XCTAssertTrue(app.switches["Work on"].waitForExistence(timeout: Self.wait))
        openRow("Work")
        expectWake("7:00")
        let chart = app.descendants(matching: .any)["wake-chart"]
        reveal(chart)
        XCTAssertTrue(chart.label.hasPrefix("Rings at") && chart.label.contains("6:55"), chart.label)
        capture("5-edit")
        chooseStyle("Divide")
        expectSelected(app.segmentedControls.buttons["÷ 2"])
        XCTAssertTrue(app.segmentedControls.buttons["Linear"].exists)
        expectWake("6:59")
        expectNoSeconds()
        let two = app.buttons["Snoozes, 2"]
        reveal(two)
        tap(two, untilWake: "6:53")
        expectNoSeconds()
        XCTAssertTrue(two.isSelected)
        XCTAssertFalse(app.buttons["Snoozes, All 4"].isSelected)
        capture("6-edit-options")
        let fewer = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'Decrement'")).firstMatch
        tap(app.buttons["Snoozes, Custom"], until: { fewer.exists }, "the custom snooze count did not open")
        reveal(fewer)
        tap(fewer, untilWake: "6:45")
        capture("6-edit-limited")
        let limited = app.descendants(matching: .any)["wake-chart"]
        XCTAssertFalse(limited.label.contains("6:55"), limited.label)
        tap(app.buttons["Revert"], untilWake: "7:00")
        tap(app.segmentedControls.buttons["Off"], untilWake: "6:30")
        capture("7-edit-off")
    }

    func testCustomSnooze() {
        launch()
        openWheel()
        setSeven()
        expectWake("7:25")
        chooseStyle("Linear")
        expectWake("7:30")
        let ten = app.buttons["First snooze, 10 min"]
        reveal(ten)
        let wake = app.staticTexts["projected-wake"]
        tap(ten, until: { wake.label.hasPrefix("7:20") }, "the first snooze did not change")
        let custom = app.buttons["Snoozes, Custom"]
        reveal(custom)
        let more = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'Increment'")).firstMatch
        tap(custom, until: { more.exists }, "the custom snooze count did not open")
        reveal(more)
        tap(more, untilWake: "7:30")
        // Past the highest number is no limit, which has no wake time to project.
        for _ in 0..<8 { more.tap() }
        XCTAssertTrue(app.staticTexts["No limit set"].waitForExistence(timeout: Self.wait))
        XCTAssertFalse(app.staticTexts["projected-wake"].exists)
        XCTAssertEqual(app.descendants(matching: .any)["wake-chart"].label, "Snoozes without a limit")
        capture("K-no-limit")
        // The infinity chip is the shortcut to the same place.
        tap(app.buttons["Snoozes, 2"], untilWake: "7:20")
        let infinity = app.buttons["Snoozes, No limit"], noLimit = app.staticTexts["No limit set"]
        tap(infinity, until: { noLimit.exists }, "the infinity chip did not remove the limit")
        XCTAssertTrue(infinity.isSelected)
    }

    func testTonePicker() {
        launch()
        openWheel()
        let menu = app.buttons["tone-menu"]
        reveal(menu)
        XCTAssertEqual(menu.value as? String, "System default")
        for choice in ["Subtract", "First snooze, 15 min", "Snoozes, 2"] {
            XCTAssertTrue(app.buttons[choice].isSelected, choice)
        }
        let marimba = app.buttons["Marimba"]
        tap(menu, until: { marimba.exists }, "the tone menu did not open")
        capture("8-tone-menu")
        tap(marimba, until: { menu.value as? String == "Marimba" }, "Marimba was not chosen")
        let stop = app.buttons["Stop sound"]
        XCTAssertTrue(stop.waitForExistence(timeout: Self.wait))
        capture("8-tone-playing")
        let play = app.buttons["Play sound"]
        tap(stop, until: { play.exists }, "the sound did not stop")
    }

    func testDayGroups() {
        launch()
        openWheel()
        app.buttons["Weekends"].swipeLeft()
        capture("H-day-chips")
        XCTAssertTrue(app.buttons["Wed, Fri"].exists)
        let groups = app.navigationBars["Day groups"]
        tap(app.buttons["Edit day groups"], until: { groups.exists }, "the day groups did not open")
        let added = app.otherElements.matching(identifier: "day-group").element(boundBy: 2)
        tap(app.buttons["Add group"], until: { added.exists }, "no group was added")
        added.buttons["Saturday"].tap()
        added.buttons["Monday"].tap()
        capture("I-day-groups")
        let monSat = app.buttons["Mon, Sat"]
        tap(groups.buttons["Done"], until: { monSat.exists }, "the new group did not show")
        capture("J-day-chips-added")
        let first = app.otherElements.matching(identifier: "day-group").firstMatch
        tap(app.buttons["Edit day groups"], until: { first.exists }, "the day groups did not open")
        first.swipeLeft()
        app.buttons["Delete"].tap()
        app.navigationBars["Day groups"].buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Mon, Sat"].waitForExistence(timeout: Self.wait))
        XCTAssertFalse(app.buttons["Mon, Tue, Thu"].exists)
    }

    func testSelfDestructing() {
        launch()
        openWheel()
        setSeven()
        let selfDestructing = app.buttons["Self-destructing"]
        select(selfDestructing)
        XCTAssertTrue(app.staticTexts["When stopped, this alarm will self-destruct."].waitForExistence(timeout: Self.wait))
        XCTAssertFalse(app.segmentedControls.buttons["Subtract"].exists)
        XCTAssertFalse(app.staticTexts["projected-wake"].exists)
        capture("L-self-destructing")
        // Days make it repeat, which brings snooze back as it was.
        tap(app.buttons["Weekdays"], untilWake: "7:25")
        XCTAssertFalse(selfDestructing.isSelected)
        select(selfDestructing)
        XCTAssertFalse(app.buttons["Weekdays"].isSelected)
        XCTAssertFalse(app.buttons["Monday"].isSelected)
        let row = app.buttons["alarm-row"]
        tap(app.buttons["add-bottom"], until: { row.exists }, "the alarm was not added")
        XCTAssertTrue(row.label.contains("Alarm · Self-destructing") && row.label.contains("7:00"), row.label)
        XCTAssertFalse(row.label.contains("Up by"), row.label)
        capture("M-self-destructing-list")
        // Kept as self-destructing when edited.
        openRow("Self-destructing")
        XCTAssertTrue(app.buttons["Self-destructing"].isSelected)
        XCTAssertFalse(app.segmentedControls.buttons["Subtract"].exists)
    }

    func testQuickEntryIsSelfDestructingWithoutDays() {
        launch()
        let field = app.textFields["Quick add"]
        XCTAssertTrue(field.waitForExistence(timeout: Self.wait))
        focus(field)
        field.typeText("in 20m nap")
        let summary = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'nap · Self-destructing'")).firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: Self.wait))
        field.typeText("\n")
        let row = app.buttons["alarm-row"]
        XCTAssertTrue(row.waitForExistence(timeout: Self.wait))
        XCTAssertTrue(row.label.contains("nap · Self-destructing"), row.label)
    }

    func testEditorNeedsADeliberatePullToClose() {
        launch(["-seed"])
        XCTAssertTrue(app.buttons["alarm-row"].firstMatch.waitForExistence(timeout: Self.wait))
        openRow("Work")
        // A short flick, like the start of a scroll, used to close the sheet.
        let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
        middle.press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: 120)), withVelocity: .fast,
                     thenHoldForDuration: 0)
        XCTAssertFalse(app.pickerWheels.firstMatch.waitForNonExistence(timeout: 3), "a short flick closed the editor")
        let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95))
        middle.press(forDuration: 0.05, thenDragTo: bottom, withVelocity: .default, thenHoldForDuration: 0)
        XCTAssertTrue(app.pickerWheels.firstMatch.waitForNonExistence(timeout: Self.wait), "a long pull left the editor open")
    }

    func testKeyboardGoesAway() {
        launch(["-seed"])
        XCTAssertTrue(app.buttons["alarm-row"].firstMatch.waitForExistence(timeout: Self.wait))
        let field = app.textFields["Quick add"]
        let keyboard = app.keyboards.firstMatch
        // A tap outside the list's field.
        focus(field)
        tap(app.descendants(matching: .any)["countdown"].firstMatch, until: { !keyboard.exists }, "a tap outside left the keyboard up")
        // Adding with the wheel while the field has focus: the keyboard used to come back when the wheel closed.
        focus(field)
        openWheel()
        let wheel = app.pickerWheels.firstMatch
        tap(app.buttons["add-top"], until: { !wheel.exists }, "the wheel did not close")
        XCTAssertFalse(keyboard.waitForExistence(timeout: 2), "the keyboard returned after adding an alarm")
        // A tap outside the editor's label.
        openRow("Work")
        focus(app.textFields["Label"])
        tap(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Rings in'")).firstMatch, until: { !keyboard.exists },
            "a tap outside the label left the keyboard up")
    }

    func testAddButtons() {
        launch()
        openWheel()
        XCTAssertFalse(app.navigationBars.buttons["Cancel"].exists)
        let top = app.buttons["add-top"]
        XCTAssertEqual(top.label, "Add")
        capture("N-add-buttons")
        let empty = app.staticTexts["No alarms yet"]
        tap(app.buttons["cancel-bottom"], until: { empty.exists }, "cancel did not close the editor")
        openWheel()
        setSeven()
        let row = app.buttons["alarm-row"]
        tap(top, until: { row.exists }, "the alarm was not added")
        // An existing alarm keeps Done and has no bottom buttons.
        openRow("Alarm")
        XCTAssertTrue(app.buttons["Done"].exists)
        XCTAssertFalse(app.buttons["add-bottom"].exists || app.buttons["cancel-bottom"].exists)
    }

    func testDenied() {
        launch(["-denied"])
        XCTAssertTrue(app.buttons["Open Settings"].waitForExistence(timeout: Self.wait))
        capture("9-denied")
        openWheel()
        app.buttons["add-top"].tap()
        XCTAssertTrue(app.alerts["Alarm not saved"].waitForExistence(timeout: Self.wait))
    }

    func testSeededLists() {
        launch(["-seed"])
        let nap = app.switches["Nap on"]
        XCTAssertTrue(nap.waitForExistence(timeout: Self.wait))
        capture("A-list")
        flip(nap, to: "1")
        app.terminate()
        launch(["-seed", "-dark"])
        XCTAssertTrue(nap.waitForExistence(timeout: Self.wait))
        capture("B-dark-list")
        openRow("Lie-in")
        capture("C-dark-edit")
    }

    func testDarkAndLargeText() {
        launch(["-seed", "-dark", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        XCTAssertTrue(app.buttons["alarm-row"].firstMatch.waitForExistence(timeout: Self.wait))
        capture("D-large-list")
        openRow("Work")
        capture("E-large-edit")
        app.swipeUp()
        capture("F-large-edit2")
        app.swipeUp()
        capture("G-large-edit3")
    }
}
