import Foundation
import Testing
@testable import AirCursorCore

@Suite("Phase 1 Core Foundation")
struct AirCursorCoreTests {
    @Test func `normalizeToTopLeft mirrors horizontally and flips vertically`() {
        let processor = LandmarkProcessor()
        let result = processor.normalizeToTopLeft(NormalizedPoint(x: 0.25, y: 0.2), mirrored: true)

        #expect(abs(result.x - 0.75) < 1e-9)
        #expect(abs(result.y - 0.8) < 1e-9)
    }

    @Test func `settings round-trip through UserDefaults`() throws {
        let suiteName = "com.aircursor.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let manager = SettingsManager(defaults: defaults)
        var settings = AppSettings.default
        settings.cursorSensitivity = 1.75
        settings.pinchThreshold = 0.28

        manager.save(settings)
        let loaded = manager.load()

        #expect(loaded == settings)
    }
}

@Suite("Phase 2 Tracking & Skeleton")
struct TrackingMonitorTests {
    @Test func `temporary loss bridges brief dropout then marks lost`() {
        var monitor = TrackingLossMonitor(graceDuration: 0.2)
        let obs = HandObservation(
            timestamp: 1.0,
            wrist: TrackedLandmark(location: NormalizedPoint(x: 0.5, y: 0.2), confidence: 0.9),
            indexTip: TrackedLandmark(location: NormalizedPoint(x: 0.5, y: 0.6), confidence: 0.9)
        )

        #expect(monitor.update(observation: nil, at: 0.5).status == .searching)

        let tracked = monitor.update(observation: obs, at: 1.0)
        #expect(tracked.status == .tracking)
        #expect(tracked.observation == obs)

        let tempLoss = monitor.update(observation: nil, at: 1.15)
        #expect(tempLoss.status == .temporaryLoss)
        #expect(tempLoss.observation == obs)

        let lost = monitor.update(observation: nil, at: 1.25)
        #expect(lost.status == .lost)
        #expect(lost.observation == nil)
    }

    @Test func `skeletonSegments connects visible joints without missing-joint crashes`() {
        let wrist = TrackedLandmark(location: NormalizedPoint(x: 0.5, y: 0.1), confidence: 0.9)
        let indexMCP = TrackedLandmark(location: NormalizedPoint(x: 0.52, y: 0.3), confidence: 0.9)
        let indexPIP = TrackedLandmark(location: NormalizedPoint(x: 0.53, y: 0.45), confidence: 0.9)
        let indexTip = TrackedLandmark(location: NormalizedPoint(x: 0.54, y: 0.6), confidence: 0.9)

        let obs = HandObservation(
            timestamp: 1.0,
            wrist: wrist,
            indexTip: indexTip,
            indexPIP: indexPIP,
            indexMCP: indexMCP
        )

        #expect(obs.visibleLandmarks.count == 4)
        #expect(obs.skeletonSegments.count == 3)
    }
}

@Suite("Phase 3 Coordinate Mapping & Smoothing")
struct CursorProcessingTests {
    @Test func `mapToCalibration maps boundaries and clamps outside region`() {
        let processor = LandmarkProcessor()
        let region = CalibrationRegion(minX: 0.2, maxX: 0.8, minY: 0.2, maxY: 0.8)

        let center = processor.mapToCalibration(NormalizedPoint(x: 0.5, y: 0.5), region: region, sensitivity: 1.0)
        #expect(abs(center.x - 0.5) < 1e-9)
        #expect(abs(center.y - 0.5) < 1e-9)

        let minEdge = processor.mapToCalibration(NormalizedPoint(x: 0.1, y: 0.2), region: region, sensitivity: 1.0)
        #expect(abs(minEdge.x - 0.0) < 1e-9)
        #expect(abs(minEdge.y - 0.0) < 1e-9)

        let highSens = processor.mapToCalibration(NormalizedPoint(x: 0.65, y: 0.5), region: region, sensitivity: 2.0)
        #expect(abs(highSens.x - 1.0) < 1e-9)
    }

    @Test func `screenPoint scales normalized top-left point to display bounds`() {
        let processor = LandmarkProcessor()
        let bounds = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let target = processor.screenPoint(from: NormalizedPoint(x: 0.5, y: 0.25), in: bounds)

        #expect(abs(target.x - 756.0) < 1e-9)
        #expect(abs(target.y - 245.5) < 1e-9)
    }

