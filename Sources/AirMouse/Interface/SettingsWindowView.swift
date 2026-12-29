import AppKit
import SwiftUI
import AirCursorCore

struct SettingsWindowView: View {
    @ObservedObject var controller: AirMouseAppController

    var body: some View {
        TabView {
            GeneralModesTab(controller: controller)
                .tabItem { Label("Modes", systemImage: "switch.2") }
            HeadModeTab(controller: controller)
                .tabItem { Label("Head Mode", systemImage: "airpods") }
            CaseModeTab(controller: controller)
                .tabItem { Label("Case Mode", systemImage: "airpodspro.chargingcase.wireless") }
            ShortcutsTab()
                .tabItem { Label("Shortcuts", systemImage: "keyboard") }
            DiagnosticsTab(controller: controller)
                .tabItem { Label("Diagnostics", systemImage: "stethoscope") }
            AboutTab()
                .tabItem { Label("About", systemImage: "info.circle") }
        }
        .padding(16)
        .frame(minWidth: 720, minHeight: 560)
    }
}

private struct GeneralModesTab: View {
    @ObservedObject var controller: AirMouseAppController

    var body: some View {
        Form {
            Section("Active Mode") {
                LabeledContent("Status") { Text(controller.status.shortLabel) }
                if let error = controller.lastError {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
                HStack {
                    Button("Start HEAD Mode (worn)") { controller.switchTo(.head) }
                    Button("Start CASE Mode (closed case)") { controller.switchTo(.case) }
                    Button("Stop All") { controller.stopAll() }
                }
                Text("Only one mode runs at a time. Switching fully stops the old mode, releases held mouse buttons, and restores audio devices and cursor size before starting the new mode.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Permissions") {
                HStack {
                    Text("Accessibility (pointer, clicks & media-key blocker)")
                    Spacer()
                    Text(controller.accessibilityTrusted ? "Allowed" : "Not allowed")
                        .foregroundStyle(controller.accessibilityTrusted ? .green : .red)
                    if !controller.accessibilityTrusted {
                        Button("Open Settings…") { controller.requestAccessibility() }
                    }
                }
                HStack {
                    Text("Motion & Fitness")
                    Spacer()
                    Text(controller.motionAuthorization.label)
                    if controller.motionAuthorization != .authorized {
                        Button("Request…") { controller.requestMotionPermission() }
                    }
                }
            }

            Section("AirPods 5 Support") {
                Toggle("Experimental: AirPods 5", isOn: $controller.settings.experimentalAirPods5)
                Text("Off by default. AirPods 5 (H2) are never blocked in HEAD mode. In CASE mode, enabling this switch allows paired Apple AirPods devices read from your Mac (including renamed AirPods 5, never guessed) to try the AirPods 4 ANC (H2) path after asking your confirmation.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Diagnostic Mode (log steps, sample rate & exit codes)", isOn: $controller.settings.diagnosticModeEnabled)
            }

            Section("Privacy") {
                Text("Zero network requests. Zero analytics. All motion data and logs stay strictly on your Mac.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct HeadModeTab: View {
    @ObservedObject var controller: AirMouseAppController

    var body: some View {
        Form {
            Section("AirPods") {
                HStack {
                    Button("Refresh Paired Headphones") { controller.headController.refreshDevices(allowPrompt: true) }
                    Spacer()
                    Text("Samples: \(controller.headController.sampleCount)")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                ForEach(controller.headController.pairedHeadphones) { dev in
                    HStack {
                        Image(systemName: dev.symbol)
                        Text(dev.name)
                        Spacer()
                        Text(dev.isConnected ? "Connected" : "Paired").font(.caption).foregroundStyle(.secondary)
                        if !dev.isConnected {
                            Button("Connect") { controller.headController.connectHeadphone(dev) }
                                .controlSize(.small)
                        }
                    }
                }
                if let trigger = controller.headController.lastTriggerDescription {
                    LabeledContent("Last trigger") { Text(trigger).font(.caption.monospaced()) }
                }
                LabeledContent("Live head angles") {
                    let l = controller.headController.live
                    Text(l.hasData ? String(format: "Yaw %.0f° · Pitch %.0f° · Roll %.0f°", l.yaw, l.pitch, l.roll) : "Waiting for motion…")
                        .font(.caption.monospacedDigit())
                }
            }

            Section("Pointer & Scroll") {
                SliderRow(title: "Sensitivity", value: $controller.settings.head.pointer.sensitivity, range: 0.2...3.0, format: "%.2f×")
                SliderRow(title: "Acceleration", value: $controller.settings.head.pointer.acceleration, range: 0.0...1.5, format: "%.2f")
                SliderRow(title: "Deadzone (°/s)", value: $controller.settings.head.pointer.deadzone, range: 0.0...10.0, format: "%.1f")
                SliderRow(title: "Smoothing", value: $controller.settings.head.pointer.smoothing, range: 0.0...0.92, format: "%.2f")
                SliderRow(title: "Scroll speed", value: $controller.settings.head.pointer.scrollSpeed, range: 0.2...3.5, format: "%.2f×")
                Toggle("Invert horizontal", isOn: $controller.settings.head.pointer.invertHorizontal)
                Toggle("Invert vertical", isOn: $controller.settings.head.pointer.invertVertical)
                Toggle("Invert scroll", isOn: $controller.settings.head.pointer.invertScroll)
                HStack {
                    Button("Toggle Scroll Mode (⌃⌥S)") { controller.headController.toggleScrollMode() }
                    Button("Test Right Click") { controller.headController.performTestAction(.rightClick) }
                    Button("Test Left Click") { controller.headController.performTestAction(.leftClick) }
                }
            }

            Section("Hover (Dwell) Click") {
                Toggle("Enable hover click", isOn: $controller.settings.head.dwell.enabled)
                Toggle("Smart (only click recognized buttons/links)", isOn: $controller.settings.head.dwell.smart)
                Text("Chrome & web apps sometimes hide custom buttons from macOS Accessibility. If hover click only fires on native toolbar buttons (like New Tab +), turn Smart OFF to hover-click anywhere you rest the pointer.")
                    .font(.caption).foregroundStyle(.secondary)
                SliderRow(title: "Hover time (s)", value: $controller.settings.head.dwell.duration, range: 0.3...2.0, format: "%.2f s")
            }

            Section("Gesture Tuning") {
                SliderRow(title: "Nod size needed (°)", value: $controller.settings.head.gestures.nodAmplitude, range: 3.5...15.0, format: "%.1f°")
                if let depth = controller.headController.lastNodDepth {
                    Text(String(format: "Last nod depth: %.1f°", depth)).font(.caption).foregroundStyle(.secondary)
                }
                SliderRow(title: "Shake swing (°)", value: $controller.settings.head.gestures.shakeAmplitude, range: 6.0...25.0, format: "%.1f°")
                SliderRow(title: "Tilt angle (°)", value: $controller.settings.head.gestures.tiltAngle, range: 12.0...40.0, format: "%.0f°")
                SliderRow(title: "Tilt hold (s)", value: $controller.settings.head.gestures.tiltHold, range: 0.15...1.0, format: "%.2f s")
                Toggle("Swap tilt left / right", isOn: $controller.settings.head.gestures.swapTiltDirection)
            }

            Section("Audio & Stem Presses (Media App Blocker)") {
                Toggle("Route Mac sound output to AirPods in HEAD mode", isOn: $controller.settings.head.routeAudioToHeadphones)
                Toggle("Keep AirPods audio route active (silent buffer)", isOn: $controller.settings.head.keepAudioRouteActive)
                Toggle("Capture stem presses & block YouTube/Music/Spotify media keys", isOn: $controller.settings.head.stemControlsEnabled)
                Text("While HEAD mode is active, AirMouse intercepts Play/Pause/Next/Previous media keys via Accessibility so pressing the stem clicks instead of playing videos. Exiting or pausing HEAD mode restores normal media controls.")
                    .font(.caption).foregroundStyle(.secondary)
                LabeledContent("Media-key blocker") {
                    Text(controller.headController.mediaTapActive ? "Active (blocking media apps)" : "Inactive")
                        .font(.caption)
                        .foregroundStyle(controller.headController.mediaTapActive ? .green : .secondary)
                }
            }

            Section("Remappable Triggers & Actions") {
                ForEach(Trigger.allCases) { trigger in
                    Picker(trigger.displayName, selection: Binding(
                        get: { controller.settings.head.actions[trigger] },
                        set: { controller.settings.head.actions[trigger] = $0 }
                    )) {
                        ForEach(PointerAction.allCases) { action in
                            Text(action.displayName).tag(action)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct CaseModeTab: View {
    @ObservedObject var controller: AirMouseAppController

    var body: some View {
        Form {
            Section("AirPods 5 & Controls") {
                Toggle("Experimental: AirPods 5 (uses AirPods 4 ANC H2 path)", isOn: $controller.settings.experimentalAirPods5)
                SliderRow(title: "Pointer speed", value: $controller.settings.caseSpeed, range: 0.4...2.4, format: "%.2f×")
                Toggle("Play click sound on tap", isOn: $controller.settings.caseClickSound)
                Toggle("Drag lock (3 taps pick up, 1 tap drop)", isOn: $controller.settings.caseDragLock)
                Toggle("Tap back for right-click", isOn: $controller.settings.caseBackTap)
                Toggle("Twist case to scroll", isOn: $controller.settings.caseTwistScroll)
                Toggle("Reverse twist scroll direction", isOn: $controller.settings.caseScrollReverse)
                Toggle("Keep Mac audio & mic off AirPods during CASE mode", isOn: $controller.settings.macAudioProtection)
                Picker("Target display", selection: $controller.settings.caseScreenIndex) {
                    ForEach(Array(NSScreen.screens.enumerated()), id: \.offset) { idx, screen in
                        Text(screen.localizedName).tag(idx)
                    }
                }
            }

            Section("Guided Connect, Calibration & Tap Test") {
                LabeledContent("Stage") { Text(String(describing: controller.caseController.stage)) }
                if controller.caseController.stage == .holding {
                    ProgressView(value: controller.caseController.holdProgress)
                }
                HStack {
                    Button("Start CASE Mode") { controller.switchTo(.case) }
                    Button("Confirm Lid Closed") { controller.caseController.confirmLidClosed() }
                        .disabled(controller.caseController.stage != .closeLid)
                    Button("Recenter") { controller.caseController.recenter() }
                        .disabled(controller.activeMode != .case)
                    Button("Recalibrate 3 Dots") { controller.caseController.recalibrate() }
                        .disabled(controller.activeMode != .case)
                    Button("Tap Test…") { controller.openTapTest() }
                }
            }

            Section("Important Safety Notes") {
                Text("• On tested models, closed-case sessions end about 30 minutes after the lid closes. Open and close the lid to reconnect.")
                    .font(.caption)
                Text("• On AirPods Pro 2/3, ending a session consumes staged diagnostic data on the case and leaves some write-only connection flags set.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Review Warnings Again") {
                    NSApp.activate(ignoringOtherApps: true)
                    _ = AirMouseAppController.presentCaseModeWarningsAlert()
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct ShortcutsTab: View {
    var body: some View {
        Form {
            Section("Global Shortcuts (No Clashes)") {
                ForEach(AirMouseHotKey.all, id: \.id) { hk in
                    LabeledContent(hk.description) {
                        Text(hk.display).font(.system(.body, design: .monospaced).bold())
                    }
                }
                Text("Your real mouse and trackpad always keep working.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct DiagnosticsTab: View {
    @ObservedObject var controller: AirMouseAppController

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button("Scan Paired AirPods") { controller.scanBluetoothAirPods() }
                Button("Copy Report") { controller.copyDiagnosticsReport() }
                Button("Refresh Log") { controller.refreshDiagnosticsLog() }
                Button("Show Log File in Finder") { controller.revealDiagnosticsFile() }
                Spacer()
                Text(String(format: "Live rate: %.1f Hz", controller.liveSampleRateHz))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 16) {
                Label(controller.accessibilityTrusted ? "Accessibility OK" : "No Accessibility",
                      systemImage: controller.accessibilityTrusted ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .foregroundStyle(controller.accessibilityTrusted ? .green : .red)
                Label("Motion: \(controller.motionAuthorization.label)", systemImage: "gyroscope")
                Label(controller.headController.mediaTapActive ? "Media tap ON" : "Media tap OFF",
                      systemImage: controller.headController.mediaTapActive ? "speaker.slash.fill" : "speaker.wave.2")
            }
            .font(.caption)

            Text("Detected AirPods (real product ID & firmware from macOS — never guessed):")
                .font(.caption.bold())
            Text(controller.bluetoothSurveyText)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
                .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))

            Text("Session Log (steps, UARP ModelName, sample rate, duration, exit codes):")
                .font(.caption.bold())
            ScrollView {
                Text(controller.diagnosticsLogText.isEmpty ? "No diagnostic events yet." : controller.diagnosticsLogText)
                    .font(.system(.caption2, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
            .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
        }
        .onAppear { controller.refreshDiagnosticsLog() }
    }
}

private struct AboutTab: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    if let icon = NSApp.applicationIconImage {
                        Image(nsImage: icon)
                            .resizable()
                            .frame(width: 64, height: 64)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("AirMouse").font(.title.bold())
                        Text("Version 1.0.0 — Head & Closed-Case AirPods Pointer")
                            .foregroundStyle(.secondary)
                    }
                }
                Divider()
                Text("Credits & Licenses").font(.headline)
                Text("AirMouse merges two MIT-licensed open-source projects:")
                Text("• AirCursor — © 2026 m-afham and AirCursor contributors (https://github.com/m-afham/AirCursor) · MIT License")
                Text("• AirPointer — © 2026 Oscar Nicholas (https://github.com/oscarcreatess/airpointer) · MIT License")
                Divider()
                Text("Original Assets").font(.headline)
                Text("AirPointer’s Assets/ folder is NOT covered by its MIT license and is excluded from AirMouse. All AirMouse icons, case lid illustrations, and tap/shimmer sounds are original procedural assets generated by scripts/make-assets.swift.")
                    .font(.caption).foregroundStyle(.secondary)
                Divider()
                Text("Privacy").font(.headline)
                Text("AirMouse never touches AirPods firmware, has zero analytics, and makes zero network requests.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let format: String

    var body: some View {
        HStack {
            Text(title)
            Slider(value: $value, in: range)
            Text(String(format: format, value))
                .monospacedDigit()
                .frame(width: 64, alignment: .trailing)
        }
    }
}
