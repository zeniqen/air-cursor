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
        isAccessibilityTrusted = Self.isAccessibilityTrustedForAllApps()
    }

    func requestCameraAccess() async -> Bool {
        let granted = await AVCaptureDevice.requestAccess(for: .video)
        refreshStatuses()
        return granted
    }

    func requestAccessibilityPrompt() {
        guard !Self.isAccessibilityTrustedForAllApps() else { return }
        _ = Self.isAccessibilityTrustedForAllApps(prompt: true)
        openAccessibilitySettings()
    }

    static func isAccessibilityTrustedForAllApps(prompt: Bool = false) -> Bool {
        if #available(macOS 27.3, *) {
            // macOS 27.3 scopes Accessibility per target app; request all-app control explicitly.
            var options: [CFString: Any] = [
                kAXTrustedCheckOptionTargetBundleIdentifier: kAXTrustedCheckTargetAllApplications
            ]
            if prompt {
                options["AXTrustedCheckOptionPrompt" as CFString] = true
            }
            return AXIsProcessTrustedWithOptions(options as CFDictionary)
        }
        guard prompt else {
            return AXIsProcessTrusted()
        }
        let options = ["AXTrustedCheckOptionPrompt" as CFString: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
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
