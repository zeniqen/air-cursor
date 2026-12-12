import Foundation

/// Persists and loads AirCursor preferences via UserDefaults.
public final class SettingsManager {
    private let defaults: UserDefaults
    private let storageKey: String

    public init(
        defaults: UserDefaults = .standard,
        storageKey: String = "com.aircursor.settings.v2"
    ) {
        self.defaults = defaults
        self.storageKey = storageKey
    }

    public func load() -> AppSettings {
        guard
            let data = defaults.data(forKey: storageKey),
            let decoded = try? JSONDecoder().decode(AppSettings.self, from: data)
        else {
            return .default
        }
        return decoded
    }

    public func save(_ settings: AppSettings) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: storageKey)
    }

    public func reset() {
        defaults.removeObject(forKey: storageKey)
    }
}
