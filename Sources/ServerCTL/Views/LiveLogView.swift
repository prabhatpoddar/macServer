import SwiftUI
import AppKit

enum LogLevel: String, CaseIterable {
    case error, warn, info, debug

    var color: Color {
        switch self {
        case .error: return STT.red
        case .warn: return STT.amber
        case .info: return STT.zinc300
        case .debug: return STT.zinc500
        }
    }

    static func classify(_ line: String) -> LogLevel {
        let l = line.lowercased()
        if l.contains("error") || l.contains("exception") || l.contains("fatal")
            || l.contains("panic") || l.contains("critical") || l.contains("failed") {
            return .error
        }
        if l.contains("warn") || l.contains("deprecated") {
            return .warn
        }
        if l.contains("debug") || l.contains("trace") || l.contains("verbose") {
            return .debug
        }
        return .info
    }
}

enum LogLevelFilter: String, CaseIterable, Identifiable {
    case all, error, warn, info, debug
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: return "All"
        case .error: return "Error"
        case .warn: return "Warn"
        case .info: return "Info"
        case .debug: return "Debug"
        }
    }
}

enum LogStreamFilter: String, CaseIterable, Identifiable {
    case all, out, err
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: return "stdout+err"
        case .out: return "stdout"
        case .err: return "stderr"
        }
    }
}

struct LogLine: Identifiable, Equatable {
    let id: UInt64
    let text: String
    let level: LogLevel
    let isErr: Bool
}

struct LogSource: Identifiable, Hashable {
    var id: String
    var label: String
}

private final class LogLineInbox: @unchecked Sendable {
    private let lock = NSLock()
    private var pending: [(String, Bool)] = []
    private var flushQueued = false

    func enqueue(_ line: String, isErr: Bool) -> Bool {
        lock.lock()
        pending.append((line, isErr))
        let shouldFlush = !flushQueued
        if shouldFlush { flushQueued = true }
        lock.unlock()
        return shouldFlush
    }

    func drain() -> [(String, Bool)] {
        lock.lock()
        let batch = pending
        pending.removeAll(keepingCapacity: true)
        flushQueued = false
        lock.unlock()
        return batch
    }
}

@MainActor
final class LogStreamController: ObservableObject {
    @Published var lines: [LogLine] = []
    @Published var filter = ""
    @Published var level: LogLevelFilter = .all
    @Published var stream: LogStreamFilter = .all
    @Published var follow = true
    @Published var running = false
    @Published var error: String?
    @Published var exitCode: Int32?
    @Published var cancelled = false

    var onLines: (([String]) -> Void)?
    var onFinish: ((Int32, Bool) -> Void)?

    private var handle: SSHStream?
    private var nextID: UInt64 = 0
    private var userStopped = false
    private var generation = 0
    private let inbox = LogLineInbox()
    private let maxLines = 5000

    var filtered: [LogLine] {
        let needle = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        return lines.filter { line in
            if stream == .out && line.isErr { return false }
            if stream == .err && !line.isErr { return false }
            if let want = level.asLevel, line.level != want { return false }
            if !needle.isEmpty && !line.text.localizedCaseInsensitiveContains(needle) { return false }
            return true
        }
    }

    var matchLabel: String {
        let shown = filtered.count
        if filter.isEmpty && level == .all && stream == .all {
            return "\(lines.count) lines"
        }
        return "\(shown) / \(lines.count) lines"
    }

    func start(session: SSHSession, command: String) {
        stop(user: false)
        generation += 1
        let gen = generation
        error = nil
        userStopped = false
        cancelled = false
        exitCode = nil
        running = true
        do {
            let inbox = self.inbox
            handle = try session.startStream(command, onLine: { [weak self] line, isErr in
                if inbox.enqueue(line, isErr: isErr) {
                    DispatchQueue.main.async {
                        guard let self, self.generation == gen else { return }
                        self.flush()
                    }
                }
            }, onExit: { [weak self] status in
                DispatchQueue.main.async {
                    self?.handleExit(status, generation: gen)
                }
            })
        } catch {
            running = false
            self.error = error.localizedDescription
            onFinish?(1, false)
        }
    }

    func stop(user: Bool = true) {
        if user && running {
            userStopped = true
            cancelled = true
        }
        handle?.stop()
        handle = nil
        running = false
    }

    func clear() {
        lines = []
        nextID = 0
    }

    private func flush() {
        let batch = inbox.drain()
        guard !batch.isEmpty else { return }

        var next = lines
        for (text, isErr) in batch {
            nextID += 1
            next.append(LogLine(id: nextID, text: text, level: LogLevel.classify(text), isErr: isErr))
        }
        if next.count > maxLines {
            next = Array(next.suffix(maxLines))
        }
        lines = next
        onLines?(batch.map(\.0))
    }

