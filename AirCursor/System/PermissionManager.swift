import AppKit
import AVFoundation
import ApplicationServices
import Observation

/// Tracks macOS Camera and Accessibility authorization states.
@Observable
final class PermissionManager {
    private(set) var cameraStatus: AVAuthorizationStatus = .notDetermined
    private(set) var isAccessibilityTrusted = false

    func refreshStatuses() {
        cameraStatus = AVCaptureDevice.authorizationStatus(for: .video)
        isAccessibilityTrusted = AXIsProcessTrusted()
    }

    func requestCameraAccess() async -> Bool {
        let granted = await AVCaptureDevice.requestAccess(for: .video)
        refreshStatuses()
        return granted
    }

    func requestAccessibilityPrompt() {
        let options = ["AXTrustedCheckOptionPrompt" as CFString: true] as CFDictionary
        isAccessibilityTrusted = AXIsProcessTrustedWithOptions(options)
    }

    func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    func openCameraSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") else {
            return
        }
        NSWorkspace.shared.open(url)
    }
}
