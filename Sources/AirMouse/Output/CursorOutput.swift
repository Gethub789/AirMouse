import AppKit
import CoreGraphics

/// Single CGEvent output shared by HEAD mode and CASE mode.
/// Tracks held mouse buttons so switching modes, pausing, sleeping, or hitting Emergency Stop
/// can never leave a mouse button stuck down. Real mouse and trackpad input always keep working.
@MainActor
final class CursorOutput {
    static let shared = CursorOutput()

    private let source = CGEventSource(stateID: .hidSystemState)
    private(set) var isLeftButtonDown = false
    private(set) var isRightButtonDown = false

    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func requestTrust() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    func currentLocation() -> CGPoint {
        CGEvent(source: nil)?.location ?? .zero
    }

    func move(to point: CGPoint, dragging: Bool? = nil) {
        let held = dragging ?? isLeftButtonDown
        let type: CGEventType = held ? .leftMouseDragged : .mouseMoved
        CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?
            .post(tap: .cghidEventTap)
    }

    func click(_ button: CGMouseButton, at point: CGPoint, count: Int = 1) {
        // Ensure apps hit-test the exact point before button down/up (fixes Chrome/Finder right-click).
        move(to: point, dragging: false)
        let (downType, upType) = Self.types(for: button)
        for n in 1...max(1, count) {
            for type in [downType, upType] {
                guard let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: button) else { continue }
                e.setIntegerValueField(.mouseEventClickState, value: Int64(n))
                e.post(tap: .cghidEventTap)
            }
        }
    }

    func leftDown(at point: CGPoint, count: Int64 = 1) {
        guard !isLeftButtonDown else { return }
        if let e = CGEvent(mouseEventSource: source, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left) {
            e.setIntegerValueField(.mouseEventClickState, value: count)
            e.post(tap: .cghidEventTap)
        }
        isLeftButtonDown = true
    }

    func leftUp(at point: CGPoint, count: Int64 = 1) {
        guard isLeftButtonDown else { return }
        if let e = CGEvent(mouseEventSource: source, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left) {
            e.setIntegerValueField(.mouseEventClickState, value: count)
            e.post(tap: .cghidEventTap)
        }
        isLeftButtonDown = false
    }

    func rightDown(at point: CGPoint) {
        guard !isRightButtonDown else { return }
        CGEvent(mouseEventSource: source, mouseType: .rightMouseDown, mouseCursorPosition: point, mouseButton: .right)?
            .post(tap: .cghidEventTap)
        isRightButtonDown = true
    }

    func rightUp(at point: CGPoint) {
        guard isRightButtonDown else { return }
        CGEvent(mouseEventSource: source, mouseType: .rightMouseUp, mouseCursorPosition: point, mouseButton: .right)?
            .post(tap: .cghidEventTap)
        isRightButtonDown = false
    }

    func releaseAllButtons(at location: CGPoint? = nil) {
        let point = location ?? currentLocation()
        if isLeftButtonDown { leftUp(at: point) }
        if isRightButtonDown { rightUp(at: point) }
    }

    func scroll(vertical: Int32, horizontal: Int32 = 0) {
        guard let e = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: horizontal == 0 ? 1 : 2, wheel1: vertical, wheel2: horizontal, wheel3: 0) else { return }
        e.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        e.post(tap: .cghidEventTap)
    }

    func keyStroke(_ keyCode: CGKeyCode, flags: CGEventFlags = []) {
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: down) else { continue }
            e.flags = flags
            e.post(tap: .cghidEventTap)
        }
    }

    private static func types(for button: CGMouseButton) -> (CGEventType, CGEventType) {
        switch button {
        case .left: return (.leftMouseDown, .leftMouseUp)
        case .right: return (.rightMouseDown, .rightMouseUp)
        default: return (.otherMouseDown, .otherMouseUp)
        }
    }
}
