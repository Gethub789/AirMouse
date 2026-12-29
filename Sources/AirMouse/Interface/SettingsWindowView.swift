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
        .frame(minWidth: 680, minHeight: 500)
    }
}

private struct GeneralModesTab: View {
    @ObservedObject var controller: AirMouseAppController

    var body: some View {
        Form {
            Section("Active Mode") {
                LabeledContent("Status") { Text(controller.status.shortLabel) }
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
                    Text("Accessibility (pointer & clicks)")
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
                Text("Off by default. AirPods 5 (H2) are never blocked in HEAD mode. In CASE mode, enabling this switch allows unlisted Apple AirPods devices read from your Mac (never guessed) to try the AirPods 4 ANC (H2) path after asking your confirmation.")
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
            Section("Pointer") {
                SliderRow(title: "Sensitivity", value: $controller.settings.head.pointer.sensitivity, range: 0.2...3.0, format: "%.2f×")
                SliderRow(title: "Acceleration", value: $controller.settings.head.pointer.acceleration, range: 0.0...1.5, format: "%.2f")
                SliderRow(title: "Deadzone (°/s)", value: $controller.settings.head.pointer.deadzone, range: 0.0...10.0, format: "%.1f")
                SliderRow(title: "Smoothing", value: $controller.settings.head.pointer.smoothing, range: 0.0...0.92, format: "%.2f")
                SliderRow(title: "Scroll speed", value: $controller.settings.head.pointer.scrollSpeed, range: 0.2...3.0, format: "%.2f×")
                Toggle("Invert horizontal", isOn: $controller.settings.head.pointer.invertHorizontal)
                Toggle("Invert vertical", isOn: $controller.settings.head.pointer.invertVertical)
                Toggle("Invert scroll", isOn: $controller.settings.head.pointer.invertScroll)
            }

            Section("Hover (Dwell) Click") {
                Toggle("Enable hover click", isOn: $controller.settings.head.dwell.enabled)
                Toggle("Smart (only click buttons/links/controls)", isOn: $controller.settings.head.dwell.smart)
                SliderRow(title: "Hover time (s)", value: $controller.settings.head.dwell.duration, range: 0.3...2.0, format: "%.2f s")
            }

            Section("Audio & Stem Presses") {
                Toggle("Route Mac sound output to AirPods in HEAD mode", isOn: $controller.settings.head.routeAudioToHeadphones)
                Toggle("Keep AirPods audio route active (silent buffer)", isOn: $controller.settings.head.keepAudioRouteActive)
                Toggle("Enable stem press controls (1× / 2× / 3×)", isOn: $controller.settings.head.stemControlsEnabled)
            }

            Section("Gestures & Remappable Actions") {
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
            Section("Case Controls") {
                SliderRow(title: "Pointer speed", value: $controller.settings.caseSpeed, range: 0.4...2.4, format: "%.2f×")
                Toggle("Play click sound on tap", isOn: $controller.settings.caseClickSound)
                Toggle("Drag lock (3 taps pick up, 1 tap drop)", isOn: $controller.settings.caseDragLock)
                Toggle("Tap back for right-click", isOn: $controller.settings.caseBackTap)
                Toggle("Twist case to scroll", isOn: $controller.settings.caseTwistScroll)
                Toggle("Reverse twist scroll direction", isOn: $controller.settings.caseScrollReverse)
                Toggle("Keep Mac audio & mic off AirPods during CASE mode", isOn: $controller.settings.macAudioProtection)
            }

            Section("Guided Connect & Calibration") {
                LabeledContent("Stage") { Text(String(describing: controller.caseController.stage)) }
                HStack {
                    Button("Confirm Lid Closed") { controller.caseController.confirmLidClosed() }
                        .disabled(controller.caseController.stage != .closeLid)
                    Button("Recenter") { controller.caseController.recenter() }
                        .disabled(controller.activeMode != .case)
                    Button("Recalibrate 3 Dots") { controller.caseController.recalibrate() }
                        .disabled(controller.activeMode != .case)
                }
            }

            Section("Important Safety Notes") {
                Text("• On tested models, closed-case sessions end about 30 minutes after the lid closes. Open and close the lid to reconnect.")
                    .font(.caption)
                Text("• On AirPods Pro 2/3, ending a session consumes staged diagnostic data on the case and leaves some write-only connection flags set.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Review Warnings Again") {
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
                Button("Refresh Log") { controller.refreshDiagnosticsLog() }
                Button("Show Log File in Finder") { controller.revealDiagnosticsFile() }
                Spacer()
                Text(String(format: "Live rate: %.1f Hz", controller.liveSampleRateHz))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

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
