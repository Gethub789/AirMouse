import AppKit
import Foundation

/// Concrete `PointerModeController` for CASE mode (wraps AirPointer's ClosedCaseSession,
/// three-dot CaseCalibrator, AudioOutputGuard, CursorSize, and safety warnings).
@MainActor
final class CaseModeController: ObservableObject, PointerModeController {
    let mode: AirMouseMode = .case
    var onStatusChange: ((ModeStatus) -> Void)?

    /// Return `true` if user explicitly accepts AirPointer's "Before you use it" warnings.
    var requestFirstUseWarnings: (() -> Bool)?
    /// Return `true` if user explicitly consents to sending session commands to an unverified AirPods 5 pair.
    var requestAirPods5Consent: ((ClosedCaseAirPods) -> Bool)?
    /// Called when a session drops (e.g., ~30-minute lid-close limit) so UI shows a reconnect prompt.
    var onReconnectSuggested: ((String) -> Void)?

    @Published private(set) var status: ModeStatus = .stopped {
        didSet {
            if status != oldValue { onStatusChange?(status) }
        }
    }
    @Published private(set) var stage: ClosedCaseStage = .off
    @Published private(set) var holdProgress: Double = 0
    @Published private(set) var aimPoint = CGPoint(x: 0.5, y: 0.5)
    @Published private(set) var detectedDeviceDescription: String = "—"

    var isActive: Bool {
        session?.isActive == true || status.isRunningOrWaiting
    }

    var warningsAccepted: Bool = false
    var experimentalAirPods5: Bool = false {
        didSet {
            UserDefaults.standard.set(experimentalAirPods5, forKey: ClosedCaseAirPods.experimentalAirPods5DefaultKey)
        }
    }
    var consentedProductIDs: Set<String> = []
    var speed: Double = 1.0 { didSet { session?.speed = speed } }
    var clickSound: Bool = true { didSet { session?.clickSound = clickSound } }
    var dragLockOn: Bool = true { didSet { session?.dragLockOn = dragLockOn } }
    var backTapOn: Bool = true { didSet { session?.backTapOn = backTapOn } }
    var twistScrollOn: Bool = true { didSet { session?.twistScrollOn = twistScrollOn } }
    var scrollReverse: Bool = false { didSet { session?.scrollReverse = scrollReverse } }
    var screenIndex: Int = 0 { didSet { session?.refreshDisplays(selecting: screenIndex) } }
    var macAudioProtection: Bool = true { didSet { AudioOutputGuard.shared.protects = macAudioProtection } }

    private(set) var session: ClosedCaseSession?
    private lazy var calibrator = CaseCalibrator()
    private var calibrationDeclined = false
    private var stoppingContinuations: [CheckedContinuation<Void, Never>] = []

    init() {
        calibrator.onCancel = { [weak self] in
            self?.calibrationDeclined = true
        }
    }

    func start() async throws {
        guard CursorOutput.isTrusted else {
            CursorOutput.requestTrust()
            throw AirMouseError.missingPermission("Accessibility")
        }
        if !warningsAccepted {
            guard requestFirstUseWarnings?() == true else {
                throw AirMouseError.caseWarningsNotAccepted
            }
            warningsAccepted = true
        }

        // Stop any stale session first.
        if let old = session, old.isActive {
            await stop()
        }

        AudioOutputGuard.shared.protects = macAudioProtection
        let newSession = ClosedCaseSession()
        newSession.speed = speed
        newSession.clickSound = clickSound
        newSession.dragLockOn = dragLockOn
        newSession.backTapOn = backTapOn
        newSession.twistScrollOn = twistScrollOn
        newSession.scrollReverse = scrollReverse
        newSession.screenIndex = screenIndex
        newSession.pointsWhenReady = false

        newSession.onConsentRequired = { [weak self] pair in
            guard let self else { return false }
            if self.consentedProductIDs.contains(pair.productIDHex) {
                return true
            }
            let ok = self.requestAirPods5Consent?(pair) ?? false
            if ok { self.consentedProductIDs.insert(pair.productIDHex) }
            return ok
        }

        newSession.onPoint = { [weak self] point in
            self?.aimPoint = point
        }

        newSession.onFrame = { [weak self] frame in
            if self?.calibrator.closedCase != nil {
                self?.calibrator.feed(frame)
            }
        }

        newSession.onUpdate = { [weak self] s in
            guard let self, self.session === s else { return }
            self.stage = s.stage
            self.holdProgress = s.holdProgress
            if let pair = s.selectedPair {
                self.detectedDeviceDescription = "\(pair.title) (\(pair.productIDHex), fw \(pair.firmwareVersion ?? "?"))"
            }
            if s.stage == .calibrating {
                self.presentCalibrationIfNeeded(s)
            } else if self.calibrator.closedCase != nil && !s.calibrated {
                let declined = self.calibrationDeclined
                self.calibrator.cancel()
                self.calibrationDeclined = declined
            }
            self.updateStatus(from: s)
        }

        newSession.onEnded = { [weak self] reason in
            guard let self else { return }
            let lost = self.session?.lostContact == true
            self.stage = .off
            self.holdProgress = 0
            CursorOutput.shared.releaseAllButtons()
            CursorSize.shared.restore()
            AudioOutputGuard.shared.sessionEnded()
            let continuations = self.stoppingContinuations
            self.stoppingContinuations.removeAll()
            for c in continuations { c.resume() }
            if let reason, !reason.isEmpty {
                self.status = .error(reason)
                if lost {
                    self.onReconnectSuggested?(reason)
                }
            } else {
                self.status = .stopped
            }
        }

        calibrationDeclined = false
        session = newSession
        status = .starting("Looking for AirPods…")
        newSession.beginSession()
    }

