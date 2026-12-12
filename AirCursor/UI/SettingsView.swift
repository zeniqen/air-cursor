import AirCursorCore
import SwiftUI

struct SettingsView: View {
    @Bindable var appState: AppState

    var body: some View {
        Form {
            Section("Cursor & Smoothing") {
                sliderRow(
                    "Cursor Sensitivity",
                    value: $appState.settings.cursorSensitivity,
                    range: 0.4...2.5,
                    format: "%.2fx"
                )
                sliderRow(
                    "Smoothing Cutoff (Hz)",
                    value: $appState.settings.smoothingMinCutoff,
                    range: 0.4...3.0,
                    format: "%.2f"
                )
                sliderRow(
                    "Dead-Zone Radius",
                    value: $appState.settings.deadZoneRadius,
                    range: 0.0...0.01,
                    format: "%.4f"
                )
            }

            Section("Scrolling & Gestures") {
                sliderRow(
                    "Scroll Sensitivity",
                    value: $appState.settings.scrollSensitivity,
                    range: 0.4...3.0,
                    format: "%.2fx"
                )
                sliderRow(
                    "Pinch Threshold",
                    value: $appState.settings.pinchThreshold,
                    range: 0.10...0.40,
                    format: "%.2f"
                )
                sliderRow(
                    "Drag Hold Duration (s)",
                    value: $appState.settings.dragHoldDuration,
                    range: 0.15...0.60,
                    format: "%.2fs"
                )
                sliderRow(
                    "Double-Click Interval (s)",
                    value: $appState.settings.doubleClickInterval,
                    range: 0.25...0.75,
                    format: "%.2fs"
                )
                Picker("Right Click Gesture", selection: $appState.settings.rightClickMapping) {
                    ForEach(RightClickMapping.allCases, id: \.self) { mapping in
                        Text(mapping.rawValue).tag(mapping)
                    }
                }
            }

            Section("Vision Tracking") {
                HStack {
                    Text("Minimum Landmark Confidence")
                    Slider(
                        value: Binding(
                            get: { Double(appState.settings.minimumLandmarkConfidence) },
                            set: { appState.settings.minimumLandmarkConfidence = Float($0) }
                        ),
                        in: 0.2...0.8
                    )
                    Text(String(format: "%.2f", appState.settings.minimumLandmarkConfidence))
                        .monospacedDigit()
                        .frame(width: 52, alignment: .trailing)
                }
            }

            Section("Calibration") {
                let region = appState.settings.calibrationRegion
                LabeledContent("Active Bounds") {
                    Text(
                        String(
                            format: "X: %.2f–%.2f, Y: %.2f–%.2f",
                            region.minX,
                            region.maxX,
                            region.minY,
                            region.maxY
                        )
                    )
                    .monospacedDigit()
                }
                HStack {
                    Button("Run Guided Calibration") {
                        appState.showCalibrationSheet = true
                    }
                    Spacer()
                    Button("Reset All to Defaults", role: .destructive) {
                        appState.resetSettingsToDefaults()
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 460, minHeight: 460)
    }

    private func sliderRow(
        _ title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        format: String
    ) -> some View {
        HStack {
            Text(title)
            Slider(value: value, in: range)
            Text(String(format: format, value.wrappedValue))
                .monospacedDigit()
                .frame(width: 60, alignment: .trailing)
        }
    }
}