    @Test func `oneEuroFilter damps jitter and converges toward step input`() {
        var filter = OneEuroFilter(minCutoff: 1.0, beta: 0.01)
        let initial = filter.filter(0.5, timestamp: 1.0)
        #expect(abs(initial - 0.5) < 1e-9)

        // Small high-frequency jitter should stay strongly damped.
        let jittered = filter.filter(0.51, timestamp: 1.033)
        #expect(jittered > 0.5 && jittered < 0.505)

        // Repeated steady target should converge.
        var latest = jittered
        for i in 2...30 {
            latest = filter.filter(0.8, timestamp: 1.0 + Double(i) * 0.033)
        }
        #expect(latest > 0.78)
    }

    @Test func `processCursorPoint suppresses micro movement inside dead zone`() {
        var processor = LandmarkProcessor()
        var settings = AppSettings.default
        settings.calibrationRegion = CalibrationRegion(minX: 0.0, maxX: 1.0, minY: 0.0, maxY: 1.0)
        settings.deadZoneRadius = 0.02

        let first = processor.processCursorPoint(NormalizedPoint(x: 0.5, y: 0.5), timestamp: 1.0, settings: settings)
        let tinyMove = processor.processCursorPoint(NormalizedPoint(x: 0.501, y: 0.501), timestamp: 1.033, settings: settings)
        #expect(tinyMove == first)

        let largeMove = processor.processCursorPoint(NormalizedPoint(x: 0.2, y: 0.2), timestamp: 1.066, settings: settings)
        #expect(largeMove != first)
    }
}

@Suite("Phase 4 Gesture Recognition & FSM")
struct GestureRecognizerTests {
    private func landmark(_ x: Double, _ y: Double, confidence: Float = 0.95) -> TrackedLandmark {
        TrackedLandmark(location: NormalizedPoint(x: x, y: y), confidence: confidence)
    }

    private func makeHand(pose: HandPose, timestamp: TimeInterval) -> HandObservation {
        let wrist = landmark(0.50, 0.10)
        let indexMCP = landmark(0.45, 0.30)
        let middleMCP = landmark(0.50, 0.30)
        let ringMCP = landmark(0.55, 0.30)
        let littleMCP = landmark(0.60, 0.30)

        let extIndexPIP = landmark(0.45, 0.45)
        let extIndexTip = landmark(0.45, 0.60)
        let extMiddlePIP = landmark(0.50, 0.45)
        let extMiddleTip = landmark(0.50, 0.60)

        let curlMiddlePIP = landmark(0.50, 0.35)
        let curlMiddleTip = landmark(0.50, 0.25)
        let curlRingPIP = landmark(0.55, 0.35)
        let curlRingTip = landmark(0.55, 0.25)
        let curlLittlePIP = landmark(0.60, 0.35)
        let curlLittleTip = landmark(0.60, 0.25)

        let extThumbIP = landmark(0.38, 0.22)
        let extThumbTip = landmark(0.30, 0.30)

        switch pose {
        case .pointing:
            return HandObservation(
                timestamp: timestamp,
                wrist: wrist,
                thumbTip: extThumbTip,
                thumbIP: extThumbIP,
                indexTip: extIndexTip,
                indexPIP: extIndexPIP,
                indexMCP: indexMCP,
                middleTip: curlMiddleTip,
                middlePIP: curlMiddlePIP,
                middleMCP: middleMCP,
                ringTip: curlRingTip,
                ringPIP: curlRingPIP,
                ringMCP: ringMCP,
                littleTip: curlLittleTip,
                littlePIP: curlLittlePIP,
                littleMCP: littleMCP
            )
        case .leftPinch:
            return HandObservation(
                timestamp: timestamp,
                wrist: wrist,
                thumbTip: landmark(0.45, 0.58),
                thumbIP: landmark(0.41, 0.42),
                indexTip: extIndexTip,
                indexPIP: extIndexPIP,
                indexMCP: indexMCP,
                middleTip: curlMiddleTip,
                middlePIP: curlMiddlePIP,
                middleMCP: middleMCP,
                ringTip: curlRingTip,
                ringPIP: curlRingPIP,
                ringMCP: ringMCP,
                littleTip: curlLittleTip,
                littlePIP: curlLittlePIP,
                littleMCP: littleMCP
            )
        case .rightPinch:
            return HandObservation(
                timestamp: timestamp,
                wrist: wrist,
                thumbTip: landmark(0.50, 0.58),
                thumbIP: landmark(0.44, 0.42),
                indexTip: landmark(0.38, 0.62),
                indexPIP: extIndexPIP,
                indexMCP: indexMCP,
                middleTip: extMiddleTip,
                middlePIP: extMiddlePIP,
                middleMCP: middleMCP,
                ringTip: curlRingTip,
                ringPIP: curlRingPIP,
                ringMCP: ringMCP,
                littleTip: curlLittleTip,
                littlePIP: curlLittlePIP,
                littleMCP: littleMCP
            )
        case .twoFingerScroll:
            return HandObservation(
                timestamp: timestamp,
                wrist: wrist,
                thumbTip: landmark(0.43, 0.24),
                thumbIP: landmark(0.44, 0.22),
                indexTip: extIndexTip,
                indexPIP: extIndexPIP,
                indexMCP: indexMCP,
                middleTip: extMiddleTip,
                middlePIP: extMiddlePIP,
                middleMCP: middleMCP,
                ringTip: curlRingTip,
                ringPIP: curlRingPIP,
                ringMCP: ringMCP,
                littleTip: curlLittleTip,
                littlePIP: curlLittlePIP,
                littleMCP: littleMCP
            )
        }
    }

