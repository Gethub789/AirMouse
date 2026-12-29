import Carbon.HIToolbox
import Foundation

/// Single global hotkey registry for AirMouse (Carbon hot keys require no Accessibility permission).
final class HotKeyRegistry {
    static let shared = HotKeyRegistry()

    private var handlers: [UInt32: () -> Void] = [:]
    private var refs: [EventHotKeyRef] = []
    private var eventHandler: EventHandlerRef?
    private static let signature: OSType = 0x414D_5345 // "AMSE"

    func register(id: UInt32, keyCode: Int, modifiers: Int, handler: @escaping () -> Void) {
        installHandlerIfNeeded()
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
        let status = RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), hotKeyID, GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else {
            DiagnosticLogger.shared.record("HOTKEY", "Hot key \(id) unavailable (status \(status)); another app may own it.")
            return
        }
        refs.append(ref)
        handlers[id] = handler
    }

    func unregisterAll() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs.removeAll()
        handlers.removeAll()
    }

    deinit {
        unregisterAll()
        if let eventHandler { RemoveEventHandler(eventHandler) }
    }

    fileprivate func fire(_ id: UInt32) {
        handlers[id]?()
    }

    private func installHandlerIfNeeded() {
        guard eventHandler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID
            )
            guard status == noErr else { return status }
            let manager = Unmanaged<HotKeyRegistry>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async { manager.fire(hotKeyID.id) }
            return noErr
        }, 1, &spec, context, &eventHandler)
    }
}

/// Resolved, clash-free keyboard shortcuts for AirMouse.
struct AirMouseHotKey {
    let id: UInt32
    let keyCode: Int
    let modifiers: Int
    let display: String
    let description: String

    static let ctrlOpt = controlKey | optionKey
    static let ctrlOptCmd = controlKey | optionKey | cmdKey

    static let toggleMode = AirMouseHotKey(id: 1, keyCode: kVK_ANSI_M, modifiers: ctrlOpt, display: "⌃⌥M", description: "Switch between HEAD and CASE mode")
    static let toggleTracking = AirMouseHotKey(id: 2, keyCode: kVK_ANSI_T, modifiers: ctrlOpt, display: "⌃⌥T", description: "Pause / resume active mode")
    static let scrollMode = AirMouseHotKey(id: 3, keyCode: kVK_ANSI_S, modifiers: ctrlOpt, display: "⌃⌥S", description: "Toggle scroll mode (HEAD mode)")
    static let recenter = AirMouseHotKey(id: 4, keyCode: kVK_ANSI_C, modifiers: ctrlOpt, display: "⌃⌥C", description: "Recenter cursor")
    static let drag = AirMouseHotKey(id: 5, keyCode: kVK_ANSI_D, modifiers: ctrlOpt, display: "⌃⌥D", description: "Start / drop drag (HEAD mode)")
    static let emergencyStop = AirMouseHotKey(id: 6, keyCode: kVK_ANSI_X, modifiers: ctrlOptCmd, display: "⌃⌥⌘X", description: "Emergency stop: halt both modes & restore everything")

    static let all = [toggleMode, toggleTracking, scrollMode, recenter, drag, emergencyStop]
}
