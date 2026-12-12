import Foundation

/// High-level pose classified from a single hand observation.
public enum HandPose: String, Sendable, Equatable {
    case pointing
    case leftPinch
    case rightPinch
    case twoFingerScroll
    case openPalm
}

/// Interprets hand landmarks and runs the deterministic gesture finite state machine.
public struct GestureRecognizer: Sendable {
    public private(set) var state: GestureState

    private var isMouseButtonHeld = false
    private var pinchStartTimestamp: TimeInterval?
    private var lastClickTimestamp: TimeInterval?
    private var awaitingDoubleClick = false

    private var rightPinchStartTimestamp: TimeInterval?
    private var rightPinchTriggered = false
    private var rightClickCooldownUntil: TimeInterval = 0
    private var postDragCooldownUntil: TimeInterval = 0

    private var candidatePose: HandPose?
    private var candidatePoseStartTimestamp: TimeInterval?
    private var lastScrollY: Double?

    private let hysteresisMultiplier = 1.35
    private let minPinchClickDuration: TimeInterval = 0.03
    private let rightPinchDwell: TimeInterval = 0.05
    private let rightClickCooldown: TimeInterval = 0.35
    private let postDragCooldown: TimeInterval = 0.15
    private let palmPauseDwell: TimeInterval = 0.25
    private let resumeFromPauseDwell: TimeInterval = 0.15
    private let scrollEnterDwell: TimeInterval = 0.10

    public init(initialState: GestureState = .idle) {
        self.state = initialState
    }

    public mutating func reset() {
        state = .idle
        isMouseButtonHeld = false
        clearTimers()
    }

    // MARK: - Geometry Helpers

    /// Returns palm reference scale (wrist to middle/index MCP), or nil if unavailable.
    public func palmScale(for observation: HandObservation) -> Double? {
        guard let wrist = observation.wrist else { return nil }
        if let middleMCP = observation.middleMCP {
            return max(distance(wrist.location, middleMCP.location), 0.05)
        }
        if let indexMCP = observation.indexMCP {
            return max(distance(wrist.location, indexMCP.location), 0.05)
        }
        return nil
    }

    /// Computes thumb-to-index distance normalized by palm scale.
    public func thumbIndexPinchRatio(for observation: HandObservation) -> Double? {
        guard
            let thumb = observation.thumbTip,
            let index = observation.indexTip,
            let scale = palmScale(for: observation)
        else {
            return nil
        }
        return distance(thumb.location, index.location) / scale
    }

    /// Computes thumb-to-middle distance normalized by palm scale.
    public func thumbMiddlePinchRatio(for observation: HandObservation) -> Double? {
        guard
            let thumb = observation.thumbTip,
            let middle = observation.middleTip,
            let scale = palmScale(for: observation)
        else {
            return nil
        }
        return distance(thumb.location, middle.location) / scale
    }

    public func classifyPose(
        for observation: HandObservation,
        settings: AppSettings,
        currentlyPinchingLeft: Bool = false
    ) -> HandPose {
        let enterThreshold = settings.pinchThreshold
        let leftThreshold = currentlyPinchingLeft ? enterThreshold * hysteresisMultiplier : enterThreshold

        let thumbIndex = thumbIndexPinchRatio(for: observation)
        let thumbMiddle = thumbMiddlePinchRatio(for: observation)

        let indexExtended = isFingerExtended(
            wrist: observation.wrist,
            mcp: observation.indexMCP,
            pip: observation.indexPIP,
            tip: observation.indexTip
        )
        let middleExtended = isFingerExtended(
            wrist: observation.wrist,
            mcp: observation.middleMCP,
            pip: observation.middlePIP,
            tip: observation.middleTip
        )
        let ringExtended = isFingerExtended(
            wrist: observation.wrist,
            mcp: observation.ringMCP,
            pip: observation.ringPIP,
            tip: observation.ringTip
        )
        let littleExtended = isFingerExtended(
            wrist: observation.wrist,
            mcp: observation.littleMCP,
            pip: observation.littlePIP,
            tip: observation.littleTip
        )

        let ringCurled = isFingerCurled(
            wrist: observation.wrist,
            mcp: observation.ringMCP,
            pip: observation.ringPIP,
            tip: observation.ringTip
        )
        let littleCurled = isFingerCurled(
            wrist: observation.wrist,
            mcp: observation.littleMCP,
            pip: observation.littlePIP,
            tip: observation.littleTip
        )

        let thumbExtended = isThumbExtended(observation: observation)

        // Left pinch takes priority while already pinching or clearly below threshold.
        if let thumbIndex, thumbIndex <= leftThreshold {
            return .leftPinch
        }

        // Right click: thumb-middle pinch guarded so it cannot overlap thumb-index pinch.
        if settings.rightClickMapping == .thumbMiddlePinch,
           let thumbMiddle,
           thumbMiddle <= enterThreshold,
           (thumbIndex ?? 1.0) > enterThreshold * hysteresisMultiplier {
            return .rightPinch
        }

        // Open palm: all 5 digits extended.
        if thumbExtended && indexExtended && middleExtended && ringExtended && littleExtended {
            return .openPalm
        }

        // Two-finger scroll: index + middle extended while ring + little curled.
        if indexExtended && middleExtended && ringCurled && littleCurled {
            return .twoFingerScroll
        }

        return .pointing
    }

