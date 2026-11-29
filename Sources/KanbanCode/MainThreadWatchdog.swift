import Foundation
import KanbanCodeCore
import QuartzCore
import os

/// Detects main thread hangs by pinging from a background thread.
/// Logs any hang > threshold to ~/.kanban-code/logs/main-thread-hangs.log
/// Enabled by default; set KANBAN_WATCHDOG=0 to disable.
final class MainThreadWatchdog: @unchecked Sendable {
    static let shared = MainThreadWatchdog()

    private let checkInterval: TimeInterval = 0.1
    private let minLogInterval: TimeInterval = 10
    private let minSampleInterval: TimeInterval = 300
    private let maxSampleFiles = 40
    private let maxSampleBytes: UInt64 = 250 * 1024 * 1024
    private let _isRunning = os.OSAllocatedUnfairLock(initialState: false)
    private let isSampling = os.OSAllocatedUnfairLock(initialState: false)
    private let lastLogTime = os.OSAllocatedUnfairLock(initialState: Date.distantPast)
    private let lastSampleTime = os.OSAllocatedUnfairLock(initialState: Date.distantPast)
    private let logPath: String
    private let samplesDir: String
    private let formatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private init() {
        let logsDir = (NSHomeDirectory() as NSString).appendingPathComponent(".kanban-code/logs")
        try? FileManager.default.createDirectory(atPath: logsDir, withIntermediateDirectories: true)
        logPath = (logsDir as NSString).appendingPathComponent("main-thread-hangs.log")
        samplesDir = (logsDir as NSString).appendingPathComponent("main-thread-samples")
        try? FileManager.default.createDirectory(atPath: samplesDir, withIntermediateDirectories: true)
        pruneSamples()
    }

    func start() {
        guard ProcessInfo.processInfo.environment["KANBAN_WATCHDOG"] != "0" else { return }

        let alreadyRunning = _isRunning.withLock { val -> Bool in
            if val { return true }
            val = true
            return false
        }
        guard !alreadyRunning else { return }
        log("WATCHDOG START pid=\(ProcessInfo.processInfo.processIdentifier)")

        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else { return }
            var stats = StallStats()

            // This block never returns, so GCD's autorelease pool around it
            // never drains; give each ping its own (see MemoryDiagnostics, #44).
            while self._isRunning.withLock({ $0 }) { autoreleasepool {
                let semaphore = DispatchSemaphore(value: 0)
                let pingTime = CACurrentMediaTime()

                DispatchQueue.main.async {
                    semaphore.signal()
                }

                if semaphore.wait(timeout: .now() + 0.5) == .timedOut {
                    self.logThrottled(String(format: "HANG: main thread blocked for >500ms at %.3f", pingTime))
                    self.captureSampleThrottled(reason: "hang")
                    semaphore.wait()
                }
                stats.record(CACurrentMediaTime() - pingTime)
                if let line = stats.flushIfDue(now: CACurrentMediaTime()) {
                    self.log(line)
                }

                Thread.sleep(forTimeInterval: self.checkInterval)
            } }
        }
    }

    /// Per-minute counts of main-thread stalls, as seen by the pings.
    private struct StallStats {
        var windowStart = CACurrentMediaTime()
        var pings = 0
        var over50 = 0
        var over100 = 0
        var over250 = 0
        var over500 = 0
        var maxStall: Double = 0

        mutating func record(_ elapsed: Double) {
            pings += 1
            if elapsed > 0.05 { over50 += 1 }
            if elapsed > 0.1 { over100 += 1 }
            if elapsed > 0.25 { over250 += 1 }
            if elapsed > 0.5 { over500 += 1 }
            maxStall = max(maxStall, elapsed)
        }

        mutating func flushIfDue(now: Double) -> String? {
            guard now - windowStart >= 60 else { return nil }
            let line = String(
                format: "STATS %.0fs pings=%d >50ms=%d >100ms=%d >250ms=%d >500ms=%d max=%.0fms",
                now - windowStart, pings, over50, over100, over250, over500, maxStall * 1000
            )
            self = StallStats(windowStart: now)
            return line
        }
    }

    func stop() {
        _isRunning.withLock { $0 = false }
    }

    private func log(_ message: String) {
        let timestamp = formatter.string(from: Date())
        let line = "[\(timestamp)] \(message)\n"
        if let data = line.data(using: .utf8) {
            do {
                let url = URL(fileURLWithPath: logPath)
                if !FileManager.default.fileExists(atPath: logPath) {
                    FileManager.default.createFile(atPath: logPath, contents: nil)
                }
                let handle = try FileHandle(forWritingTo: url)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: data)
            } catch {
                // Diagnostic logging must never make an existing hang worse.
            }
        }
    }

    private func logThrottled(_ message: String) {
        let shouldLog = lastLogTime.withLock { last -> Bool in
            let now = Date()
            guard now.timeIntervalSince(last) >= minLogInterval else { return false }
            last = now
            return true
        }
        if shouldLog {
            log(message)
            KanbanCodeLog.warn("main-thread", message)
        }
    }

    private func captureSampleThrottled(reason: String) {
        let startedSampling = isSampling.withLock { sampling -> Bool in
            guard !sampling else { return false }
            sampling = true
            return true
        }
        guard startedSampling else { return }

        let shouldSample = lastSampleTime.withLock { last -> Bool in
            let now = Date()
            guard now.timeIntervalSince(last) >= minSampleInterval else { return false }
            last = now
            return true
        }
        guard shouldSample else {
            isSampling.withLock { $0 = false }
            return
        }

        let pid = String(ProcessInfo.processInfo.processIdentifier)
        let stamp = formatter.string(from: Date())
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: ".", with: "-")
        let samplePath = (samplesDir as NSString).appendingPathComponent(
            "main-thread-\(reason)-\(stamp)-pid\(pid).sample.txt"
        )
        log("SAMPLE START reason=\(reason) path=\(samplePath)")

        DispatchQueue.global(qos: .utility).async { [samplePath] in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/sample")
            process.arguments = [pid, "1", "-file", samplePath]
            process.standardOutput = nil
            process.standardError = nil
            process.terminationHandler = { proc in
                self.log("SAMPLE END status=\(proc.terminationStatus) path=\(samplePath)")
                self.pruneSamples()
                self.isSampling.withLock { $0 = false }
            }
            do {
                try process.run()
            } catch {
                self.log("SAMPLE FAILED error=\(error) path=\(samplePath)")
                self.isSampling.withLock { $0 = false }
            }
        }
    }

    private func pruneSamples() {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: URL(fileURLWithPath: samplesDir),
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        let files = urls.compactMap { url -> (url: URL, date: Date, size: UInt64)? in
            guard url.pathExtension == "txt",
                  let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            else { return nil }
            return (
                url,
                values.contentModificationDate ?? .distantPast,
                UInt64(values.fileSize ?? 0)
            )
        }
        .sorted { $0.date > $1.date }

        var totalBytes: UInt64 = 0
        for (index, file) in files.enumerated() {
            totalBytes += file.size
            if index >= maxSampleFiles || totalBytes > maxSampleBytes {
                try? fm.removeItem(at: file.url)
            }
        }
    }
}
