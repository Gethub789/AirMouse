import Foundation
import AirCursorCore

/// Unified persistent settings for AirMouse (stored locally in UserDefaults).
struct AirMouseSettings: Codable, Equatable, Sendable {
    var head = AppSettings()

    // Mode preferences
    var lastMode: AirMouseMode = .head
    var caseWarningsAccepted: Bool = false

    // AirPods 5 experimental support (default OFF per spec)
    var experimentalAirPods5: Bool = false
    /// Saved only when the user explicitly confirmed mutating session commands for a specific AirPods 5 product ID.
    var consentedAirPods5ProductIDs: [String] = []
    /// Optional product IDs captured from real `system_profiler` output on the user's Mac (never guessed).
    var diagnosticModeEnabled: Bool = false

    // Case mode preferences (mirrors AirPointer's PointerSettingsState)
    var caseSpeed: Double = 1.0
    var caseClickSound: Bool = true
    var caseDragLock: Bool = true
    var caseBackTap: Bool = true
    var caseTwistScroll: Bool = true
    var caseScrollReverse: Bool = false
    var caseTapDirection: [Double]? = nil
    var caseScreenIndex: Int = 0
    var caseScreenID: UInt32 = 0
    var macAudioProtection: Bool = true

    static let storageKey = "AirMouse.settings.v1"

    static func load(from defaults: UserDefaults = .standard) -> AirMouseSettings {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(AirMouseSettings.self, from: data) else {
            return AirMouseSettings()
        }
        var copy = decoded
        copy.head = decoded.head.migrated()
        copy.head.checkForUpdates = false // AirMouse makes zero network requests.
        return copy
    }

    func save(to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.storageKey)
    }
}