    // MARK: - Finite State Machine

    public mutating func process(
        observation: HandObservation?,
        trackingStatus: TrackingStatus,
        at timestamp: TimeInterval,
        settings: AppSettings
    ) -> GestureOutput {
        if state == .emergencyStop {
            return GestureOutput(state: .emergencyStop, shouldMoveCursor: false)
        }

        switch trackingStatus {
        case .inactive, .searching:
            let events = releaseDragIfNeeded()
            clearTimers()
            state = .idle
            return GestureOutput(state: state, shouldMoveCursor: false, events: events)

        case .lost:
            let events = releaseDragIfNeeded()
            clearTimers()
            state = .trackingLost
            return GestureOutput(state: state, shouldMoveCursor: false, events: events)

        case .temporaryLoss:
            // Hold state safely through brief dropouts without emitting clicks or dropping drag.
            return GestureOutput(state: state, shouldMoveCursor: false)

        case .tracking:
            guard let observation else {
                let events = releaseDragIfNeeded()
                clearTimers()
                state = .trackingLost
                return GestureOutput(state: state, shouldMoveCursor: false, events: events)
            }
            return handleTrackedObservation(observation, at: timestamp, settings: settings)
        }
    }

    private mutating func handleTrackedObservation(
        _ observation: HandObservation,
        at timestamp: TimeInterval,
        settings: AppSettings
    ) -> GestureOutput {
        let isLeftPinchingState = (state == .pinchPending || state == .dragging)
        let pose = classifyPose(
            for: observation,
            settings: settings,
            currentlyPinchingLeft: isLeftPinchingState
        )

        if state == .paused {
            if pose != .openPalm && dwellSatisfied(for: pose, at: timestamp, required: resumeFromPauseDwell) {
                state = .cursorControl
                resetPoseCandidate()
                return GestureOutput(state: state, shouldMoveCursor: true)
            }
            if pose == .openPalm {
                resetPoseCandidate()
            }
            return GestureOutput(state: state, shouldMoveCursor: false)
        }

        // Open palm pauses cursor/scroll output after dwell.
        if pose == .openPalm {
            if dwellSatisfied(for: .openPalm, at: timestamp, required: palmPauseDwell) {
                let events = releaseDragIfNeeded()
                pinchStartTimestamp = nil
                lastScrollY = nil
                state = .paused
                resetPoseCandidate()
                return GestureOutput(state: state, shouldMoveCursor: false, events: events)
            }
            return GestureOutput(state: state, shouldMoveCursor: state == .cursorControl)
        }

        switch state {
        case .idle, .trackingLost:
            state = .cursorControl
            resetPoseCandidate()
            return handleCursorControlPose(pose, observation: observation, at: timestamp, settings: settings)

        case .cursorControl:
            return handleCursorControlPose(pose, observation: observation, at: timestamp, settings: settings)

        case .pinchPending:
            return handlePinchPending(pose, at: timestamp, settings: settings)

        case .dragging:
            return handleDragging(pose, at: timestamp)

        case .scrollMode:
            return handleScrollMode(pose, observation: observation, at: timestamp, settings: settings)

        case .paused, .emergencyStop:
            return GestureOutput(state: state, shouldMoveCursor: false)
        }
    }

