import CoreGraphics
import Foundation

/// A normalized 2D point in [0, 1] coordinate space.
public struct NormalizedPoint: Sendable, Equatable, Codable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public var cgPoint: CGPoint {
        CGPoint(x: x, y: y)
    }
}

/// A tracked landmark with its Vision confidence score.
public struct TrackedLandmark: Sendable, Equatable {
    public let location: NormalizedPoint
    public let confidence: Float

    public init(location: NormalizedPoint, confidence: Float) {
        self.location = location
        self.confidence = confidence
    }
}

/// Snapshot of single-hand landmarks extracted from one camera frame.
public struct HandObservation: Sendable, Equatable {
    public let timestamp: TimeInterval
    public let wrist: TrackedLandmark?
    public let thumbTip: TrackedLandmark?
    public let thumbIP: TrackedLandmark?
    public let indexTip: TrackedLandmark?
    public let indexPIP: TrackedLandmark?
    public let indexMCP: TrackedLandmark?
    public let middleTip: TrackedLandmark?
    public let middlePIP: TrackedLandmark?
    public let middleMCP: TrackedLandmark?
    public let ringTip: TrackedLandmark?
    public let ringPIP: TrackedLandmark?
    public let ringMCP: TrackedLandmark?
    public let littleTip: TrackedLandmark?
    public let littlePIP: TrackedLandmark?
    public let littleMCP: TrackedLandmark?

    public init(
        timestamp: TimeInterval,
        wrist: TrackedLandmark? = nil,
        thumbTip: TrackedLandmark? = nil,
        thumbIP: TrackedLandmark? = nil,
        indexTip: TrackedLandmark? = nil,
        indexPIP: TrackedLandmark? = nil,
        indexMCP: TrackedLandmark? = nil,
        middleTip: TrackedLandmark? = nil,
        middlePIP: TrackedLandmark? = nil,
        middleMCP: TrackedLandmark? = nil,
        ringTip: TrackedLandmark? = nil,
        ringPIP: TrackedLandmark? = nil,
        ringMCP: TrackedLandmark? = nil,
        littleTip: TrackedLandmark? = nil,
        littlePIP: TrackedLandmark? = nil,
        littleMCP: TrackedLandmark? = nil
    ) {
        self.timestamp = timestamp
        self.wrist = wrist
        self.thumbTip = thumbTip
        self.thumbIP = thumbIP
        self.indexTip = indexTip
        self.indexPIP = indexPIP
        self.indexMCP = indexMCP
        self.middleTip = middleTip
        self.middlePIP = middlePIP
        self.middleMCP = middleMCP
        self.ringTip = ringTip
        self.ringPIP = ringPIP
        self.ringMCP = ringMCP
        self.littleTip = littleTip
        self.littlePIP = littlePIP
        self.littleMCP = littleMCP
    }

    public var visibleLandmarks: [TrackedLandmark] {
        [
            wrist, thumbTip, thumbIP,
            indexTip, indexPIP, indexMCP,
            middleTip, middlePIP, middleMCP,
            ringTip, ringPIP, ringMCP,
            littleTip, littlePIP, littleMCP
        ].compactMap(\.self)
    }

    /// Connected joint pairs for skeleton visualization.
    public var skeletonSegments: [(TrackedLandmark, TrackedLandmark)] {
        let chains: [[TrackedLandmark?]] = [
            [wrist, thumbIP, thumbTip],
            [wrist, indexMCP, indexPIP, indexTip],
            [wrist, middleMCP, middlePIP, middleTip],
            [wrist, ringMCP, ringPIP, ringTip],
            [wrist, littleMCP, littlePIP, littleTip],
            [indexMCP, middleMCP, ringMCP, littleMCP]
        ]
        var segments: [(TrackedLandmark, TrackedLandmark)] = []
        for chain in chains {
            for idx in 0..<(chain.count - 1) {
                if let a = chain[idx], let b = chain[idx + 1] {
                    segments.append((a, b))
                }
            }
        }
        return segments
    }
}

