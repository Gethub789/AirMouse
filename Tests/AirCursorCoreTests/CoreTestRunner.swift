import Foundation
import AirCursorCore

// Standalone runner preserving every assertion from AirCursor's GestureTests, DwellTests,
// SettingsTests, and PointerTests so tests run cleanly with CommandLineTools (no XCTest needed).

private var assertions = 0
private var failures: [String] = []

private func expect(_ cond: Bool, _ msg: String, file: StaticString = #fileID, line: UInt = #line) {
    assertions += 1
    if !cond { failures.append("FAIL [\(file):\(line)] \(msg)") }
}

private func expectNear(_ a: Double, _ b: Double, _ tol: Double, _ msg: String, file: StaticString = #fileID, line: UInt = #line) {
    assertions += 1
    if abs(a - b) > tol { failures.append("FAIL [\(file):\(line)] \(msg): got \(a), expected \(b) ± \(tol)") }
}

// MARK: - PointerTests

private func runPointerTests() {
    // Deadzone
    var ps = PointerSettings()
    ps.deadzone = 5
    expect(PointerMapper.axisSpeed(4.9, settings: ps) == 0, "deadzone +4.9")
    expect(PointerMapper.axisSpeed(-4.9, settings: ps) == 0, "deadzone -4.9")
    expect(PointerMapper.axisSpeed(6, settings: ps) > 0, "deadzone +6")

    // Symmetric & monotonic
    let def = PointerSettings()
    var prev = 0.0
    for rate in stride(from: 5.0, through: 300, by: 5) {
        let v = PointerMapper.axisSpeed(rate, settings: def)
        expectNear(v, -PointerMapper.axisSpeed(-rate, settings: def), 1e-9, "symmetry at \(rate)")
        expect(v >= prev, "monotonic at \(rate)")
        prev = v
    }

    // Sensitivity scales linearly
    var sens = PointerSettings()
    let base = PointerMapper.axisSpeed(40, settings: sens)
    sens.sensitivity = 2
    expectNear(PointerMapper.axisSpeed(40, settings: sens), base * 2, 1e-9, "sensitivity linear")

    // Directions & inversion
    var dir = PointerSettings()
    dir.deadzone = 0
    let rates = AngularRates(timestamp: 0, yaw: 30, pitch: 30, roll: 0)
    let v = PointerMapper.cursorVelocity(rates: rates, settings: dir)
    expect(v.x < 0 && v.y < 0, "yaw+/pitch+ move left/up")
    dir.invertHorizontal = true
    dir.invertVertical = true
    let inv = PointerMapper.cursorVelocity(rates: rates, settings: dir)
    expectNear(inv.x, -v.x, 1e-9, "invert H")
    expectNear(inv.y, -v.y, 1e-9, "invert V")

    // Differentiator wrap-around & gap rejection
    var d = MotionDifferentiator()
    expect(d.push(MotionSample(timestamp: 0, yaw: .pi - 0.01, pitch: 0, roll: 0)) == nil, "first sample nil")
    let r = d.push(MotionSample(timestamp: 0.04, yaw: -.pi + 0.01, pitch: 0, roll: 0))
    expectNear(r?.yaw ?? 0, AngleMath.degrees(0.02) / 0.04, 1e-6, "wrap-around")
    var g = MotionDifferentiator()
    _ = g.push(MotionSample(timestamp: 0, yaw: 0, pitch: 0, roll: 0))
    expect(g.push(MotionSample(timestamp: 1.0, yaw: 1, pitch: 0, roll: 0)) == nil, "gap rejected")
    expect(g.push(MotionSample(timestamp: 1.04, yaw: 1.01, pitch: 0, roll: 0)) != nil, "resumes after gap")

    // Smoother
    var sm = PointerSmoother()
    sm.setTarget(Vec2(1000, 0), at: 0)
    var t = 0.0
    for _ in 0..<12 { t += 1.0 / 120; _ = sm.step(now: t, dt: 1.0 / 120, smoothing: 0.5) }
    expectNear(sm.velocity.x, 1000, 30, "smoother converges")
    for _ in 0..<120 { t += 1.0 / 120; _ = sm.step(now: t, dt: 1.0 / 120, smoothing: 0.5) }
    expect(sm.velocity == .zero, "smoother stops when stale")
    var sm0 = PointerSmoother()
    sm0.setTarget(Vec2(120, -60), at: 0)
    let delta0 = sm0.step(now: 0.01, dt: 0.01, smoothing: 0)
    expectNear(delta0.x, 1.2, 1e-9, "zero smoothing x")
    expectNear(delta0.y, -0.6, 1e-9, "zero smoothing y")

    // CursorHistory
    var h = CursorHistory(capacity: 4)
    expect(h.position(at: 1) == nil, "empty history")
    for i in 0..<6 { h.append(Vec2(Double(i), 0), at: Double(i)) }
    expect(h.position(at: 3.5)?.x == 3, "history lookup mid")
    expect(h.position(at: 100)?.x == 5, "history lookup latest")
    expect(h.position(at: -1)?.x == 2, "history lookup oldest")
}

