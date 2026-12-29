import AppKit
import Foundation

// Shared enums & geometry helpers used by reused AirPointer CaseMode files.

enum SetupLink: Equatable {
    case idle, openLid, connecting, closeLid, turnUpright, holdStill, connected
}

enum ClosedCaseStep: Equatable {
    case openLid, closeLid, turnUpright, holdStill, calibrate, recenter
}

enum HomeControlPhase: Equatable {
    case needsInputs
    case connecting
    case needsAccessibility
    case closedCase(ClosedCaseStep)
    case ready
    case running
    case paused(String)
}

func screenPoint(_ normalized: CGPoint, bounds: CGRect) -> CGPoint {
    CGPoint(
        x: bounds.minX + 1 + normalized.x * (bounds.width - 2),
        y: bounds.minY + 1 + normalized.y * (bounds.height - 2)
    )
}

// Re-uses AirMouse's unified data directory for saved case state & diagnostics.
extension ClosedCaseAirPods {
    static var allPairedAppleAirPods: [ClosedCaseAirPods] = []
}

// Minimal stub so CaseLessons compiles cleanly with shared AirMouse assets.
enum PointerSettingsState {
    static let minimumSpeed = 0.4
    static let maximumSpeed = 2.4

    static func screenIndex(chosen: UInt32, current: Int, in ids: [UInt32]) -> Int {
        if let match = ids.firstIndex(of: chosen) { return match }
        return max(0, min(current, max(0, ids.count - 1)))
    }
}

extension NSScreen {
    var displayID: UInt32 {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}