/// Finite state machine states for hand-driven cursor and scroll control.
public enum GestureState: String, Sendable, Equatable, CaseIterable {
    case idle = "IDLE"
    case cursorControl = "CURSOR_CONTROL"
    case scrollMode = "SCROLL_MODE"
    case pinchPending = "PINCH_PENDING"
    case dragging = "DRAGGING"
    case paused = "PAUSED"
    case trackingLost = "TRACKING_LOST"
    case emergencyStop = "EMERGENCY_STOP"
}

/// Discrete system input events emitted by GestureRecognizer.
public enum GestureEvent: Sendable, Equatable {
    case leftClick
    case doubleClick
    case rightClick
    case beginDrag
    case endDrag
    case scroll(deltaY: Double)
}

/// Output produced by evaluating one frame through the gesture state machine.
public struct GestureOutput: Sendable, Equatable {
    public let state: GestureState
    public let shouldMoveCursor: Bool
    public let events: [GestureEvent]

    public init(state: GestureState, shouldMoveCursor: Bool, events: [GestureEvent] = []) {
        self.state = state
        self.shouldMoveCursor = shouldMoveCursor
        self.events = events
    }
}

/// Configurable right-click gesture mapping.
public enum RightClickMapping: String, Sendable, Equatable, Codable, CaseIterable {
    case thumbMiddlePinch = "Thumb-Middle Pinch"
    case disabled = "Disabled"
}

/// Normalized active tracking bounds inside the camera frame.
public struct CalibrationRegion: Sendable, Equatable, Codable {
    public var minX: Double
    public var maxX: Double
    public var minY: Double
    public var maxY: Double

    public static let `default` = CalibrationRegion(
        minX: 0.15,
        maxX: 0.85,
        minY: 0.15,
        maxY: 0.85
    )

    public init(minX: Double, maxX: Double, minY: Double, maxY: Double) {
        self.minX = minX
        self.maxX = maxX
        self.minY = minY
        self.maxY = maxY
    }
}

/// Persistent user configuration for tracking, gestures, and sensitivity.
public struct AppSettings: Sendable, Equatable, Codable {
    public var cursorSensitivity: Double
    public var scrollSensitivity: Double
    public var pinchThreshold: Double
    public var smoothingMinCutoff: Double
    public var smoothingBeta: Double
    public var deadZoneRadius: Double
    public var minimumLandmarkConfidence: Float
    public var calibrationRegion: CalibrationRegion
    public var rightClickMapping: RightClickMapping
    public var doubleClickInterval: Double
    public var dragHoldDuration: Double

    public static let `default` = AppSettings(
        cursorSensitivity: 1.0,
        scrollSensitivity: 1.0,
        pinchThreshold: 0.35,
        smoothingMinCutoff: 1.2,
        smoothingBeta: 0.01,
        deadZoneRadius: 0.002,
        minimumLandmarkConfidence: 0.35,
        calibrationRegion: .default,
        rightClickMapping: .thumbMiddlePinch,
        doubleClickInterval: 0.45,
        dragHoldDuration: 0.20
    )

    public init(
        cursorSensitivity: Double,
        scrollSensitivity: Double,
        pinchThreshold: Double,
        smoothingMinCutoff: Double,
        smoothingBeta: Double,
        deadZoneRadius: Double,
        minimumLandmarkConfidence: Float,
        calibrationRegion: CalibrationRegion,
        rightClickMapping: RightClickMapping = .thumbMiddlePinch,
        doubleClickInterval: Double = 0.45,
        dragHoldDuration: Double = 0.20
    ) {
        self.cursorSensitivity = cursorSensitivity
        self.scrollSensitivity = scrollSensitivity
        self.pinchThreshold = pinchThreshold
        self.smoothingMinCutoff = smoothingMinCutoff
        self.smoothingBeta = smoothingBeta
        self.deadZoneRadius = deadZoneRadius
        self.minimumLandmarkConfidence = minimumLandmarkConfidence
        self.calibrationRegion = calibrationRegion
        self.rightClickMapping = rightClickMapping
        self.doubleClickInterval = doubleClickInterval
        self.dragHoldDuration = dragHoldDuration
    }
}
