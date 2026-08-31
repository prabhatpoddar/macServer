import Foundation
import Combine
import SwiftUI

enum DockerJobPhase: String {
    case running, succeeded, failed, cancelled

    var label: String {
        switch self {
        case .running: return "Running"
        case .succeeded: return "Done"
        case .failed: return "Failed"
        case .cancelled: return "Cancelled"
        }
    }
}

enum DockerJobKind: String {
    case pull, prune

    var title: String {
        switch self {
        case .pull: return "Pull image"
        case .prune: return "Clean junk"
        }
    }
}

@MainActor
final class DockerJob: ObservableObject, Identifiable {
    let id: UUID
    let kind: DockerJobKind
    let target: String
    let logs = LogStreamController()

    @Published var phase: DockerJobPhase = .running
    @Published var progress: Double?
    @Published var statusLine = "Starting…"

    var title: String { kind.title }

    private var tracker = DockerPullTracker()
    private var session: SSHSession?

    init(kind: DockerJobKind, target: String, id: UUID = UUID()) {
        self.id = id
        self.kind = kind
        self.target = target
        if kind == .prune {
            progress = nil
        } else {
            progress = 0.02
        }
    }

    func start(session: SSHSession, command: String, onFinish: @escaping (DockerJob) -> Void) {
        self.session = session
        logs.clear()
        logs.onLines = { [weak self] batch in
            self?.ingest(batch)
        }
        logs.onFinish = { [weak self] status, cancelled in
            guard let self else { return }
            if cancelled || self.phase == .cancelled {
                self.phase = .cancelled
                self.statusLine = "Cancelled"
            } else if status == 0 {
                self.phase = .succeeded
                self.progress = 1
                self.statusLine = self.kind == .pull ? "Pulled \(self.target)" : "Cleanup finished"
            } else {
                self.phase = .failed
                self.statusLine = "Failed (exit \(status))"
            }
            onFinish(self)
        }
        logs.start(session: session, command: command)
    }

    func cancel() {
        guard phase == .running else { return }
        phase = .cancelled
        statusLine = "Cancelling…"
        let session = self.session
        let id = self.id
        Task {
            if let session {
                await session.dockerInterrupt(jobID: id)
            }
            await MainActor.run {
                self.logs.stop(user: true)
            }
        }
    }

    private func ingest(_ batch: [String]) {
        guard phase == .running else { return }
        for line in batch {
            if kind == .pull {
                let update = tracker.ingest(line)
                progress = update.progress
                statusLine = update.label
            } else if !line.trimmingCharacters(in: .whitespaces).isEmpty {
                statusLine = line
            }
        }
    }
}

@MainActor
final class DockerTaskCenter: ObservableObject {
    @Published private(set) var jobs: [DockerJob] = []
    @Published var focusedJobID: UUID?
    @Published private(set) var runningCount = 0

    var onNotify: ((String, Bool) -> Void)?
    var onJobFinished: ((DockerJob) -> Void)?

    var hasRunning: Bool { runningCount > 0 }
    var focusedJob: DockerJob? { jobs.first(where: { $0.id == focusedJobID }) }

    func startPull(session: SSHSession, image: String) -> DockerJob? {
        let img = image.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !img.isEmpty else { return nil }
        guard session.acceptsDockerImage(img) else {
            onNotify?("Invalid image name", true)
            return nil
        }
        if jobs.contains(where: { $0.kind == .pull && $0.target == img && $0.phase == .running }) {
            onNotify?("Already pulling \(img)", false)
            if let existing = jobs.first(where: { $0.kind == .pull && $0.target == img && $0.phase == .running }) {
                focusedJobID = existing.id
                return existing
            }
        }
        let job = DockerJob(kind: .pull, target: img)
        attach(job)
        job.start(session: session, command: session.dockerJobCommand(body: "docker pull '\(session.quoted(img))'", jobID: job.id)) { [weak self] finished in
            self?.handleFinish(finished)
        }
        return job
    }

    func startPrune(session: SSHSession) -> DockerJob? {
        if let existing = jobs.first(where: { $0.kind == .prune && $0.phase == .running }) {
            onNotify?("Cleanup already running", false)
            focusedJobID = existing.id
            return existing
        }
        let job = DockerJob(kind: .prune, target: "system prune")
        attach(job)
        let body = """
        echo "Removing unused images, stopped containers, networks, and build cache…"
        docker system prune -af
        echo
        echo "Disk after cleanup:"
        docker system df
        """
        job.start(session: session, command: session.dockerJobCommand(body: body, jobID: job.id)) { [weak self] finished in
            self?.handleFinish(finished)
        }
        return job
    }

    func cancel(_ job: DockerJob) {
        job.cancel()
        recount()
    }

