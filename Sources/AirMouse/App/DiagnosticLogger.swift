import Foundation
import os

let airMouseDataFolder: URL = {
    let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("AirMouse", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}()

/// Local-only diagnostic logger. Never sends any data over the network.
/// Records connection steps, Bluetooth product ID & firmware version, live motion
/// sample rate (Hz), closed-case session duration, and exact exit reasons.
final class DiagnosticLogger {
    static let shared = DiagnosticLogger()
    static let log = Logger(subsystem: "local.airmouse", category: "app")

    private let queue = DispatchQueue(label: "local.airmouse.diagnostics", qos: .utility)
    private let folder: URL
    private let currentLogURL: URL
    private var entries: [String] = []
    private var sessionStartUptime: TimeInterval?
    private var sessionMode: String?
    private var sampleTimestamps: [TimeInterval] = []
    private var maxEntries = 1000

    private init() {
        folder = airMouseDataFolder.appendingPathComponent("Diagnostics", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        currentLogURL = folder.appendingPathComponent("airmouse-\(stamp).log")
        record("SYSTEM", SystemInfo.summary)
    }

    func record(_ category: String, _ message: String) {
        let up = ProcessInfo.processInfo.systemUptime
        let line = String(format: "[%.3f] [%@] %@", up, category, message)
        Self.log.notice("\(line, privacy: .public)")
        queue.async { [weak self] in
            guard let self else { return }
            self.entries.append(line)
            if self.entries.count > self.maxEntries {
                self.entries.removeFirst(self.entries.count - self.maxEntries)
            }
            let data = Data((line + "\n").utf8)
            if FileManager.default.fileExists(atPath: self.currentLogURL.path),
               let handle = try? FileHandle(forWritingTo: self.currentLogURL) {
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
                try? handle.close()
            } else {
                try? data.write(to: self.currentLogURL, options: .atomic)
                try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: self.currentLogURL.path)
            }
        }
    }

    func beginSession(mode: AirMouseMode, details: String = "") {
        let now = ProcessInfo.processInfo.systemUptime
        queue.async { [weak self] in
            self?.sessionStartUptime = now
            self?.sessionMode = mode.displayName
            self?.sampleTimestamps.removeAll(keepingCapacity: true)
        }
        record("SESSION_START", "mode=\(mode.displayName) \(details)")
    }

    func noteSample() {
        let now = ProcessInfo.processInfo.systemUptime
        queue.async { [weak self] in
            guard let self else { return }
            self.sampleTimestamps.append(now)
            let cutoff = now - 5.0
            while let first = self.sampleTimestamps.first, first < cutoff {
                self.sampleTimestamps.removeFirst()
            }
        }
    }

    func measuredSampleRateHz() -> Double {
        queue.sync {
            guard sampleTimestamps.count >= 2,
                  let first = sampleTimestamps.first,
                  let last = sampleTimestamps.last,
                  last > first else { return 0 }
            return Double(sampleTimestamps.count - 1) / (last - first)
        }
    }

    func endSession(mode: AirMouseMode, reason: String) {
        let now = ProcessInfo.processInfo.systemUptime
        let duration: TimeInterval = queue.sync {
            defer { sessionStartUptime = nil; sessionMode = nil }
            guard let start = sessionStartUptime else { return 0 }
            return max(0, now - start)
        }
        record("SESSION_END", String(format: "mode=%@ duration=%.1fs reason=%@", mode.displayName, duration, reason))
    }

    func recentText() -> String {
        queue.sync { entries.suffix(250).joined(separator: "\n") }
    }

    func exportURL() -> URL { currentLogURL }
}

/// Mac model, chip and macOS version for local diagnostics.
enum SystemInfo {
    static let summary: String = {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let chip = isAppleSilicon ? "Apple silicon" : "Intel"
        return "\(sysctlString("hw.model") ?? "Mac") · \(chip) · macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
    }()

    static var isAppleSilicon: Bool {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname("hw.optional.arm64", &value, &size, nil, 0) == 0 && value == 1
    }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }
}
