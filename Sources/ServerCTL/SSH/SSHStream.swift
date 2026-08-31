import Foundation
import Darwin

/// Long-running SSH command that delivers stdout/stderr line by line until stopped.
final class SSHStream: @unchecked Sendable {
    private let process: Process
    private let onLine: @Sendable (String, Bool) -> Void
    private let onExit: @Sendable (Int32) -> Void
    private let lock = NSLock()
    private var outBuf = Data()
    private var errBuf = Data()
    private var stopped = false
    private var exited = false

    init(
        executable: String,
        arguments: [String],
        environment: [String: String]? = nil,
        onLine: @escaping @Sendable (String, Bool) -> Void,
        onExit: @escaping @Sendable (Int32) -> Void
    ) throws {
        self.onLine = onLine
        self.onExit = onExit

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let environment { process.environment = environment }
        process.qualityOfService = .userInitiated

        let out = Pipe()
        let err = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice
        self.process = process

        out.fileHandleForReading.readabilityHandler = { [weak self] handle in
            self?.consume(handle.availableData, isErr: false)
        }
        err.fileHandleForReading.readabilityHandler = { [weak self] handle in
            self?.consume(handle.availableData, isErr: true)
        }
        process.terminationHandler = { [weak self] proc in
            self?.finish(status: proc.terminationStatus)
        }

        try process.run()
    }

    func stop() {
        lock.lock()
        if stopped {
            lock.unlock()
            return
        }
        stopped = true
        lock.unlock()

        (process.standardOutput as? Pipe)?.fileHandleForReading.readabilityHandler = nil
        (process.standardError as? Pipe)?.fileHandleForReading.readabilityHandler = nil
        if process.isRunning {
            process.terminate()
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.4) { [process] in
                if process.isRunning {
                    kill(process.processIdentifier, SIGKILL)
                }
            }
        }
    }

    deinit { stop() }

    private func consume(_ data: Data, isErr: Bool) {
        guard !data.isEmpty else { return }
        lock.lock()
        if stopped {
            lock.unlock()
            return
        }
        if isErr { errBuf.append(data) } else { outBuf.append(data) }
        let lines = drainLocked(isErr: isErr, flush: false)
        lock.unlock()
        for line in lines { onLine(line, isErr) }
    }

    private func finish(status: Int32) {
        lock.lock()
        if exited {
            lock.unlock()
            return
        }
        exited = true
        let outLines = drainLocked(isErr: false, flush: true)
        let errLines = drainLocked(isErr: true, flush: true)
        lock.unlock()

        (process.standardOutput as? Pipe)?.fileHandleForReading.readabilityHandler = nil
        (process.standardError as? Pipe)?.fileHandleForReading.readabilityHandler = nil

        for line in outLines { onLine(line, false) }
        for line in errLines { onLine(line, true) }
        onExit(status)
    }

    private func drainLocked(isErr: Bool, flush: Bool) -> [String] {
        var buf = isErr ? errBuf : outBuf
        var lines: [String] = []
        while let range = Self.firstLineBreak(in: buf) {
            let chunk = buf.subdata(in: buf.startIndex..<range.lowerBound)
            buf.removeSubrange(..<range.upperBound)
            if let line = Self.decodeLine(chunk) {
                lines.append(line)
            }
        }
        if flush, !buf.isEmpty {
            if let line = Self.decodeLine(buf) {
                lines.append(line)
            }
            buf.removeAll()
        }
        if isErr { errBuf = buf } else { outBuf = buf }
        return lines
    }

    /// Treat both `\n` and `\r` as line breaks so docker pull progress (`\r` updates) streams live.
    private static func firstLineBreak(in buf: Data) -> Range<Data.Index>? {
        guard let cr = buf.firstIndex(of: 0x0d) else {
            return buf.range(of: Data([0x0a]))
        }
        if let lf = buf.firstIndex(of: 0x0a), lf < cr {
            return lf..<buf.index(after: lf)
        }
        let afterCR = buf.index(after: cr)
        if afterCR < buf.endIndex, buf[afterCR] == 0x0a {
            return cr..<buf.index(after: afterCR)
        }
        return cr..<afterCR
    }

    private static func decodeLine(_ data: Data) -> String? {
        var s = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        if s.hasSuffix("\r") { s.removeLast() }
        s = PTYTerminalController.stripANSI(s)
        let trimmed = s.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? nil : s
    }
}
