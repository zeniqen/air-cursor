import Foundation

/// High-level hand tracking availability with temporary-loss grace handling.
public enum TrackingStatus: String, Sendable, Equatable {
    case inactive = "Inactive"
    case searching = "Searching"
    case tracking = "Tracking"
    case temporaryLoss = "Temporary Loss"
    case lost = "Lost"
}

/// Bridges brief Vision detection dropouts before declaring tracking lost.
public struct TrackingLossMonitor: Sendable {
    public let graceDuration: TimeInterval
    private var lastValidObservation: HandObservation?

    public init(graceDuration: TimeInterval = 0.18) {
        self.graceDuration = graceDuration
    }

    public mutating func reset() {
        lastValidObservation = nil
    }

    public mutating func update(
        observation: HandObservation?,
        at timestamp: TimeInterval
    ) -> (status: TrackingStatus, observation: HandObservation?) {
        if let observation {
            lastValidObservation = observation
            return (.tracking, observation)
        }

        guard let lastValidObservation else {
            return (.searching, nil)
        }

        if timestamp - lastValidObservation.timestamp <= graceDuration {
            return (.temporaryLoss, lastValidObservation)
        }

        self.lastValidObservation = nil
        return (.lost, nil)
    }
}