    private func makeOpenPalmHand(wristX: Double = 0.50, timestamp: TimeInterval) -> HandObservation {
        let dx = wristX - 0.50
        return HandObservation(
            timestamp: timestamp,
            wrist: landmark(0.50 + dx, 0.10),
            thumbTip: landmark(0.30 + dx, 0.30),
            thumbIP: landmark(0.38 + dx, 0.22),
            indexTip: landmark(0.45 + dx, 0.60),
            indexPIP: landmark(0.45 + dx, 0.45),
            indexMCP: landmark(0.45 + dx, 0.30),
            middleTip: landmark(0.50 + dx, 0.60),
            middlePIP: landmark(0.50 + dx, 0.45),
            middleMCP: landmark(0.50 + dx, 0.30),
            ringTip: landmark(0.55 + dx, 0.60),
            ringPIP: landmark(0.55 + dx, 0.45),
            ringMCP: landmark(0.55 + dx, 0.30),
            littleTip: landmark(0.60 + dx, 0.60),
            littlePIP: landmark(0.60 + dx, 0.45),
            littleMCP: landmark(0.60 + dx, 0.30)
        )
    }

    @Test func `pinch ratio is scale normalized by palm size`() throws {
        let recognizer = GestureRecognizer()
        let pinchObs = makeHand(pose: .leftPinch, timestamp: 1.0)
        let ratio = try #require(recognizer.thumbIndexPinchRatio(for: pinchObs))
        #expect(abs(ratio - 0.1) < 1e-6)
    }

    @Test func `short pinch emits leftClick and rejects sub-threshold spike`() {
        var recognizer = GestureRecognizer()
        let settings = AppSettings.default

        _ = recognizer.process(observation: makeHand(pose: .pointing, timestamp: 1.00), trackingStatus: .tracking, at: 1.00, settings: settings)

        // 1-frame accidental spike (< 30 ms) should be ignored.
        _ = recognizer.process(observation: makeHand(pose: .leftPinch, timestamp: 1.05), trackingStatus: .tracking, at: 1.05, settings: settings)
        let spikeRelease = recognizer.process(observation: makeHand(pose: .pointing, timestamp: 1.06), trackingStatus: .tracking, at: 1.06, settings: settings)
        #expect(spikeRelease.events.isEmpty)

        // Valid short pinch (80 ms) emits leftClick on release.
        let pending = recognizer.process(observation: makeHand(pose: .leftPinch, timestamp: 1.20), trackingStatus: .tracking, at: 1.20, settings: settings)
        #expect(pending.state == .pinchPending)
        #expect(!pending.shouldMoveCursor)

        let click = recognizer.process(observation: makeHand(pose: .pointing, timestamp: 1.28), trackingStatus: .tracking, at: 1.28, settings: settings)
        #expect(click.state == .cursorControl)
        #expect(click.events == [.leftClick])
    }

