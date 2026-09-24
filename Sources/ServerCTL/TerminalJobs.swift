import Foundation
import Combine
import SwiftUI
import AppKit

enum TerminalJobPhase: String, Equatable {
    case running, succeeded, failed, cancelled

    var label: String {
        switch self {
        case .running: return "Running"
        case .succeeded: return "Succeeded"
        case .failed: return "Failed"
        case .cancelled: return "Cancelled"
        }
    }
}

@MainActor
final class BackgroundTerminalJob: ObservableObject, Identifiable {
    let id: UUID
    let title: String
    let project: String
    let projectPath: String?
    let pm2Target: String?
    let kind: String
    let command: String
    let logs: LogStreamController
    let startedAt: Date

    @Published var isMinimized: Bool = false
    @Published var phase: TerminalJobPhase = .running
    @Published var statusMessage: String = "Starting…"
    @Published var finishedAt: Date? = nil

    private var cancellables = Set<AnyCancellable>()
    private var session: SSHSession?

    init(
        title: String,
        project: String,
        projectPath: String? = nil,
        pm2Target: String? = nil,
        kind: String = "job",
        command: String,
        logs: LogStreamController? = nil,
        id: UUID = UUID()
    ) {
        self.id = id
        self.title = title
        self.project = project
        self.projectPath = projectPath
        self.pm2Target = pm2Target
        self.kind = kind
        self.command = command
        let controller = logs ?? LogStreamController()
        self.logs = controller
        self.startedAt = Date()
        self.statusMessage = "Running…"

        // Subscribe to controller running state changes
        controller.$running
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isRunning in
                guard let self else { return }
                if isRunning {
                    self.phase = .running
                    self.statusMessage = "Running…"
                }
            }
            .store(in: &cancellables)

        // Subscribe to exit code
        controller.$exitCode
            .receive(on: DispatchQueue.main)
            .sink { [weak self] code in
                guard let self else { return }
                if let code {
                    self.finishedAt = Date()
                    if code == 0 {
                        self.phase = .succeeded
                        self.statusMessage = "Succeeded"
                    } else {
                        self.phase = .failed
                        self.statusMessage = "Failed · exit \(code)"
                    }
                }
            }
            .store(in: &cancellables)

        // Subscribe to cancellation
        controller.$cancelled
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isCancelled in
                guard let self else { return }
                if isCancelled {
                    self.phase = .cancelled
                    self.statusMessage = "Cancelled"
                }
            }
            .store(in: &cancellables)
        // Forward controller changes
        controller.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)
    }

    var isRunning: Bool {
        logs.running || phase == .running
    }

    var isSuccess: Bool {
        if logs.running { return false }
        if let code = logs.exitCode { return code == 0 }
        return phase == .succeeded
    }

    var isFailed: Bool {
        if logs.running { return false }
        if let code = logs.exitCode, code != 0 { return true }
        if logs.error != nil { return true }
        return phase == .failed
    }

    var isCancelled: Bool {
        if logs.running { return false }
        return logs.cancelled || phase == .cancelled
    }

    func start(session: SSHSession, onFinish: ((BackgroundTerminalJob) -> Void)? = nil) {
        self.session = session
        phase = .running
        statusMessage = "Running…"
        logs.clear()

        logs.onFinish = { [weak self] status, wasCancelled in
            guard let self else { return }
            self.finishedAt = Date()
            if wasCancelled {
                self.phase = .cancelled
                self.statusMessage = "Cancelled"
            } else if status == 0 {
                self.phase = .succeeded
                self.statusMessage = "Succeeded"
            } else {
                self.phase = .failed
                self.statusMessage = "Failed · exit \(status)"
            }
            onFinish?(self)
        }

        logs.start(session: session, command: command)
    }

    func cancel() {
        logs.stop(user: true)
        phase = .cancelled
        statusMessage = "Cancelled"
        finishedAt = Date()
    }
}

@MainActor
final class TerminalJobCenter: ObservableObject {
    @Published var jobs: [BackgroundTerminalJob] = []
    @Published var focusedJobID: UUID? = nil

