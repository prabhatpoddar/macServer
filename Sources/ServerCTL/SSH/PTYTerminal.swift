import AppKit
import SwiftUI
import Darwin

final class PTYTerminalController: NSObject, ObservableObject {
    @Published var connected = false
    @Published var error: String?

    var onRawData: ((Data) -> Void)?
    var onTerminated: (() -> Void)?

    var currentCols: Int = 100
    var currentRows: Int = 30

    private var process: Process?
    private var masterFd: Int32 = -1
    private var readSource: (any DispatchSourceRead)?
    private let maxChars = 50_000
    private let readQueue = DispatchQueue(label: "com.spacetotech.pty.read", qos: .userInitiated)

    // Thread-safe output buffer without @Published overhead
    private let outputLock = NSLock()
    private var _output = ""
    private var pendingOutputBuffer = ""
    private var isFlushPending = false

    var output: String {
        outputLock.lock()
        defer { outputLock.unlock() }
        return _output + pendingOutputBuffer
    }

    func start(arguments: [String], sudoPassword: String? = nil, initialCols: Int? = nil, initialRows: Int? = nil) {
        stop()
        error = nil
        let cols = initialCols ?? currentCols
        let rows = initialRows ?? currentRows
        currentCols = cols
        currentRows = rows

        if output.isEmpty {
            appendOutput("Connecting interactive shell…\r\n")
        } else {
            appendOutput("\r\n— reconnecting —\r\n")
        }

        var mFd: Int32 = -1
        var sFd: Int32 = -1
        var ws = winsize(ws_row: UInt16(rows), ws_col: UInt16(cols), ws_xpixel: 0, ws_ypixel: 0)
        if openpty(&mFd, &sFd, nil, nil, &ws) != 0 {
            error = "Failed to create pseudo-terminal"
            connected = false
            return
        }

        masterFd = mFd
        let sHandle = FileHandle(fileDescriptor: sFd, closeOnDealloc: true)

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
        proc.arguments = arguments
        proc.standardInput = sHandle
        proc.standardOutput = sHandle
        proc.standardError = sHandle

        var env = ProcessInfo.processInfo.environment
        env["TERM"] = "xterm-256color"
        env["COLORTERM"] = "truecolor"
        env["LANG"] = env["LANG"] ?? "en_US.UTF-8"
        // Ensure static terminal size variables in parent env do not override the PTY
        env.removeValue(forKey: "COLUMNS")
        env.removeValue(forKey: "LINES")
        proc.environment = env
        proc.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                self?.connected = false
                self?.appendOutput("\r\n[session ended]\r\n")
                self?.onTerminated?()
            }
        }

        do {
            try proc.run()
            process = proc
            connected = true
            startReader()

            // Ensure window size is synced to process right after spawn
            if proc.processIdentifier > 0 {
                kill(proc.processIdentifier, SIGWINCH)
            }

            // Delayed SIGWINCH ensures SSH channel receives window-change after PTY setup
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.25) { [weak self] in
                guard let self = self, let pid = self.process?.processIdentifier, pid > 0, self.masterFd >= 0 else { return }
                var currentWs = winsize(ws_row: UInt16(self.currentRows), ws_col: UInt16(self.currentCols), ws_xpixel: 0, ws_ypixel: 0)
                _ = ioctl(self.masterFd, TIOCSWINSZ, &currentWs)
                kill(pid, SIGWINCH)
            }

            if let sudoPassword, !sudoPassword.isEmpty {
                DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.3) { [weak self] in
                    _ = self?.sendText(sudoPassword + "\n")
                }
            }
        } catch {
            connected = false
            self.error = error.localizedDescription
            stop()
        }
    }

    func resize(cols: Int, rows: Int) {
        guard cols > 0, rows > 0 else { return }
        currentCols = cols
        currentRows = rows
        guard masterFd >= 0 else { return }
        var ws = winsize(ws_row: UInt16(rows), ws_col: UInt16(cols), ws_xpixel: 0, ws_ypixel: 0)
        _ = ioctl(masterFd, TIOCSWINSZ, &ws)
        if let pid = process?.processIdentifier, pid > 0 {
            kill(pid, SIGWINCH)
        }
    }

    @discardableResult
    func send(_ data: Data) -> Bool {
        guard masterFd >= 0, !data.isEmpty else { return false }
        return data.withUnsafeBytes { ptr -> Bool in
            guard let base = ptr.baseAddress else { return false }
            let written = Darwin.write(masterFd, base, data.count)
            return written == data.count
        }
    }

    @discardableResult
    func sendText(_ text: String) -> Bool {
        guard let data = text.data(using: .utf8) else { return false }
        return send(data)
    }

    @discardableResult
    func sendCommand(_ command: String) -> Bool {
        sendText(command + "\r")
    }

    func interrupt() {
        _ = send(Data([0x03])) // Ctrl+C
    }

    func clear() {
        outputLock.lock()
        _output = ""
        pendingOutputBuffer = ""
        isFlushPending = false
        outputLock.unlock()
    }

    func appendOutput(_ text: String) {
        outputLock.lock()
        pendingOutputBuffer += text
        let shouldSchedule = !isFlushPending
        if shouldSchedule { isFlushPending = true }
        outputLock.unlock()

        if shouldSchedule {
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.05) { [weak self] in
                self?.flushOutputBuffer()
            }
        }
    }

    private func flushOutputBuffer() {
        outputLock.lock()
        guard isFlushPending else {
            outputLock.unlock()
            return
        }
        isFlushPending = false
        _output += pendingOutputBuffer
        pendingOutputBuffer = ""
        if _output.count > maxChars {
            _output = String(_output.suffix(maxChars - 10_000))
        }
        outputLock.unlock()
    }

    func stop() {
        if let source = readSource {
            readSource = nil
            source.cancel()
        }

        if masterFd >= 0 {
            Darwin.close(masterFd)
            masterFd = -1
        }

        process?.terminationHandler = nil
        process?.terminate()
        process = nil
        connected = false
    }

    deinit { stop() }

    private func startReader() {
        guard masterFd >= 0 else { return }
        let source = DispatchSource.makeReadSource(fileDescriptor: masterFd, queue: readQueue)
        source.setEventHandler { [weak self] in
            guard let self = self, self.masterFd >= 0 else { return }
            var buffer = [UInt8](repeating: 0, count: 8192)
            let readBytes = Darwin.read(self.masterFd, &buffer, buffer.count)
            if readBytes <= 0 {
                source.cancel()
                DispatchQueue.main.async {
                    self.connected = false
                }
            } else {
                let data = Data(buffer[..<readBytes])
                
                // Pass raw binary data directly to xterm delegate
                self.onRawData?(data)

                // Maintain raw text log for export/copy without choking CPU
                if let str = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .ascii) {
                    let cleaned = Self.stripANSI(str)
                    if !cleaned.isEmpty {
                        self.appendOutput(cleaned)
                    }
                }
            }
        }
        source.setCancelHandler { [weak self] in
            if let fd = self?.masterFd, fd >= 0 {
                Darwin.close(fd)
                self?.masterFd = -1
            }
        }
        readSource = source
        source.resume()
    }

    private static let ansiRegex1 = try? NSRegularExpression(pattern: "\\x1B\\[[0-9;?=]*[A-Za-z]")
    private static let ansiRegex2 = try? NSRegularExpression(pattern: "\\x1B\\][^\u{0007}]*\u{0007}")
    private static let ansiRegex3 = try? NSRegularExpression(pattern: "\\x1B[()].")

    static func stripANSI(_ input: String) -> String {
        guard !input.isEmpty else { return "" }
        guard input.contains("\u{001B}") || input.contains("\r") else { return input }

        var s = input
        let fullRange = NSRange(location: 0, length: (s as NSString).length)
        if let r1 = ansiRegex1 {
            s = r1.stringByReplacingMatches(in: s, options: [], range: fullRange, withTemplate: "")
        }
        let range2 = NSRange(location: 0, length: (s as NSString).length)
        if let r2 = ansiRegex2 {
            s = r2.stringByReplacingMatches(in: s, options: [], range: range2, withTemplate: "")
        }
        let range3 = NSRange(location: 0, length: (s as NSString).length)
        if let r3 = ansiRegex3 {
            s = r3.stringByReplacingMatches(in: s, options: [], range: range3, withTemplate: "")
        }
        s = s.replacingOccurrences(of: "\r\n", with: "\n")
        return s.replacingOccurrences(of: "\r", with: "\n")
    }
}