    @Test func `double click fires on second short pinch without triple click`() {
        var recognizer = GestureRecognizer()
        let settings = AppSettings.default

        _ = recognizer.process(observation: makeHand(pose: .leftPinch, timestamp: 1.00), trackingStatus: .tracking, at: 1.00, settings: settings)
        let first = recognizer.process(observation: makeHand(pose: .pointing, timestamp: 1.06), trackingStatus: .tracking, at: 1.06, settings: settings)
        #expect(first.events == [.leftClick])

        _ = recognizer.process(observation: makeHand(pose: .leftPinch, timestamp: 1.20), trackingStatus: .tracking, at: 1.20, settings: settings)
        let second = recognizer.process(observation: makeHand(pose: .pointing, timestamp: 1.26), trackingStatus: .tracking, at: 1.26, settings: settings)
        #expect(second.events == [.doubleClick])

        // Third short pinch starts a fresh single click rather than triple click.
        _ = recognizer.process(observation: makeHand(pose: .leftPinch, timestamp: 1.38), trackingStatus: .tracking, at: 1.38, settings: settings)
        let third = recognizer.process(observation: makeHand(pose: .pointing, timestamp: 1.44), trackingStatus: .tracking, at: 1.44, settings: settings)
        #expect(third.events == [.leftClick])
    }

    @Test func `sustained pinch transitions to dragging and releases on unpinch or tracking loss`() {
        var recognizer = GestureRecognizer()
        let settings = AppSettings.default

        _ = recognizer.process(observation: makeHand(pose: .leftPinch, timestamp: 1.00), trackingStatus: .tracking, at: 1.00, settings: settings)
        let dragging = recognizer.process(observation: makeHand(pose: .leftPinch, timestamp: 1.35), trackingStatus: .tracking, at: 1.35, settings: settings)
        #expect(dragging.state == .dragging)
        #expect(dragging.shouldMoveCursor)
        #expect(dragging.events == [.beginDrag])

        // Temporary loss must preserve drag without dropping prematurely.
        let tempLoss = recognizer.process(observation: nil, trackingStatus: .temporaryLoss, at: 1.30, settings: settings)
        #expect(tempLoss.state == .dragging)
        #expect(tempLoss.events.isEmpty)

        // Full tracking loss must release held mouse button immediately.
        let lost = recognizer.process(observation: nil, trackingStatus: .lost, at: 1.50, settings: settings)
        #expect(lost.state == .trackingLost)
        #expect(lost.events == [.endDrag])
    }

    @Test func `right click fires once while held and respects disabled mapping`() {
        var recognizer = GestureRecognizer()
        var settings = AppSettings.default

        _ = recognizer.process(observation: makeHand(pose: .rightPinch, timestamp: 1.00), trackingStatus: .tracking, at: 1.00, settings: settings)
        let fired = recognizer.process(observation: makeHand(pose: .rightPinch, timestamp: 1.07), trackingStatus: .tracking, at: 1.07, settings: settings)
        #expect(fired.events == [.rightClick])

        let held = recognizer.process(observation: makeHand(pose: .rightPinch, timestamp: 1.50), trackingStatus: .tracking, at: 1.50, settings: settings)
        #expect(held.events.isEmpty)

        settings.rightClickMapping = .disabled
        _ = recognizer.process(observation: makeHand(pose: .pointing, timestamp: 1.60), trackingStatus: .tracking, at: 1.60, settings: settings)
        let disabledOut = recognizer.process(observation: makeHand(pose: .rightPinch, timestamp: 1.70), trackingStatus: .tracking, at: 1.70, settings: settings)
        #expect(disabledOut.events.isEmpty)
    }

