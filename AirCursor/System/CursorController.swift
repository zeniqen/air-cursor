import AirCursorCore
import ApplicationServices
import CoreGraphics
import Foundation

/// Dispatches CoreGraphics mouse move, click, and drag events on the main display.
final class CursorController {
    private(set) var isMouseButtonDown = false
    private(set) var lastScreenPoint: CGPoint?

    private let processor = LandmarkProcessor()

    @discardableResult
    func moveCursor(toNormalizedPoint point: NormalizedPoint) -> Bool {
        guard PermissionManager.isAccessibilityTrustedForAllApps() else {
            return false
        }

        let displayBounds = CGDisplayBounds(CGMainDisplayID())
        let target = processor.screenPoint(from: point, in: displayBounds)
        let eventType: CGEventType = isMouseButtonDown ? .leftMouseDragged : .mouseMoved

        guard postMouseEvent(type: eventType, button: .left, at: target) else {
            return false
        }
        lastScreenPoint = target
        return true
    }

    func performLeftClick() {
        let point = currentTargetPoint()
        postMouseEvent(type: .leftMouseDown, button: .left, at: point, clickState: 1)
        postMouseEvent(type: .leftMouseUp, button: .left, at: point, clickState: 1)
    }

    func performDoubleClick() {
        let point = currentTargetPoint()
        postMouseEvent(type: .leftMouseDown, button: .left, at: point, clickState: 2)
        postMouseEvent(type: .leftMouseUp, button: .left, at: point, clickState: 2)
    }

    func performRightClick() {
        let point = currentTargetPoint()
        postMouseEvent(type: .rightMouseDown, button: .right, at: point, clickState: 1)
        postMouseEvent(type: .rightMouseUp, button: .right, at: point, clickState: 1)
    }

    func beginDrag() {
        guard !isMouseButtonDown else { return }
        let point = currentTargetPoint()
        if postMouseEvent(type: .leftMouseDown, button: .left, at: point, clickState: 1) {
            isMouseButtonDown = true
        }
    }

    func endDrag() {
        releaseHeldButtons()
    }

    func releaseHeldButtons() {
        guard isMouseButtonDown else { return }
        let point = currentTargetPoint()
        postMouseEvent(type: .leftMouseUp, button: .left, at: point, clickState: 1)
        isMouseButtonDown = false
    }

    private func currentTargetPoint() -> CGPoint {
        lastScreenPoint ?? CGEvent(source: nil)?.location ?? .zero
    }

    @discardableResult
    private func postMouseEvent(
        type: CGEventType,
        button: CGMouseButton,
        at point: CGPoint,
        clickState: Int64? = nil
    ) -> Bool {
        guard PermissionManager.isAccessibilityTrustedForAllApps() else {
            return false
        }
        guard let event = CGEvent(
            mouseEventSource: nil,
            mouseType: type,
            mouseCursorPosition: point,
            mouseButton: button
        ) else {
            return false
        }
        if let clickState {
            event.setIntegerValueField(.mouseEventClickState, value: clickState)
        }
        event.post(tap: .cghidEventTap)
        return true
    }
}
