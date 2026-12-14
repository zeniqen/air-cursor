<p>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="brand/source/aircursor-logo-horizontal-on-dark.svg">
    <img src="brand/source/aircursor-logo-horizontal.svg" alt="AirCursor" height="56">
  </picture>
</p>

# AirCursor

Native macOS hand-gesture cursor and scroll controller built with Swift, SwiftUI, AVFoundation, Apple Vision, and CoreGraphics. Runs 100% locally on Apple Silicon with zero cloud calls or frame storage.

## Architecture

- **`AirCursorCore`** (`AirCursorCore/Package.swift`): Nonisolated core logic and Swift Testing suite.
  - `Models`: `NormalizedPoint`, `TrackedLandmark`, `HandObservation`, `GestureState`, `GestureEvent`, `AppSettings`, `CalibrationRegion`
  - `Tracking`: `TrackingLossMonitor` (0.18 s grace window for brief Vision dropouts)
  - `Processing`: `OneEuroFilter` / `OneEuroFilter2D`, `LandmarkProcessor` (mirror, Y-flip, calibration mapping, dead-zone), `ScrollProcessor` (smoothed pixel deltas + subpixel carry)
  - `Gestures`: `GestureRecognizer` deterministic FSM (`IDLE`, `CURSOR_CONTROL`, `SCROLL_MODE`, `PINCH_PENDING`, `DRAGGING`, `TRACKING_LOST`, `EMERGENCY_STOP`)
  - `Calibration` & `Settings`: `CalibrationManager`, `SettingsManager` (`UserDefaults`)
- **`AirCursor`** (`AirCursor.xcodeproj`): `@MainActor`-isolated macOS SwiftUI app.
  - `CameraManager` (`AVCaptureSession` on built-in FaceTime camera, `alwaysDiscardsLateVideoFrames = true`, `.bufferingNewest(1)` `AsyncStream`)
  - `HandTrackingEngine` (`VNDetectHumanHandPoseRequest`, `maximumHandCount = 2`, `Mutex` busy-frame drop)
  - `CursorController` & `ScrollController` (`CGEvent` pointer, click, drag, and pixel scroll dispatch)
  - `PermissionManager` (Camera & Accessibility status + System Settings links)
  - `DashboardView`, `CalibrationView`, `SettingsView`, `PermissionOnboardingView`, and `MenuBarExtra`

## Gestures

| Gesture | Action |
|---|---|
| Index finger move | Cursor movement (calibrated + One Euro smoothed) |
| Short thumb–index pinch | Left click |
| Two short thumb–index pinches | Double click |
| Sustained thumb–index pinch (> 0.32 s) | Drag and drop (release pinch to drop) |
| Thumb–middle pinch | Right click (configurable / disableable) |
| Index + middle extended together | Two-finger scroll mode (freezes cursor) |
| Both open palms shown together | Emergency stop (releases held buttons and halts input) |

Emergency Stop remains available from the menu bar (`⌘E`) and Dashboard.

## Requirements & Permissions

- Apple Silicon Mac running macOS 15.0+ (built and targeted for macOS 27.2 / Xcode 27.2 / Swift 6.4)
- **Camera (`NSCameraUsageDescription`)**: Local hand-pose tracking only; frames are never saved or uploaded.
- **Accessibility (`AXIsProcessTrusted`)**: Required to post system-wide `CGEvent` input. AirCursor runs non-sandboxed with Hardened Runtime because macOS App Sandbox blocks synthetic `CGEvent` posting.

## Build & Test

```bash
# Run core unit tests (Swift Testing)
swift test --package-path AirCursorCore

# Build macOS app (Debug / Release)
xcodebuild build -project AirCursor.xcodeproj -scheme AirCursor -configuration Debug
xcodebuild build -project AirCursor.xcodeproj -scheme AirCursor -configuration Release
```

For consistent Accessibility TCC permissions across rebuilds, open `AirCursor.xcodeproj` in Xcode and sign with a local Apple Development certificate.

## Physical Verification Checklist (Hardware Required)

Unit tests verify coordinate transforms, One Euro smoothing, calibration, scroll math, and FSM transitions with simulated landmarks. Run `AirCursor.app` directly on MacBook hardware to verify:
1. Camera permission prompt and live mirrored FaceTime preview with 15-joint overlay.
2. Accessibility prompt/toggle and live cursor travel across screen corners.
3. Click, double-click, right-click, drag-and-drop, two-finger scroll, and both-palms / menu-bar emergency stop under normal and dim lighting.
