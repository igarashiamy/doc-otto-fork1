import Foundation

// MARK: - Vehicles

/// A car in the user's garage, as the dashboard sees it.
///
/// TODO(Garage / Use Case #5): replace `SampleVehicles` with the real vehicle profiles
/// once Create Vehicle Profile and its Supabase tables exist. The dashboard only needs
/// an id (to save one layout per car) and a name to show.
struct Vehicle: Identifiable, Equatable {
    let id: String
    let nickname: String
    let description: String

    var displayName: String { "\(nickname) · \(description)" }
}

enum SampleVehicles {
    static let all = [
        Vehicle(id: "demo-civic", nickname: "Daily Driver", description: "2015 Honda Civic"),
        Vehicle(id: "demo-tacoma", nickname: "Weekend Truck", description: "2010 Toyota Tacoma"),
    ]
}

// MARK: - Saving layouts

/// Where dashboard layouts are saved and loaded, one layout per car.
///
/// The view model only talks to this protocol. To move saving to Supabase later,
/// write a `SupabaseLayoutStore` with these two functions and pass it to
/// `DashboardViewModel(store:)`. The screen code does not change.
protocol LayoutStore {
    /// Returns the saved layout for this car, or nil if the user never saved one.
    func loadLayout(for vehicleID: String) async throws -> DashboardLayout?
    /// Saves the layout for this car. Throws if saving fails.
    func saveLayout(_ layout: DashboardLayout, for vehicleID: String) async throws
}

/// Saves layouts on the phone itself (UserDefaults), so it works offline.
struct UserDefaultsLayoutStore: LayoutStore {
    var defaults: UserDefaults = .standard

    private func key(for vehicleID: String) -> String { "dashboard.layout.\(vehicleID)" }

    func loadLayout(for vehicleID: String) async throws -> DashboardLayout? {
        defaults.string(forKey: key(for: vehicleID)).flatMap(DashboardLayout.decode)
    }

    func saveLayout(_ layout: DashboardLayout, for vehicleID: String) async throws {
        defaults.set(layout.encoded(), forKey: key(for: vehicleID))
    }
}

// MARK: - Sample live data

/// Pretend car data that changes each time `next()` is called, so the dashboard can
/// be built and tried in the Simulator without an adapter.
///
/// TODO(Live Data / Use Case #4): replace with real readings from the adapter
/// (through the DocOttoDiagnostics package).
struct DemoReadingsGenerator {
    private var speed = 30.0
    private var coolant = 160
    private var odometer = 84_210.0

    mutating func next() -> LiveReadings {
        speed = min(max(speed + Double.random(in: -4...4), 0), 75)
        let throttle = min(max(12 + speed * 0.4 + Double.random(in: -3...3), 0), 100)
        let rpm = 750 + speed * 32 + Double.random(in: -60...60)
        coolant = coolant < 198 ? coolant + 2 : 198 + Int.random(in: 0..<8)
        let mpg: Double = speed < 3 ? 0 : max(40 - throttle * 0.3, 8)
        odometer += speed / 3600

        return LiveReadings(
            speedMPH: Int(speed),
            rpm: Int(rpm),
            throttlePercent: Int(throttle),
            coolantTempF: coolant,
            fuelEconomyMPG: mpg,
            engineCodeCount: 1,
            odometerMiles: Int(odometer)
        )
    }
}

// MARK: - View model

/// The dashboard's "brain". `DashboardView` draws whatever is in here and calls these
/// functions when buttons are tapped. The view never changes the layout directly.
@MainActor
final class DashboardViewModel: ObservableObject {
    @Published private(set) var vehicles: [Vehicle]
    @Published private(set) var selectedVehicleID: String
    /// The layout last saved for the selected car.
    @Published private(set) var savedLayout: DashboardLayout = .standard
    /// The copy being edited. nil means we are NOT in edit mode.
    @Published private(set) var draftLayout: DashboardLayout?
    @Published private(set) var isLoading = true
    @Published private(set) var isSaving = false
    @Published private(set) var readings = LiveReadings()
    /// Set to true to show the "Discard unsaved layout changes?" alert.
    @Published var showDiscardAlert = false
    /// A short message shown at the bottom of the screen, such as "Layout saved".
    @Published private(set) var message: String?