    private mutating func handleCursorControlPose(
        _ pose: HandPose,
        observation: HandObservation,
        at timestamp: TimeInterval,
        settings: AppSettings
    ) -> GestureOutput {
        switch pose {
        case .leftPinch:
            resetRightPinch()
            resetPoseCandidate()
            guard timestamp >= postDragCooldownUntil else {
                return GestureOutput(state: .cursorControl, shouldMoveCursor: true)
            }
            pinchStartTimestamp = timestamp
            state = .pinchPending
            return GestureOutput(state: .pinchPending, shouldMoveCursor: false)

        case .rightPinch:
            resetPoseCandidate()
            var events: [GestureEvent] = []
            if timestamp >= rightClickCooldownUntil && !rightPinchTriggered {
                if rightPinchStartTimestamp == nil {
                    rightPinchStartTimestamp = timestamp
                } else if let start = rightPinchStartTimestamp, timestamp - start >= rightPinchDwell {
                    events.append(.rightClick)
                    rightPinchTriggered = true
                    rightClickCooldownUntil = timestamp + rightClickCooldown
                }
            }
            return GestureOutput(state: .cursorControl, shouldMoveCursor: false, events: events)

        case .twoFingerScroll:
            resetRightPinch()
            if dwellSatisfied(for: .twoFingerScroll, at: timestamp, required: scrollEnterDwell) {
                state = .scrollMode
                lastScrollY = scrollAnchorY(for: observation)
                resetPoseCandidate()
                return GestureOutput(state: .scrollMode, shouldMoveCursor: false)
            }
            return GestureOutput(state: .cursorControl, shouldMoveCursor: true)

        case .pointing, .openPalm:
            resetRightPinch()
            resetPoseCandidate()
            return GestureOutput(state: .cursorControl, shouldMoveCursor: true)
        }
    }

    private mutating func handlePinchPending(
        _ pose: HandPose,
        at timestamp: TimeInterval,
        settings: AppSettings
    ) -> GestureOutput {
        if pose == .leftPinch {
            guard let start = pinchStartTimestamp else {
                pinchStartTimestamp = timestamp
                return GestureOutput(state: .pinchPending, shouldMoveCursor: false)
            }
            if timestamp - start >= settings.dragHoldDuration {
                state = .dragging
                isMouseButtonHeld = true
                awaitingDoubleClick = false
                lastClickTimestamp = nil
                return GestureOutput(state: .dragging, shouldMoveCursor: true, events: [.beginDrag])
            }
            return GestureOutput(state: .pinchPending, shouldMoveCursor: false)
        }

        // Pinch released before drag threshold: evaluate short click vs double-click.
        let heldDuration = pinchStartTimestamp.map { timestamp - $0 } ?? 0
        pinchStartTimestamp = nil
        state = .cursorControl

        guard heldDuration >= minPinchClickDuration else {
            return GestureOutput(state: .cursorControl, shouldMoveCursor: true)
        }

        if awaitingDoubleClick,
           let lastClick = lastClickTimestamp,
           timestamp - lastClick <= settings.doubleClickInterval {
            awaitingDoubleClick = false
            lastClickTimestamp = nil
            return GestureOutput(state: .cursorControl, shouldMoveCursor: true, events: [.doubleClick])
        } else {
            awaitingDoubleClick = true
            lastClickTimestamp = timestamp
            return GestureOutput(state: .cursorControl, shouldMoveCursor: true, events: [.leftClick])
        }
    }

    private mutating func handleDragging(_ pose: HandPose, at timestamp: TimeInterval) -> GestureOutput {
        if pose == .leftPinch {
            return GestureOutput(state: .dragging, shouldMoveCursor: true)
        }
        pinchStartTimestamp = nil
        postDragCooldownUntil = timestamp + postDragCooldown
        state = .cursorControl
        let events = releaseDragIfNeeded()
        return GestureOutput(state: .cursorControl, shouldMoveCursor: true, events: events)
    }

