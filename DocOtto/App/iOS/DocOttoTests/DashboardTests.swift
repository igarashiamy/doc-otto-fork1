import XCTest
@testable import DocOtto

/// Tests for the dashboard layout rules (no screen involved).
final class DashboardLayoutTests: XCTestCase {
    private let three = DashboardLayout(widgets: [
        WidgetConfig(type: .speed),
        WidgetConfig(type: .rpm),
        WidgetConfig(type: .throttle),
    ])

    func testStandardLayoutHasAtLeastFiveWidgets() {
        // Phase 2 deliverable: "customizable dashboard with 5+ widgets".
        XCTAssertGreaterThanOrEqual(DashboardLayout.standard.widgets.count, 5)
        XCTAssertGreaterThanOrEqual(WidgetType.allCases.count, 5)
    }

    func testMoveEarlierSwapsWithThePreviousWidget() {
        var layout = three
        layout.moveEarlier(.rpm)
        XCTAssertEqual(layout.widgets.map(\.type), [.rpm, .speed, .throttle])
    }

    func testMovingPastEitherEndChangesNothing() {
        var layout = three
        layout.moveEarlier(.speed)
        layout.moveLater(.throttle)
        XCTAssertEqual(layout, three)
    }

    func testRemoveAndAddUpdateHiddenWidgets() {
        var layout = three
        layout.remove(.rpm)
        XCTAssertNil(layout.position(of: .rpm))
        XCTAssertTrue(layout.hiddenTypes.contains(.rpm))

        layout.add(.rpm)
        XCTAssertEqual(layout.widgets.last?.type, .rpm)
        XCTAssertFalse(layout.hiddenTypes.contains(.rpm))
    }

    func testTheLastWidgetCannotBeRemoved() {
        var layout = DashboardLayout(widgets: [WidgetConfig(type: .speed)])
        XCTAssertFalse(layout.canRemoveWidget)
        layout.remove(.speed)
        XCTAssertEqual(layout.widgets.map(\.type), [.speed])
    }

    func testToggleSizeOnlyChangesThatWidget() {
        var layout = three
        layout.toggleSize(.rpm)
        XCTAssertEqual(layout.widgets.map(\.size), [.small, .large, .small])
        layout.toggleSize(.rpm)
        XCTAssertEqual(layout, three)
    }

    func testRowsPairSmallWidgetsAndGiveLargeOnesTheirOwnRow() {
        var layout = three
        layout.toggleSize(.rpm) // speed (small), rpm (large), throttle (small)
        XCTAssertEqual(layout.rows.map { $0.widgets.map(\.type) }, [[.speed], [.rpm], [.throttle]])

        XCTAssertEqual(three.rows.map { $0.widgets.map(\.type) }, [[.speed, .rpm], [.throttle]])
    }

    func testEncodeThenDecodeGivesTheSameLayout() {
        var layout = three
        layout.toggleSize(.throttle)
        XCTAssertEqual(DashboardLayout.decode(layout.encoded()), layout)
    }

    func testDecodeSkipsUnknownWidgetsAndRejectsGarbage() {
        let decoded = DashboardLayout.decode("speed:large,fluxCapacitor:small,rpm")
        XCTAssertEqual(decoded?.widgets, [WidgetConfig(type: .speed, size: .large), WidgetConfig(type: .rpm)])
        XCTAssertNil(DashboardLayout.decode(""))
        XCTAssertNil(DashboardLayout.decode("not a layout"))
    }

    func testCoolantAboveTheLimitIsAWarning() {
        let hot = LiveReadings(coolantTempF: LiveReadings.coolantWarningF + 1).display(for: .coolantTemp)
        let fine = LiveReadings(coolantTempF: 195).display(for: .coolantTemp)
        XCTAssertEqual(hot.status, .warning)
        XCTAssertEqual(fine.status, .normal)
    }