    func pause() {
        CursorOutput.shared.releaseAllButtons()
        session?.pause("CASE paused")
        CursorSize.shared.restore()
        status = .paused("CASE paused")
    }

    func resume() {
        guard let session, session.isActive else { return }
        session.resumeCursor()
        updateStatus(from: session)
    }

    func confirmLidClosed() {
        session?.confirmLidClosed()
    }

    func recenter() {
        session?.recenter()
    }

    func recalibrate() {
        calibrationDeclined = false
        session?.recalibrate()
        if let session, session.stage == .calibrating {
            presentCalibrationIfNeeded(session)
        }
    }

    func stop() async {
        calibrator.cancel()
        CursorOutput.shared.releaseAllButtons()
        guard let session, session.isActive else {
            CursorSize.shared.restore()
            AudioOutputGuard.shared.stop()
            stage = .off
            status = .stopped
            return
        }
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            stoppingContinuations.append(cont)
            session.disconnect()
            // Hard safety timeout so a mode switch can never hang forever.
            DispatchQueue.main.asyncAfter(deadline: .now() + 8.0) { [weak self] in
                guard let self, !self.stoppingContinuations.isEmpty else { return }
                let pending = self.stoppingContinuations
                self.stoppingContinuations.removeAll()
                CursorOutput.shared.releaseAllButtons()
                CursorSize.shared.restore()
                AudioOutputGuard.shared.stop()
                pending.forEach { $0.resume() }
            }
        }
        CursorOutput.shared.releaseAllButtons()
        CursorSize.shared.restore()
        AudioOutputGuard.shared.stop()
        self.session = nil
        stage = .off
        status = .stopped
    }

    func presentCalibrationIfNeeded(_ s: ClosedCaseSession) {
        guard !calibrator.isActive, !calibrationDeclined else { return }
        calibrator.closedCase = { [weak s] center, right, up in
            guard let s else {
                throw LessonError.message("The case lost its connection. Connect again, then open the lid.")
            }
            try s.applyCalibration(center: center, right: right, up: up)
        }
        calibrator.closedCenter = s.centerOnly ? { [weak s] center in
            guard let s else {
                throw LessonError.message("The case lost its connection. Connect again, then open the lid.")
            }
            return try s.applyCenter(center)
        } : nil
        let targetScreen = NSScreen.screens.indices.contains(screenIndex) ? NSScreen.screens[screenIndex] : NSScreen.main
        calibrator.show(on: targetScreen)
    }

    private func updateStatus(from s: ClosedCaseSession) {
        switch s.stage {
        case .off: status = .stopped
        case .openLid: status = .waiting("Open the lid (both AirPods inside)")
        case .connecting: status = .starting("Connecting to case…")
        case .closeLid: status = .waiting("Close the lid (or click Confirm)")
        case .settling: status = .waiting("Turn the closed case upright")
        case .holding: status = .waiting("Hold case still on a flat surface")
        case .calibrating: status = .waiting("Point at the 3 calibration dots")
        case .ready: status = .paused("Ready — press Resume or Start Pointing")
        case .pointing: status = .running("Pointing (CASE)")
        }
    }
}
