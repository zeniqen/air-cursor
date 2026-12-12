import AirCursorCore
import CoreMedia
import Foundation
import os
import Synchronization
import Vision

enum FrameTrackingResult: Sendable {
    case skipped
    case noHand(timestamp: TimeInterval)
    case detected(HandObservation)
}

/// Executes single-hand Vision pose detection synchronously on the capture queue.
nonisolated final class HandTrackingEngine: Sendable {
    private static let logger = Logger(subsystem: "com.aircursor.app", category: "HandTracking")

    private struct State: ~Copyable {
        var isProcessing = false
        let request: VNDetectHumanHandPoseRequest

        init() {
            let req = VNDetectHumanHandPoseRequest()
            req.maximumHandCount = 1
            self.request = req
        }
    }

    // VNDetectHumanHandPoseRequest is not Sendable; serializing through Mutex prevents concurrent access.
    private let state = Mutex(State())

    func process(sampleBuffer: CMSampleBuffer, minimumConfidence: Float) -> FrameTrackingResult {
        let acquired = state.withLock { state -> VNDetectHumanHandPoseRequest? in
            guard !state.isProcessing else { return nil }
            state.isProcessing = true
            return state.request
        }
        guard let request = acquired else { return .skipped }
        defer { state.withLock { $0.isProcessing = false } }

        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        let timestamp = pts.isValid && pts.isNumeric ? pts.seconds : ProcessInfo.processInfo.systemUptime

        let handler = VNImageRequestHandler(cmSampleBuffer: sampleBuffer, orientation: .up, options: [:])
        do {
            try handler.perform([request])
        } catch {
            Self.logger.error("Vision hand pose request failed: \(error.localizedDescription, privacy: .public)")
            return .noHand(timestamp: timestamp)
        }

        guard
            let observation = request.results?.first,
            let hand = extractObservation(from: observation, timestamp: timestamp, minimumConfidence: minimumConfidence)
        else {
            return .noHand(timestamp: timestamp)
        }

        return .detected(hand)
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
                location: NormalizedPoint(x: point.location.x, y: point.location.y),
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