    func dismiss(_ job: DockerJob) {
        if job.phase == .running { job.cancel() }
        jobs.removeAll { $0.id == job.id }
        if focusedJobID == job.id { focusedJobID = nil }
        recount()
    }

    func cancelAll() {
        for job in jobs where job.phase == .running {
            job.cancel()
        }
        recount()
    }

    func clear() {
        cancelAll()
        jobs = []
        focusedJobID = nil
        runningCount = 0
    }

    private func attach(_ job: DockerJob) {
        jobs.insert(job, at: 0)
        if jobs.count > 12 { jobs = Array(jobs.prefix(12)) }
        focusedJobID = job.id
        recount()
    }

    private func handleFinish(_ job: DockerJob) {
        recount()
        switch job.phase {
        case .succeeded:
            onNotify?(job.kind == .pull ? "Pulled \(job.target)" : "Docker junk cleaned", false)
        case .failed:
            onNotify?(job.kind == .pull ? "Pull failed for \(job.target)" : "Cleanup failed", true)
        case .cancelled:
            onNotify?(job.kind == .pull ? "Pull cancelled" : "Cleanup cancelled", true)
        case .running:
            break
        }
        onJobFinished?(job)
    }

    private func recount() {
        runningCount = jobs.filter { $0.phase == .running }.count
    }
}

struct DockerPullTracker {
    private var layers: [String: Double] = [:]
    private var lastLabel = "Starting…"

    mutating func ingest(_ line: String) -> (progress: Double, label: String) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (currentProgress(), lastLabel) }

        let lower = trimmed.lowercased()
        if lower.hasPrefix("status:") || lower.contains("up to date") || lower.hasPrefix("digest:") {
            lastLabel = trimmed
            if lower.contains("up to date") || lower.contains("downloaded newer") || lower.hasPrefix("digest:") {
                return (1, lastLabel)
            }
            return (max(currentProgress(), 0.95), lastLabel)
        }

        guard let colon = trimmed.firstIndex(of: ":") else {
            lastLabel = trimmed
            return (currentProgress(), lastLabel)
        }
        let id = String(trimmed[..<colon])
        let rest = trimmed[trimmed.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        guard isLayerID(id) else {
            lastLabel = trimmed
            return (currentProgress(), lastLabel)
        }

        layers[id] = layerFraction(rest)
        lastLabel = trimmed
        return (currentProgress(), lastLabel)
    }

    private func currentProgress() -> Double {
        guard !layers.isEmpty else { return 0.04 }
        let avg = layers.values.reduce(0, +) / Double(layers.count)
        return min(0.99, max(0.03, avg))
    }

    private func isLayerID(_ id: String) -> Bool {
        let hex = CharacterSet(charactersIn: "0123456789abcdefABCDEF")
        return id.count >= 8 && id.count <= 64 && id.unicodeScalars.allSatisfy { hex.contains($0) }
    }

    private func layerFraction(_ rest: String) -> Double {
        let l = rest.lowercased()
        if l.hasPrefix("already exists") || l.hasPrefix("pull complete") { return 1 }
        if l.hasPrefix("download complete") || l.hasPrefix("verifying") { return 0.62 }
        if l.hasPrefix("waiting") || l.hasPrefix("pulling fs layer") { return 0.04 }
        if let ratio = parseRatio(rest) {
            if l.hasPrefix("extracting") { return 0.62 + 0.36 * ratio }
            if l.hasPrefix("downloading") { return 0.06 + 0.54 * ratio }
        }
        if l.hasPrefix("extracting") { return 0.7 }
        if l.hasPrefix("downloading") { return 0.25 }
        return 0.1
    }

    private func parseRatio(_ rest: String) -> Double? {
        let pattern = #"([0-9]*\.?[0-9]+)\s*([kKmMgGtT]?i?[bB])\s*/\s*([0-9]*\.?[0-9]+)\s*([kKmMgGtT]?i?[bB])"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: rest, range: NSRange(rest.startIndex..., in: rest)),
              let a = Range(match.range(at: 1), in: rest),
              let au = Range(match.range(at: 2), in: rest),
              let b = Range(match.range(at: 3), in: rest),
              let bu = Range(match.range(at: 4), in: rest),
              let left = Double(rest[a]),
              let right = Double(rest[b]),
              right > 0
        else { return nil }
        return min(1, max(0, bytes(left, String(rest[au])) / bytes(right, String(rest[bu]))))
    }

    private func bytes(_ value: Double, _ unit: String) -> Double {
        switch unit.lowercased() {
        case "kb", "kib": return value * 1024
        case "mb", "mib": return value * 1024 * 1024
        case "gb", "gib": return value * 1024 * 1024 * 1024
        case "tb", "tib": return value * 1024 * 1024 * 1024 * 1024
        default: return value
        }
    }
}