    private var jobCancellables = [UUID: AnyCancellable]()
    var onNotify: ((_ message: String, _ isError: Bool, _ project: String) -> Void)?

    init() {}

    private func observe(job: BackgroundTerminalJob) {
        jobCancellables[job.id] = job.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
    }

    var focusedJob: BackgroundTerminalJob? {
        guard let id = focusedJobID else { return nil }
        return jobs.first { $0.id == id && !$0.isMinimized }
    }

    var minimizedJobs: [BackgroundTerminalJob] {
        jobs.filter { $0.isMinimized }
    }

    var runningCount: Int {
        jobs.filter { $0.isRunning }.count
    }

    var hasRunning: Bool {
        jobs.contains { $0.isRunning }
    }

    func start(
        session: SSHSession,
        title: String,
        project: String,
        projectPath: String? = nil,
        pm2Target: String? = nil,
        kind: String = "job",
        command: String
    ) -> BackgroundTerminalJob {
        objectWillChange.send()
        let job = BackgroundTerminalJob(
            title: title,
            project: project,
            projectPath: projectPath,
            pm2Target: pm2Target,
            kind: kind,
            command: command
        )
        observe(job: job)
        jobs.append(job)
        focusedJobID = job.id
        job.isMinimized = false

        job.start(session: session) { [weak self] finishedJob in
            guard let self else { return }
            self.objectWillChange.send()
            if finishedJob.isSuccess {
                self.onNotify?("\(finishedJob.title) finished for \(finishedJob.project)", false, finishedJob.project)
            } else if finishedJob.isFailed {
                let codeStr = finishedJob.logs.exitCode != nil ? " (exit \(finishedJob.logs.exitCode!))" : ""
                self.onNotify?("\(finishedJob.title) failed\(codeStr) for \(finishedJob.project)", true, finishedJob.project)
            }
        }

        return job
    }

    func minimize(_ job: BackgroundTerminalJob) {
        objectWillChange.send()
        job.isMinimized = true
        if focusedJobID == job.id {
            focusedJobID = nil
        }
    }

    func restore(_ job: BackgroundTerminalJob) {
        objectWillChange.send()
        job.isMinimized = false
        focusedJobID = job.id
    }

    func dismiss(_ job: BackgroundTerminalJob) {
        objectWillChange.send()
        if job.isRunning {
            job.cancel()
        }
        jobCancellables.removeValue(forKey: job.id)
        jobs.removeAll { $0.id == job.id }
        if focusedJobID == job.id {
            focusedJobID = nil
        }
    }

    func cancel(_ job: BackgroundTerminalJob) {
        objectWillChange.send()
        job.cancel()
    }

    func isBusy(project: String) -> Bool {
        jobs.contains { $0.project == project && $0.isRunning }
    }

    func clear() {
        objectWillChange.send()
        for job in jobs where job.isRunning {
            job.cancel()
        }
        jobCancellables.removeAll()
        jobs.removeAll()
        focusedJobID = nil
    }
}

// MARK: - Floating Terminal Job Dock & Button

struct FloatingTerminalJobDock: View {
    @EnvironmentObject var terminalJobs: TerminalJobCenter

    init() {}

    var body: some View {
        let minimized = terminalJobs.minimizedJobs
        if !minimized.isEmpty {
            VStack(alignment: .trailing, spacing: 8) {
                if minimized.count > 1 {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(terminalJobs.hasRunning ? STT.cyan : STT.zinc500)
                            .frame(width: 6, height: 6)
                        Text("\(minimized.count) active tasks")
                            .font(STT.monoXs)
                            .foregroundStyle(STT.zinc400)
                        Spacer()
                        Button("Dismiss All") {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                for job in minimized {
                                    terminalJobs.dismiss(job)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc400)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color(red: 18 / 255, green: 18 / 255, blue: 22 / 255).opacity(0.95))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.border, lineWidth: 1))
                }

                ForEach(minimized) { job in
                    FloatingJobPill(
                        job: job,
                        onRestore: {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                terminalJobs.restore(job)
                            }
                        },
                        onDismiss: {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                terminalJobs.dismiss(job)
                            }
                        }
                    )
                }
            }
            .frame(width: 320)
            .transition(.move(edge: .trailing).combined(with: .opacity))
        }
    }
}