    private mutating func handleScrollMode(
        _ pose: HandPose,
        observation: HandObservation,
        at timestamp: TimeInterval,
        settings: AppSettings
    ) -> GestureOutput {
        if pose == .twoFingerScroll {
            resetPoseCandidate()
            guard let currentY = scrollAnchorY(for: observation) else {
                return GestureOutput(state: .scrollMode, shouldMoveCursor: false)
            }
            defer { lastScrollY = currentY }
            guard let previousY = lastScrollY else {
                return GestureOutput(state: .scrollMode, shouldMoveCursor: false)
            }
            let deltaY = currentY - previousY
            guard abs(deltaY) > 0.0005 else {
                return GestureOutput(state: .scrollMode, shouldMoveCursor: false)
            }
            return GestureOutput(state: .scrollMode, shouldMoveCursor: false, events: [.scroll(deltaY: deltaY)])
        }

        if dwellSatisfied(for: pose, at: timestamp, required: scrollEnterDwell) {
            lastScrollY = nil
            state = .cursorControl
            resetPoseCandidate()
            return GestureOutput(state: .cursorControl, shouldMoveCursor: true)
        }
        return GestureOutput(state: .scrollMode, shouldMoveCursor: false)
    }

    // MARK: - Private Helpers

    private mutating func releaseDragIfNeeded() -> [GestureEvent] {
        guard isMouseButtonHeld else { return [] }
        isMouseButtonHeld = false
        return [.endDrag]
    }

    private mutating func clearTimers() {
        pinchStartTimestamp = nil
        lastClickTimestamp = nil
        awaitingDoubleClick = false
        lastScrollY = nil
        resetRightPinch()
        resetPoseCandidate()
    }

    private mutating func resetRightPinch() {
        rightPinchStartTimestamp = nil
        rightPinchTriggered = false
    }

    private mutating func resetPoseCandidate() {
        candidatePose = nil
        candidatePoseStartTimestamp = nil
    }

    private mutating func dwellSatisfied(
        for pose: HandPose,
        at timestamp: TimeInterval,
        required: TimeInterval
    ) -> Bool {
        if candidatePose != pose {
            candidatePose = pose
            candidatePoseStartTimestamp = timestamp
            return false
        }
        guard let start = candidatePoseStartTimestamp else {
            candidatePoseStartTimestamp = timestamp
            return false
        }
        return (timestamp - start) >= required
    }

    private func scrollAnchorY(for observation: HandObservation) -> Double? {
        switch (observation.indexTip, observation.middleTip) {
        case let (index?, middle?):
            (index.location.y + middle.location.y) * 0.5
        case let (index?, nil):
            index.location.y
        case let (nil, middle?):
            middle.location.y
        case (nil, nil):
            nil
        }
    }

    private func distance(_ a: NormalizedPoint, _ b: NormalizedPoint) -> Double {
        hypot(a.x - b.x, a.y - b.y)
    }

    private func isFingerExtended(
        wrist: TrackedLandmark?,
        mcp: TrackedLandmark?,
        pip: TrackedLandmark?,
        tip: TrackedLandmark?
    ) -> Bool {
        guard let wrist, let pip, let tip else { return false }
        let dTip = distance(wrist.location, tip.location)
        let dPip = distance(wrist.location, pip.location)
        if let mcp {
            let dMcp = distance(wrist.location, mcp.location)
            return dTip > dPip * 1.10 && dTip > dMcp * 1.25
        }
        return dTip > dPip * 1.12
    }

    private func isFingerCurled(
        wrist: TrackedLandmark?,
        mcp: TrackedLandmark?,
        pip: TrackedLandmark?,
        tip: TrackedLandmark?
    ) -> Bool {
        guard let wrist, let pip, let tip else { return false }
        let dTip = distance(wrist.location, tip.location)
        let dPip = distance(wrist.location, pip.location)
        if let mcp {
            let dMcp = distance(wrist.location, mcp.location)
            return dTip <= dPip * 1.03 || dTip <= dMcp * 1.15
        }
        return dTip <= dPip * 1.03
    }

    private func isThumbExtended(observation: HandObservation) -> Bool {
        guard
            let wrist = observation.wrist,
            let thumbTip = observation.thumbTip,
            let thumbIP = observation.thumbIP,
            let indexMCP = observation.indexMCP,
            let scale = palmScale(for: observation)
        else {
            return false
        }
        let dWristTip = distance(wrist.location, thumbTip.location)
        let dWristIP = distance(wrist.location, thumbIP.location)
        let dThumbIndexMCP = distance(thumbTip.location, indexMCP.location)
        return dWristTip > dWristIP * 1.05 && dThumbIndexMCP > scale * 0.55
    }
}
