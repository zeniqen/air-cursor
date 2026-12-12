import AVFoundation
import SwiftUI

struct PermissionOnboardingView: View {
    let appState: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("AirCursor Permissions")
                .font(.title2.bold())

            Text("AirCursor processes all camera frames locally on your Mac. No video frames or hand data are saved or uploaded.")
                .foregroundStyle(.secondary)

            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label(
                            "1. Built-in Camera",
                            systemImage: cameraAuthorized ? "checkmark.circle.fill" : "camera"
                        )
                        .font(.headline)
                        .foregroundStyle(cameraAuthorized ? .green : .primary)
                        Spacer()
                        if !cameraAuthorized {
                            Button(appState.permissionManager.cameraStatus == .notDetermined ? "Allow Camera" : "Open Settings") {
                                if appState.permissionManager.cameraStatus == .notDetermined {
                                    Task { _ = await appState.permissionManager.requestCameraAccess() }
                                } else {
                                    appState.permissionManager.openCameraSettings()
                                }
                            }
                        }
                    }
                    Text("Used solely to detect hand landmarks in real time via Apple Vision.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .padding(6)
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label(
                            "2. Accessibility Control",
                            systemImage: appState.permissionManager.isAccessibilityTrusted ? "checkmark.circle.fill" : "cursorarrow.click.2"
                        )
                        .font(.headline)
                        .foregroundStyle(appState.permissionManager.isAccessibilityTrusted ? .green : .primary)
                        Spacer()
                        if !appState.permissionManager.isAccessibilityTrusted {
                            Button("Prompt") {
                                appState.permissionManager.requestAccessibilityPrompt()
                            }
                            Button("Open Settings") {
                                appState.permissionManager.openAccessibilitySettings()
                            }
                        }
                    }
                    Text("Required by macOS to send pointer movement, clicks, and scrolling to other applications.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .padding(6)
            }

            HStack {
                Button("Refresh Status") {
                    appState.permissionManager.refreshStatuses()
                }
                Spacer()
                Button(allGranted ? "Done" : "Continue Anyway") {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(22)
        .frame(width: 500)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            appState.permissionManager.refreshStatuses()
        }
    }

    private var cameraAuthorized: Bool {
        appState.permissionManager.cameraStatus == .authorized
    }

    private var allGranted: Bool {
        cameraAuthorized && appState.permissionManager.isAccessibilityTrusted
    }
}
