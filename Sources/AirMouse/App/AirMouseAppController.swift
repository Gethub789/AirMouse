import AppKit
import CoreBluetooth
import CoreMotion
import Foundation
import SwiftUI
import AirCursorCore

@MainActor
final class AirMouseAppController: ObservableObject {
    static let shared = AirMouseAppController()

    @Published var settings: AirMouseSettings {
        didSet {
            guard settings != oldValue else { return }
            settings.save()
            syncSettingsToControllers()
        }
    }

    @Published private(set) var activeMode: AirMouseMode?
    @Published private(set) var status: ModeStatus = .stopped
    @Published private(set) var lastError: String?
    @Published private(set) var isSwitching = false
    @Published private(set) var switchCount = 0
    @Published private(set) var accessibilityTrusted = CursorOutput.isTrusted
    @Published private(set) var motionAuthorization: CMAuthorizationStatus = HeadphoneMotionService.authorizationStatus
    @Published private(set) var bluetoothSurveyText: String = "Press “Scan AirPods” to inspect paired devices."
    @Published private(set) var detectedAirPodsSummary: String = "None scanned yet"
    @Published private(set) var liveSampleRateHz: Double = 0
    @Published private(set) var diagnosticsLogText: String = ""
    @Published private(set) var reconnectPrompt: String?

    let headController: HeadModeController
    let caseController: CaseModeController
    let safetyCleaner: LiveSafetyCleaner
    let modeManager: ModeManager

    var windowOpener: ((String) -> Void)?
    private var housekeepingTimer: Timer?
    private var started = false

    private init() {
        let loaded = AirMouseSettings.load()
        settings = loaded
        headController = HeadModeController(settings: loaded.head)
        caseController = CaseModeController()
        safetyCleaner = LiveSafetyCleaner()
        modeManager = ModeManager(head: headController, caseMode: caseController, safety: safetyCleaner)

        syncSettingsToControllers()

        modeManager.onModeChange = { [weak self] mode, newStatus in
            guard let self else { return }
            self.activeMode = mode
            self.status = newStatus
            self.lastError = self.modeManager.lastError
            self.isSwitching = self.modeManager.isSwitching
            self.switchCount = self.modeManager.switchCount
        }

        caseController.requestFirstUseWarnings = { [weak self] in
            guard let self else { return false }
            NSApp.activate(ignoringOtherApps: true)
            let accepted = Self.presentCaseModeWarningsAlert()
            if accepted {
                self.settings.caseWarningsAccepted = true
            } else {
                DiagnosticLogger.shared.record("CASE_START", "First-use warnings declined or dismissed")
            }
            return accepted
        }

        caseController.requestAirPods5Consent = { [weak self] pair in
            guard let self else { return false }
            NSApp.activate(ignoringOtherApps: true)
            let ok = Self.presentAirPods5ConsentAlert(for: pair)
            if ok && !self.settings.consentedAirPods5ProductIDs.contains(pair.productIDHex) {
                self.settings.consentedAirPods5ProductIDs.append(pair.productIDHex)
            } else if !ok {
                DiagnosticLogger.shared.record("CASE_START", "AirPods 5 consent declined for \(pair.productIDHex)")
            }
            return ok
        }

        caseController.onReconnectSuggested = { [weak self] reason in
            self?.reconnectPrompt = reason
        }
    }

