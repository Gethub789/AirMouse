import AppKit
import SwiftUI

enum AirMouseWindowID {
    static let settings = "settings"
}

struct AirMouseApp: App {
    @NSApplicationDelegateAdaptor(AirMouseAppDelegate.self) private var delegate
    @StateObject private var controller = AirMouseAppController.shared

    var body: some Scene {
        MenuBarExtra {
            MenuBarPopoverView(controller: controller)
        } label: {
            HStack(spacing: 3) {
                Image(systemName: controller.menuBarSymbol)
                if !controller.menuBarTitle.isEmpty {
                    Text(controller.menuBarTitle)
                }
            }
        }
        .menuBarExtraStyle(.window)

        Window("AirMouse Settings", id: AirMouseWindowID.settings) {
            SettingsWindowView(controller: controller)
        }
        .defaultSize(width: 720, height: 540)
        .defaultLaunchBehavior(.suppressed)
    }
}

final class AirMouseAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            AirMouseAppController.shared.start()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            AirMouseAppController.shared.shutdown()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

@main
struct AirMouseEntryPoint {
    static func main() {
        let args = CommandLine.arguments
        if args.contains("--check-audio-output-policy") {
            runAudioOutputPolicyChecks()
        } else if let idx = args.firstIndex(of: "--check-closed-case-tap") {
            let fixtures = args.indices.contains(idx + 1) ? URL(fileURLWithPath: args[idx + 1]) : nil
            do { try runClosedCaseTapChecks(fixtures: fixtures) }
            catch { fputs("Closed-case tap check failed: \(error.localizedDescription)\n", stderr); exit(1) }
        } else if args.contains("--check-closed-case-native") {
            do { try runClosedCaseNativeChecks() }
            catch { fputs("Closed-case native check failed: \(error.localizedDescription)\n", stderr); exit(1) }
        } else if args.contains("--self-test") {
            runAudioOutputPolicyChecks()
            let bounds = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
            selfCheck(screenPoint(CGPoint(x: 0.5, y: 0.5), bounds: bounds) == CGPoint(x: -960, y: 540))
            selfCheck(screenPoint(.zero, bounds: bounds) == CGPoint(x: -1919, y: 1))
            selfCheck(screenPoint(CGPoint(x: 1, y: 1), bounds: bounds) == CGPoint(x: -1, y: 1079))
            runPoseChecks()
            runSlideControlChecks()
            do { try runClosedCaseStageChecks() }
            catch { fputs("Closed-case stage check failed: \(error.localizedDescription)\n", stderr); exit(1) }
            do { try runClosedCaseTapChecks(fixtures: nil) }
            catch { fputs("Closed-case tap check failed: \(error.localizedDescription)\n", stderr); exit(1) }
            do { try runDragLockChecks() }
            catch { fputs("Drag lock check failed: \(error.localizedDescription)\n", stderr); exit(1) }
            do { try runTwistScrollChecks() }
            catch { fputs("Twist-to-scroll check failed: \(error.localizedDescription)\n", stderr); exit(1) }
            print("PASS: AirMouse self-test (audio output policy, screen mapping, pose math, slideshow taps, session stages, closed-case tap detection, drag lock, twist-to-scroll)")
        } else {
            AirMouseApp.main()
        }
    }
}