    private func handleExit(_ status: Int32, generation: Int) {
        guard generation == self.generation else { return }
        flush()
        running = false
        handle = nil
        exitCode = status
        onFinish?(status, userStopped || cancelled)
        if userStopped { return }
        if status == 0 || status == 15 || status == 143 { return }
        if lines.isEmpty {
            error = "Command failed (exit \(status))"
        }
    }
}

private extension LogLevelFilter {
    var asLevel: LogLevel? {
        switch self {
        case .all: return nil
        case .error: return .error
        case .warn: return .warn
        case .info: return .info
        case .debug: return .debug
        }
    }
}

struct LiveLogPane: View {
    @ObservedObject var controller: LogStreamController
    var sources: [LogSource]
    @Binding var selected: String
    var allowsEmptySelection: Bool = false
    var emptyHint: String = "Select a source to stream logs"
    var onStart: (String) -> Void

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            if let error = controller.error {
                ErrorBanner(text: error) {
                    onStart(selected)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
            logBody
        }
        .background(STT.card)
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .onAppear { kickoff() }
        .onDisappear { controller.stop() }
        .onChange(of: selected) { _, _ in
            controller.clear()
            kickoff()
        }
    }

    private var toolbar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(controller.running ? STT.emerald : STT.zinc600)
                        .frame(width: 7, height: 7)
                        .shadow(color: controller.running ? STT.emerald.opacity(0.8) : .clear, radius: 3)
                    Text("LIVE LOGS")
                        .font(STT.monoXs)
                        .tracking(0.8)
                        .foregroundStyle(STT.zinc400)
                    Text(controller.matchLabel)
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc600)
                }
                Spacer()
                if !sources.isEmpty {
                    Picker("Source", selection: $selected) {
                        ForEach(sources) { src in
                            Text(src.label).tag(src.id)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(maxWidth: 220)
                }
                STTButton(
                    title: controller.running ? "Pause" : "Resume",
                    symbol: controller.running ? "pause.fill" : "play.fill",
                    kind: .ghost
                ) {
                    if controller.running {
                        controller.stop()
                    } else {
                        kickoff()
                    }
                }
                STTButton(title: "Clear", symbol: "trash", kind: .ghost) {
                    controller.clear()
                }
            }
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                        .font(.system(size: 12))
                        .foregroundStyle(STT.zinc500)
                    TextField("Filter logs…", text: $controller.filter)
                        .textFieldStyle(.plain)
                        .font(STT.monoSm)
                    if !controller.filter.isEmpty {
                        Button {
                            controller.filter = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(STT.zinc600)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .frame(height: 28)
                .background(STT.zinc900)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.zinc800, lineWidth: 1))

                Picker("Level", selection: $controller.level) {
                    ForEach(LogLevelFilter.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 280)

                Picker("Stream", selection: $controller.stream) {
                    ForEach(LogStreamFilter.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.menu)
                .frame(width: 120)

                Toggle("Follow", isOn: $controller.follow)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11))
                    .foregroundStyle(STT.zinc400)
            }
        }
        .padding(10)
        .overlay(alignment: .bottom) { STT.border.frame(height: 1) }
    }

    @ViewBuilder
    private var logBody: some View {
        let rows = controller.filtered
        if selected.isEmpty && !allowsEmptySelection {
            Text(emptyHint)
                .font(STT.mono)
                .foregroundStyle(STT.zinc600)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if rows.isEmpty {
            Text(emptyMessage)
                .font(STT.mono)
                .foregroundStyle(STT.zinc600)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(rows) { line in
                            HStack(alignment: .top, spacing: 8) {
                                if line.isErr {
                                    Text("ERR")
                                        .font(STT.monoXs)
                                        .foregroundStyle(STT.red)
                                        .frame(width: 28, alignment: .leading)
                                }
                                Text(line.text)
                                    .font(STT.monoSm)
                                    .foregroundStyle(line.level.color)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.vertical, 1)
                            .id(line.id)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                }
                .onChange(of: rows.last?.id) { _, id in
                    guard controller.follow, let id else { return }
                    proxy.scrollTo(id, anchor: .bottom)
                }
            }
        }
    }

    private var emptyMessage: String {
        if controller.running {
            if !controller.filter.isEmpty || controller.level != .all || controller.stream != .all {
                return "No lines match the current filters"
            }
            return "Waiting for logs…"
        }
        return "Stream paused"
    }

    private func kickoff() {
        if selected.isEmpty && !allowsEmptySelection {
            controller.stop()
            return
        }
        onStart(selected)
    }
}

struct JobTerminalPane: View {
    @ObservedObject var controller: LogStreamController
    var onCancel: () -> Void

    private var statusText: String {
        if controller.running { return "Running" }
        if controller.cancelled { return "Cancelled" }
        if let code = controller.exitCode {
            return code == 0 ? "Succeeded" : "Failed · exit \(code)"
        }
        return "Waiting"
    }