    func start() {
        guard !started else { return }
        started = true

        // Recover any state left behind after a force quit or crash.
        CursorOutput.shared.releaseAllButtons()
        CursorSize.shared.restore()
        AudioOutputGuard.shared.restoreAfterCrash()
        AudioRouter.restorePreviousOutput()

        DispatchQueue.global(qos: .utility).async {
            pruneClosedCaseSessions(in: ClosedCaseSession.pointerSessions, keeping: ClosedCaseSession.keptSessions)
        }

        registerHotKeys()

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.safetyCleaner.releaseAllMouseButtons()
                self?.modeManager.activeController?.pause()
                DiagnosticLogger.shared.record("SYSTEM", "Mac going to sleep — buttons released and active mode paused")
            }
        }

        housekeepingTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshStatusSnapshot() }
        }
        refreshStatusSnapshot()
        DiagnosticLogger.shared.record("APP", "AirMouse launched (\(SystemInfo.summary))")
    }

    func shutdown() {
        HotKeyRegistry.shared.unregisterAll()
        housekeepingTimer?.invalidate()
        housekeepingTimer = nil
        safetyCleaner.releaseAllMouseButtons()
        caseController.session?.shutdown()
        CursorSize.shared.restore()
        AudioOutputGuard.shared.stop()
        AudioRouter.restorePreviousOutput()
    }

    // MARK: - User Actions

    func switchTo(_ mode: AirMouseMode) {
        reconnectPrompt = nil
        settings.lastMode = mode
        Task { await modeManager.switchTo(mode) }
    }

    func toggleMode() {
        let next = activeMode?.opposite ?? settings.lastMode.opposite
        switchTo(next)
    }

    func pauseOrResume() {
        modeManager.pauseOrResume()
    }

    func stopAll() {
        reconnectPrompt = nil
        Task { await modeManager.stopAll() }
    }

    func emergencyStop() {
        reconnectPrompt = nil
        DiagnosticLogger.shared.record("EMERGENCY", "Emergency stop triggered (⌃⌥⌘X)")
        Task { await modeManager.emergencyStop() }
    }

    func recenter() {
        switch activeMode {
        case .head: headController.recenter()
        case .case: caseController.recenter()
        case nil: break
        }
    }

    func clearError() {
        lastError = nil
        modeManager.clearError()
    }

    func requestAccessibility() {
        CursorOutput.requestTrust()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func requestMotionPermission() {
        let temp = HeadphoneMotionService()
        temp.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            temp.stop()
            self?.refreshStatusSnapshot()
        }
    }

    func scanBluetoothAirPods() {
        let includeExp = settings.experimentalAirPods5
        bluetoothSurveyText = "Scanning paired Bluetooth devices via system_profiler…"
        ClosedCaseAirPods.survey(includeExperimentalAirPods5: includeExp) { [weak self] survey in
            guard let self else { return }
            guard let survey else {
                self.bluetoothSurveyText = "Could not read Bluetooth devices from system_profiler."
                return
            }
            if !survey.poweredOn {
                self.bluetoothSurveyText = "Bluetooth is OFF on this Mac."
                self.detectedAirPodsSummary = "Bluetooth Off"
                return
            }
            if survey.pairs.isEmpty {
                self.bluetoothSurveyText = includeExp
                    ? "No paired AirPods found (including experimental AirPods 5 scan)."
                    : "No legacy AirPods Pro / AirPods 4 found. If you use AirPods 5, turn on “Experimental: AirPods 5” in Modes & General and scan again."
                self.detectedAirPodsSummary = "No AirPods found"
                return
            }
            var lines: [String] = []
            for p in survey.pairs {
                let conn = p.connected ? "Connected" : "Paired"
                let fw = p.firmwareVersion ?? "unknown"
                let line = "• \(p.title) | productID=\(p.productIDHex) | fw=\(fw) | \(conn) | experimental=\(p.isExperimentalAirPods5)"
                lines.append(line)
                DiagnosticLogger.shared.record("BT_SCAN", line)
            }
            self.bluetoothSurveyText = lines.joined(separator: "\n")
            self.detectedAirPodsSummary = survey.pairs.first.map { "\($0.title) (\($0.productIDHex))" } ?? "—"
        }
    }

    func refreshDiagnosticsLog() {
        liveSampleRateHz = DiagnosticLogger.shared.measuredSampleRateHz()
        diagnosticsLogText = DiagnosticLogger.shared.recentText()
    }

    func revealDiagnosticsFile() {
        NSWorkspace.shared.activateFileViewerSelecting([DiagnosticLogger.shared.exportURL()])
    }

    func copyDiagnosticsReport() {
        let report = """
        AirMouse Diagnostic Report
        \(SystemInfo.summary)
        Active mode: \(activeMode?.displayName ?? "OFF")
        Status: \(status.shortLabel)
        Experimental AirPods 5: \(settings.experimentalAirPods5)
        Live sample rate: \(String(format: "%.1f Hz", DiagnosticLogger.shared.measuredSampleRateHz()))

        --- Bluetooth Survey ---
        \(bluetoothSurveyText)

        --- Session Log ---
        \(DiagnosticLogger.shared.recentText())
        """
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report, forType: .string)
    }

    // MARK: - Menu Bar Presentation

    var menuBarSymbol: String {
        switch activeMode {
        case .head:
            if case .paused = status { return "airpods" }
            return headController.trackingMode == .scroll ? "arrow.up.and.down.circle" : "cursorarrow.motionlines"
        case .case:
            if case .paused = status { return "airpodspro.chargingcase.wireless" }
            return "dot.radiowaves.left.and.right"
        case nil:
            return status.isError ? "exclamationmark.triangle" : "cursorarrow"
        }
    }

    var menuBarTitle: String {
        switch activeMode {
        case .head: return "HEAD"
        case .case: return "CASE"
        case nil: return ""
        }
    }

    // MARK: - Sync & Hotkeys

    private func syncSettingsToControllers() {
        headController.settings = settings.head
        caseController.warningsAccepted = settings.caseWarningsAccepted
        caseController.experimentalAirPods5 = settings.experimentalAirPods5
        caseController.consentedProductIDs = Set(settings.consentedAirPods5ProductIDs)
        caseController.speed = settings.caseSpeed
        caseController.clickSound = settings.caseClickSound
        caseController.dragLockOn = settings.caseDragLock
        caseController.backTapOn = settings.caseBackTap
        caseController.twistScrollOn = settings.caseTwistScroll
        caseController.scrollReverse = settings.caseScrollReverse
        caseController.screenIndex = settings.caseScreenIndex
        caseController.macAudioProtection = settings.macAudioProtection
    }

    private func registerHotKeys() {
        let hk = HotKeyRegistry.shared
        hk.register(id: AirMouseHotKey.toggleMode.id, keyCode: AirMouseHotKey.toggleMode.keyCode, modifiers: AirMouseHotKey.toggleMode.modifiers) { [weak self] in
            self?.toggleMode()
        }
        hk.register(id: AirMouseHotKey.toggleTracking.id, keyCode: AirMouseHotKey.toggleTracking.keyCode, modifiers: AirMouseHotKey.toggleTracking.modifiers) { [weak self] in
            self?.pauseOrResume()
        }
        hk.register(id: AirMouseHotKey.scrollMode.id, keyCode: AirMouseHotKey.scrollMode.keyCode, modifiers: AirMouseHotKey.scrollMode.modifiers) { [weak self] in
            guard let self, self.activeMode == .head else { return }
            self.headController.toggleScrollMode()
        }
        hk.register(id: AirMouseHotKey.recenter.id, keyCode: AirMouseHotKey.recenter.keyCode, modifiers: AirMouseHotKey.recenter.modifiers) { [weak self] in
            self?.recenter()
        }
        hk.register(id: AirMouseHotKey.drag.id, keyCode: AirMouseHotKey.drag.keyCode, modifiers: AirMouseHotKey.drag.modifiers) { [weak self] in
            guard let self, self.activeMode == .head else { return }
            self.headController.toggleDrag()
        }
        hk.register(id: AirMouseHotKey.emergencyStop.id, keyCode: AirMouseHotKey.emergencyStop.keyCode, modifiers: AirMouseHotKey.emergencyStop.modifiers) { [weak self] in
            self?.emergencyStop()
        }
    }

    private func refreshStatusSnapshot() {
        accessibilityTrusted = CursorOutput.isTrusted
        motionAuthorization = HeadphoneMotionService.authorizationStatus
        activeMode = modeManager.activeMode
        status = modeManager.status
        isSwitching = modeManager.isSwitching
        switchCount = modeManager.switchCount
        liveSampleRateHz = DiagnosticLogger.shared.measuredSampleRateHz()
        if settings.diagnosticModeEnabled {
            diagnosticsLogText = DiagnosticLogger.shared.recentText()
        }
    }

    // MARK: - Safety & Consent Alerts

    /// Full "Before you use it" warnings from AirPointer, shown before the very first CASE mode use.
    private static func presentCaseModeWarningsAlertUnused() -> Bool { false }
    func openTapTest() {
        NSApp.activate(ignoringOtherApps: true)
        if tapTestWindow == nil {
            tapTestWindow = TapTestWindow { [weak self] in self?.caseController.session }
        }
        tapTestWindow?.show()
    }

    private var tapTestWindow: TapTestWindow?

    static func presentCaseModeWarningsAlert() -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Before you use Case Mode"
        alert.informativeText = """
        Case Mode relies on reverse-engineered AirPods behavior. Review these effects before continuing:

        • Case data (Pro 2/3): Ending a session uses up the diagnostic data stored on the case.
        • AirPods settings (Pro 2/3): Some AirPods connection settings stay as the session set them. We do not know yet if this lasts after the Bluetooth link resets.
        • Audio: Audio is moved off the AirPods during a session. Pro 2/3 connections also drop Bluetooth for a moment. Do not connect during a call.
        • Microphone: Sound and microphone are kept off all AirPods during a session and restored when it ends (or at next launch after a force quit).
        • Silent audio (Pro 2/3): Plays silence to keep the AirPods link active. You do not hear it.
        • Cursor size: A cursor smaller than 2× grows to 2× while pointing and returns afterward (uses a private macOS call).
        • Session length: On tested models, closed-case sessions end about 30 minutes after the lid closes. Open and close the lid to reconnect.

        AirMouse never modifies AirPods firmware and makes no network requests.
        """
        alert.addButton(withTitle: "I Understand — Start Case Mode")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// Explicit consent before sending mutating session commands to an unverified AirPods 5 pair.
    static func presentAirPods5ConsentAlert(for pair: ClosedCaseAirPods) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Confirm Experimental AirPods 5 Commands"
        alert.informativeText = """
        Device: \(pair.title)
        Product ID: \(pair.productIDHex)  •  Firmware: \(pair.firmwareVersion ?? "unknown")

        Starting a closed-case session on this unverified model sends these commands (same H2 path as AirPods 4 with ANC):
        • One Bluetooth reconnect and L2CAP PSM 0x1001 session setup (0x4d feature flags, 0x0f notification mask — write-only, not restored on exit)
        • Sensor start/stop requests (accelerometer & gyroscope)
        • MTIC keep-alive solicitations and ACK/Abandon (may consume staged diagnostic analytics on the case)

        AirMouse will NEVER write firmware. If closed-case motion does not work, Head Mode stays available and Diagnostics will show the exact failing step.
        """
        alert.addButton(withTitle: "Allow for \(pair.productIDHex)")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }
}