struct FloatingJobPill: View {
    @ObservedObject var job: BackgroundTerminalJob
    var onRestore: () -> Void
    var onDismiss: () -> Void

    @State private var isHovered = false

    init(job: BackgroundTerminalJob, onRestore: @escaping () -> Void, onDismiss: @escaping () -> Void) {
        self.job = job
        self.onRestore = onRestore
        self.onDismiss = onDismiss
    }

    private var statusBorderColor: Color {
        if job.isRunning { return STT.cyan.opacity(0.65) }
        if job.isSuccess { return STT.emerald.opacity(0.7) }
        if job.isFailed { return STT.red.opacity(0.75) }
        return STT.border
    }

    private var statusGlowColor: Color {
        if job.isRunning { return STT.cyan.opacity(0.25) }
        if job.isSuccess { return STT.emerald.opacity(0.3) }
        if job.isFailed { return STT.red.opacity(0.35) }
        return Color.clear
    }

    var body: some View {
        HStack(spacing: 8) {
            // Main clickable restore area
            Button(action: onRestore) {
                HStack(spacing: 10) {
                    // Status Icon: Spinner when running, Green checkmark when success, Red danger icon when failed
                    ZStack {
                        if job.isRunning {
                            ProgressView()
                                .controlSize(.small)
                                .tint(STT.cyan)
                        } else if job.isSuccess {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(STT.emerald)
                                .shadow(color: STT.emerald.opacity(0.8), radius: 4)
                        } else if job.isFailed {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(STT.red)
                                .shadow(color: STT.red.opacity(0.8), radius: 5)
                        } else {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(STT.zinc500)
                        }
                    }
                    .frame(width: 24, height: 24)

                    // Middle info: Project name, job title, streaming status
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(job.project)
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(STT.zinc100)
                                .lineLimit(1)

                            Text(job.kind.uppercased())
                                .font(STT.monoXs)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(STT.zinc800)
                                .foregroundStyle(STT.zinc400)
                                .clipShape(RoundedRectangle(cornerRadius: 3))
                        }

                        HStack(spacing: 4) {
                            if job.isRunning {
                                Text(job.logs.lines.isEmpty ? "Running…" : "\(job.logs.lines.count) lines")
                                    .font(.system(size: 11))
                                    .foregroundStyle(STT.cyan)
                            } else if job.isSuccess {
                                Text("Succeeded · \(job.title)")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(STT.emerald)
                                    .lineLimit(1)
                            } else if job.isFailed {
                                Text(job.logs.error ?? "Failed (exit \(job.logs.exitCode ?? 1))")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(STT.red)
                                    .lineLimit(1)
                            } else {
                                Text("Cancelled")
                                    .font(.system(size: 11))
                                    .foregroundStyle(STT.zinc400)
                            }
                        }
                    }

                    Spacer(minLength: 4)

                    // Expand icon
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(isHovered ? STT.cyan : STT.zinc400)
                        .padding(4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // Dismiss 'x' button
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(STT.zinc400)
                    .frame(width: 20, height: 20)
                    .background(STT.zinc800)
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Dismiss floating task")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(width: 320)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(red: 18 / 255, green: 18 / 255, blue: 22 / 255).opacity(0.95))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(statusBorderColor, lineWidth: isHovered ? 1.5 : 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .shadow(color: Color.black.opacity(0.55), radius: 10, x: 0, y: 5)
        .shadow(color: statusGlowColor, radius: 8, x: 0, y: 2)
        .scaleEffect(isHovered ? 1.02 : 1.0)
        .animation(.easeInOut(duration: 0.15), value: isHovered)
        .onHover { isHovered = $0 }
        .help("Click to restore terminal window")
    }
}