// MARK: - GestureTests

private let hz = 25.0
private let allGestures = Set(HeadGesture.allCases)

private func feed(
    _ d: inout GestureDetector,
    pitch: [Double],
    yaw: [Double]? = nil,
    roll: [Double]? = nil,
    start: Double = 0,
    enabled: Set<HeadGesture>? = nil
) -> [GestureEvent] {
    var out: [GestureEvent] = []
    for i in pitch.indices {
        let s = MotionSample(
            timestamp: start + Double(i) / hz,
            yaw: AngleMath.radians(yaw?[i] ?? 0),
            pitch: AngleMath.radians(pitch[i]),
            roll: AngleMath.radians(roll?[i] ?? 0)
        )
        if let e = d.process(s, enabled: enabled ?? allGestures) { out.append(e) }
    }
    return out
}

private func dip(_ depth: Double, over duration: Double, lead: Int = 5, tail: Int = 8) -> [Double] {
    let n = max(2, Int(duration * hz))
    let curve = (0...n).map { i in depth * sin(.pi * Double(i) / Double(n)) }
    return Array(repeating: 0, count: lead) + curve + Array(repeating: 0, count: tail)
}

private func tiltRun(_ d: inout GestureDetector, rolls: [Double], start: Double = 0) -> [GestureEvent] {
    feed(&d, pitch: Array(repeating: 0, count: rolls.count), roll: rolls, start: start)
}

private func runGestureTests() {
    var d = GestureDetector()
    let nod = feed(&d, pitch: dip(-12, over: 0.4))
    expect(nod.map(\.gesture) == [.nod], "natural nod")
    expectNear(nod.first?.magnitude ?? 0, 12, 1, "nod magnitude")
    expect((nod.first?.startTime ?? 99) <= 5 / hz + 0.01, "nod startTime")

    d = GestureDetector(); expect(feed(&d, pitch: dip(-7, over: 0.5)).map(\.gesture) == [.nod], "gentle nod")
    d = GestureDetector(); expect(feed(&d, pitch: dip(10, over: 0.4)).map(\.gesture) == [.nod], "upward nod")
    d = GestureDetector(); expect(feed(&d, pitch: dip(-3, over: 0.3)).isEmpty, "tiny jitter not nod")
    d = GestureDetector(); expect(feed(&d, pitch: dip(-15, over: 2.0)).isEmpty, "slow look down not nod")

    d = GestureDetector()
    let stayDown = Array(repeating: 0.0, count: 5) + (0...10).map { -1.5 * Double($0) } + Array(repeating: -15.0, count: 30)
    expect(feed(&d, pitch: stayDown).isEmpty, "staying down not nod")

    d = GestureDetector()
    let diag = dip(-10, over: 0.4)
    expect(feed(&d, pitch: diag, yaw: diag.indices.map { Double($0) * 1.5 }, enabled: [.nod]).isEmpty, "diagonal not nod")

    d = GestureDetector()
    expect(feed(&d, pitch: dip(-12, over: 0.4, tail: 0) + dip(6, over: 0.3, lead: 0)).count == 1, "rebound fires once")

    d = GestureDetector()
    expect(feed(&d, pitch: dip(-10, over: 0.4, tail: 0) + dip(-10, over: 0.4, lead: 0, tail: 0) + dip(-10, over: 0.4, lead: 0)).count == 1, "nod burst fires once")

    d = GestureDetector()
    expect(feed(&d, pitch: dip(-10, over: 0.4, tail: 15) + dip(-10, over: 0.4, lead: 0)).map(\.gesture) == [.nod, .nod], "separate nods fire twice")

    d = GestureDetector()
    let longShakeN = Int(2.0 * hz)
    let longShakeYaw = (0...longShakeN).map { 14 * sin(2 * .pi * Double($0) / (0.45 * hz)) } + Array(repeating: 0.0, count: 10)
    expect(feed(&d, pitch: Array(repeating: 0, count: longShakeYaw.count), yaw: longShakeYaw).map(\.gesture) == [.shake], "long shake fires once")

    d = GestureDetector()
    expect(feed(&d, pitch: dip(-12, over: 0.4), enabled: [.shake]).isEmpty, "disabled gesture ignored")

    d = GestureDetector()
    let sn = Int(1.1 * hz)
    let shakeYaw = Array(repeating: 0.0, count: 4) + (0...sn).map { 15 * sin(2 * .pi * Double($0) / (0.5 * hz)) } + Array(repeating: 0.0, count: 4)
    expect(feed(&d, pitch: Array(repeating: 0, count: shakeYaw.count), yaw: shakeYaw).map(\.gesture) == [.shake], "shake detected")

    d = GestureDetector()
    var glance: [Double] = Array(repeating: 0, count: 4)
    for i in 0...6 { glance.append(-18.0 * Double(i) / 6.0) }
    for i in 0...10 { glance.append(-18.0 + 36.0 * Double(i) / 10.0) }
    for i in 0...6 { glance.append(18.0 - 18.0 * Double(i) / 6.0) }
    glance += Array(repeating: 0.0, count: 6)
    expect(feed(&d, pitch: Array(repeating: 0, count: glance.count), yaw: glance).isEmpty, "glance not shake")

    d = GestureDetector()
    expect(feed(&d, pitch: Array(repeating: 0, count: 30), yaw: (0..<30).map { $0 % 2 == 0 ? 179.0 : -179.0 }).isEmpty, "yaw wrap-around continuous")

    var ts = GestureSettings()
    ts.tiltAngle = 20
    ts.tiltHold = 0.3
    d = GestureDetector(settings: ts)
    var tev = tiltRun(&d, rolls: Array(repeating: 0, count: 5) + Array(repeating: 30, count: 30))
    expect(tev.map(\.gesture) == [.tiltRight], "tilt right")
    tev += tiltRun(&d, rolls: Array(repeating: 0, count: 5) + Array(repeating: -30, count: 15), start: 35 / hz)
    expect(tev.map(\.gesture) == [.tiltRight, .tiltLeft], "tilt left")

    var swap = GestureSettings()
    swap.swapTiltDirection = true
    d = GestureDetector(settings: swap)
    expect(tiltRun(&d, rolls: [0] + Array(repeating: 30, count: 20)).map(\.gesture) == [.tiltLeft], "swap tilt direction")

    d = GestureDetector()
    expect(tiltRun(&d, rolls: [0, 0, 30, 30, 0, 0]).isEmpty, "brief tilt ignored")

    d = GestureDetector()
    _ = tiltRun(&d, rolls: [50])
    _ = tiltRun(&d, rolls: Array(repeating: 0, count: 150), start: 1 / hz)
    expectNear(d.relativeRoll(0), 0, 1, "stale neutral recovers")
    expect(tiltRun(&d, rolls: Array(repeating: 30, count: 20), start: 151 / hz).map(\.gesture) == [.tiltRight], "tilt after re-neutral")
}

