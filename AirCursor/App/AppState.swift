import AirCursorCore
import Foundation
import Observation

@Observable
final class AppState {
    var isTracking = false
    var isCalibrating = false
    var showCalibrationSheet = false
    var showOnboardingSheet = false

    var cameraStatus = "Stopped"
    var trackingStatus: TrackingStatus = .inactive
    var gestureState: GestureState = .idle
    var latestObservation: HandObservation?
    var latestSecondaryObservation: HandObservation?
    var latestCursorPoint: NormalizedPoint?
    var latestPinchRatio: Double?
    var trackingFPS: Double = 0
    var errorMessage: String?

    var settings: AppSettings {
        didSet {
            settingsManager.save(settings)
            cameraManager.updateMinimumConfidence(settings.minimumLandmarkConfidence)
        }
    }

    var handDetected: Bool {
        trackingStatus == .tracking || trackingStatus == .temporaryLoss
    }

    let permissionManager = PermissionManager()
    let cameraManager = CameraManager()
    let handTrackingEngine = HandTrackingEngine()
    let cursorController = CursorController()
    let scrollController = ScrollController()
    var calibrationManager: CalibrationManager

    private let settingsManager = SettingsManager()
    private var landmarkProcessor = LandmarkProcessor()
    private var gestureRecognizer = GestureRecognizer()
    private var trackingLossMonitor = TrackingLossMonitor()
    private var trackingTask: Task<Void, Never>?
    private var lastFrameTimestamp: TimeInterval?

    init() {
        let loaded = settingsManager.load()
        self.settings = loaded
        self.calibrationManager = CalibrationManager(region: loaded.calibrationRegion)
        permissionManager.refreshStatuses()
        if permissionManager.cameraStatus != .authorized || !permissionManager.isAccessibilityTrusted {
            showOnboardingSheet = true
        }
    }

    func toggleTracking() {
        if isTracking {
            stopTracking()
        } else {
            startTracking()
        }
    }

    func startTracking() {
        guard !isTracking else { return }
        errorMessage = nil
        permissionManager.refreshStatuses()
        cameraStatus = "Starting..."
        trackingStatus = .searching
        isTracking = true
        gestureRecognizer.reset()
        gestureState = .cursorControl
        landmarkProcessor.reset()
        scrollController.reset()
        trackingLossMonitor.reset()
        lastFrameTimestamp = nil
        trackingFPS = 0

        trackingTask = Task {
            do {
                let stream = try await cameraManager.start(
                    handTracker: handTrackingEngine,
                    minimumConfidence: settings.minimumLandmarkConfidence
                ) { [weak self] runtimeError in
                    self?.errorMessage = runtimeError
                    self?.stopTracking()
                }
                permissionManager.refreshStatuses()
                cameraStatus = "Live (Built-in FaceTime Camera)"

                for await result in stream {
                    guard !Task.isCancelled else { break }
                    handleFrameResult(result)
                }
            } catch {
                permissionManager.refreshStatuses()
                errorMessage = error.localizedDescription
                stopTracking()
            }
        }
    }

    func stopTracking() {
        trackingTask?.cancel()
        trackingTask = nil
        cameraManager.stop()
        cursorController.releaseHeldButtons()
        scrollController.reset()
        isTracking = false
        latestObservation = nil
        latestSecondaryObservation = nil
        latestCursorPoint = nil
        latestPinchRatio = nil
        trackingFPS = 0
        lastFrameTimestamp = nil
        gestureRecognizer.reset()
        landmarkProcessor.reset()
        trackingLossMonitor.reset()
        trackingStatus = .inactive
        gestureState = .idle
        cameraStatus = "Stopped"
    }

    func emergencyStop() {
        stopTracking()
        gestureState = .emergencyStop
        cameraStatus = "Emergency Stopped"
    }

    func resetSettingsToDefaults() {
        settingsManager.reset()
        settings = .default
        calibrationManager.reset()
    }

    private func handleFrameResult(_ result: FrameTrackingResult) {
        let observation: HandObservation?
        let secondaryObservation: HandObservation?
        let timestamp: TimeInterval

        switch result {
        case .skipped:
            return
        case .noHand(let ts):
            observation = nil
            secondaryObservation = nil
            timestamp = ts
        case .detected(let primary, let secondary):
            observation = primary
            secondaryObservation = secondary
            timestamp = primary.timestamp
        }

        if let prev = lastFrameTimestamp, timestamp > prev {
            let instantFPS = 1.0 / (timestamp - prev)
            trackingFPS = trackingFPS == 0 ? instantFPS : (trackingFPS * 0.8 + instantFPS * 0.2)
        }
        lastFrameTimestamp = timestamp

        let health = trackingLossMonitor.update(observation: observation, at: timestamp)
        trackingStatus = health.status
        latestObservation = health.observation
        latestSecondaryObservation = health.status == .tracking ? secondaryObservation : nil

        if let obs = health.observation {
            latestPinchRatio = gestureRecognizer.thumbIndexPinchRatio(for: obs)
        } else {
            latestPinchRatio = nil
        }

        let previousState = gestureState
        let output = gestureRecognizer.process(
            observation: health.observation,
            secondaryObservation: latestSecondaryObservation,
            trackingStatus: health.status,
            at: timestamp,
            settings: settings
        )
        gestureState = output.state

        if output.state != .scrollMode && previousState == .scrollMode {
            scrollController.reset()
        }

        // Suppress system CGEvent output while calibrating so test pinches do not click other apps.
        guard !isCalibrating else { return }

        for event in output.events {
            dispatchGestureEvent(event, at: timestamp)
        }

        if output.shouldMoveCursor, let indexTip = health.observation?.indexTip {
            if previousState == .scrollMode {
                landmarkProcessor.reset()
            }
            let cursorPoint = landmarkProcessor.processCursorPoint(
                indexTip.location,
                timestamp: timestamp,
                settings: settings
            )
            latestCursorPoint = cursorPoint
            if !cursorController.moveCursor(toNormalizedPoint: cursorPoint) {
                permissionManager.refreshStatuses()
                if !permissionManager.isAccessibilityTrusted {
                    errorMessage = "Accessibility permission was revoked. Re-enable AirCursor in System Settings > Privacy & Security > Accessibility."
                    stopTracking()
                }
            }
        } else if health.status == .lost || health.status == .inactive {
            landmarkProcessor.reset()
            scrollController.reset()
            latestCursorPoint = nil
        }
    }

    private func dispatchGestureEvent(_ event: GestureEvent, at timestamp: TimeInterval) {
        switch event {
        case .leftClick:
            cursorController.performLeftClick()
        case .doubleClick:
            cursorController.performDoubleClick()
        case .rightClick:
            cursorController.performRightClick()
        case .beginDrag:
            cursorController.beginDrag()
        case .endDrag:
            cursorController.endDrag()
        case .scroll(let deltaY):
            scrollController.scroll(
                deltaY: deltaY,
                at: timestamp,
                sensitivity: settings.scrollSensitivity
            )
        case .emergencyStop:
            emergencyStop()
        }
    }
}
