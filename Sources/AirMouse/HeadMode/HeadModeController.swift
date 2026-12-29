import AppKit
import Carbon.HIToolbox
import CoreBluetooth
import CoreMotion
import AirCursorCore

/// Live safety cleaner invoked by ModeManager during every stop, switch, failure, and emergency stop.
@MainActor
final class LiveSafetyCleaner: SafetyCleaner {
    func releaseAllMouseButtons() {
        CursorOutput.shared.releaseAllButtons()
    }

    func restoreAudioDevices() {
        AudioOutputGuard.shared.stop()
        AudioRouter.restorePreviousOutput()
    }

    func restoreCursorSize() {
        CursorSize.shared.restore()
    }
}

enum HeadTrackingSubMode: String {
    case pointer, scroll
    var title: String { self == .pointer ? "Pointer" : "Scroll" }
}

/// Live sensor readout for Head mode UI.
struct HeadLiveReadout: Equatable {
    var hasData = false
    var yaw = 0.0, pitch = 0.0, roll = 0.0
    var yawRate = 0.0, pitchRate = 0.0
    var relativeRoll = 0.0
}

/// Concrete `PointerModeController` for HEAD mode (reuses AirCursorCore + AirCursor services).
@MainActor
final class HeadModeController: ObservableObject, PointerModeController {
    let mode: AirMouseMode = .head
    var onStatusChange: ((ModeStatus) -> Void)?

    @Published private(set) var status: ModeStatus = .stopped {
        didSet {
            if status != oldValue { onStatusChange?(status) }
        }
    }
    @Published private(set) var trackingMode: HeadTrackingSubMode = .pointer
    @Published private(set) var isDragging = false
    @Published private(set) var motionStreaming = false
    @Published private(set) var live = HeadLiveReadout()
    @Published private(set) var lastTriggerDescription: String?
    @Published private(set) var lastNodDepth: Double?
    @Published private(set) var pairedHeadphones: [HeadphoneDevice] = []
    @Published private(set) var sampleCount = 0
    @Published private(set) var mediaTapActive = false

    var isActive: Bool { status.isRunningOrWaiting }

    var settings: AppSettings {
        didSet {
            guard settings != oldValue else { return }
            gestures.settings = settings.gestures
            dwell.settings = settings.dwell
            if !settings.dwell.enabled { cursorOverlay.hide() }
            if isActive { updateServices() }
        }
    }

    private let motion = HeadphoneMotionService()
    private let synth = CursorOutput.shared
    private let stem = StemControlService()
    private let keepAlive = AudioKeepAlive()
    private let bluetooth = BluetoothService()
    private let hud = HUDController()
    private let cursorOverlay = CursorOverlayController()
    private let screens = ScreenGeometry()

    private var differentiator = MotionDifferentiator()
    private var gestures: GestureDetector
    private var smoother = PointerSmoother()
    private var dwell: DwellDetector
    private var history = CursorHistory(capacity: 360)

    private var frameTimer: Timer?
    private var housekeepingTimer: Timer?
    private var lastFrame: TimeInterval?
    private var cursor: CGPoint?
    private var lastPosted: [CGPoint] = []
    private var lastFrameDelta: Double = 0
    private var scrollRemainder = Vec2.zero
    private var lastSampleHostTime: TimeInterval = 0
    private var lastLivePublish: TimeInterval = 0
    private var pausedByUser = false
    private var motionStartedAt: TimeInterval?
    private var lastMotionRestart: TimeInterval = 0
    private var motionRetryDelay: TimeInterval = 10
    private var motionRestartCount = 0
    private var probedAnchor = -1
    private var anchorClickable: Bool?
    private var pendingDwellClick = false
    private var active = false

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    init(settings: AppSettings = AppSettings()) {
        self.settings = settings
        self.gestures = GestureDetector(settings: settings.gestures)
        self.dwell = DwellDetector(settings: settings.dwell)

        motion.onSample = { [weak self] s in self?.handle(sample: s) }
        motion.onConnectionChange = { [weak self] connected in self?.headphonesChanged(connected: connected) }
        motion.onError = { [weak self] error in self?.motionFailed(error) }
        stem.onPress = { [weak self] trigger in self?.handle(trigger: trigger, gestureStart: nil) }
    }

