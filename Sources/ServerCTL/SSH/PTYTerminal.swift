import AppKit
import SwiftUI

final class PTYTerminalController: NSObject, ObservableObject {
    @Published var connected = false
    @Published var error: String?
    @Published var output = ""

    private var process: Process?
    private var stdinHandle: FileHandle?
    private var stdoutHandle: FileHandle?
    private var utf8Leftover = Data()
    private let maxChars = 180_000

    func start(arguments: [String], sudoPassword: String? = nil) {
        stop()
        error = nil
        if output.isEmpty {
            output = "Connecting interactive shell…\n"
        } else {
            output += "\n— reconnecting —\n"
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
        proc.arguments = arguments

        let stdinPipe = Pipe()
        let stdoutPipe = Pipe()
        proc.standardInput = stdinPipe
        proc.standardOutput = stdoutPipe
        proc.standardError = stdoutPipe

        var env = ProcessInfo.processInfo.environment
        env["TERM"] = "xterm-256color"
        env["LANG"] = env["LANG"] ?? "en_US.UTF-8"
        proc.environment = env
        proc.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                self?.connected = false
                self?.append("\n[session ended]\n")
            }
        }

        do {
            try proc.run()
            process = proc
            stdinHandle = stdinPipe.fileHandleForWriting
            stdoutHandle = stdoutPipe.fileHandleForReading
            connected = true
            startReader()
            if let sudoPassword, !sudoPassword.isEmpty {
                DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.8) { [weak self] in
                    _ = self?.sendText(sudoPassword + "\n")
                }
            }
        } catch {
            connected = false
            self.error = error.localizedDescription
        }
    }

    @discardableResult
    func send(_ data: Data) -> Bool {
        guard let handle = stdinHandle, !data.isEmpty else { return false }
        do {
            try handle.write(contentsOf: data)
            return true
        } catch {
            DispatchQueue.main.async { self.connected = false }
            return false
        }
    }

    @discardableResult
    func sendText(_ text: String) -> Bool {
        send(Data(text.utf8))
    }

    @discardableResult
    func sendCommand(_ command: String) -> Bool {
        sendText(command + "\n")
    }

    func interrupt() {
        _ = send(Data([0x03]))
    }

    func clear() {
        output = ""
    }

    func appendOutput(_ text: String) {
        append(text)
    }

    func stop() {
        stdoutHandle?.readabilityHandler = nil
        process?.terminationHandler = nil
        process?.terminate()
        process = nil
        try? stdinHandle?.close()
        stdinHandle = nil
        stdoutHandle = nil
        utf8Leftover.removeAll()
        connected = false
    }

    deinit { stop() }

    private func startReader() {
        stdoutHandle?.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                DispatchQueue.main.async {
                    self?.connected = false
                    self?.append("\n[session ended]\n")
                }
                return
            }
            self?.ingest(data)
        }
    }

    private func ingest(_ data: Data) {
        utf8Leftover.append(data)
        if let text = String(data: utf8Leftover, encoding: .utf8) {
            utf8Leftover.removeAll(keepingCapacity: true)
            let cleaned = Self.stripANSI(text)
            guard !cleaned.isEmpty else { return }
            DispatchQueue.main.async { self.append(cleaned) }
            return
        }
        if utf8Leftover.count > 4 {
            let keep = utf8Leftover.suffix(4)
            let ready = Data(utf8Leftover.dropLast(4))
            utf8Leftover = Data(keep)
            let text = Self.stripANSI(String(decoding: ready, as: UTF8.self))
            guard !text.isEmpty else { return }
            DispatchQueue.main.async { self.append(text) }
        }
    }

    private func append(_ text: String) {
        output += text
        if output.count > maxChars {
            output = String(output.suffix(maxChars - 30_000))
        }
    }

    static func stripANSI(_ input: String) -> String {
        var s = input
            .replacingOccurrences(of: "\u{001B}\\[[0-9;?=]*[A-Za-z]", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\u{001B}\\][^\u{0007}]*\u{0007}", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\u{001B}[()].", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\r\n", with: "\n")
        s = s.replacingOccurrences(of: "\r", with: "\n")
        return s
    }
}