// MARK: - DwellTests & SettingsTests

private func runDwellAndSettingsTests() throws {
    var ds = DwellSettings()
    ds.enabled = true; ds.duration = 1.0; ds.radius = 10
    var dd = DwellDetector(settings: ds)
    _ = dd.update(position: .zero, time: 0)
    _ = dd.update(position: Vec2(50, 0), time: 0.1)
    var fires = 0; var t = 0.1
    while t < 4 { t += 1.0 / 60; if dd.update(position: Vec2(52, 1), time: t).fired { fires += 1 } }
    expect(fires == 1, "dwell fires once")

    dd = DwellDetector(settings: ds)
    t = 0
    while t < 3 { expect(!dd.update(position: Vec2(5, 5), time: t).fired, "no dwell without move"); t += 0.05 }

    dd = DwellDetector(settings: ds)
    _ = dd.update(position: .zero, time: 0)
    _ = dd.update(position: Vec2(40, 0), time: 0)
    expect(dd.update(position: Vec2(40, 0), time: 0.1).progress == nil, "progress hidden early")
    expectNear(dd.update(position: Vec2(40, 0), time: 0.5).progress ?? 0, 0.5, 1e-9, "progress midpoint")
    dd.reset()
    expect(!dd.update(position: Vec2(40, 0), time: 2).fired, "reset disarms")

    // Settings round-trip + migrations
    var s = AppSettings()
    s.pointer.sensitivity = 2.5
    s.actions[.nod] = .doubleClick
    let encoded = try JSONEncoder().encode(s)
    expect(try JSONDecoder().decode(AppSettings.self, from: encoded) == s, "settings round trip")

    let v1 = #"{"dwell":{"enabled":false,"duration":1.0},"gestures":{"nodAmplitude":9},"pointer":{"sensitivity":2}}"#
    let m1 = try JSONDecoder().decode(AppSettings.self, from: Data(v1.utf8)).migrated()
    expect(m1.dwell.enabled && m1.dwell.smart && m1.pointer.sensitivity == 2 && m1.version == AppSettings.currentVersion, "v1 migration")

    let v2 = #"{"version":2,"gestures":{"shakeAmplitude":8,"shakeWindow":1.1},"dwell":{"enabled":false}}"#
    let m2 = try JSONDecoder().decode(AppSettings.self, from: Data(v2.utf8)).migrated()
    expect(m2.gestures.shakeAmplitude == GestureSettings().shakeAmplitude && !m2.dwell.enabled, "v2 migration")

    var am = ActionMap()
    expect(am.headGestureCanToggleTracking && !am.stemCanToggleTracking, "action map defaults")
    am[.stemTriple] = .toggleTracking
    expect(am.stemCanToggleTracking, "stem toggle query")
}

@main
struct CoreTestMain {
    static func main() throws {
        runPointerTests()
        runGestureTests()
        try runDwellAndSettingsTests()
        if !failures.isEmpty {
            failures.forEach { fputs($0 + "\n", stderr) }
            exit(1)
        }
        print("PASS: AirCursorCore tests (\(assertions) assertions passed)")
    }
}
