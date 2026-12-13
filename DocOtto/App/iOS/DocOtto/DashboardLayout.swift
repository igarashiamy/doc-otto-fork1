import Foundation

// The rules for the customizable dashboard (Use Case #12, FR #10).
// Nothing in this file draws anything on screen, so it is easy to unit test.

/// Every kind of widget the dashboard can show.
/// To add a widget later: add a case here, fill in `title`, `detail` and `symbol`,
/// then add a matching case in `LiveReadings.display(for:)` at the bottom of this file.
enum WidgetType: String, CaseIterable, Identifiable {
    case speed
    case rpm
    case throttle
    case coolantTemp
    case fuelEconomy
    case engineCodes
    case odometer

    var id: String { rawValue }

    var title: String {
        switch self {
        case .speed: return "Speed"
        case .rpm: return "Engine RPM"
        case .throttle: return "Throttle"
        case .coolantTemp: return "Coolant Temp"
        case .fuelEconomy: return "Fuel Economy"
        case .engineCodes: return "Engine Codes"
        case .odometer: return "Odometer"
        }
    }

    /// One-line explanation shown in the "Add widgets" list.
    var detail: String {
        switch self {
        case .speed: return "How fast the car is going"
        case .rpm: return "How fast the engine is spinning"
        case .throttle: return "How far the gas pedal is pressed"
        case .coolantTemp: return "Engine temperature, with a warning if it runs hot"
        case .fuelEconomy: return "Current miles per gallon"
        case .engineCodes: return "Number of check-engine codes found"
        case .odometer: return "Total miles on the car"
        }
    }

    /// SF Symbol shown next to the widget title.
    var symbol: String {
        switch self {
        case .speed: return "speedometer"
        case .rpm: return "gauge.with.dots.needle.67percent"
        case .throttle: return "arrow.up.circle"
        case .coolantTemp: return "thermometer"
        case .fuelEconomy: return "fuelpump"
        case .engineCodes: return "exclamationmark.triangle"
        case .odometer: return "road.lanes"
        }
    }
}

/// `small` takes half the screen width, `large` takes the full width.
enum WidgetSize: String {
    case small
    case large

    var toggled: WidgetSize { self == .small ? .large : .small }
}

/// One widget that is ON the dashboard: what it shows and how big it is.
struct WidgetConfig: Equatable, Identifiable {
    let type: WidgetType
    var size: WidgetSize = .small

    var id: WidgetType { type }
}

/// A row on screen: one large widget, or one or two small widgets side by side.
struct WidgetRow: Identifiable, Equatable {
    let widgets: [WidgetConfig]

    var id: String { widgets.map(\.type.rawValue).joined(separator: "+") }
}

/// The whole dashboard layout for ONE car.
///
/// `widgets` lists the widgets that are shown, in screen order (left to right,
/// top to bottom). A widget type that is not in the list is hidden.
///
/// This is a struct, so assigning it to another variable makes a separate copy.
/// That is what makes Cancel work: the view model edits a copy (`draftLayout`)
/// and the last saved layout (`savedLayout`) never changes until you tap Save.
struct DashboardLayout: Equatable {
    var widgets: [WidgetConfig]

    /// Widget types that are not on the dashboard right now (shown under "Add widgets").
    var hiddenTypes: [WidgetType] {
        WidgetType.allCases.filter { type in !widgets.contains { $0.type == type } }
    }

    /// Use Case #12, extension 5a: the user may not remove the very last widget.
    var canRemoveWidget: Bool { widgets.count > 1 }

    /// Groups the widgets into screen rows. Two small widgets share a row;
    /// a large widget always gets a row to itself.
    var rows: [WidgetRow] {
        var result: [WidgetRow] = []
        var waitingSmall: WidgetConfig?
        for widget in widgets {
            if widget.size == .large {
                if let small = waitingSmall {
                    result.append(WidgetRow(widgets: [small]))
                    waitingSmall = nil
                }
                result.append(WidgetRow(widgets: [widget]))
            } else if let small = waitingSmall {
                result.append(WidgetRow(widgets: [small, widget]))
                waitingSmall = nil
            } else {
                waitingSmall = widget
            }
        }
        if let small = waitingSmall {
            result.append(WidgetRow(widgets: [small]))
        }
        return result
    }

    func position(of type: WidgetType) -> Int? {
        widgets.firstIndex { $0.type == type }
    }

    mutating func moveEarlier(_ type: WidgetType) { move(type, by: -1) }

    mutating func moveLater(_ type: WidgetType) { move(type, by: 1) }

    private mutating func move(_ type: WidgetType, by offset: Int) {
        guard let from = position(of: type) else { return }
        let to = from + offset
        guard widgets.indices.contains(to) else { return }
        widgets.swapAt(from, to)
    }

    mutating func remove(_ type: WidgetType) {
        guard canRemoveWidget else { return }
        widgets.removeAll { $0.type == type }
    }

