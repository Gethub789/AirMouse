import Foundation

// Unit tests for ModeManager switching, cleanup order, rollback on failure,
// emergency stop, AirPods 5 experimental gate (default OFF, zero guessed IDs).

@MainActor
private final class MockSafety: SafetyCleaner {
    var log: [String] = []
    var buttonReleaseCount = 0
    var audioRestoreCount = 0
    var cursorRestoreCount = 0

    func releaseAllMouseButtons() { buttonReleaseCount += 1; log.append("releaseButtons") }
    func restoreAudioDevices() { audioRestoreCount += 1; log.append("restoreAudio") }
    func restoreCursorSize() { cursorRestoreCount += 1; log.append("restoreCursor") }
}

@MainActor
private final class MockModeController: PointerModeController {
    let mode: AirMouseMode
    var status: ModeStatus = .stopped { didSet { onStatusChange?(status) } }
    var isActive: Bool = false
    var onStatusChange: ((ModeStatus) -> Void)?
    var log: [String]
    var shouldThrowOnStart: Error?
    var startCount = 0
    var stopCount = 0

    init(mode: AirMouseMode, log: [String] = []) {
        self.mode = mode
        self.log = log
    }

    var onEvent: ((String) -> Void)?

    func start() async throws {
        onEvent?("start:\(mode.rawValue)")
        if let err = shouldThrowOnStart {
            status = .error(err.localizedDescription)
            throw err
        }
        startCount += 1
        isActive = true
        status = .running("\(mode.displayName) active")
    }

    func pause() {
        guard isActive else { return }
        onEvent?("pause:\(mode.rawValue)")
        status = .paused("\(mode.displayName) paused")
    }

    func resume() {
        guard isActive else { return }
        onEvent?("resume:\(mode.rawValue)")
        status = .running("\(mode.displayName) active")
    }

    func stop() async {
        onEvent?("stop:\(mode.rawValue)")
        stopCount += 1
        isActive = false
        status = .stopped
    }
}

private var checks = 0
private var errors: [String] = []

private func check(_ cond: Bool, _ msg: String, line: UInt = #line) {
    checks += 1
    if !cond { errors.append("FAIL [line \(line)] \(msg)") }
}