    @Test func `single open palm does not pause and both open palms trigger emergency stop`() {
        var recognizer = GestureRecognizer()
        let settings = AppSettings.default

        let palm1 = makeOpenPalmHand(wristX: 0.25, timestamp: 1.00)
        let singlePalmOut = recognizer.process(observation: palm1, trackingStatus: .tracking, at: 1.00, settings: settings)
        #expect(singlePalmOut.state == .cursorControl)
        #expect(singlePalmOut.shouldMoveCursor)

        let singlePalmHeld = recognizer.process(observation: makeOpenPalmHand(wristX: 0.25, timestamp: 1.40), trackingStatus: .tracking, at: 1.40, settings: settings)
        #expect(singlePalmHeld.state == .cursorControl)
        #expect(singlePalmHeld.shouldMoveCursor)

        // Start a drag, then show both open palms to verify endDrag + emergencyStop.
        _ = recognizer.process(observation: makeHand(pose: .leftPinch, timestamp: 2.00), trackingStatus: .tracking, at: 2.00, settings: settings)
        let dragging = recognizer.process(observation: makeHand(pose: .leftPinch, timestamp: 2.35), trackingStatus: .tracking, at: 2.35, settings: settings)
        #expect(dragging.state == .dragging)

        let leftPalmStart = makeOpenPalmHand(wristX: 0.25, timestamp: 2.40)
        let rightPalmStart = makeOpenPalmHand(wristX: 0.75, timestamp: 2.40)
        let pendingStop = recognizer.process(
            observation: leftPalmStart,
            secondaryObservation: rightPalmStart,
            trackingStatus: .tracking,
            at: 2.40,
            settings: settings
        )
        #expect(pendingStop.state == .dragging)
        #expect(pendingStop.events.isEmpty)

        let stopped = recognizer.process(
            observation: makeOpenPalmHand(wristX: 0.25, timestamp: 2.70),
            secondaryObservation: makeOpenPalmHand(wristX: 0.75, timestamp: 2.70),
            trackingStatus: .tracking,
            at: 2.70,
            settings: settings
        )
        #expect(stopped.state == .emergencyStop)
        #expect(stopped.events == [.endDrag, .emergencyStop])

        // Remains locked until explicit reset.
        let locked = recognizer.process(observation: makeHand(pose: .pointing, timestamp: 2.90), trackingStatus: .tracking, at: 2.90, settings: settings)
        #expect(locked.state == .emergencyStop)
        #expect(!locked.shouldMoveCursor)
    }

    @Test func `near-pinch fingers without touching do not trigger pinch or drag`() {
        var recognizer = GestureRecognizer()
        let settings = AppSettings.default

        // palmScale = 0.20; distance(thumbTip, indexTip) = 0.07 -> ratio = 0.35 (close, not touching).
        let nearPinch = HandObservation(
            timestamp: 1.00,
            wrist: landmark(0.50, 0.10),
            thumbTip: landmark(0.45, 0.53),
            thumbIP: landmark(0.41, 0.40),
            indexTip: landmark(0.45, 0.60),
            indexPIP: landmark(0.45, 0.45),
            indexMCP: landmark(0.45, 0.30),
            middleMCP: landmark(0.50, 0.30)
        )
        let first = recognizer.process(observation: nearPinch, trackingStatus: .tracking, at: 1.00, settings: settings)
        let held = recognizer.process(observation: nearPinch, trackingStatus: .tracking, at: 1.50, settings: settings)
        #expect(first.state == .cursorControl)
        #expect(held.state == .cursorControl)
        #expect(held.events.isEmpty)
        #expect(held.shouldMoveCursor)
    }

    @Test func `two finger scroll freezes cursor and emits vertical deltas`() {
        var recognizer = GestureRecognizer()
        let settings = AppSettings.default

        _ = recognizer.process(observation: makeHand(pose: .twoFingerScroll, timestamp: 1.00), trackingStatus: .tracking, at: 1.00, settings: settings)
        let entered = recognizer.process(observation: makeHand(pose: .twoFingerScroll, timestamp: 1.12), trackingStatus: .tracking, at: 1.12, settings: settings)
        #expect(entered.state == .scrollMode)
        #expect(!entered.shouldMoveCursor)

        let movedHand = HandObservation(
            timestamp: 1.15,
            wrist: landmark(0.50, 0.15),
            thumbTip: landmark(0.43, 0.29),
            thumbIP: landmark(0.44, 0.27),
            indexTip: landmark(0.45, 0.65),
            indexPIP: landmark(0.45, 0.50),
            indexMCP: landmark(0.45, 0.35),
            middleTip: landmark(0.50, 0.65),
            middlePIP: landmark(0.50, 0.50),
            middleMCP: landmark(0.50, 0.35),
            ringTip: landmark(0.55, 0.30),
            ringPIP: landmark(0.55, 0.40),
            ringMCP: landmark(0.55, 0.35),
            littleTip: landmark(0.60, 0.30),
            littlePIP: landmark(0.60, 0.40),
            littleMCP: landmark(0.60, 0.35)
        )
        let scrolled = recognizer.process(observation: movedHand, trackingStatus: .tracking, at: 1.15, settings: settings)
        #expect(scrolled.state == .scrollMode)
        #expect(!scrolled.shouldMoveCursor)
        #expect(scrolled.events.count == 1)
        if case let .scroll(deltaY) = scrolled.events.first {
            #expect(abs(deltaY - 0.05) < 1e-9)
        } else {
            Issue.record("Expected scroll event, got \(scrolled.events)")
        }

        // Exiting back to pointing after dwell restores cursor control.
        _ = recognizer.process(observation: makeHand(pose: .pointing, timestamp: 1.20), trackingStatus: .tracking, at: 1.20, settings: settings)
        let exited = recognizer.process(observation: makeHand(pose: .pointing, timestamp: 1.32), trackingStatus: .tracking, at: 1.32, settings: settings)
        #expect(exited.state == .cursorControl)
        #expect(exited.shouldMoveCursor)
    }
}