    func testMissingValuesShowNoData() {
        let display = LiveReadings().display(for: .rpm)
        XCTAssertEqual(display.value, "--")
        XCTAssertEqual(display.status, .noData)
    }
}

/// Keeps layouts in memory so tests don't touch the real saved data.
private final class InMemoryLayoutStore: LayoutStore {
    struct SaveFailed: Error {}

    var layouts: [String: DashboardLayout] = [:]
    var failSaves = false

    func loadLayout(for vehicleID: String) async throws -> DashboardLayout? {
        layouts[vehicleID]
    }

    func saveLayout(_ layout: DashboardLayout, for vehicleID: String) async throws {
        if failSaves { throw SaveFailed() }
        layouts[vehicleID] = layout
    }
}

/// Tests for edit mode, saving and per-car layouts in the view model.
@MainActor
final class DashboardViewModelTests: XCTestCase {
    private func waitFor(
        _ condition: @escaping @MainActor () -> Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        let deadline = Date().addingTimeInterval(2)
        while !condition(), Date() < deadline {
            try await Task.sleep(nanoseconds: 1_000_000)
        }
        XCTAssertTrue(condition(), "Operation did not settle", file: file, line: line)
    }

    private func loadedModel(store: InMemoryLayoutStore) async throws -> DashboardViewModel {
        let model = DashboardViewModel(store: store)
        try await waitFor { !model.isLoading }
        return model
    }

    func testCarWithNoSavedLayoutShowsTheStandardPreset() async throws {
        let model = try await loadedModel(store: InMemoryLayoutStore())
        XCTAssertEqual(model.savedLayout, .standard)
        XCTAssertFalse(model.isEditing)
    }

    func testEachCarKeepsItsOwnLayout() async throws {
        let store = InMemoryLayoutStore()
        let model = try await loadedModel(store: store)

        model.startEditing()
        model.removeWidget(.speed)
        model.saveLayout()
        try await waitFor { !model.isEditing }

        XCTAssertNil(store.layouts["demo-civic"]?.position(of: .speed))
        XCTAssertEqual(model.message, "Layout saved")

        model.selectVehicle("demo-tacoma")
        try await waitFor { !model.isLoading }
        XCTAssertEqual(model.savedLayout, .standard)

        model.selectVehicle("demo-civic")
        try await waitFor { !model.isLoading }
        XCTAssertNil(model.savedLayout.position(of: .speed))
    }

    func testCancelWithChangesAsksBeforeDiscarding() async throws {
        let model = try await loadedModel(store: InMemoryLayoutStore())
        model.startEditing()
        model.toggleSize(.speed)

        model.cancelEditing()
        XCTAssertTrue(model.showDiscardAlert)
        XCTAssertTrue(model.isEditing)

        model.discardChanges()
        XCTAssertFalse(model.isEditing)
        XCTAssertEqual(model.layoutOnScreen, .standard)
    }

    func testCancelWithoutChangesLeavesEditModeRightAway() async throws {
        let model = try await loadedModel(store: InMemoryLayoutStore())
        model.startEditing()
        model.cancelEditing()
        XCTAssertFalse(model.showDiscardAlert)
        XCTAssertFalse(model.isEditing)
    }

    func testFailedSaveKeepsTheUserInEditMode() async throws {
        let store = InMemoryLayoutStore()
        store.failSaves = true
        let model = try await loadedModel(store: store)

        model.startEditing()
        model.addWidget(.odometer)
        model.saveLayout()
        try await waitFor { !model.isSaving }

        XCTAssertTrue(model.isEditing)
        XCTAssertEqual(model.savedLayout, .standard)
        XCTAssertEqual(model.message, "Couldn't save your layout. Please try again.")
    }

    func testVehicleCannotBeSwitchedWhileEditing() async throws {
        let model = try await loadedModel(store: InMemoryLayoutStore())
        model.startEditing()
        model.selectVehicle("demo-tacoma")
        XCTAssertEqual(model.selectedVehicleID, "demo-civic")
    }
}
