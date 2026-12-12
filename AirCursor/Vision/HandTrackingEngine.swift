import AirCursorCore
import CoreMedia
import Foundation
import os
import Synchronization
import Vision

enum FrameTrackingResult: Sendable {
    case skipped
    case noHand(timestamp: TimeInterval)
    case detected(primary: HandObservation, secondary: HandObservation?)
}

/// Executes Vision hand-pose detection (up to two hands) synchronously on the capture queue.
nonisolated final class HandTrackingEngine: Sendable {
    private static let logger = Logger(subsystem: "com.aircursor.app", category: "HandTracking")

    private struct State: ~Copyable {
        var isProcessing = false
        var lastPrimaryWrist: AirCursorCore.NormalizedPoint?
        let request: VNDetectHumanHandPoseRequest

        init() {
            let req = VNDetectHumanHandPoseRequest()
            req.maximumHandCount = 2
            self.request = req
        }
    }

    // VNDetectHumanHandPoseRequest is not Sendable; serializing through Mutex prevents concurrent access.
    private let state = Mutex(State())

    func process(sampleBuffer: CMSampleBuffer, minimumConfidence: Float) -> FrameTrackingResult {
        let acquired = state.withLock { state -> (VNDetectHumanHandPoseRequest, AirCursorCore.NormalizedPoint?)? in
            guard !state.isProcessing else { return nil }
            state.isProcessing = true
            return (state.request, state.lastPrimaryWrist)
        }
        guard let (request, lastWrist) = acquired else { return .skipped }
        defer { state.withLock { $0.isProcessing = false } }

        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        let timestamp = pts.isValid && pts.isNumeric ? pts.seconds : ProcessInfo.processInfo.systemUptime

        let handler = VNImageRequestHandler(cmSampleBuffer: sampleBuffer, orientation: .up, options: [:])
        do {
            try handler.perform([request])
        } catch {
            Self.logger.error("Vision hand pose request failed: \(error.localizedDescription, privacy: .public)")
            state.withLock { $0.lastPrimaryWrist = nil }
            return .noHand(timestamp: timestamp)
        }

        let hands = (request.results ?? []).compactMap {
            extractObservation(from: $0, timestamp: timestamp, minimumConfidence: minimumConfidence)
        }

        guard let (primary, secondary) = selectPrimaryAndSecondary(from: hands, lastPrimaryWrist: lastWrist) else {
            state.withLock { $0.lastPrimaryWrist = nil }
            return .noHand(timestamp: timestamp)
        }

        state.withLock { $0.lastPrimaryWrist = primary.wrist?.location }
        return .detected(primary: primary, secondary: secondary)
    }

    private func selectPrimaryAndSecondary(
        from hands: [HandObservation],
        lastPrimaryWrist: AirCursorCore.NormalizedPoint?
    ) -> (HandObservation, HandObservation?)? {
        guard !hands.isEmpty else { return nil }
        if hands.count == 1 {
            return (hands[0], nil)
        }

        let first = hands[0]
        let second = hands[1]

        // Discard duplicate overlapping detections on the same hand.
        if let w1 = first.wrist?.location, let w2 = second.wrist?.location,
           hypot(w1.x - w2.x, w1.y - w2.y) < 0.10 {
            let preferred = first.visibleLandmarks.count >= second.visibleLandmarks.count ? first : second
            return (preferred, nil)
        }

        if let lastWrist = lastPrimaryWrist,
           let w1 = first.wrist?.location,
           let w2 = second.wrist?.location {
            let d1 = hypot(w1.x - lastWrist.x, w1.y - lastWrist.y)
            let d2 = hypot(w2.x - lastWrist.x, w2.y - lastWrist.y)
            return d1 <= d2 ? (first, second) : (second, first)
        }

        return first.visibleLandmarks.count >= second.visibleLandmarks.count
            ? (first, second)
            : (second, first)
    }

    private func extractObservation(
        from observation: VNHumanHandPoseObservation,
        timestamp: TimeInterval,
        minimumConfidence: Float
    ) -> HandObservation? {
        guard let points = try? observation.recognizedPoints(.all) else {
            return nil
        }

        func landmark(_ joint: VNHumanHandPoseObservation.JointName) -> TrackedLandmark? {
            guard let point = points[joint], point.confidence >= minimumConfidence else {
                return nil
            }
            return TrackedLandmark(
                location: AirCursorCore.NormalizedPoint(x: point.location.x, y: point.location.y),
                confidence: point.confidence
            )
        }

        let hand = HandObservation(
            timestamp: timestamp,
            wrist: landmark(.wrist),
            thumbTip: landmark(.thumbTip),
            thumbIP: landmark(.thumbIP),
            indexTip: landmark(.indexTip),
            indexPIP: landmark(.indexPIP),
            indexMCP: landmark(.indexMCP),
            middleTip: landmark(.middleTip),
            middlePIP: landmark(.middlePIP),
            middleMCP: landmark(.middleMCP),
            ringTip: landmark(.ringTip),
            ringPIP: landmark(.ringPIP),
            ringMCP: landmark(.ringMCP),
            littleTip: landmark(.littleTip),
            littlePIP: landmark(.littlePIP),
            littleMCP: landmark(.littleMCP)
        )

        return hand.visibleLandmarks.isEmpty ? nil : hand
    }
}
