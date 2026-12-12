import Foundation

/// Guides boundary capture and pinch-threshold calibration.
public struct CalibrationManager: Sendable {
    public private(set) var region: CalibrationRegion
    public private(set) var sampledBounds: CalibrationRegion?
    public private(set) var minimumObservedPinchRatio: Double?

    private let processor = LandmarkProcessor()
    private let minimumSpan = 0.15

    public init(region: CalibrationRegion = .default) {
        self.region = region
    }

    public mutating func reset() {
        region = .default
        sampledBounds = nil
        minimumObservedPinchRatio = nil
    }

    public mutating func beginBoundaryCapture() {
        sampledBounds = nil
    }

    /// Expands captured tracking bounds from a raw Vision index-tip coordinate.
    public mutating func recordBoundarySample(rawIndexTip: NormalizedPoint) {
        let point = processor.normalizeToTopLeft(rawIndexTip, mirrored: true)
        if var current = sampledBounds {
            current.minX = min(current.minX, point.x)
            current.maxX = max(current.maxX, point.x)
            current.minY = min(current.minY, point.y)
            current.maxY = max(current.maxY, point.y)
            sampledBounds = current
        } else {
            sampledBounds = CalibrationRegion(
                minX: point.x,
                maxX: point.x,
                minY: point.y,
                maxY: point.y
            )
        }
    }

    /// Commits sampled bounds while enforcing a minimum usable span.
    @discardableResult
    public mutating func finalizeBoundaryCapture() -> CalibrationRegion {
        guard let sampled = sampledBounds else {
            return region
        }
        let adjusted = enforceMinimumSpan(sampled)
        region = adjusted
        return adjusted
    }

    public mutating func beginPinchCapture() {
        minimumObservedPinchRatio = nil
    }

    public mutating func recordPinchRatio(_ ratio: Double) {
        guard ratio > 0 else { return }
        if let current = minimumObservedPinchRatio {
            minimumObservedPinchRatio = min(current, ratio)
        } else {
            minimumObservedPinchRatio = ratio
        }
    }

    /// Computes a stable pinch threshold above the observed closed-pinch ratio.
    public func recommendedPinchThreshold(fallback: Double = 0.35) -> Double {
        guard let minRatio = minimumObservedPinchRatio else {
            return fallback
        }
        return min(max(minRatio * 1.45, 0.20), 0.55)
    }

    private func enforceMinimumSpan(_ bounds: CalibrationRegion) -> CalibrationRegion {
        let (minX, maxX) = expandAxis(minVal: bounds.minX, maxVal: bounds.maxX)
        let (minY, maxY) = expandAxis(minVal: bounds.minY, maxVal: bounds.maxY)
        return CalibrationRegion(minX: minX, maxX: maxX, minY: minY, maxY: maxY)
    }

    private func expandAxis(minVal: Double, maxVal: Double) -> (Double, Double) {
        if maxVal - minVal >= minimumSpan {
            return (max(minVal, 0.02), min(maxVal, 0.98))
        }
        let center = (minVal + maxVal) * 0.5
        let half = minimumSpan * 0.5
        let clampedCenter = min(max(center, 0.02 + half), 0.98 - half)
        return (clampedCenter - half, clampedCenter + half)
    }
}