    func start() async throws {
        guard CursorOutput.isTrusted else {
            CursorOutput.requestTrust()
            throw AirMouseError.missingPermission("Accessibility")
        }
        let auth = HeadphoneMotionService.authorizationStatus
        if auth == .denied || auth == .restricted {
            throw AirMouseError.missingPermission("Motion & Fitness")
        }

        active = true
        pausedByUser = false
        sampleCount = 0
        motionStreaming = false
        motionRestartCount = 0
        motionRetryDelay = 10
        differentiator.reset()
        gestures.reset()
        smoother.reset()
        dwell.reset()
        history.removeAll()
        cursor = nil
        lastFrame = nil
        scrollRemainder = .zero

        DiagnosticLogger.shared.beginSession(mode: .head, details: "motionAuth=\(auth.label)")
        if settings.routeAudioToHeadphones {
            AudioRouter.savePreviousOutputIfNeeded()
            routeAudioToHeadphonesIfNeeded()
        }
        refreshDevices(allowPrompt: true)
        updateServices()

        housekeepingTimer?.invalidate()
        housekeepingTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.housekeeping() }
        }
        updateStatusLabel()
        toast("HEAD mode on", symbol: "cursorarrow.motionlines")
    }

    func pause() {
        guard active else { return }
        pausedByUser = true
        releaseButtons()
        smoother.reset()
        dwell.reset()
        cursorOverlay.hide()
        frameTimer?.invalidate()
        frameTimer = nil
        updateStatusLabel()
        toast("HEAD mode paused", symbol: "pause.circle.fill")
    }

    func resume() {
        guard active else { return }
        pausedByUser = false
        differentiator.reset()
        smoother.reset()
        cursor = nil
        lastFrame = nil
        updateServices()
        updateStatusLabel()
        toast("HEAD mode resumed", symbol: "cursorarrow.motionlines")
    }

    func stop() async {
        let wasActive = active
        active = false
        pausedByUser = false
        releaseButtons()
        dwell.reset()
        cursorOverlay.hide()
        frameTimer?.invalidate()
        frameTimer = nil
        housekeepingTimer?.invalidate()
        housekeepingTimer = nil
        stem.stop()
        keepAlive.stop()
        motion.stop()
        motionStreaming = false
        AudioRouter.restorePreviousOutput()
        status = .stopped
        if wasActive {
            DiagnosticLogger.shared.endSession(mode: .head, reason: "stopped")
        }
    }

    func toggleScrollMode() {
        setSubMode(trackingMode == .pointer ? .scroll : .pointer)
    }

    func setSubMode(_ newMode: HeadTrackingSubMode) {
        guard newMode != trackingMode else { return }
        if isDragging { endDrag(at: cursor ?? synth.currentLocation()) }
        trackingMode = newMode
        scrollRemainder = .zero
        smoother.reset()
        dwell.reset()
        cursorOverlay.hide()
        updateStatusLabel()
        toast(newMode == .scroll ? "Scroll mode — turn head to scroll" : "Pointer mode",
              symbol: newMode == .scroll ? "arrow.up.and.down.circle.fill" : "cursorarrow")
    }

    func recenter() {
        let point = cursor ?? synth.currentLocation()
        let r = screens.display(containing: point)
        let center = CGPoint(x: r.midX, y: r.midY)
        cursor = center
        post(center)
        smoother.reset()
        gestures.resetTiltBaseline()
        toast("Recentered", symbol: "scope")
    }

    func toggleDrag() {
        guard active, !pausedByUser else { return }
        perform(.toggleDrag, at: cursor ?? synth.currentLocation())
    }

    func refreshDevices(allowPrompt: Bool = false) {
        guard allowPrompt || CBManager.authorization == .allowedAlways else { return }
        let devices = bluetooth.pairedHeadphones()
        if devices != pairedHeadphones {
            pairedHeadphones = devices
        }
    }

    @discardableResult
    func routeAudioToHeadphonesIfNeeded() -> Bool {
        guard settings.routeAudioToHeadphones else { return false }
        let preferred = pairedHeadphones.first(where: \.isConnected)?.name ?? pairedHeadphones.first?.name
        guard let target = AudioRouter.headphoneOutput(preferredName: preferred) else {
            DiagnosticLogger.shared.record("HEAD_AUDIO", "No AirPods audio output found yet")
            return false
        }
        if AudioRouter.defaultOutput()?.id == target.id { return true }
        let ok = AudioRouter.setDefaultOutput(target)
        DiagnosticLogger.shared.record("HEAD_AUDIO", "Route Mac output to \(target.name): \(ok ? "ok" : "failed")")
        if ok { motionStartedAt = Self.now }
        return ok
    }

    private func updateServices() {
        guard active else { return }
        let wantMotion = !pausedByUser || settings.actions.headGestureCanToggleTracking
        if wantMotion {
            if !motion.isActive { motionStartedAt = Self.now }
            motion.start()
        } else {
            motion.stop()
            motionStreaming = false
        }

        if settings.stemControlsEnabled {
            stem.blockMediaApps = true
            stem.start()
        } else {
            stem.stop()
        }
        mediaTapActive = stem.mediaTapInstalled

        if settings.keepAudioRouteActive && (wantMotion || settings.stemControlsEnabled) {
            keepAlive.start()
        } else {
            keepAlive.stop()
        }

        if !pausedByUser {
            if frameTimer == nil {
                let timer = Timer(timeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.frame() }
                }
                RunLoop.main.add(timer, forMode: .common)
                frameTimer = timer
            }
        } else {
            frameTimer?.invalidate()
            frameTimer = nil
        }
    }

    func connectHeadphone(_ device: HeadphoneDevice) {
        Task {
            let ok = await bluetooth.connect(address: device.id)
            refreshDevices()
            if ok {
                DiagnosticLogger.shared.record("HEAD_BT", "Connected to \(device.name)")
                if active { routeAudioToHeadphonesIfNeeded(); motion.start() }
            }
        }
    }

    func performTestAction(_ action: PointerAction) {
        guard CursorOutput.isTrusted else { CursorOutput.requestTrust(); return }
        let pt = cursor ?? synth.currentLocation()
        perform(action, at: pt)
    }

    private func updateStatusLabel() {
        guard active else { status = .stopped; return }
        if pausedByUser { status = .paused("HEAD paused"); return }
        if !motionStreaming { status = .waiting("Waiting for AirPods motion…"); return }
        if isDragging { status = .running("Dragging (HEAD)"); return }
        status = .running(trackingMode == .scroll ? "Scrolling (HEAD)" : "Tracking head")
    }

    private func housekeeping() {
        guard active else { return }
        refreshDevices()
        let now = Self.now
        if motionStreaming, now - lastSampleHostTime > 1.5 {
            motionStreaming = false
            smoother.reset()
            releaseButtons()
            updateStatusLabel()
            DiagnosticLogger.shared.record("HEAD_MOTION", "Motion samples stopped arriving")
        }
        if motion.isActive, !motionStreaming, !pausedByUser,
           let started = motionStartedAt, now - started > motionRetryDelay,
           now - lastMotionRestart > motionRetryDelay {
            lastMotionRestart = now
            motionRestartCount += 1
            DiagnosticLogger.shared.record("HEAD_MOTION", "Restarting motion stream (attempt \(motionRestartCount))")
            motionRetryDelay = min(motionRetryDelay * 2, 60)
            routeAudioToHeadphonesIfNeeded()
            motion.restart()
        }
    }

    private func headphonesChanged(connected: Bool) {
        refreshDevices()
        if connected {
            if active && !pausedByUser { routeAudioToHeadphonesIfNeeded() }
            differentiator.reset()
            gestures.resetTiltBaseline()
            DiagnosticLogger.shared.record("HEAD_BT", "AirPods head-tracking link connected")
        } else {
            motionStreaming = false
            smoother.reset()
            releaseButtons()
            updateStatusLabel()
            DiagnosticLogger.shared.record("HEAD_BT", "AirPods head-tracking link disconnected")
        }
    }

    private func motionFailed(_ error: Error) {
        DiagnosticLogger.shared.record("HEAD_ERROR", error.localizedDescription)
        if HeadphoneMotionService.authorizationStatus == .denied {
            status = .error("Motion access denied in System Settings.")
        }
    }

    private func handle(sample: MotionSample) {
        let hostNow = Self.now
        lastSampleHostTime = hostNow
        sampleCount += 1
        DiagnosticLogger.shared.noteSample()

        if !motionStreaming {
            motionStreaming = true
            motionRetryDelay = 10
            DiagnosticLogger.shared.record("HEAD_MOTION", "Live samples arriving")
            updateStatusLabel()
        }

        let enabled = settings.actions.enabledHeadGestures
        if let event = gestures.process(sample, enabled: enabled) {
            DiagnosticLogger.shared.record("HEAD_GESTURE", "\(event.gesture.rawValue) (\(String(format: "%.1f", event.magnitude))°)")
            if event.gesture == .nod { lastNodDepth = event.magnitude }
            let start = event.startTime + (hostNow - sample.timestamp)
            handle(trigger: Trigger(event.gesture), gestureStart: start)
        }

        guard let rates = differentiator.push(sample) else { return }
        let rollDegrees = AngleMath.degrees(sample.roll)
        if active && !pausedByUser {
            smoother.setTarget(PointerMapper.cursorVelocity(rates: rates, settings: settings.pointer), at: hostNow)
        }
        if hostNow - lastLivePublish > 0.1 {
            lastLivePublish = hostNow
            live = HeadLiveReadout(
                hasData: true,
                yaw: AngleMath.degrees(sample.yaw),
                pitch: AngleMath.degrees(sample.pitch),
                roll: rollDegrees,
                yawRate: rates.yaw,
                pitchRate: rates.pitch,
                relativeRoll: gestures.relativeRoll(rollDegrees)
            )
        }
    }

    private func frame() {
        guard active, !pausedByUser else { return }
        let now = Self.now
        let dt = min(max(now - (lastFrame ?? now), 0), 0.05)
        lastFrame = now

        let delta = smoother.step(now: now, dt: dt, smoothing: settings.pointer.smoothing)
        syncCursorWithSystem()
        guard var position = cursor else { return }

        switch trackingMode {
        case .pointer:
            if delta.length > 0.01 {
                let next = screens.clamp(CGPoint(x: position.x + delta.x, y: position.y + delta.y), from: position)
                lastFrameDelta = hypot(next.x - position.x, next.y - position.y)
                position = next
                cursor = next
                post(next)
            } else {
                lastFrameDelta = 0
            }
        case .scroll:
            scrollRemainder += delta * (1.25 * settings.pointer.scrollSpeed)
            let sx = scrollRemainder.x.rounded(.towardZero)
            let sy = scrollRemainder.y.rounded(.towardZero)
            if sx != 0 || sy != 0 {
                scrollRemainder -= Vec2(sx, sy)
                let sign: Double = settings.pointer.invertScroll ? 1 : -1
                synth.scroll(vertical: Int32(sy * sign), horizontal: Int32(sx * sign))
            }
        }

        history.append(Vec2(position.x, position.y), at: now)

        if trackingMode == .pointer, settings.dwell.enabled, settings.actions[.dwell] != .none,
           motionStreaming, !isDragging,
           CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) >= 1.5 {
            let update = dwell.update(position: Vec2(position.x, position.y), time: now)
            var progress = update.progress
            var fired = update.fired
            if settings.dwell.smart {
                // Probe immediately when the cursor rests somewhere new (not after revealFraction)
                // so slow Chrome/Electron renderers answer before the dwell timer finishes.
                let anchor = dwell.anchorID
                if probedAnchor != anchor {
                    probedAnchor = anchor
                    anchorClickable = nil
                    pendingDwellClick = false
                    ClickableProbe.check(position) { [weak self] clickable in
                        guard let self, self.probedAnchor == anchor else { return }
                        self.anchorClickable = clickable
                        if self.pendingDwellClick && clickable {
                            self.pendingDwellClick = false
                            self.handle(trigger: .dwell, gestureStart: nil)
                        } else if !clickable {
                            self.pendingDwellClick = false
                        }
                    }
                }
                if anchorClickable == nil && fired {
                    pendingDwellClick = true
                    fired = false
                } else if anchorClickable != true {
                    progress = nil
                    fired = false
                }
            }
            cursorOverlay.update(dwellProgress: progress, at: position)
            if fired { handle(trigger: .dwell, gestureStart: nil) }
        } else {
            pendingDwellClick = false
            cursorOverlay.update(dwellProgress: nil, at: position)
        }
    }

    private func syncCursorWithSystem() {
        let actual = synth.currentLocation()
        guard let ours = cursor else {
            cursor = actual
            lastPosted = [actual]
            return
        }
        let tolerance = max(6, lastFrameDelta * 2 + 6)
        let candidates = lastPosted.isEmpty ? [ours] : lastPosted
        if !candidates.contains(where: { hypot($0.x - actual.x, $0.y - actual.y) <= tolerance }) {
            cursor = actual
            lastPosted = [actual]
            smoother.reset()
            dwell.reset()
        }
    }

    private func post(_ point: CGPoint) {
        synth.move(to: point)
        lastPosted.append(point)
        if lastPosted.count > 3 { lastPosted.removeFirst(lastPosted.count - 3) }
    }

    private func handle(trigger: Trigger, gestureStart: TimeInterval?) {
        let action = settings.actions[trigger]
        guard action != .none else { return }
        guard active else { return }
        if pausedByUser && action != .toggleTracking { return }

        var point = cursor ?? synth.currentLocation()
        if let start = gestureStart, !pausedByUser, trackingMode == .pointer,
           let before = history.position(at: start - 0.06) {
            point = CGPoint(x: before.x, y: before.y)
            cursor = point
            post(point)
            smoother.reset()
        }

        lastTriggerDescription = "\(trigger.displayName) → \(action.displayName)"
        perform(action, at: point)
    }

    private func perform(_ action: PointerAction, at point: CGPoint) {
        switch action {
        case .none: return
        case .leftClick:
            if isDragging { endDrag(at: point) } else {
                synth.click(.left, at: point)
                if settings.showClickPulse { cursorOverlay.pulse(at: point) }
            }
        case .rightClick:
            if isDragging { endDrag(at: point) }
            synth.click(.right, at: point)
            if settings.showClickPulse { cursorOverlay.pulse(at: point) }
        case .doubleClick:
            if isDragging { endDrag(at: point) }
            synth.click(.left, at: point, count: 2)
            if settings.showClickPulse { cursorOverlay.pulse(at: point) }
        case .middleClick:
            synth.click(.center, at: point)
            if settings.showClickPulse { cursorOverlay.pulse(at: point) }
        case .toggleDrag:
            if isDragging { endDrag(at: point) } else { beginDrag(at: point) }
        case .toggleScrollMode:
            toggleScrollMode()
        case .toggleTracking:
            if pausedByUser { resume() } else { pause() }
        case .recenter:
            recenter()
        case .missionControl, .appWindows, .previousSpace, .nextSpace, .back, .forward, .screenshot:
            if let sc = action.keyShortcut {
                synth.keyStroke(sc.key, flags: sc.flags)
                toast(action.displayName, symbol: action.symbol)
            }
        }
        if action.isClick { dwell.reset() }
    }

    private func beginDrag(at point: CGPoint) {
        synth.leftDown(at: point)
        isDragging = true
        if settings.showClickPulse { cursorOverlay.pulse(at: point) }
        updateStatusLabel()
        toast("Dragging — click again to drop", symbol: "hand.draw.fill")
    }

    private func endDrag(at point: CGPoint) {
        synth.leftUp(at: point)
        isDragging = false
        if settings.showClickPulse { cursorOverlay.pulse(at: point) }
        updateStatusLabel()
    }

    private func releaseButtons() {
        synth.releaseAllButtons(at: cursor ?? synth.currentLocation())
        isDragging = false
    }

    private func toast(_ text: String, symbol: String) {
        guard settings.showHUD else { return }
        hud.show(text, symbol: symbol, near: cursor ?? synth.currentLocation())
    }
}