@Suite("Phase 5 Scroll Processing")
struct ScrollProcessorTests {
    @Test func `scrollProcessor suppresses dead zone and scales by sensitivity`() {
        var processor = ScrollProcessor(basePixelsPerUnit: 1000, deadZone: 0.002, maxPixelsPerFrame: 120)

        let jitter = processor.process(deltaY: 0.001, at: 1.00, sensitivity: 1.0)
        #expect(jitter == 0)

        let slow = processor.process(deltaY: 0.01, at: 1.033, sensitivity: 1.0)
        let fast = processor.process(deltaY: 0.01, at: 1.066, sensitivity: 2.0)
        #expect(slow > 0)
        #expect(fast > slow)

        let clamped = processor.process(deltaY: 0.5, at: 1.10, sensitivity: 3.0)
        #expect(clamped <= 120)
    }

    @Test func `scrollProcessor accumulates subpixel motion across slow frames`() {
        var processor = ScrollProcessor(basePixelsPerUnit: 100, deadZone: 0.0, maxPixelsPerFrame: 120)
        var total = 0
        for i in 0..<10 {
            total += processor.process(deltaY: 0.006, at: 1.0 + Double(i) * 0.033, sensitivity: 1.0)
        }
        #expect(total > 0)
    }
}

@Suite("Phase 6 Calibration")
struct CalibrationManagerTests {
    @Test func `boundary capture mirrors coordinates and enforces minimum span`() {
        var calibration = CalibrationManager()
        calibration.beginBoundaryCapture()
        calibration.recordBoundarySample(rawIndexTip: NormalizedPoint(x: 0.8, y: 0.8))
        calibration.recordBoundarySample(rawIndexTip: NormalizedPoint(x: 0.2, y: 0.3))
        let region = calibration.finalizeBoundaryCapture()

        #expect(abs(region.minX - 0.2) < 1e-9)
        #expect(abs(region.maxX - 0.8) < 1e-9)
        #expect(abs(region.minY - 0.2) < 1e-9)
        #expect(abs(region.maxY - 0.7) < 1e-9)

        // Tiny single-point sample expands to >= 0.15 span.
        calibration.beginBoundaryCapture()
        calibration.recordBoundarySample(rawIndexTip: NormalizedPoint(x: 0.5, y: 0.5))
        let tiny = calibration.finalizeBoundaryCapture()
        #expect((tiny.maxX - tiny.minX) >= 0.149)
        #expect((tiny.maxY - tiny.minY) >= 0.149)
    }

    @Test func `pinch capture computes bounded threshold above closed pinch`() {
        var calibration = CalibrationManager()
        calibration.beginPinchCapture()
        calibration.recordPinchRatio(0.20)
        calibration.recordPinchRatio(0.35)

        let recommended = calibration.recommendedPinchThreshold()
        #expect(abs(recommended - 0.27) < 1e-9)
    }
}

