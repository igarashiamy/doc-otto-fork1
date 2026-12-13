import SwiftUI
import UIKit

/// The customizable main dashboard on the Live tab (Use Case #12 - Custom Main Dashboard).
///
/// Normal mode: shows the selected car's widgets with live values.
/// Edit mode (slider button): reorder, resize, remove and add widgets, then
/// Save Layout or Cancel.
struct DashboardView: View {
    @ObservedObject var model: DashboardViewModel

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    vehiclePicker

                    if model.isLoading {
                        ProgressView()
                            .tint(OttoTheme.accent)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                    } else {
                        if model.isEditing {
                            Text("Use the arrows to change the order, resize or remove widgets, then tap Save Layout.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        widgetGrid
                        if model.isEditing {
                            addWidgetsSection
                            presetsSection
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 24)
                .padding(.bottom, 36)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
                .animation(.default, value: model.layoutOnScreen)
                .animation(.default, value: model.isEditing)
            }
            .background(OttoTheme.background)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .bottom) {
                if model.isEditing {
                    editBar
                }
            }
            .overlay(alignment: .bottom) { messageBanner }
            .animation(.default, value: model.message)
            .alert("Discard unsaved layout changes?", isPresented: $model.showDiscardAlert) {
                Button("Discard", role: .destructive) { model.discardChanges() }
                Button("Keep Editing", role: .cancel) {}
            } message: {
                Text("Your dashboard will go back to the last layout you saved.")
            }
            // Runs while the Live tab is on screen and stops automatically when it isn't.
            .task { await model.runDemoReadings() }
            // Hides the message banner a few seconds after it appears.
            .task(id: model.message) {
                guard let message = model.message else { return }
                UIAccessibility.post(notification: .announcement, argument: message)
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                if !Task.isCancelled { model.clearMessage() }
            }
        }
    }

    // MARK: Top of the screen

    private var header: some View {
        HStack(alignment: .center) {
            Text(model.isEditing ? "Customize Dashboard" : "Dashboard")
                .font(.system(.title, design: .rounded).weight(.bold))
            Spacer()
            if !model.isEditing {
                Button {
                    model.startEditing()
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.title3.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .background(OttoTheme.accent.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(OttoTheme.accent)
                .disabled(model.isLoading)
                .accessibilityLabel("Customize dashboard")
                .accessibilityIdentifier("customizeDashboard")
            }
        }
    }

    private var vehiclePicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            Menu {
                ForEach(model.vehicles) { vehicle in
                    Button {
                        model.selectVehicle(vehicle.id)
                    } label: {
                        if vehicle.id == model.selectedVehicleID {
                            Label(vehicle.displayName, systemImage: "checkmark")
                        } else {
                            Text(vehicle.displayName)
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "car.fill")
                    Text(model.selectedVehicle?.displayName ?? "Choose a vehicle")
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .frame(height: 40)
                .background(OttoTheme.card, in: Capsule())
            }
            .foregroundStyle(.primary)
            .disabled(model.isEditing)
            .accessibilityLabel("Vehicle, \(model.selectedVehicle?.displayName ?? "none")")
            .accessibilityHint("Choose which car's dashboard to show")

            // TODO(Adapter connection / Use Case #2): show the real connection status here.
            Text("Adapter not connected · showing sample data")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Widgets

    /// Rows of widgets. Two small widgets share a row; a large one fills the row.
    private var widgetGrid: some View {
        let layout = model.layoutOnScreen
        return VStack(spacing: 12) {
            ForEach(layout.rows) { row in
                HStack(alignment: .top, spacing: 12) {
                    ForEach(row.widgets) { widget in
                        card(for: widget, in: layout)
                    }
                    // Keeps a lone small widget at half width instead of stretching it.
                    if row.widgets.count == 1, row.widgets[0].size == .small {
                        Color.clear.frame(maxWidth: .infinity)
                    }
                }
                // Lets both cards in a row grow to the same height.
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func card(for widget: WidgetConfig, in layout: DashboardLayout) -> some View {
        let position = layout.position(of: widget.type) ?? 0
        return WidgetCard(
            widget: widget,
            reading: model.readings.display(for: widget.type),
            isEditing: model.isEditing,
            canMoveEarlier: position > 0,
            canMoveLater: position < layout.widgets.count - 1,
            canRemove: layout.canRemoveWidget,
            onMoveEarlier: { model.moveEarlier(widget.type) },
            onMoveLater: { model.moveLater(widget.type) },
            onToggleSize: { model.toggleSize(widget.type) },
            onRemove: { model.removeWidget(widget.type) }
        )
    }

    // MARK: Edit mode extras

    private var addWidgetsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Add widgets")
                .font(.title3.weight(.bold))
                .padding(.top, 8)

            let hidden = model.layoutOnScreen.hiddenTypes
            if hidden.isEmpty {
                Text("Every widget is already on your dashboard.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(hidden) { type in
                HStack(spacing: 12) {
                    Image(systemName: type.symbol)
                        .foregroundStyle(OttoTheme.accent)
                        .frame(width: 28)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(type.title)
                            .font(.subheadline.weight(.semibold))
                        Text(type.detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Button {
                        model.addWidget(type)
                    } label: {
                        Label("Add", systemImage: "plus")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .frame(height: 36)
                            .background(OttoTheme.accent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.black)
                    .accessibilityLabel("Add \(type.title)")
                }
                .padding(12)
                .background(OttoTheme.card, in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }

    private var presetsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Or start from a preset")
                .font(.title3.weight(.bold))
                .padding(.top, 8)
            HStack(spacing: 10) {
                presetButton("Default", layout: .standard)
                presetButton("Minimal", layout: .minimal)
            }
        }
    }

    private func presetButton(_ title: String, layout: DashboardLayout) -> some View {
        Button {
            model.applyPreset(layout)
        } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 18)
                .frame(height: 36)
                .overlay(Capsule().strokeBorder(OttoTheme.accent, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .foregroundStyle(OttoTheme.accent)
    }

    /// Cancel / Save Layout, pinned above the tab bar while editing.
    private var editBar: some View {
        HStack(spacing: 12) {
            Button {
                model.cancelEditing()
            } label: {
                Text("Cancel")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(OttoTheme.card, in: RoundedRectangle(cornerRadius: 16))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("cancelLayout")

            Button {
                model.saveLayout()
            } label: {
                HStack(spacing: 8) {
                    if model.isSaving {
                        ProgressView()
                            .tint(.black)
                    }
                    Text(model.isSaving ? "Saving…" : "Save Layout")
                }
                .font(.headline)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(OttoTheme.accent, in: RoundedRectangle(cornerRadius: 16))
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.black)
            .accessibilityIdentifier("saveLayout")
        }
        .disabled(model.isSaving)
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(.bar)
    }

    @ViewBuilder
    private var messageBanner: some View {
        if let message = model.message {
            Text(message)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.thinMaterial, in: Capsule())
                .padding(.bottom, model.isEditing ? 84 : 16)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .accessibilityHidden(true) // Already read aloud as an announcement.
        }
    }
}

// MARK: - One widget

/// One dashboard widget: title, big value, unit and an optional note.
/// In edit mode it gets a cyan border (the "visual edit indicator") and edit buttons.
private struct WidgetCard: View {
    let widget: WidgetConfig
    let reading: ReadingDisplay
    let isEditing: Bool
    let canMoveEarlier: Bool
    let canMoveLater: Bool
    let canRemove: Bool
    let onMoveEarlier: () -> Void
    let onMoveLater: () -> Void
    let onToggleSize: () -> Void
    let onRemove: () -> Void

    private var title: String { widget.type.title }

    private var valueColor: Color {
        switch reading.status {
        case .warning: return OttoTheme.amber
        case .noData: return .secondary
        case .normal: return .primary
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                Label(title, systemImage: widget.type.symbol)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(reading.value)
                        .monospacedDigit()
                        .font(.system(widget.size == .large ? .largeTitle : .title, design: .rounded).weight(.bold))
                        .foregroundStyle(valueColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    if !reading.unit.isEmpty {
                        Text(reading.unit)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                if let note = reading.note {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(valueColor)
                }
            }
            // A screen reader reads this part as one sentence, e.g. "Speed, 42, mph".
            .accessibilityElement(children: .combine)

            if isEditing {
                editControls
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(OttoTheme.card, in: RoundedRectangle(cornerRadius: 18))
        .overlay {
            if isEditing {
                RoundedRectangle(cornerRadius: 18)
                    .strokeBorder(OttoTheme.accent, lineWidth: 2)
            }
        }
    }

    private var editControls: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                iconButton("chevron.left", label: "Move \(title) earlier", enabled: canMoveEarlier, action: onMoveEarlier)
                iconButton("chevron.right", label: "Move \(title) later", enabled: canMoveLater, action: onMoveLater)
                iconButton("trash", label: "Remove \(title)", enabled: canRemove, action: onRemove)
            }
            Button(action: onToggleSize) {
                Text(widget.size == .small ? "Make wide" : "Make narrow")
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 40)
            }
            .buttonStyle(.plain)
            .foregroundStyle(OttoTheme.accent)
            .accessibilityLabel(widget.size == .small ? "Make \(title) wide" : "Make \(title) narrow")
        }
    }

    private func iconButton(
        _ symbol: String,
        label: String,
        enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: 40, height: 40)
                .background(OttoTheme.accent.opacity(enabled ? 0.12 : 0.05), in: Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(enabled ? OttoTheme.accent : Color.secondary)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}
