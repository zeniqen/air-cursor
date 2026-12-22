import AirCursorCore
import ApplicationServices
import CoreGraphics
import Foundation

/// Dispatches CoreGraphics smooth pixel scroll events while scroll mode is active.
final class ScrollController {
    private(set) var isActive = false
    private var processor = ScrollProcessor()

    func reset() {
        isActive = false
        processor.reset()
    }

    @discardableResult
    func scroll(deltaY: Double, at timestamp: TimeInterval, sensitivity: Double) -> Int {
        isActive = true
        let pixelDelta = processor.process(deltaY: deltaY, at: timestamp, sensitivity: sensitivity)
        guard pixelDelta != 0, PermissionManager.isAccessibilityTrustedForAllApps() else {
            return pixelDelta
        }

        guard let event = CGEvent(
            scrollWheelEvent2Source: nil,
            units: .pixel,
            wheelCount: 1,
            wheel1: Int32(pixelDelta),
            wheel2: 0,
            wheel3: 0
        ) else {
            return pixelDelta
        }

        event.post(tap: .cghidEventTap)
        return pixelDelta
    }
}
