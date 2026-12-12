import Foundation

/// Converts raw vertical hand deltas into smoothed, pixel-quantized scroll steps.
public struct ScrollProcessor: Sendable {
    private var filter = OneEuroFilter(minCutoff: 2.0, beta: 0.05, dCutoff: 1.0)
    private var pixelResidual: Double = 0

    public var basePixelsPerUnit: Double
    public var deadZone: Double
    public var maxPixelsPerFrame: Int

    public init(
        basePixelsPerUnit: Double = 900.0,
        deadZone: Double = 0.0012,
        maxPixelsPerFrame: Int = 120
    ) {
        self.basePixelsPerUnit = basePixelsPerUnit
        self.deadZone = deadZone
        self.maxPixelsPerFrame = maxPixelsPerFrame
    }

    public mutating func reset() {
        filter.reset()
        pixelResidual = 0
    }

    /// Smooths normalized vertical movement and returns discrete pixel scroll delta.
    public mutating func process(
        deltaY: Double,
        at timestamp: TimeInterval,
        sensitivity: Double
    ) -> Int {
        let clampedSensitivity = max(sensitivity, 0.1)
        let gatedDelta = abs(deltaY) < deadZone ? 0.0 : deltaY
        let smoothedDelta = filter.filter(gatedDelta, timestamp: timestamp)

        let rawPixels = smoothedDelta * basePixelsPerUnit * clampedSensitivity + pixelResidual
        let wholePixels = Int(rawPixels.rounded(.towardZero))
        pixelResidual = rawPixels - Double(wholePixels)

        return min(max(wholePixels, -maxPixelsPerFrame), maxPixelsPerFrame)
    }
}
