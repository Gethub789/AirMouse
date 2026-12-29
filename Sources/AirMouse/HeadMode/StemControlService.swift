import AppKit
import CoreGraphics
import MediaPlayer
import AirCursorCore

/// Captures AirPods stem presses AND blocks media apps (YouTube, Chrome, Spotify, Music)
/// from playing/pausing/skipping while HEAD mode is active.
///
/// Uses two complementary mechanisms:
/// 1. `MPRemoteCommandCenter` + `MPNowPlayingInfoCenter` (re-claimed periodically).
/// 2. Session-level `CGEvent` tap on `systemDefined` subtype 8 (hardware media keys:
///    Play/Pause=16, Next=17/19, Previous=18/20) so stem presses are swallowed before
///    reaching browsers or media apps, and routed directly to AirMouse actions.
final class StemControlService {
    var onPress: ((Trigger) -> Void)?
    /// When true (default), installs an Accessibility event tap to swallow media keys.
    var blockMediaApps = true

    private(set) var isActive = false
    private(set) var mediaTapInstalled = false

    private var targets: [(MPRemoteCommand, Any)] = []
    private var lastTriggerTime: [Trigger: TimeInterval] = [:]
    private var claimTimer: Timer?
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    /// Debounce so MPRemoteCommandCenter + CGEvent tap never double-fire one stem press.
    static let debounce: TimeInterval = 0.35

    func start() {
        guard !isActive else { return }
        isActive = true

        let center = MPRemoteCommandCenter.shared()
        register(center.togglePlayPauseCommand, as: .stemSingle)
        register(center.playCommand, as: .stemSingle)
        register(center.pauseCommand, as: .stemSingle)
        register(center.nextTrackCommand, as: .stemDouble)
        register(center.previousTrackCommand, as: .stemTriple)

        // Disable secondary commands so they don't slip through to other apps.
        center.stopCommand.isEnabled = false
        center.skipForwardCommand.isEnabled = false
        center.skipBackwardCommand.isEnabled = false
        center.seekForwardCommand.isEnabled = false
        center.seekBackwardCommand.isEnabled = false
        center.changePlaybackPositionCommand.isEnabled = false
        center.likeCommand.isEnabled = false
        center.dislikeCommand.isEnabled = false
        center.bookmarkCommand.isEnabled = false

        publishNowPlaying()

        // Periodically re-assert Now Playing so browsers/videos don't steal stem presses.
        claimTimer?.invalidate()
        claimTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            guard let self, self.isActive else { return }
            self.publishNowPlaying()
        }

        if blockMediaApps {
            installMediaKeyTap()
        }
        DiagnosticLogger.shared.record("STEM", "Stem controls active (mediaKeyTap=\(mediaTapInstalled))")
    }

    func stop() {
        guard isActive else { return }
        isActive = false
        claimTimer?.invalidate()
        claimTimer = nil
        removeMediaKeyTap()

        for (command, target) in targets { command.removeTarget(target) }
        targets.removeAll()

        let info = MPNowPlayingInfoCenter.default()
        info.nowPlayingInfo = nil
        info.playbackState = .stopped
        DiagnosticLogger.shared.record("STEM", "Stem controls released — media keys restored")
    }

    deinit {
        removeMediaKeyTap()
        claimTimer?.invalidate()
    }

    private func register(_ command: MPRemoteCommand, as trigger: Trigger) {
        command.isEnabled = true
        let target = command.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.handle(trigger, source: "MPRemote") }
            return .success
        }
        targets.append((command, target))
    }

    fileprivate func handle(_ trigger: Trigger, source: String) {
        guard isActive else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if let prev = lastTriggerTime[trigger], now - prev < Self.debounce {
            return
        }
        lastTriggerTime[trigger] = now
        DiagnosticLogger.shared.record("STEM", "press=\(trigger.rawValue) via=\(source)")
        publishNowPlaying()
        onPress?(trigger)
    }

    private func publishNowPlaying() {
        let info = MPNowPlayingInfoCenter.default()
        info.nowPlayingInfo = [
            MPMediaItemPropertyTitle: "AirMouse",
            MPMediaItemPropertyArtist: "Stem control active",
            MPNowPlayingInfoPropertyPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyIsLiveStream: true,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        info.playbackState = .playing
    }

    // MARK: - Media Key CGEvent Tap (swallows play/pause/next/prev so Chrome/Music/Spotify stay quiet)

    private func installMediaKeyTap() {
        guard eventTap == nil, AXIsProcessTrusted() else { return }
        // NX_SYSDEFINED = 14
        let mask = CGEventMask(1 << 14)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let service = Unmanaged<StemControlService>.fromOpaque(userInfo).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let tap = service.eventTap { CGEvent.tapEnable(tap: tap, enable: true) }
                return Unmanaged.passUnretained(event)
            }
            guard let nsEvent = NSEvent(cgEvent: event),
                  nsEvent.type == .systemDefined,
                  nsEvent.subtype.rawValue == 8 else {
                return Unmanaged.passUnretained(event)
            }
            let data1 = nsEvent.data1
            let keyCode = (data1 & 0xFFFF0000) >> 16
            let keyFlags = data1 & 0x0000FFFF
            let keyState = (keyFlags & 0xFF00) >> 8
            let isKeyDown = (keyState == 0x0A)
            let isRepeat = (keyFlags & 0x1) != 0

            // NX_KEYTYPE_PLAY=16, NEXT=17, PREVIOUS=18, FAST=19, REWIND=20
            let mapped: Trigger?
            switch keyCode {
            case 16: mapped = .stemSingle
            case 17, 19: mapped = .stemDouble
            case 18, 20: mapped = .stemTriple
            default: mapped = nil
            }
            guard let trigger = mapped else {
                return Unmanaged.passUnretained(event)
            }
            if isKeyDown && !isRepeat {
                DispatchQueue.main.async { service.handle(trigger, source: "CGEventTap(\(keyCode))") }
            }
            // Swallow both down and up events so media apps never react!
            return nil
        }

        if let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: refcon
        ) {
            eventTap = tap
            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
            runLoopSource = source
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            mediaTapInstalled = true
        } else {
            mediaTapInstalled = false
            DiagnosticLogger.shared.record("STEM", "Media-key event tap could not be created (check Accessibility)")
        }
    }

    private func removeMediaKeyTap() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        runLoopSource = nil
        eventTap = nil
        mediaTapInstalled = false
    }
}
