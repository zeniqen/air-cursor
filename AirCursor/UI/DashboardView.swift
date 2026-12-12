import AirCursorCore
import AVFoundation
import SwiftUI

struct DashboardView: View {
    @Bindable var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("AirCursor")
                    .font(.largeTitle.bold())
                Spacer()
                Button("Calibrate") {
                    appState.showCalibrationSheet = true
                }
                SettingsLink {
                    Text("Settings")
                }
                if appState.isTracking {
                    Button("Emergency Stop") {
                        appState.emergencyStop()
                    }
                    .buttonStyle(.bordered)
                }
                Button(appState.isTracking ? "Stop Tracking" : "Start Tracking") {
                    appState.toggleTracking()
                }
                .buttonStyle(.borderedProminent)
            }

            if let errorMessage = appState.errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
            }

            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(.black.opacity(0.85))

                if appState.isTracking {
                    CameraPreviewView(session: appState.cameraManager.session)
                    HandLandmarkOverlayView(
                        observation: appState.latestObservation,
                        secondaryObservation: appState.latestSecondaryObservation,
                        trackingStatus: appState.trackingStatus,
                        calibrationRegion: appState.settings.calibrationRegion
                    )
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "video.slash")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("Camera preview inactive. Click Start Tracking.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 12))

            HStack(spacing: 16) {
                GroupBox("Status") {
                    Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                        GridRow {
                            Text("Camera").foregroundStyle(.secondary)
                            Text(appState.cameraStatus)
                        }
                        GridRow {
                            Text("Hand Tracking").foregroundStyle(.secondary)
                            Text(appState.trackingStatus.rawValue)
                        }
                        GridRow {
                            Text("Gesture State").foregroundStyle(.secondary)
                            Text(appState.gestureState.rawValue)
                        }
                        GridRow {
                            Text("Pipeline FPS").foregroundStyle(.secondary)
                            Text(String(format: "%.1f", appState.trackingFPS))
                        }
                        GridRow {
                            Text("Landmarks").foregroundStyle(.secondary)
                            Text("\(appState.latestObservation?.visibleLandmarks.count ?? 0) / 15")
                        }
                        if let cursorPoint = appState.latestCursorPoint {
                            GridRow {
                                Text("Cursor Target").foregroundStyle(.secondary)
                                Text(String(format: "(%.2f, %.2f)", cursorPoint.x, cursorPoint.y))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(6)
                }

                GroupBox("Permissions") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label(
                                cameraPermissionLabel,
                                systemImage: appState.permissionManager.cameraStatus == .authorized ? "checkmark.circle.fill" : "camera"
                            )
                            Spacer()
                            if appState.permissionManager.cameraStatus != .authorized {
                                Button("Camera Settings") {
                                    appState.permissionManager.openCameraSettings()
                                }
                            }
                        }

                        HStack {
                            Label(
                                appState.permissionManager.isAccessibilityTrusted ? "Accessibility: Trusted" : "Accessibility: Required for Cursor",
                                systemImage: appState.permissionManager.isAccessibilityTrusted ? "checkmark.circle.fill" : "hand.raised.slash"
                            )
                            Spacer()
                            if !appState.permissionManager.isAccessibilityTrusted {
                                Button("Prompt") {
                                    appState.permissionManager.requestAccessibilityPrompt()
                                }
                                Button("Settings") {
                                    appState.permissionManager.openAccessibilitySettings()
                                }
                            }
                        }

                        HStack {
                            Button("Refresh Permissions") {
                                appState.permissionManager.refreshStatuses()
                            }
                            Spacer()
                            Button("Permission Guide") {
                                appState.showOnboardingSheet = true
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(6)
                }
            }
        }
        .padding(20)
        .onAppear {
            appState.permissionManager.refreshStatuses()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            appState.permissionManager.refreshStatuses()
        }
        .sheet(isPresented: $appState.showCalibrationSheet) {
            CalibrationView(appState: appState)
        }
        .sheet(isPresented: $appState.showOnboardingSheet) {
            PermissionOnboardingView(appState: appState)
        }
    }

    private var cameraPermissionLabel: String {
        switch appState.permissionManager.cameraStatus {
        case .authorized:
            "Camera: Authorized"
        case .denied:
            "Camera: Denied"
        case .restricted:
            "Camera: Restricted"
        case .notDetermined:
            "Camera: Not Requested"
        @unknown default:
            "Camera: Unknown"
        }
    }
}
