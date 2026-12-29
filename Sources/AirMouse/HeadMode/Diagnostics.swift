import CoreMotion
import os

enum Diagnostics {
    static let log = Logger(subsystem: "local.airmouse", category: "head")
}

extension CMAuthorizationStatus {
    var label: String {
        switch self {
        case .notDetermined: "not asked yet"
        case .restricted: "restricted"
        case .denied: "denied"
        case .authorized: "allowed"
        @unknown default: "unknown"
        }
    }
}
