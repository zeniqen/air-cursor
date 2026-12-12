import Foundation

/// Adaptive low-pass filter that reduces jitter at low speeds and lag at high speeds.
public struct OneEuroFilter: Sendable {
    public var minCutoff: Double
    public var beta: Double
    public var dCutoff: Double

    private var previousValue: Double?
    private var previousDerivative: Double = 0
    private var previousTimestamp: TimeInterval?

    public init(minCutoff: Double = 1.2, beta: Double = 0.01, dCutoff: Double = 1.0) {
        self.minCutoff = max(minCutoff, 0.01)
        self.beta = max(beta, 0.0)
        self.dCutoff = max(dCutoff, 0.01)
    }

    public mutating func reset() {
        previousValue = nil
        previousDerivative = 0
        previousTimestamp = nil
    }

    public mutating func filter(_ value: Double, timestamp: TimeInterval) -> Double {
        guard let prevValue = previousValue, let prevTimestamp = previousTimestamp else {
            previousValue = value
            previousDerivative = 0
            previousTimestamp = timestamp
            return value
        }

        let dt = timestamp - prevTimestamp
        // Reset filter continuity on non-monotonic timestamps or long tracking gaps.
        guard dt > 0, dt < 0.5 else {
            previousValue = value
            previousDerivative = 0
            previousTimestamp = timestamp
            return value
        }

        let rawDerivative = (value - prevValue) / dt
        let filteredDerivative = lowPass(
            current: rawDerivative,
            previous: previousDerivative,
            alpha: smoothingFactor(cutoff: dCutoff, dt: dt)
        )

        let cutoff = minCutoff + beta * abs(filteredDerivative)
        let filteredValue = lowPass(
            current: value,
            previous: prevValue,
            alpha: smoothingFactor(cutoff: cutoff, dt: dt)
        )

        previousValue = filteredValue
        previousDerivative = filteredDerivative
        previousTimestamp = timestamp
        return filteredValue
    }

    private func smoothingFactor(cutoff: Double, dt: TimeInterval) -> Double {
        let tau = 1.0 / (2.0 * .pi * cutoff)
        return 1.0 / (1.0 + tau / dt)
    }

    private func lowPass(current: Double, previous: Double, alpha: Double) -> Double {
        alpha * current + (1.0 - alpha) * previous
    }
}

/// Paired 2D One Euro filter for cursor and scroll coordinates.
public struct OneEuroFilter2D: Sendable {
    private var xFilter: OneEuroFilter
    private var yFilter: OneEuroFilter

    public init(minCutoff: Double = 1.2, beta: Double = 0.01, dCutoff: Double = 1.0) {
        self.xFilter = OneEuroFilter(minCutoff: minCutoff, beta: beta, dCutoff: dCutoff)
        self.yFilter = OneEuroFilter(minCutoff: minCutoff, beta: beta, dCutoff: dCutoff)
    }

    public mutating func updateParameters(minCutoff: Double, beta: Double) {
        xFilter.minCutoff = max(minCutoff, 0.01)
        xFilter.beta = max(beta, 0.0)
        yFilter.minCutoff = max(minCutoff, 0.01)
        yFilter.beta = max(beta, 0.0)
    }

    public mutating func reset() {
        xFilter.reset()
        yFilter.reset()
    }

    public mutating func filter(_ point: NormalizedPoint, timestamp: TimeInterval) -> NormalizedPoint {
        NormalizedPoint(
            x: xFilter.filter(point.x, timestamp: timestamp),
            y: yFilter.filter(point.y, timestamp: timestamp)
        )
    }
}