    private let store: LayoutStore
    private var demoReadings = DemoReadingsGenerator()
    private var loadTask: Task<Void, Never>?

    init(store: LayoutStore = UserDefaultsLayoutStore(), vehicles: [Vehicle] = SampleVehicles.all) {
        self.store = store
        self.vehicles = vehicles
        self.selectedVehicleID = vehicles.first?.id ?? ""
        loadLayout()
    }

    var isEditing: Bool { draftLayout != nil }
    var hasUnsavedChanges: Bool { draftLayout.map { $0 != savedLayout } ?? false }
    /// What the screen shows: the draft while editing, otherwise the saved layout.
    var layoutOnScreen: DashboardLayout { draftLayout ?? savedLayout }
    var selectedVehicle: Vehicle? { vehicles.first { $0.id == selectedVehicleID } }

    // MARK: Choosing a car

    func selectVehicle(_ vehicleID: String) {
        guard !isEditing, vehicleID != selectedVehicleID else { return }
        selectedVehicleID = vehicleID
        loadLayout()
    }

    private func loadLayout() {
        let vehicleID = selectedVehicleID
        isLoading = true
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            guard let self else { return }
            var loaded: DashboardLayout?
            var failed = false
            do {
                loaded = try await self.store.loadLayout(for: vehicleID)
            } catch {
                failed = true
            }
            // If the user switched cars while this was loading, ignore this result.
            guard !Task.isCancelled, vehicleID == self.selectedVehicleID else { return }
            // No saved layout yet (or loading failed): use the default preset.
            self.savedLayout = loaded ?? .standard
            self.isLoading = false
            if failed {
                self.message = "Couldn't load your saved layout, so the default is shown."
            }
        }
    }

    // MARK: Edit mode

    func startEditing() {
        guard !isLoading, !isEditing else { return }
        draftLayout = savedLayout
    }

    func moveEarlier(_ type: WidgetType) { draftLayout?.moveEarlier(type) }

    func moveLater(_ type: WidgetType) { draftLayout?.moveLater(type) }

    func toggleSize(_ type: WidgetType) { draftLayout?.toggleSize(type) }

    func addWidget(_ type: WidgetType) { draftLayout?.add(type) }

    func removeWidget(_ type: WidgetType) {
        guard let draft = draftLayout else { return }
        guard draft.canRemoveWidget else {
            message = "Your dashboard needs at least one widget."
            return
        }
        draftLayout?.remove(type)
    }

    func applyPreset(_ preset: DashboardLayout) {
        guard isEditing else { return }
        draftLayout = preset
    }

    func saveLayout() {
        guard let draft = draftLayout, !isSaving else { return }
        let vehicleID = selectedVehicleID
        isSaving = true
        Task { [weak self] in
            guard let self else { return }
            do {
                try await self.store.saveLayout(draft, for: vehicleID)
                self.savedLayout = draft
                self.draftLayout = nil
                self.message = "Layout saved"
            } catch {
                // Stay in edit mode so the user doesn't lose their changes.
                self.message = "Couldn't save your layout. Please try again."
            }
            self.isSaving = false
        }
    }

    /// Use Case #12, extension 7a: ask before throwing away unsaved changes.
    func cancelEditing() {
        guard isEditing, !isSaving else { return }
        if hasUnsavedChanges {
            showDiscardAlert = true
        } else {
            draftLayout = nil
        }
    }

    func discardChanges() {
        draftLayout = nil
        showDiscardAlert = false
    }

    func clearMessage() {
        message = nil
    }

    // MARK: Live data

    /// Updates `readings` once per second until the calling task is cancelled.
    /// `DashboardView` calls this from `.task`, which cancels it when the screen goes away.
    func runDemoReadings() async {
        while !Task.isCancelled {
            readings = demoReadings.next()
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
    }
}
