import Foundation

/// Which mutually exclusive pointer mode AirMouse is running.
public enum AirMouseMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case head
    case `case`

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .head: return "HEAD"
        case .case: return "CASE"
        }
    }

    public var subtitle: String {
        switch self {
        case .head: return "AirPods worn in your ears"
        case .case: return "AirPods inside the closed case"
        }
    }

    public var opposite: AirMouseMode {
        self == .head ? .case : .head
    }
}

/// Shared status model reported by both HEAD and CASE mode controllers.
public enum ModeStatus: Equatable, Sendable {
    case stopped
    case starting(String)
    case waiting(String)
    case running(String)
    case paused(String)
    case error(String)

    public var isRunningOrWaiting: Bool {
        switch self {
        case .starting, .waiting, .running, .paused: return true
        case .stopped, .error: return false
        }
    }

    public var shortLabel: String {
        switch self {
        case .stopped: return "Off"
        case .starting(let s): return s
        case .waiting(let s): return s
        case .running(let s): return s
        case .paused(let s): return s.isEmpty ? "Paused" : s
        case .error(let s): return "Error: \(s)"
        }
    }

    public var isError: Bool {
        if case .error = self { return true }
        return false
    }
}

/// Shared Swift protocol implemented by both HeadModeController and CaseModeController.
@MainActor
public protocol PointerModeController: AnyObject {
    var mode: AirMouseMode { get }
    var status: ModeStatus { get }
    var isActive: Bool { get }
    var onStatusChange: ((ModeStatus) -> Void)? { get set }

    func start() async throws
    func pause()
    func resume()
    /// Must release held buttons, stop helpers/streams, and restore audio/cursor changes.
    func stop() async
}

/// Injectable safety hook called by ModeManager during every stop, switch, failure, and emergency stop.
@MainActor
public protocol SafetyCleaner: AnyObject {
    func releaseAllMouseButtons()
    func restoreAudioDevices()
    func restoreCursorSize()
}

/// Errors surfaced during mode switching or startup.
public enum AirMouseError: LocalizedError, Equatable {
    case switchFailed(target: AirMouseMode, reason: String)
    case missingPermission(String)
    case caseWarningsNotAccepted
    case airPods5ConsentRequired(modelDescription: String)
    case message(String)

    public var errorDescription: String? {
        switch self {
        case .switchFailed(let target, let reason):
            return "Couldn’t switch to \(target.displayName) mode: \(reason). Both modes were stopped and audio, cursor size, and mouse buttons were restored."
        case .missingPermission(let what):
            return "\(what) permission is required."
        case .caseWarningsNotAccepted:
            return "Please review and accept the Case Mode warnings before first use."
        case .airPods5ConsentRequired(let model):
            return "Confirmation is required before sending session commands to unverified \(model)."
        case .message(let text):
            return text
        }
    }
}