    private var statusColor: Color {
        if controller.running { return STT.amber }
        if controller.cancelled { return STT.zinc400 }
        if controller.exitCode == 0 { return STT.emerald }
        if controller.exitCode != nil { return STT.red }
        return STT.zinc500
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 8, height: 8)
                    .shadow(color: controller.running ? statusColor.opacity(0.85) : .clear, radius: 4)
                Text(statusText.uppercased())
                    .font(STT.monoXs)
                    .tracking(0.8)
                    .foregroundStyle(statusColor)
                Text("\(controller.lines.count) lines")
                    .font(STT.monoXs)
                    .foregroundStyle(STT.zinc600)
                Spacer()
                Toggle("Follow", isOn: $controller.follow)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11))
                    .foregroundStyle(STT.zinc400)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

            terminal
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if !controller.running, let code = controller.exitCode, code != 0 {
                let logText = controller.lines.map(\.text).joined(separator: "\n")
                let diagnostics = BuildDiagnostics.analyzeBuildLog(logText)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "wrench.and.screwdriver.fill")
                            .foregroundStyle(STT.amber)
                        Text(code == 79 ? "MERGE CONFLICT ENCOUNTERED" : "BUILD FAILURE DIAGNOSTICS")
                            .font(STT.monoXs)
                            .tracking(1)
                            .foregroundStyle(STT.amber)
                    }
                    if code == 79 {
                        Text("Git pull encountered unmerged files during deployment. Use the 'Resolve Conflicts' tool on the project page to select merge strategy.")
                            .font(.system(size: 11))
                            .foregroundStyle(STT.zinc300)
                    } else {
                        ForEach(diagnostics) { diag in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(diag.title)
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(STT.red)
                                Text(diag.description)
                                    .font(.system(size: 11))
                                    .foregroundStyle(STT.zinc300)
                                Text("Suggested Fix: \(diag.suggestedFix)")
                                    .font(STT.monoXs)
                                    .foregroundStyle(STT.cyan)
                            }
                            .padding(8)
                            .background(STT.zinc900)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                    }
                }
                .padding(10)
                .background(STT.amber.opacity(0.12))
                .overlay(alignment: .top) { STT.border.frame(height: 1) }
            }

            HStack(spacing: 8) {
                STTButton(title: "Copy log", symbol: "doc.on.doc", kind: .ghost, enabled: !controller.lines.isEmpty) {
                    copyLog()
                }
                Spacer()
                if controller.running {
                    STTButton(title: "Cancel", symbol: "stop.fill", kind: .destructive, action: onCancel)
                } else if controller.exitCode == 0 {
                    Badge(text: "Done", kind: .success)
                } else if controller.exitCode == 79 {
                    Badge(text: "Merge Conflict", kind: .warning)
                } else if controller.exitCode != nil {
                    Badge(text: "Build Failed", kind: .error)
                }
            }
            .padding(12)
            .overlay(alignment: .top) { STT.border.frame(height: 1) }
        }
        .background(STT.zinc900)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.border, lineWidth: 1))
    }

    private var terminal: some View {
        let rows = controller.lines
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    if rows.isEmpty {
                        Text(controller.running ? "Waiting for remote output…" : "No output")
                            .font(STT.monoSm)
                            .foregroundStyle(STT.zinc600)
                            .padding(.vertical, 8)
                    }
                    ForEach(rows) { line in
                        HStack(alignment: .top, spacing: 10) {
                            Text(prompt)
                                .font(STT.monoXs)
                                .foregroundStyle(line.isErr ? STT.red.opacity(0.7) : STT.cyan.opacity(0.55))
                            Text(line.text)
                                .font(STT.monoSm)
                                .foregroundStyle(line.isErr ? STT.red : line.level.color)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .id(line.id)
                    }
                    if controller.running {
                        HStack(spacing: 8) {
                            Text(prompt)
                                .font(STT.monoXs)
                                .foregroundStyle(STT.cyan.opacity(0.55))
                            Rectangle()
                                .fill(STT.cyan)
                                .frame(width: 7, height: 13)
                                .opacity(0.85)
                        }
                        .id("cursor")
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color.black.opacity(0.35))
            .onChange(of: controller.lines.count) {
                guard controller.follow else { return }
                if controller.running {
                    proxy.scrollTo("cursor", anchor: .bottom)
                } else if let id = controller.lines.last?.id {
                    proxy.scrollTo(id, anchor: .bottom)
                }
            }
            .onChange(of: controller.running) {
                guard controller.follow, let id = controller.lines.last?.id else { return }
                proxy.scrollTo(id, anchor: .bottom)
            }
        }
    }

    private var prompt: String { "›" }

    private func copyLog() {
        let text = controller.lines.map(\.text).joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
