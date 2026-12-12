import CoreGraphics
import Foundation

/// Transforms raw Vision hand coordinates into smoothed, display-ready normalized coordinates.
public struct LandmarkProcessor: Sendable {
    private var filter = OneEuroFilter2D()
    private var lastEmittedPoint: NormalizedPoint?

    public init() {}

    public mutating func reset() {
        filter.reset()
        lastEmittedPoint = nil
    }

    /// Converts Vision's bottom-left coordinates (with optional horizontal mirror) into top-left [0, 1] coordinates.
    public func normalizeToTopLeft(_ point: NormalizedPoint, mirrored: Bool = true) -> NormalizedPoint {
        let x = mirrored ? (1.0 - point.x) : point.x
        let y = 1.0 - point.y
        return NormalizedPoint(
            x: clampUnit(x),
            y: clampUnit(y)
        )
    }

    /// Maps top-left [0, 1] coordinates through the calibrated active region and sensitivity scale.
    public func mapToCalibration(
        _ point: NormalizedPoint,
        region: CalibrationRegion,
        sensitivity: Double
    ) -> NormalizedPoint {
        let spanX = max(region.maxX - region.minX, 0.05)
        let spanY = max(region.maxY - region.minY, 0.05)

        let normalizedX = (point.x - region.minX) / spanX
        let normalizedY = (point.y - region.minY) / spanY

        let scaledSensitivity = max(sensitivity, 0.1)
        let scaledX = (normalizedX - 0.5) * scaledSensitivity + 0.5
        let scaledY = (normalizedY - 0.5) * scaledSensitivity + 0.5

        return NormalizedPoint(
            x: clampUnit(scaledX),
            y: clampUnit(scaledY)
        )
    }

    /// Converts normalized top-left [0, 1] coordinates to CoreGraphics display coordinates.
    public func screenPoint(from normalized: NormalizedPoint, in displayBounds: CGRect) -> CGPoint {
        let clampedX = clampUnit(normalized.x)
        let clampedY = clampUnit(normalized.y)
        return CGPoint(
            x: displayBounds.minX + clampedX * displayBounds.width,
            y: displayBounds.minY + clampedY * displayBounds.height
        )
    }

    /// Full cursor pipeline: mirror/Y-flip -> calibration mapping -> One Euro smoothing -> dead-zone filter.
    public mutating func processCursorPoint(
        _ rawPoint: NormalizedPoint,
        timestamp: TimeInterval,
        settings: AppSettings
    ) -> NormalizedPoint {
        filter.updateParameters(minCutoff: settings.smoothingMinCutoff, beta: settings.smoothingBeta)

        let topLeft = normalizeToTopLeft(rawPoint, mirrored: true)
        let mapped = mapToCalibration(
            topLeft,
            region: settings.calibrationRegion,
            sensitivity: settings.cursorSensitivity
        )
        let smoothed = filter.filter(mapped, timestamp: timestamp)
        let clamped = NormalizedPoint(x: clampUnit(smoothed.x), y: clampUnit(smoothed.y))

        if let last = lastEmittedPoint {
            let dx = clamped.x - last.x
            let dy = clamped.y - last.y
            let distance = hypot(dx, dy)
            if distance < max(settings.deadZoneRadius, 0) {
                return last
            }
        }

        lastEmittedPoint = clamped
        return clamped
    }

    private func clampUnit(_ value: Double) -> Double {
        min(max(value, 0.0), 1.0)
    }
}
