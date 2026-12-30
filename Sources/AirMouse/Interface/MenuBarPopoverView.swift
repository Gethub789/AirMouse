import SwiftUI

struct MenuBarPopoverView: View {
    @ObservedObject var controller: AirMouseAppController
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("AirMouse")
                        .font(.headline)
                    Text(controller.status.shortLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer()
                modeBadge
            }

            if let error = controller.lastError {
                VStack(alignment: .leading, spacing: 6) {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                    HStack {
                        if !controller.settings.experimentalAirPods5 && error.localizedCaseInsensitiveContains("no supported airpods") {
                            Button("Enable Experimental AirPods 5 & Retry") {
                                controller.settings.experimentalAirPods5 = true
                                controller.switchTo(.case)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.mini)
                        }
                        Button("Dismiss") { controller.clearError() }
                            .buttonStyle(.link)
                            .font(.caption)
                    }
                }
                .padding(8)
                .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            }

            if let prompt = controller.reconnectPrompt {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Session ended — open & close the lid to reconnect.")
                        .font(.caption.bold())
                    Text(prompt)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Button("Reconnect Case Mode") { controller.switchTo(.case) }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
                .padding(8)
                .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
            }

            if !controller.accessibilityTrusted {
                HStack {
                    Label("Needs Accessibility", systemImage: "lock.shield")
                        .font(.caption)
                    Spacer()
                    Button("Allow…") { controller.requestAccessibility() }
                        .controlSize(.small)
                }
            }

            Divider()

            // Primary mode buttons (only one active at a time)
            HStack(spacing: 8) {
                Button {
                    controller.switchTo(.head)
                } label: {
                    Label("HEAD Mode", systemImage: "airpods")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(controller.activeMode == .head ? .blue : .gray.opacity(0.35))
                .disabled(controller.isSwitching)

                Button {
                    controller.switchTo(.case)
                } label: {
                    Label("CASE Mode", systemImage: "airpodspro.chargingcase.wireless")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(controller.activeMode == .case ? .teal : .gray.opacity(0.35))
                .disabled(controller.isSwitching)
            }

            Button {
                controller.toggleMode()
            } label: {
                HStack {
                    Text("Switch Mode")
                    Spacer()
                    Text("⌃⌥M").foregroundStyle(.secondary).font(.caption)
                }
            }
            .buttonStyle(.borderless)
            .disabled(controller.isSwitching)

            if controller.activeMode != nil {
                HStack(spacing: 8) {
                    Button {
                        controller.pauseOrResume()
                    } label: {
                        if case .paused = controller.status {
                            Label("Resume", systemImage: "play.fill")
                        } else {
                            Label("Pause", systemImage: "pause.fill")
                        }
                    }
                    .controlSize(.small)

                    Button {
                        controller.recenter()
                    } label: {
                        Label("Recenter", systemImage: "scope")
                    }
                    .controlSize(.small)

                    Button("Stop") {
                        controller.stopAll()
                    }
                    .controlSize(.small)
                }

                if controller.activeMode == .head {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Button(controller.headController.trackingMode == .scroll ? "Exit Scroll (⌃⌥S)" : "Scroll Mode (⌃⌥S)") {
                                controller.headController.toggleScrollMode()
                            }
                            .controlSize(.small)
                            if controller.headController.mediaTapActive {
                                Label("Media blocked", systemImage: "speaker.slash")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Toggle("Auto-click on hover", isOn: $controller.settings.head.dwell.enabled)
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .font(.caption)
                    }
                }
                if controller.activeMode == .case, controller.caseController.stage == .holding {
                    ProgressView(value: controller.caseController.holdProgress)
                }
                if controller.activeMode == .case, controller.caseController.stage == .closeLid {
                    Button("Confirm Lid Closed") {
                        controller.caseController.confirmLidClosed()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                if controller.activeMode == .case, controller.caseController.stage == .calibrating {
                    Button("Recalibrate 3 Dots") {
                        controller.caseController.recalibrate()
                    }
                    .controlSize(.small)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 3) {
                Text("Keyboard Shortcuts")
                    .font(.caption2.bold())
                    .foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 3) {
                    ShortcutChip(keys: "⌃⌥M", label: "Switch mode")
                    ShortcutChip(keys: "⌃⌥T", label: "Pause/resume")
                    ShortcutChip(keys: "⌃⌥S", label: "Scroll mode")
                    ShortcutChip(keys: "⌃⌥C", label: "Recenter")
                    ShortcutChip(keys: "⌃⌥D", label: "Drag")
                    ShortcutChip(keys: "⌃⌥⌘X", label: "Emergency stop")
                }
            }

            Divider()

            Button(role: .destructive) {
                controller.emergencyStop()
            } label: {
                HStack {
                    Label("Emergency Stop", systemImage: "stop.circle.fill")
                    Spacer()
                    Text("⌃⌥⌘X").font(.caption).foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.borderless)

            HStack {
                Button("Settings & Diagnostics…") {
                    openWindow(id: AirMouseWindowID.settings)
                    NSApp.activate(ignoringOtherApps: true)
                }
                Spacer()
                Button("Quit") {
                    controller.shutdown()
                    NSApp.terminate(nil)
                }
            }
            .font(.caption)
        }
        .padding(14)
        .frame(width: 310)
    }

    private var modeBadge: some View {
        let text = controller.activeMode?.displayName ?? "OFF"
        let color: Color = controller.activeMode == .head ? .blue : (controller.activeMode == .case ? .teal : .secondary)
        return Text(text)
            .font(.caption2.bold())
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }
}

private struct ShortcutChip: View {
    let keys: String
    let label: String

    var body: some View {
        HStack(spacing: 4) {
            Text(keys)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(Color.secondary.opacity(0.14), in: RoundedRectangle(cornerRadius: 4))
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}
