import AirCursorCore
import SwiftUI

@main
struct AirCursorApp: App {
    @State private var appState = AppState()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("AirCursor", id: "dashboard") {
            DashboardView(appState: appState)
                .frame(minWidth: 720, minHeight: 620)
        }

        Settings {
            SettingsView(appState: appState)
        }

        MenuBarExtra {
            Text("Tracking: \(appState.isTracking ? "Active" : "Stopped")")
            Text("Hand: \(appState.trackingStatus.rawValue)")
            Text("Gesture: \(appState.gestureState.rawValue)")
            Divider()
            Button(appState.isTracking ? "Stop Tracking" : "Start Tracking") {
                appState.toggleTracking()
            }
            .keyboardShortcut("t")

            Button("Emergency Stop") {
                appState.emergencyStop()
            }
            .keyboardShortcut("e")

            Divider()
            Button("Calibrate...") {
                NSApplication.shared.activate(ignoringOtherApps: true)
                openWindow(id: "dashboard")
                appState.showCalibrationSheet = true
            }
            Button("Open Dashboard") {
                NSApplication.shared.activate(ignoringOtherApps: true)
                openWindow(id: "dashboard")
            }
            SettingsLink {
                Text("Settings...")
            }
            .keyboardShortcut(",")

            Divider()
            Button("Quit AirCursor") {
                appState.emergencyStop()
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        } label: {
            Label(
                "AirCursor",
                systemImage: menuBarIconName
            )
        }
    }

    private var menuBarIconName: String {
        switch appState.gestureState {
        case .emergencyStop:
            "hand.raised.slash.fill"
        case .paused:
            "pause.circle.fill"
        default:
            appState.isTracking ? "hand.raised.fill" : "hand.raised"
        }
    }
}
