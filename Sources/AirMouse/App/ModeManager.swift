import Foundation

/// Owns HEAD and CASE mode controllers and guarantees only one mode is active at a time.
/// Every switch fully stops the old mode, releases held buttons, restores audio and cursor
/// size, and only then starts the new mode. If starting fails, both modes are stopped and
/// everything is restored so nothing is ever left stuck.
@MainActor
public final class ModeManager: ObservableObject {
    public let head: PointerModeController
    public let `case`: PointerModeController
    private let safety: SafetyCleaner

    @Published public private(set) var activeMode: AirMouseMode?
    @Published public private(set) var status: ModeStatus = .stopped
    @Published public private(set) var lastError: String?
    @Published public private(set) var isSwitching = false
    @Published public private(set) var switchCount = 0

    public var onModeChange: ((AirMouseMode?, ModeStatus) -> Void)?

    public init(head: PointerModeController, caseMode: PointerModeController, safety: SafetyCleaner) {
        self.head = head
        self.`case` = caseMode
        self.safety = safety

        head.onStatusChange = { [weak self] newStatus in
            guard let self, self.activeMode == .head else { return }
            self.status = newStatus
            if case .error(let msg) = newStatus { self.lastError = msg }
            if case .stopped = newStatus { self.activeMode = nil }
            self.onModeChange?(self.activeMode, self.status)
        }
        caseMode.onStatusChange = { [weak self] newStatus in
            guard let self, self.activeMode == .case else { return }
            self.status = newStatus
            if case .error(let msg) = newStatus { self.lastError = msg }
            if case .stopped = newStatus { self.activeMode = nil }
            self.onModeChange?(self.activeMode, self.status)
        }
    }

    public func controller(for mode: AirMouseMode) -> PointerModeController {
        mode == .head ? head : `case`
    }

    public var activeController: PointerModeController? {
        activeMode.map(controller(for:))
    }

    /// Starts the requested mode, cleanly stopping the other mode first if needed.
    public func switchTo(_ target: AirMouseMode) async {
        guard !isSwitching else { return }
        if activeMode == target && controller(for: target).isActive {
            return
        }
        isSwitching = true
        lastError = nil
        defer { isSwitching = false }

        // 1. Always fully tear down both active states (old mode first), release buttons,
        //    restore audio devices and cursor size before starting the new mode.
        safety.releaseAllMouseButtons()
        if let current = activeMode {
            await controller(for: current).stop()
        } else {
            // Defensive: ensure neither controller is lingering active.
            if head.isActive { await head.stop() }
            if `case`.isActive { await `case`.stop() }
        }
        safety.releaseAllMouseButtons()
        safety.restoreAudioDevices()
        safety.restoreCursorSize()
        activeMode = nil
        status = .starting("Starting \(target.displayName) mode…")
        onModeChange?(nil, status)

        // 2. Start the target mode. On any failure, stop BOTH and restore everything.
        do {
            let next = controller(for: target)
            activeMode = target
            try await next.start()
            status = next.status
            if case .error(let msg) = status {
                await rollbackAfterFailure(target: target, error: AirMouseError.message(msg))
                return
            }
            if case .stopped = status {
                // Controller stopped immediately during start (e.g. missing device or cancelled alert).
                activeMode = nil
                onModeChange?(nil, .stopped)
                return
            }
            switchCount += 1
            onModeChange?(activeMode, status)
        } catch {
            await rollbackAfterFailure(target: target, error: error)
        }
    }

    /// Menu bar / Ctrl+Option+M toggle between HEAD and CASE mode.
    public func toggleMode(preferredWhenOff: AirMouseMode = .head) async {
        let next = activeMode?.opposite ?? preferredWhenOff
        await switchTo(next)
    }

    public func pauseOrResume() {
        guard let active = activeController else { return }
        if case .paused = active.status {
            active.resume()
        } else {
            safety.releaseAllMouseButtons()
            active.pause()
        }
    }

    public func stopAll() async {
        guard !isSwitching else {
            await emergencyStop()
            return
        }
        isSwitching = true
        defer { isSwitching = false }
        safety.releaseAllMouseButtons()
        await head.stop()
        await `case`.stop()
        safety.releaseAllMouseButtons()
        safety.restoreAudioDevices()
        safety.restoreCursorSize()
        activeMode = nil
        status = .stopped
        onModeChange?(nil, .stopped)
    }

    /// Emergency stop: unconditionally halts both modes, releases all mouse buttons,
    /// restores audio devices and cursor size.
    public func emergencyStop() async {
        safety.releaseAllMouseButtons()
        await head.stop()
        await `case`.stop()
        safety.releaseAllMouseButtons()
        safety.restoreAudioDevices()
        safety.restoreCursorSize()
        activeMode = nil
        status = .stopped
        lastError = nil
        onModeChange?(nil, .stopped)
    }

    public func clearError() {
        lastError = nil
        if case .error = status {
            status = .stopped
            onModeChange?(activeMode, status)
        }
    }

    private func rollbackAfterFailure(target: AirMouseMode, error: Error) async {
        safety.releaseAllMouseButtons()
        await head.stop()
        await `case`.stop()
        safety.releaseAllMouseButtons()
        safety.restoreAudioDevices()
        safety.restoreCursorSize()
        activeMode = nil
        let msg = AirMouseError.switchFailed(target: target, reason: error.localizedDescription).localizedDescription
        lastError = msg
        status = .error(msg)
        onModeChange?(nil, status)
    }
}