@MainActor
private func runAll() async {
    var trace: [String] = []
    final class TracingSafety: SafetyCleaner {
        let emit: (String) -> Void
        init(_ emit: @escaping (String) -> Void) { self.emit = emit }
        func releaseAllMouseButtons() { emit("releaseButtons") }
        func restoreAudioDevices() { emit("restoreAudio") }
        func restoreCursorSize() { emit("restoreCursor") }
    }

    let safety = TracingSafety { trace.append($0) }
    let head = MockModeController(mode: .head)
    let caseMode = MockModeController(mode: .case)
    head.onEvent = { trace.append($0) }
    caseMode.onEvent = { trace.append($0) }

    let mgr = ModeManager(head: head, caseMode: caseMode, safety: safety)

    // 1. Start HEAD mode
    await mgr.switchTo(.head)
    check(mgr.activeMode == .head && head.isActive && !caseMode.isActive, "HEAD starts cleanly")
    check(trace.contains("releaseButtons") && trace.contains("restoreAudio") && trace.contains("restoreCursor"), "pre-start cleanup ran")

    // 2. Switch HEAD -> CASE verifies exact teardown order before CASE starts
    trace.removeAll()
    await mgr.switchTo(.case)
    check(mgr.activeMode == .case && !head.isActive && caseMode.isActive, "mutual exclusion HEAD->CASE")
    let stopIdx = trace.firstIndex(of: "stop:head") ?? -1
    let restoreAudioIdx = trace.firstIndex(of: "restoreAudio") ?? -1
    let restoreCursorIdx = trace.firstIndex(of: "restoreCursor") ?? -1
    let startCaseIdx = trace.firstIndex(of: "start:case") ?? -1
    check(stopIdx >= 0 && startCaseIdx > stopIdx, "old HEAD stopped before CASE started")
    check(restoreAudioIdx > stopIdx && restoreAudioIdx < startCaseIdx, "audio restored between stop and start")
    check(restoreCursorIdx > stopIdx && restoreCursorIdx < startCaseIdx, "cursor restored between stop and start")

    // 3. Switch 10 times back and forth
    for i in 0..<10 {
        let target: AirMouseMode = i % 2 == 0 ? .head : .case
        await mgr.switchTo(target)
        check(mgr.activeMode == target, "switch \(i) activeMode == \(target)")
        check(head.isActive != caseMode.isActive, "switch \(i) exactly one active")
    }

    // 4. Switch failure (from HEAD -> CASE) stops BOTH and restores everything
    await mgr.switchTo(.head)
    trace.removeAll()
    caseMode.shouldThrowOnStart = AirMouseError.message("Simulated case failure")
    await mgr.switchTo(.case)
    check(mgr.activeMode == nil && !head.isActive && !caseMode.isActive, "failure stops both modes")
    check(mgr.lastError?.contains("Simulated case failure") == true, "failure exposes clear error")
    check(trace.contains("stop:head") && trace.contains("stop:case"), "rollback stopped both controllers")
    check(trace.filter({ $0 == "releaseButtons" }).count >= 2, "rollback released buttons")
    check(trace.filter({ $0 == "restoreAudio" }).count >= 2, "rollback restored audio")
    check(trace.filter({ $0 == "restoreCursor" }).count >= 2, "rollback restored cursor")
    caseMode.shouldThrowOnStart = nil

    // 5. Emergency stop halts everything
    await mgr.switchTo(.head)
    trace.removeAll()
    await mgr.emergencyStop()
    check(mgr.activeMode == nil && !head.isActive && !caseMode.isActive, "emergency stop halts both")
    check(mgr.status == .stopped, "emergency stop sets status .stopped")
    check(trace.contains("releaseButtons") && trace.contains("restoreAudio") && trace.contains("restoreCursor"), "emergency stop restores all")

    // 6. Pause/resume toggles status and releases buttons on pause
    await mgr.switchTo(.head)
    trace.removeAll()
    mgr.pauseOrResume()
    check(trace.contains("releaseButtons") && trace.contains("pause:head"), "pause releases buttons")
    mgr.pauseOrResume()
    check(trace.contains("resume:head"), "resume restarts active mode")

    // 7. AirMouseSettings safe defaults (experimental AirPods 5 OFF, zero network)
    let defaults = AirMouseSettings()
    check(defaults.experimentalAirPods5 == false, "AirPods 5 experimental switch defaults OFF")
    check(defaults.caseWarningsAccepted == false, "Case mode warnings start unaccepted")

    // 8. AirPods 5 parsing: never guessed, gated behind includeExperimentalAirPods5
    let sampleJSON = """
    {"SPBluetoothDataType":[{"controller_properties":{"controller_state":"attrib_on"},
      "device_connected":[{"My AirPods 5":{"device_vendorID":"0x004C","device_productID":"0x20FF","device_firmwareVersion":"9B100","device_address":"11-22-33-44-55-66"}}],
      "device_not_connected":[{"Third Party Buds":{"device_vendorID":"0x9999","device_productID":"0x20FF","device_address":"AA-BB-CC-DD-EE-FF"}}]
    }]}
    """.data(using: .utf8)!
    let strict = ClosedCaseAirPods.parse(sampleJSON, includeExperimentalAirPods5: false)
    check(strict?.pairs.isEmpty == true, "strict parse skips unlisted product ID")
    let exp = ClosedCaseAirPods.parse(sampleJSON, includeExperimentalAirPods5: true)
    check(exp?.pairs.count == 1, "experimental parse includes unlisted Apple AirPods only (ignores non-Apple)")
    check(exp?.pairs.first?.isExperimentalAirPods5 == true, "experimental flag set")
    check(exp?.pairs.first?.firmwareVersion == "9B100", "real firmware version captured")
    check(exp?.pairs.first?.productIDHex == "0x20ff", "real product ID captured")

    let renamedJSON = """
    {"SPBluetoothDataType":[{"controller_properties":{"controller_state":"attrib_on"},
      "device_connected":[{"James Pods":{"device_vendorID":"0x004C","device_productID":"0x20fe","device_firmwareVersion":"9B101","device_address":"11-22-33-44-55-77"}}]
    }]}
    """.data(using: .utf8)!
    check(ClosedCaseAirPods.parse(renamedJSON, includeExperimentalAirPods5: false)?.pairs.isEmpty == true, "strict parse skips renamed unlisted 0x20xx")
    check(ClosedCaseAirPods.parse(renamedJSON, includeExperimentalAirPods5: true)?.pairs.count == 1, "experimental parse catches renamed Apple 0x20xx AirPods 5")
}

@main
struct ModeSwitchTestMain {
    static func main() async {
        await runAll()
        if !errors.isEmpty {
            errors.forEach { fputs($0 + "\n", stderr) }
            exit(1)
        }
        print("PASS: ModeSwitchTests (\(checks) assertions passed)")
    }
}