extension PointerAction {
    var keyShortcut: (key: CGKeyCode, flags: CGEventFlags)? {
        let arrow: CGEventFlags = [.maskSecondaryFn, .maskNumericPad]
        switch self {
        case .missionControl: return (CGKeyCode(kVK_UpArrow), arrow.union(.maskControl))
        case .appWindows: return (CGKeyCode(kVK_DownArrow), arrow.union(.maskControl))
        case .previousSpace: return (CGKeyCode(kVK_LeftArrow), arrow.union(.maskControl))
        case .nextSpace: return (CGKeyCode(kVK_RightArrow), arrow.union(.maskControl))
        case .back: return (CGKeyCode(kVK_ANSI_LeftBracket), .maskCommand)
        case .forward: return (CGKeyCode(kVK_ANSI_RightBracket), .maskCommand)
        case .screenshot: return (CGKeyCode(kVK_ANSI_5), [.maskCommand, .maskShift])
        default: return nil
        }
    }

    var symbol: String {
        switch self {
        case .none: "circle.slash"
        case .leftClick: "cursorarrow.click"
        case .rightClick: "contextualmenu.and.cursorarrow"
        case .doubleClick: "cursorarrow.click.2"
        case .middleClick: "computermouse"
        case .toggleDrag: "hand.draw"
        case .toggleScrollMode: "arrow.up.and.down"
        case .toggleTracking: "pause.circle"
        case .recenter: "scope"
        case .missionControl: "rectangle.3.group"
        case .appWindows: "macwindow.on.rectangle"
        case .previousSpace: "arrow.left.square"
        case .nextSpace: "arrow.right.square"
        case .back: "chevron.backward"
        case .forward: "chevron.forward"
        case .screenshot: "camera.viewfinder"
        }
    }
}
