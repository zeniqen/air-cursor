import AirCursorCore
import SwiftUI

struct CalibrationView: View {
    enum Step: Int, CaseIterable {
        case detectHand = 1
        case recordBounds = 2
        case sensitivity = 3
        case testPinch = 4
        case testScroll = 5
        case save = 6

        var title: String {
            switch self {
            case .detectHand: "1. Detect Your Hand"
            case .recordBounds: "2. Movement Boundaries"
            case .sensitivity: "3. Cursor Sensitivity"
            case .testPinch: "4. Test Pinch Detection"
            case .testScroll: "5. Test Scrolling"
            case .save: "6. Review & Save"
            }
        }

        var instructions: String {
            switch self {
            case .detectHand:
                "Hold one hand in front of the FaceTime camera until tracking turns active."
            case .recordBounds:
                "Move your index fingertip around the comfortable area you want to map to your screen."
            case .sensitivity:
                "Adjust how quickly cursor movement scales inside your calibrated region."
            case .testPinch:
                "Pinch thumb and index finger together to verify detection and optionally tune threshold."
            case .testScroll:
                "Extend index and middle fingers together and move vertically to verify scroll mode."
            case .save:
                "Save your calibrated region and thresholds, or cancel to keep previous settings."
            }
        }
    }

    @Bindable var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var currentStep: Step = .detectHand
    @State private var originalSettings: AppSettings = .default
    @State private var isRecordingBounds = false
    @State private var pinchDetectedInStep = false
    @State private var scrollDetectedInStep = false
    @State private var wasTrackingBeforeCalibration = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Guided Calibration")
                    .font(.title2.bold())
                Spacer()
                Text("Step \(currentStep.rawValue) of \(Step.allCases.count)")
                    .foregroundStyle(.secondary)
            }

            ProgressView(value: Double(currentStep.rawValue), total: Double(Step.allCases.count))

            VStack(alignment: .leading, spacing: 6) {
                Text(currentStep.title)
                    .font(.headline)
                Text(currentStep.instructions)
                    .foregroundStyle(.secondary)
            }

            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(.black.opacity(0.85))
                if appState.isTracking {
                    CameraPreviewView(session: appState.cameraManager.session)
                    HandLandmarkOverlayView(
                        observation: appState.latestObservation,
                        trackingStatus: appState.trackingStatus,
                        calibrationRegion: displayedRegion
                    )
                } else {
                    Text("Starting camera...")
                        .foregroundStyle(.secondary)
                }
            }
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 10))

            stepControls

            HStack {
                Button("Cancel") {
                    cancelAndDismiss()
                }
                Spacer()
                if currentStep != .detectHand {
                    Button("Back") {
                        moveStep(by: -1)
                    }
                }
                if currentStep == .save {
                    Button("Save Calibration") {
                        saveAndDismiss()
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Button("Next") {
                        moveStep(by: 1)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!canAdvance)
                }
            }
        }
        .padding(20)
        .frame(width: 640)
        .onAppear {
            originalSettings = appState.settings
            wasTrackingBeforeCalibration = appState.isTracking
            appState.isCalibrating = true
            appState.calibrationManager = CalibrationManager(region: appState.settings.calibrationRegion)
            if !appState.isTracking {
                appState.startTracking()
            }
        }
        .onDisappear {
            appState.isCalibrating = false
            if !wasTrackingBeforeCalibration && appState.isTracking {
                appState.stopTracking()
            }
        }
        .onChange(of: appState.latestObservation) { _, observation in
            handleObservation(observation)
        }
        .onChange(of: appState.gestureState) { _, state in
            if currentStep == .testScroll && state == .scrollMode {
                scrollDetectedInStep = true
            }
            if currentStep == .testPinch && (state == .pinchPending || state == .dragging) {
                pinchDetectedInStep = true
            }
        }
    }

    @ViewBuilder
    private var stepControls: some View {
        switch currentStep {
        case .detectHand:
            Label(
                appState.handDetected ? "Hand detected (\(appState.latestObservation?.visibleLandmarks.count ?? 0) landmarks)" : "Waiting for hand...",
                systemImage: appState.handDetected ? "checkmark.circle.fill" : "hand.raised"
            )
            .foregroundStyle(appState.handDetected ? .green : .secondary)

        case .recordBounds:
            HStack {
                Button(isRecordingBounds ? "Finish Recording Bounds" : "Start Recording Bounds") {
                    if isRecordingBounds {
                        isRecordingBounds = false
                        let finalized = appState.calibrationManager.finalizeBoundaryCapture()
                        appState.settings.calibrationRegion = finalized
                    } else {
                        appState.calibrationManager.beginBoundaryCapture()
                        isRecordingBounds = true
                    }
                }
                .buttonStyle(.bordered)

                Spacer()
                if let bounds = appState.calibrationManager.sampledBounds {
                    Text(String(format: "X: %.2f–%.2f  Y: %.2f–%.2f", bounds.minX, bounds.maxX, bounds.minY, bounds.maxY))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

        case .sensitivity:
            HStack {
                Text("Cursor Sensitivity")
                Slider(value: $appState.settings.cursorSensitivity, in: 0.4...2.5)
                Text(String(format: "%.2fx", appState.settings.cursorSensitivity))
                    .monospacedDigit()
                    .frame(width: 56, alignment: .trailing)
            }

        case .testPinch:
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label(
                        pinchDetectedInStep ? "Pinch detected" : "Pinch thumb and index finger",
                        systemImage: pinchDetectedInStep ? "checkmark.circle.fill" : "hand.pinch"
                    )
                    .foregroundStyle(pinchDetectedInStep ? .green : .secondary)
                    Spacer()
                    if let ratio = appState.latestPinchRatio {
                        Text(String(format: "Ratio: %.2f (Threshold: %.2f)", ratio, appState.settings.pinchThreshold))
                            .monospacedDigit()
                    }
                }
                HStack {
                    Slider(value: $appState.settings.pinchThreshold, in: 0.18...0.55)
                    Button("Auto-Tune") {
                        appState.settings.pinchThreshold = appState.calibrationManager.recommendedPinchThreshold(
                            fallback: appState.settings.pinchThreshold
                        )
                    }
                }
            }

        case .testScroll:
            VStack(alignment: .leading, spacing: 8) {
                Label(
                    scrollDetectedInStep ? "Scroll mode active" : "Extend index + middle fingers together",
                    systemImage: scrollDetectedInStep ? "checkmark.circle.fill" : "arrow.up.and.down"
                )
                .foregroundStyle(scrollDetectedInStep ? .green : .secondary)
                HStack {
                    Text("Scroll Sensitivity")
                    Slider(value: $appState.settings.scrollSensitivity, in: 0.4...3.0)
                    Text(String(format: "%.2fx", appState.settings.scrollSensitivity))
                        .monospacedDigit()
                        .frame(width: 56, alignment: .trailing)
                }
            }

        case .save:
            let region = appState.settings.calibrationRegion
            VStack(alignment: .leading, spacing: 4) {
                Text(String(format: "Active Region: X %.2f–%.2f, Y %.2f–%.2f", region.minX, region.maxX, region.minY, region.maxY))
                Text(String(format: "Sensitivity: Cursor %.2fx, Scroll %.2fx", appState.settings.cursorSensitivity, appState.settings.scrollSensitivity))
                Text(String(format: "Pinch Threshold: %.2f", appState.settings.pinchThreshold))
            }
            .font(.callout)
            .monospacedDigit()
        }
    }

    private var displayedRegion: CalibrationRegion {
        if isRecordingBounds, let sampled = appState.calibrationManager.sampledBounds {
            return sampled
        }
        return appState.settings.calibrationRegion
    }

    private var canAdvance: Bool {
        switch currentStep {
        case .detectHand:
            appState.handDetected
        case .recordBounds:
            !isRecordingBounds
        default:
            true
        }
    }

    private func handleObservation(_ observation: HandObservation?) {
        guard let observation else { return }
        if currentStep == .recordBounds && isRecordingBounds, let tip = observation.indexTip {
            appState.calibrationManager.recordBoundarySample(rawIndexTip: tip.location)
        }
        if currentStep == .testPinch, let ratio = appState.latestPinchRatio {
            appState.calibrationManager.recordPinchRatio(ratio)
            if ratio <= appState.settings.pinchThreshold {
                pinchDetectedInStep = true
            }
        }
    }

    private func moveStep(by delta: Int) {
        guard let next = Step(rawValue: currentStep.rawValue + delta) else { return }
        if next == .testPinch {
            appState.calibrationManager.beginPinchCapture()
        }
        currentStep = next
    }

    private func saveAndDismiss() {
        appState.isCalibrating = false
        dismiss()
    }

    private func cancelAndDismiss() {
        appState.settings = originalSettings
        appState.isCalibrating = false
        dismiss()
    }
}