    mutating func add(_ type: WidgetType) {
        guard position(of: type) == nil else { return }
        widgets.append(WidgetConfig(type: type))
    }

    mutating func toggleSize(_ type: WidgetType) {
        guard let index = position(of: type) else { return }
        widgets[index].size = widgets[index].size.toggled
    }

    /// Turns the layout into short text like "speed:small,rpm:large" so it can be saved.
    /// A Supabase version could store this same text in a column.
    func encoded() -> String {
        widgets.map { "\($0.type.rawValue):\($0.size.rawValue)" }.joined(separator: ",")
    }

    /// Reads text made by `encoded()`. Unknown widget names are skipped, so an older
    /// app version won't break on a newer saved layout. Returns nil if nothing usable
    /// is left, so the caller can fall back to `.standard`.
    static func decode(_ text: String) -> DashboardLayout? {
        var widgets: [WidgetConfig] = []
        for part in text.split(separator: ",") {
            let pieces = part.trimmingCharacters(in: .whitespaces).split(separator: ":").map(String.init)
            guard let name = pieces.first, let type = WidgetType(rawValue: name) else { continue }
            guard !widgets.contains(where: { $0.type == type }) else { continue }
            let size = pieces.count > 1 ? WidgetSize(rawValue: pieces[1]) ?? .small : .small
            widgets.append(WidgetConfig(type: type, size: size))
        }
        return widgets.isEmpty ? nil : DashboardLayout(widgets: widgets)
    }

    /// Use Case #12, extension 2a: the preset used when a car has no saved layout.
    static let standard = DashboardLayout(widgets: [
        WidgetConfig(type: .speed),
        WidgetConfig(type: .rpm),
        WidgetConfig(type: .coolantTemp),
        WidgetConfig(type: .throttle),
        WidgetConfig(type: .fuelEconomy),
        WidgetConfig(type: .engineCodes, size: .large),
    ])

    /// The "Minimalist" quick preset mentioned in the Use Case #12 open issues.
    static let minimal = DashboardLayout(widgets: [
        WidgetConfig(type: .speed, size: .large),
        WidgetConfig(type: .engineCodes, size: .large),
    ])
}

// MARK: - Readings

/// One snapshot of the car's live values. nil means "no value" (not supported by
/// the car, or not connected), and the widget shows "--" for it.
struct LiveReadings: Equatable {
    var speedMPH: Int?
    var rpm: Int?
    var throttlePercent: Int?
    var coolantTempF: Int?
    var fuelEconomyMPG: Double?
    var engineCodeCount: Int?
    var odometerMiles: Int?
}

enum ReadingStatus {
    case normal
    case warning
    case noData
}

/// What one widget displays: the big number, its unit, and an optional note.
struct ReadingDisplay: Equatable {
    let value: String
    let unit: String
    var status: ReadingStatus = .normal
    var note: String?
}

extension LiveReadings {
    /// Coolant above this (°F) is shown in amber with a "Running hot" note.
    static let coolantWarningF = 230

    /// Turns the raw readings into what a given widget shows.
    func display(for type: WidgetType) -> ReadingDisplay {
        switch type {
        case .speed:
            return Self.whole(speedMPH, unit: "mph")
        case .rpm:
            return Self.whole(rpm, unit: "rpm")
        case .throttle:
            return Self.whole(throttlePercent, unit: "%")
        case .coolantTemp:
            guard let temp = coolantTempF else { return Self.noData(unit: "°F") }
            if temp > Self.coolantWarningF {
                return ReadingDisplay(value: "\(temp)", unit: "°F", status: .warning, note: "Running hot")
            }
            return ReadingDisplay(value: "\(temp)", unit: "°F")
        case .fuelEconomy:
            guard let mpg = fuelEconomyMPG else { return Self.noData(unit: "mpg") }
            return ReadingDisplay(value: String(format: "%.1f", mpg), unit: "mpg")
        case .engineCodes:
            guard let count = engineCodeCount else { return Self.noData(unit: "codes") }
            if count == 0 {
                return ReadingDisplay(value: "0", unit: "codes", note: "No problems found")
            }
            return ReadingDisplay(
                value: "\(count)",
                unit: count == 1 ? "code" : "codes",
                status: .warning,
                note: "Open Scan for details"
            )
        case .odometer:
            guard let miles = odometerMiles else { return Self.noData(unit: "mi") }
            return ReadingDisplay(value: miles.formatted(), unit: "mi")
        }
    }

    private static func whole(_ value: Int?, unit: String) -> ReadingDisplay {
        guard let value else { return noData(unit: unit) }
        return ReadingDisplay(value: "\(value)", unit: unit)
    }

    private static func noData(unit: String) -> ReadingDisplay {
        ReadingDisplay(value: "--", unit: unit, status: .noData, note: "No data")
    }
}