@Suite("Phase 7 Edge Cases & Extended Session")
struct EdgeCaseTests {
    @Test func `stop tracking or inactive status during drag releases held button`() {
        var recognizer = GestureRecognizer()
        let settings = AppSettings.default

        let wrist = TrackedLandmark(location: NormalizedPoint(x: 0.50, y: 0.10), confidence: 0.9)
        let indexMCP = TrackedLandmark(location: NormalizedPoint(x: 0.45, y: 0.30), confidence: 0.9)
        let middleMCP = TrackedLandmark(location: NormalizedPoint(x: 0.50, y: 0.30), confidence: 0.9)
        let pinch = HandObservation(
            timestamp: 1.0,
            wrist: wrist,
            thumbTip: TrackedLandmark(location: NormalizedPoint(x: 0.45, y: 0.58), confidence: 0.9),
            thumbIP: TrackedLandmark(location: NormalizedPoint(x: 0.41, y: 0.42), confidence: 0.9),
            indexTip: TrackedLandmark(location: NormalizedPoint(x: 0.45, y: 0.60), confidence: 0.9),
            indexPIP: TrackedLandmark(location: NormalizedPoint(x: 0.45, y: 0.45), confidence: 0.9),
            indexMCP: indexMCP,
            middleMCP: middleMCP
        )

        _ = recognizer.process(observation: pinch, trackingStatus: .tracking, at: 1.00, settings: settings)
        let dragStart = recognizer.process(observation: pinch, trackingStatus: .tracking, at: 1.35, settings: settings)
        #expect(dragStart.events == [.beginDrag])

        let stopped = recognizer.process(observation: nil, trackingStatus: .inactive, at: 1.30, settings: settings)
        #expect(stopped.state == .idle)
        #expect(stopped.events == [.endDrag])
    }

    @Test func `sparse poor-lighting landmarks do not trigger false gestures or crash`() {
        var recognizer = GestureRecognizer()
        let settings = AppSettings.default

        let sparse = HandObservation(
            timestamp: 1.0,
            wrist: TrackedLandmark(location: NormalizedPoint(x: 0.5, y: 0.1), confidence: 0.4),
            indexTip: TrackedLandmark(location: NormalizedPoint(x: 0.5, y: 0.6), confidence: 0.4)
        )
        let out = recognizer.process(observation: sparse, trackingStatus: .tracking, at: 1.0, settings: settings)
        #expect(out.state == .cursorControl)
        #expect(out.events.isEmpty)
    }

    @Test func `boundary coordinates outside unit square clamp safely`() {
        var processor = LandmarkProcessor()
        let out = processor.processCursorPoint(
            NormalizedPoint(x: -0.4, y: 1.4),
            timestamp: 1.0,
            settings: AppSettings.default
        )
        #expect(out.x >= 0.0 && out.x <= 1.0)
        #expect(out.y >= 0.0 && out.y <= 1.0)
    }

    @Test func `extended 3000-frame pipeline remains bounded and finite`() {
        var processor = LandmarkProcessor()
        var recognizer = GestureRecognizer()
        var scroller = ScrollProcessor()
        let settings = AppSettings.default

        let wrist = TrackedLandmark(location: NormalizedPoint(x: 0.5, y: 0.1), confidence: 0.95)
        let indexMCP = TrackedLandmark(location: NormalizedPoint(x: 0.45, y: 0.3), confidence: 0.95)
        let middleMCP = TrackedLandmark(location: NormalizedPoint(x: 0.5, y: 0.3), confidence: 0.95)

        for frame in 0..<3000 {
            let t = 1.0 + Double(frame) / 30.0
            let x = 0.5 + 0.2 * sin(t)
            let y = 0.5 + 0.2 * cos(t)
            let obs = HandObservation(
                timestamp: t,
                wrist: wrist,
                thumbTip: TrackedLandmark(location: NormalizedPoint(x: 0.3, y: 0.3), confidence: 0.95),
                thumbIP: TrackedLandmark(location: NormalizedPoint(x: 0.38, y: 0.22), confidence: 0.95),
                indexTip: TrackedLandmark(location: NormalizedPoint(x: x, y: y), confidence: 0.95),
                indexPIP: TrackedLandmark(location: NormalizedPoint(x: x, y: y - 0.15), confidence: 0.95),
                indexMCP: indexMCP,
                middleMCP: middleMCP
            )
            let out = recognizer.process(observation: obs, trackingStatus: .tracking, at: t, settings: settings)
            if out.shouldMoveCursor {
                let pt = processor.processCursorPoint(obs.indexTip!.location, timestamp: t, settings: settings)
                #expect(pt.x.isFinite && pt.y.isFinite)
            }
            _ = scroller.process(deltaY: 0.002, at: t, sensitivity: 1.0)
        }
    }
}
