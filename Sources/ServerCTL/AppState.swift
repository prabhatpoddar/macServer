import Foundation
import Combine
import AppKit
import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case general = "General & Connection"
    case taskManager = "Task Manager"
    case cron = "Cron Jobs"
    case users = "User Management"
    case storage = "Storage & Services"
    case packages = "System Packages (APT)"
    case github = "GitHub Integration"
    case gemini = "Gemini AI"
    case appPrefs = "App & Terminal"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .general: return "slider.horizontal.3"
        case .taskManager: return "cpu"
        case .cron: return "clock.arrow.2.circlepath"
        case .users: return "person.2.fill"
        case .storage: return "internaldrive"
        case .packages: return "shippingbox"
        case .github: return "key.fill"
        case .gemini: return "sparkles"
        case .appPrefs: return "terminal"
        }
    }
}

enum Page: String, CaseIterable, Identifiable {
    case dashboard, files, projects, pm2, benchmark, docker, mongo, nginx, redis, security, deployments, health, terminal, settings
    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: return "Dashboard"
        case .files: return "Files"
        case .projects: return "Projects"
        case .pm2: return "PM2"
        case .benchmark: return "Benchmark"
        case .docker: return "Docker"
        case .mongo: return "MongoDB"
        case .nginx: return "Nginx"
        case .redis: return "Redis"
        case .security: return "Security & Network"
        case .deployments: return "Deployments"
        case .health: return "Health & Uptime"
        case .terminal: return "Terminal"
        case .settings: return "Settings"
        }
    }

    var subtitle: String {
        switch self {
        case .dashboard: return "Server overview"
        case .files: return "Browse, download, upload, copy, move"
        case .projects: return "Git apps under projects root"
        case .pm2: return "Host process manager"
        case .benchmark: return "HTTP timing and resource use from PM2 logs"
        case .docker: return "Host containers"
        case .mongo: return "Browse data in Docker MongoDB"
        case .nginx: return "Web server & reverse proxy"
        case .redis: return "In-memory database, key browser & CLI"
        case .security: return "Open ports, UFW firewall & SSL certificates"
        case .deployments: return "Git webhooks, auto-deploys & build histories"
        case .health: return "Realtime stats, alert rules & uptime targets"
        case .terminal: return "Interactive SSH shell"
        case .settings: return "Connection & paths"
        }
    }

    var symbol: String {
        switch self {
        case .dashboard: return "square.grid.2x2"
        case .files: return "folder"
        case .projects: return "server.rack"
        case .pm2: return "terminal"
        case .benchmark: return "speedometer"
        case .docker: return "shippingbox"
        case .mongo: return "cylinder.split.1x2"
        case .nginx: return "globe"
        case .redis: return "bolt.horizontal.fill"
        case .security: return "shield.checkerboard"
        case .deployments: return "arrow.triangle.pull"
        case .health: return "heart.text.square"
        case .terminal: return "chevron.left.forwardslash.chevron.right"
        case .settings: return "gearshape"
        }
    }
}

struct Toast: Equatable {
    let message: String
    let isError: Bool
}

@MainActor
final class AppState: ObservableObject {
    @Published var isConnected = false
    @Published var connecting = false
    @Published var connectError = ""
    @Published var page: Page = .dashboard
    @Published var settingsTab: SettingsTab = .general
    @Published var sidebarCollapsed = false
    @Published var toast: Toast?
    @Published var activity: [ActivityItem] = []
    @Published var projectsRoot = UserDefaults.standard.string(forKey: "stt.projectsRoot") ?? "/var/www"
    @Published var terminalFontSize: Double = UserDefaults.standard.double(forKey: "stt.terminalFontSize") == 0 ? 13.0 : UserDefaults.standard.double(forKey: "stt.terminalFontSize")
    @Published var refreshInterval: Int = UserDefaults.standard.object(forKey: "stt.refreshInterval") == nil ? 5 : UserDefaults.standard.integer(forKey: "stt.refreshInterval")
    @Published var defaultShell: String = UserDefaults.standard.string(forKey: "stt.defaultShell") ?? "/bin/bash"
    @Published var autoScrollTerminal: Bool = UserDefaults.standard.object(forKey: "stt.autoScrollTerminal") == nil ? true : UserDefaults.standard.bool(forKey: "stt.autoScrollTerminal")

    @Published var cronJobs: [CronJob] = []
    @Published var cronLogs: String = ""
    @Published var loadingCronJobs: Bool = false
    @Published var loadingCronLogs: Bool = false

    @Published var host = UserDefaults.standard.string(forKey: "stt.host") ?? "010-p"
    @Published var port = UserDefaults.standard.string(forKey: "stt.port") ?? "49779"
    @Published var username = UserDefaults.standard.string(forKey: "stt.user") ?? "prabhat_stt"
    @Published var serverName = UserDefaults.standard.string(forKey: "stt.serverName") ?? ""
    @Published var password = ""
    @Published var rememberPassword = true
    @Published var useSudo = UserDefaults.standard.bool(forKey: "stt.sudo")
    @Published var sudoPassword = ""
    @Published var sudoActive = false
    @Published var savedServers: [SavedServer] = ServerStore.load()
    @Published var selectedServerID: String?
    @Published var mongoContainerID: String?
    @Published var mongoAvailable = false
    @Published var benchmarkTarget = ""
    @Published var benchmarkSnapshots: [BenchmarkSnapshot] = []
    @Published var sloTargets: SLOTargets = SLOTargets()
    @Published var githubToken = ""
    @Published var githubTokenSaved = false

    @Published var geminiApiKey = ""
    @Published var geminiApiKeySaved = false

    // MARK: - Health & Uptime State
    @Published var healthAlertRules: [HealthAlertRule] = [
        HealthAlertRule(metricName: "CPU Usage", thresholdPercent: 85.0),
        HealthAlertRule(metricName: "Memory Usage", thresholdPercent: 90.0),
        HealthAlertRule(metricName: "Disk Usage", thresholdPercent: 90.0)
    ]
    @Published var uptimeTargets: [UptimeTarget] = [
        UptimeTarget(name: "Local HTTP Port 80", url: "http://localhost:80"),
        UptimeTarget(name: "Local Node Service", url: "http://localhost:3000")
    ]
    @Published var healthHistory: [HealthHistoryPoint] = []

    // MARK: - Deployments & Webhooks State
    @Published var deploymentPipelines: [DeploymentPipeline] = []
    @Published var deploymentRecords: [DeploymentRecord] = []
    @Published var isDeploying: Bool = false

    // MARK: - Security & Network State
    @Published var listeningPorts: [ListeningPortInfo] = []
    @Published var ufwRules: [UFWRuleInfo] = []
    @Published var ufwStatusText: String = "Status: inactive"
    @Published var sslCerts: [SSLCertInfo] = []
    @Published var loadingSecurity: Bool = false

    // MARK: - Redis State
    @Published var redisInfo: RedisServerInfo = RedisServerInfo()
    @Published var redisKeys: [RedisKeyItem] = []
    @Published var redisSlowLogs: [RedisSlowLogEntry] = []
    @Published var redisCLILogs: String = "Redis Console ready. Type a command e.g. INFO, KEYS *, GET key\n"
    @Published var loadingRedis: Bool = false

    let session = SSHSession()
    let dockerTasks = DockerTaskCenter()
    private var toastTask: Task<Void, Never>?
    private var heartbeat: Task<Void, Never>?

    var connectionLabel: String {
        let name = serverName.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = name.isEmpty ? host : name
        let base = "\(label) · \(username)@\(host):\(port)"
        return sudoActive ? "\(base) · sudo" : base
    }

    var displayUser: String {
        sudoActive ? "root" : username
    }

    var accent: Color {
        sudoActive ? STT.rootAccent : STT.cyan
    }

    var hasGitHubToken: Bool {
        githubTokenSaved || !githubToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var githubTokenMasked: String {
        let t = githubToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count > 8 else { return githubTokenSaved ? "Saved in Keychain" : "Not set" }
        return "\(t.prefix(4))…\(t.suffix(4))"
    }

    static let githubKeychainAccount = "github-pat"

    var hasGeminiApiKey: Bool {
        geminiApiKeySaved || !geminiApiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var geminiApiKeyMasked: String {
        let k = geminiApiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard k.count > 8 else { return geminiApiKeySaved ? "Saved in Keychain" : "Not set" }
        return "\(k.prefix(4))…\(k.suffix(4))"
    }

    static let geminiKeychainAccount = "gemini-api-key"

    func saveGeminiApiKey(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            Keychain.delete(account: Self.geminiKeychainAccount)
            geminiApiKey = ""
            geminiApiKeySaved = false
        } else {
            Keychain.save(password: trimmed, account: Self.geminiKeychainAccount)
            geminiApiKey = trimmed
            geminiApiKeySaved = true
        }
    }

    func clearGeminiApiKey() {
        Keychain.delete(account: Self.geminiKeychainAccount)
        geminiApiKey = ""
        geminiApiKeySaved = false
    }

    init() {
        NotificationManager.shared.requestAuthorization()
        let account = "\(username)@\(host):\(port)"
        if let saved = Keychain.password(account: account) {
            password = saved
        }
        if let saved = Keychain.password(account: "sudo:\(account)") {
            sudoPassword = saved
        }
        if let token = Keychain.password(account: Self.githubKeychainAccount), !token.isEmpty {
            githubToken = token
            githubTokenSaved = true
        }
        if let key = Keychain.password(account: Self.geminiKeychainAccount), !key.isEmpty {
            geminiApiKey = key
            geminiApiKeySaved = true
        }
        dockerTasks.onNotify = { [weak self] message, isError in
            self?.showToast(message, isError: isError)
            let action: String
            if message.lowercased().contains("pulled") { action = "Docker pull" }
            else if message.lowercased().contains("clean") || message.lowercased().contains("junk") { action = "Docker cleanup" }
            else { action = message }
            self?.log(action, status: isError ? .failure : .success)
        }
    }

    func connect() async {
        connectError = ""
        let host = host.trimmingCharacters(in: .whitespacesAndNewlines)
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty, !user.isEmpty else {
            connectError = "Host and username are required"
            return
        }
        guard let portNum = Int(port), portNum > 0, portNum < 65536 else {
            connectError = "Port must be a number between 1 and 65535"
            return
        }

        connecting = true
        defer { connecting = false }

        do {
            try await session.connect(
                host: host,
                port: portNum,
                username: user,
                password: password,
                useSudo: useSudo,
                sudoPassword: sudoPassword
            )
            UserDefaults.standard.set(host, forKey: "stt.host")
            UserDefaults.standard.set(port, forKey: "stt.port")
            UserDefaults.standard.set(user, forKey: "stt.user")
            UserDefaults.standard.set(useSudo, forKey: "stt.sudo")
            UserDefaults.standard.set(serverName, forKey: "stt.serverName")
            let account = "\(user)@\(host):\(port)"
            if rememberPassword, !password.isEmpty {
                Keychain.save(password: password, account: account)
            }
            if rememberPassword, useSudo, !sudoPassword.isEmpty {
                Keychain.save(password: sudoPassword, account: "sudo:\(account)")
            }
            sudoActive = session.isSudo
            isConnected = true
            page = .dashboard
            mongoAvailable = false
            rememberServer(name: serverName, host: host, port: port, user: user)
            log("SSH connected \(user)@\(host):\(portNum)\(sudoActive ? " (sudo)" : "")", status: .success)
            showToast(sudoActive ? "Connected as sudo (root)" : "Connected to \(serverName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? host : serverName)")
            NotificationManager.shared.sendNotification(
                title: "🔌 SSH Connected",
                body: "Connected to \(serverName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? host : serverName) (\(user)@\(host):\(portNum))"
            )
            startHeartbeat()
            await refreshMongoAvailability()
        } catch {
            connectError = error.localizedDescription
            isConnected = false
        }
    }

    func disconnect(quiet: Bool = false) {
        heartbeat?.cancel()
        heartbeat = nil
        dockerTasks.clear()
        session.disconnect()
        isConnected = false
        sudoActive = false
        mongoAvailable = false
        mongoContainerID = nil
        benchmarkTarget = ""
        page = .dashboard
        if !quiet {
            log("SSH disconnected", status: .success)
            showToast("Disconnected")
            NotificationManager.shared.sendNotification(
                title: "⚠️ SSH Disconnected",
                body: "SSH session ended."
            )
        }
    }

    func saveGitHubToken() {
        let token = githubToken.trimmingCharacters(in: .whitespacesAndNewlines)
        githubToken = token
        if token.isEmpty {
            Keychain.delete(account: Self.githubKeychainAccount)
            githubTokenSaved = false
            showToast("GitHub token removed")
            return
        }
        Keychain.save(password: token, account: Self.githubKeychainAccount)
        githubTokenSaved = true
        showToast("GitHub token saved in Keychain")
    }

    func clearGitHubToken() {
        githubToken = ""
        githubTokenSaved = false
        Keychain.delete(account: Self.githubKeychainAccount)
        showToast("GitHub token removed")
    }

    func openMongo(containerID: String) {
        mongoAvailable = true
        mongoContainerID = containerID
        page = .mongo
    }

    func openBenchmark(target: String = "") {
        benchmarkTarget = target
        page = .benchmark
    }

    func openTerminal(initialCommand: String = "") {
        page = .terminal
    }

    func openTaskManager() {
        settingsTab = .taskManager
        page = .settings
    }

    func setMongoAvailable(from containers: [DockerContainer]) {
        applyMongoAvailable(containers.contains { $0.isMongo && $0.status == "running" })
    }

    func setMongoRunning(_ running: Bool) {
        applyMongoAvailable(running)
    }

    func refreshMongoAvailability() async {
        let running = await session.hasRunningMongo()
        applyMongoAvailable(running)
    }

    private func applyMongoAvailable(_ running: Bool) {
        mongoAvailable = running
        if !running {
            if page == .mongo { page = .dashboard }
            mongoContainerID = nil
        }
    }

    func showToast(_ message: String, isError: Bool = false) {
        toastTask?.cancel()
        toast = Toast(message: message, isError: isError)
        let nanos: UInt64 = isError ? 8_000_000_000 : 2_500_000_000
        toastTask = Task {
            try? await Task.sleep(nanoseconds: nanos)
            if !Task.isCancelled { toast = nil }
        }
    }

    func log(_ action: String, status: ActivityItem.Status = .success, project: String? = nil) {
        activity.insert(
            ActivityItem(action: action, projectName: project, userName: username, status: status),
            at: 0
        )
        if activity.count > 80 { activity = Array(activity.prefix(80)) }
    }

    func apply(server: SavedServer) {
        serverName = server.name
        host = server.host
        port = server.port
        username = server.username
        useSudo = server.useSudo
        selectedServerID = server.id
        password = Keychain.password(account: server.account) ?? ""
        sudoPassword = Keychain.password(account: "sudo:\(server.account)") ?? ""
        connectError = ""
    }

    func connect(to server: SavedServer) async {
        apply(server: server)
        await connect()
    }

    func removeServer(_ server: SavedServer) {
        savedServers = ServerStore.remove(id: server.id)
        if selectedServerID == server.id {
            selectedServerID = nil
            password = ""
            sudoPassword = ""
        }
    }

    func clearForm() {
        selectedServerID = nil
        serverName = ""
        host = ""
        port = "22"
        username = ""
        password = ""
        sudoPassword = ""
        useSudo = false
        connectError = ""
    }

    private func rememberServer(name: String, host: String, port: String, user: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let server = SavedServer(
            name: trimmed.isEmpty ? host : trimmed,
            host: host,
            port: port,
            username: user,
            useSudo: useSudo,
            lastConnected: Date()
        )
        savedServers = ServerStore.upsert(server)
        selectedServerID = server.id
        if serverName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            serverName = server.name
        }
    }

    private func startHeartbeat() {
        heartbeat?.cancel()
        heartbeat = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 12_000_000_000)
                guard let self, self.isConnected else { return }
                let alive = await self.session.isAlive()
                if !alive {
                    await MainActor.run {
                        self.isConnected = false
                        self.mongoAvailable = false
                        self.connectError = "SSH session dropped"
                        self.showToast("SSH session dropped", isError: true)
                        NotificationManager.shared.sendNotification(
                            title: "🚨 SSH Session Dropped",
                            body: "Connection to remote server was lost.",
                            identifierKey: "ssh_dropped"
                        )
                    }
                    return
                }
                await self.refreshMongoAvailability()
                await self.checkUptimeTargets()
                await self.pollBackgroundAlertsAndLogins()
            }
        }
    }

    func updateTerminalFontSize(_ size: Double) {
        terminalFontSize = size
        UserDefaults.standard.set(size, forKey: "stt.terminalFontSize")
    }

    func updateRefreshInterval(_ seconds: Int) {
        refreshInterval = seconds
        UserDefaults.standard.set(seconds, forKey: "stt.refreshInterval")
    }

    func updateDefaultShell(_ shell: String) {
        defaultShell = shell
        UserDefaults.standard.set(shell, forKey: "stt.defaultShell")
    }

    func updateAutoScrollTerminal(_ enabled: Bool) {
        autoScrollTerminal = enabled
        UserDefaults.standard.set(enabled, forKey: "stt.autoScrollTerminal")
    }

    func updateProjectsRoot(_ path: String) {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        projectsRoot = trimmed.isEmpty ? "/var/www" : trimmed
        UserDefaults.standard.set(projectsRoot, forKey: "stt.projectsRoot")
        showToast("Projects root updated to \(projectsRoot)")
    }

    func runDiagnostics() async -> ServerDiagnosticResult? {
        guard isConnected else { return nil }
        let startTime = Date()
        let cmd = "uname -sr 2>/dev/null; uptime 2>/dev/null; df -h / 2>/dev/null | tail -n 1; free -h 2>/dev/null | grep Mem || vmstat 2>/dev/null | tail -n 1; docker --version 2>/dev/null || echo 'Not installed'; id"
        do {
            let output = try await session.exec(cmd)
            let latencyMs = Int(Date().timeIntervalSince(startTime) * 1000)
            let lines = output.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }

            let osInfo = lines.indices.contains(0) ? lines[0] : "Linux"
            let uptime = lines.indices.contains(1) ? lines[1] : "N/A"
            let diskLine = lines.indices.contains(2) ? lines[2] : ""

            let diskParts = diskLine.split(separator: " ").map(String.init)
            let diskUsage: String
            if diskParts.count >= 5 {
                diskUsage = "\(diskParts[4]) used (\(diskParts[3]) free of \(diskParts[1]))"
            } else {
                diskUsage = diskLine.isEmpty ? "N/A" : diskLine
            }

            let memLine = lines.indices.contains(3) ? lines[3] : "N/A"
            let dockerLine = lines.indices.contains(4) ? lines[4] : "N/A"
            let idLine = lines.indices.contains(5) ? lines[5] : ""

            let sudoPriv: String
            if sudoActive {
                sudoPriv = "Root Active (sudo)"
            } else if idLine.contains("uid=0") {
                sudoPriv = "Root User"
            } else {
                sudoPriv = "Standard User"
            }

            return ServerDiagnosticResult(
                latencyMs: latencyMs,
                osInfo: osInfo,
                uptime: uptime,
                diskUsage: diskUsage,
                memoryUsage: memLine,
                sudoPrivilege: sudoPriv,
                dockerVersion: dockerLine
            )
        } catch {
            return nil
        }
    }

    func verifyRemotePath(_ path: String) async -> (exists: Bool, isDir: Bool) {
        guard isConnected else { return (false, false) }
        do {
            let res = try await session.exec("test -d '\(path)' && echo 'DIR' || (test -e '\(path)' && echo 'FILE' || echo 'NONE')")
            let trimmed = res.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed == "DIR" { return (true, true) }
            if trimmed == "FILE" { return (true, false) }
            return (false, false)
        } catch {
            return (false, false)
        }
    }

    func createRemoteDirectory(_ path: String) async -> Bool {
        guard isConnected else { return false }
        do {
            _ = try await session.exec("mkdir -p '\(path)'")
            showToast("Created directory \(path)")
            return true
        } catch {
            showToast("Failed to create directory: \(error.localizedDescription)", isError: true)
            return false
        }
    }

    func testGitHubToken() async -> (valid: Bool, message: String) {
        let token = githubToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { return (false, "No GitHub token configured") }
        do {
            let cmd = "curl -s -H 'Authorization: token \(token)' https://api.github.com/user"
            let output = try await session.exec(cmd)
            if output.contains("\"login\":") {
                if let range = output.range(of: "\"login\":\\s*\"([^\"]+)\"", options: .regularExpression) {
                    let match = String(output[range])
                    let username = match.replacingOccurrences(of: "\"login\":", with: "")
                        .replacingOccurrences(of: "\"", with: "")
                        .replacingOccurrences(of: ":", with: "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    return (true, "Valid token for @\(username)")
                }
                return (true, "Token validated successfully")
            } else if output.contains("Bad credentials") {
                return (false, "Bad credentials — token invalid or expired")
            } else {
                return (false, "Unexpected response from GitHub API")
            }
        } catch {
            return (false, "Connection error: \(error.localizedDescription)")
        }
    }

    func clearSavedCredentials() {
        let account = "\(username)@\(host):\(port)"
        Keychain.delete(account: account)
        Keychain.delete(account: "sudo:\(account)")
        password = ""
        sudoPassword = ""
        showToast("Saved passwords removed from Keychain")
    }

    // MARK: - Installed Services & APT Operations
    func fetchServicesDiskSpace() async -> [InstalledServiceSpace] {
        guard isConnected else { return [] }
        let servicesToCheck = [
            ("Docker", "docker", ["/var/lib/docker"]),
            ("Node.js / npm / nvm", "node", ["/usr/lib/node_modules", "~/.nvm", "/usr/local/lib/node_modules", "~/.npm"]),
            ("Git", "git", ["/usr/lib/git-core", "/usr/share/git-core"]),
            ("PM2", "pm2", ["~/.pm2"]),
            ("MongoDB", "mongod", ["/var/lib/mongodb"]),
            ("Nginx", "nginx", ["/var/log/nginx", "/etc/nginx"]),
            ("Python", "python3", ["/usr/lib/python3", "~/.cache/pip"]),
            ("Go", "go", ["~/go", "/usr/local/go"])
        ]

        var results: [InstalledServiceSpace] = []

        for (name, cmd, targetPaths) in servicesToCheck {
            do {
                let whichPath = try await session.exec("command -v \(cmd) 2>/dev/null || true").trimmingCharacters(in: .whitespacesAndNewlines)
                let isInstalled = !whichPath.isEmpty

                if !isInstalled {
                    results.append(InstalledServiceSpace(name: name, command: cmd, path: "Not installed", spaceUsage: "0 B", isInstalled: false))
                } else {
                    var pathsToMeasure = targetPaths
                    if !whichPath.isEmpty && !pathsToMeasure.contains(whichPath) {
                        pathsToMeasure.insert(whichPath, at: 0)
                    }
                    let pathsArg = pathsToMeasure.joined(separator: " ")
                    let duCmd = "du -shc \(pathsArg) 2>/dev/null | tail -n 1 | cut -f1"
                    let usage = try await session.exec(duCmd).trimmingCharacters(in: .whitespacesAndNewlines)
                    let finalUsage = usage.isEmpty ? "N/A" : usage
                    let displayPath = whichPath.isEmpty ? targetPaths.joined(separator: ", ") : whichPath

                    results.append(InstalledServiceSpace(name: name, command: cmd, path: displayPath, spaceUsage: finalUsage, isInstalled: true))
                }
            } catch {
                results.append(InstalledServiceSpace(name: name, command: cmd, path: "Error", spaceUsage: "N/A", isInstalled: false))
            }
        }
        return results
    }

    func fetchAptUpdateStatus() async -> AptUpdateInfo {
        guard isConnected else {
            return AptUpdateInfo(lastUpdateDate: "Not connected", upgradableCount: 0, upgradableSummary: "N/A")
        }
        do {
            let dateCmd = """
            if [ -f /var/lib/apt/periodic/update-success-stamp ]; then
                stat -c %y /var/lib/apt/periodic/update-success-stamp 2>/dev/null || date -r /var/lib/apt/periodic/update-success-stamp 2>/dev/null
            elif [ -f /var/cache/apt/pkgcache.bin ]; then
                stat -c %y /var/cache/apt/pkgcache.bin 2>/dev/null || date -r /var/cache/apt/pkgcache.bin 2>/dev/null
            else
                echo "Unknown"
            fi
            """
            let dateRaw = try await session.exec(dateCmd).trimmingCharacters(in: .whitespacesAndNewlines)
            let formattedDate = dateRaw.components(separatedBy: ".").first ?? dateRaw

            let upgradableRaw = try await session.exec("apt list --upgradable 2>/dev/null | grep -v 'Listing...' | wc -l").trimmingCharacters(in: .whitespacesAndNewlines)
            let count = Int(upgradableRaw) ?? 0

            let summary = count > 0 ? "\(count) package\(count == 1 ? "" : "s") can be upgraded" : "All system packages up to date"
            return AptUpdateInfo(lastUpdateDate: formattedDate.isEmpty ? "Never / Unknown" : formattedDate, upgradableCount: count, upgradableSummary: summary)
        } catch {
            return AptUpdateInfo(lastUpdateDate: "Error checking", upgradableCount: 0, upgradableSummary: error.localizedDescription)
        }
    }

    func runAptUpdate() async -> (success: Bool, output: String) {
        guard isConnected else { return (false, "Not connected") }
        do {
            let cmd = sudoActive ? "sudo apt update" : "apt update"
            let output = try await session.exec(cmd)
            showToast("apt update completed successfully")
            log("Executed apt update", status: .success)
            return (true, output)
        } catch {
            showToast("apt update failed: \(error.localizedDescription)", isError: true)
            log("apt update failed", status: .failure)
            return (false, error.localizedDescription)
        }
    }

    func runAptUpgrade() async -> (success: Bool, output: String) {
        guard isConnected else { return (false, "Not connected") }
        do {
            let cmd = sudoActive ? "sudo apt upgrade -y" : "apt upgrade -y"
            let output = try await session.exec(cmd)
            showToast("apt upgrade completed successfully")
            log("Executed apt upgrade", status: .success)
            return (true, output)
        } catch {
            showToast("apt upgrade failed: \(error.localizedDescription)", isError: true)
            log("apt upgrade failed", status: .failure)
            return (false, error.localizedDescription)
        }
    }

    // MARK: - Remote User Management (Root / Sudo restricted)
    func fetchRemoteUsers() async -> [RemoteUser] {
        guard isConnected else { return [] }
        do {
            let passwdRaw = try await session.exec("cat /etc/passwd | awk -F: '$3>=1000 || $3==0 {print $1\":\"$3\":\"$4\":\"$6\":\"$7}'").trimmingCharacters(in: .whitespacesAndNewlines)
            let sudoersRaw = try await session.exec("getent group sudo wheel 2>/dev/null || cat /etc/group | grep -E 'sudo|wheel' || true").trimmingCharacters(in: .whitespacesAndNewlines)
            
            let lines = passwdRaw.components(separatedBy: "\n").filter { !$0.isEmpty }
            var users: [RemoteUser] = []
            
            for line in lines {
                let parts = line.components(separatedBy: ":")
                guard parts.count >= 5 else { continue }
                let uname = parts[0]
                let uid = parts[1]
                let gid = parts[2]
                let home = parts[3]
                let shell = parts[4]
                
                // Exclude system pseudo users if needed (except root)
                if uid != "0" && (shell.contains("nologin") || shell.contains("false")) { continue }

                let hasSudo = uid == "0" || sudoersRaw.contains(uname)
                
                // Check ssh key existence
                let sshCheck = try await session.exec("test -f '\(home)/.ssh/authorized_keys' && echo 'YES' || echo 'NO'").trimmingCharacters(in: .whitespacesAndNewlines)
                let hasKey = sshCheck == "YES"
                
                // Check project root directory write access
                let permCheck = try await session.exec("test -w '\(projectsRoot)' && echo 'ROOT' || (sudo -u '\(uname)' test -w '\(projectsRoot)' 2>/dev/null && echo 'WRITE' || echo 'READ')").trimmingCharacters(in: .whitespacesAndNewlines)
                let accessList = permCheck == "WRITE" || permCheck == "ROOT" || hasSudo ? ["All Projects (\(projectsRoot))"] : ["Read-Only"]

                users.append(RemoteUser(
                    username: uname,
                    uid: uid,
                    gid: gid,
                    homeDir: home,
                    shell: shell,
                    hasSudo: hasSudo,
                    hasSSHKey: hasKey,
                    projectAccess: accessList
                ))
            }
            return users
        } catch {
            return []
        }
    }

    func fetchUserActivities() async -> [RemoteUserActivity] {
        guard isConnected else { return [] }
        do {
            let psRaw = try await session.exec("ps aux --sort=-%cpu | head -n 25 | awk 'NR>1 {print $1\"|\"$2\"|\"$10\"|\"$11\" \"$12\" \"$13}'").trimmingCharacters(in: .whitespacesAndNewlines)
            let lines = psRaw.components(separatedBy: "\n").filter { !$0.isEmpty }
            var list: [RemoteUserActivity] = []
            for line in lines {
                let p = line.components(separatedBy: "|")
                if p.count >= 4 {
                    list.append(RemoteUserActivity(user: p[0], command: p[3], time: p[2], pid: p[1]))
                }
            }
            return list
        } catch {
            return []
        }
    }

    func createRemoteUser(username: String, pass: String, grantSudo: Bool, createSSH: Bool) async -> (success: Bool, message: String) {
        guard isConnected else { return (false, "Not connected") }
        guard sudoActive || username == "root" else { return (false, "Root / Sudo privilege required to manage users") }
        let u = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !u.isEmpty else { return (false, "Username is required") }
        
        do {
            let p = pass.trimmingCharacters(in: .whitespacesAndNewlines)
            let createCmd = "useradd -m -s /bin/bash '\(u)'"
            _ = try await session.exec(sudoActive ? "sudo \(createCmd)" : createCmd)

            if !p.isEmpty {
                let passCmd = "echo '\(u):\(p)' | chpasswd"
                _ = try await session.exec(sudoActive ? "sudo sh -c \"\(passCmd)\"" : passCmd)
            }

            if grantSudo {
                let sudoCmd = "usermod -aG sudo '\(u)' 2>/dev/null || usermod -aG wheel '\(u)' 2>/dev/null || true"
                _ = try await session.exec(sudoActive ? "sudo \(sudoCmd)" : sudoCmd)
            }

            if createSSH {
                let sshCmd = """
                mkdir -p '/home/\(u)/.ssh' &&
                chmod 700 '/home/\(u)/.ssh' &&
                ssh-keygen -t ed25519 -N '' -f '/home/\(u)/.ssh/id_ed25519' -C '\(u)@server' 2>/dev/null &&
                cat '/home/\(u)/.ssh/id_ed25519.pub' >> '/home/\(u)/.ssh/authorized_keys' &&
                chmod 600 '/home/\(u)/.ssh/authorized_keys' &&
                chown -R '\(u):\(u)' '/home/\(u)/.ssh'
                """
                _ = try await session.exec(sudoActive ? "sudo sh -c \"\(sshCmd)\"" : sshCmd)
            }

            showToast("User '\(u)' created successfully")
            log("Created linux user '\(u)'", status: .success)
            return (true, "User '\(u)' created successfully")
        } catch {
            showToast("Failed to create user: \(error.localizedDescription)", isError: true)
            return (false, error.localizedDescription)
        }
    }

    func grantProjectAccessToUser(username: String, directory: String) async -> (success: Bool, message: String) {
        guard isConnected else { return (false, "Not connected") }
        guard sudoActive else { return (false, "Root / Sudo required") }
        let targetDir = directory.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !targetDir.isEmpty else { return (false, "Target directory is required") }
        
        do {
            // Strategy:
            // 1. Ensure setfacl tool is installed or fallback to POSIX directory permissions.
            // 2. Grant execute-only (+x) on parent paths (e.g., /var/www) so the user can traverse to their folder without listing other folders.
            // 3. Set directory permissions on /var/www to 711 or 750 so unprivileged users cannot 'ls' /var/www unless granted access.
            // 4. Grant explicit read/write (+rwx) access on the specific subfolder using setfacl or chown.
            let aclCmd = """
            if command -v setfacl >/dev/null 2>&1; then
                sudo chmod 711 '\(projectsRoot)' 2>/dev/null || true &&
                sudo setfacl -m u:\(username):x '\(projectsRoot)' 2>/dev/null || true &&
                sudo setfacl -R -m u:\(username):rwx '\(targetDir)' 2>/dev/null &&
                sudo setfacl -d -m u:\(username):rwx '\(targetDir)' 2>/dev/null
            else
                sudo chmod 711 '\(projectsRoot)' 2>/dev/null || true &&
                sudo chown -R \(username):\(username) '\(targetDir)' &&
                sudo chmod -R 770 '\(targetDir)'
            fi
            """
            _ = try await session.exec(aclCmd)
            showToast("Restricted visibility: \(username) can now only access '\(targetDir)'")
            log("Configured folder access restriction for \(username) on '\(targetDir)'", status: .success)
            return (true, "Folder access successfully restricted for \(username)")
        } catch {
            return (false, error.localizedDescription)
        }
    }

    func addSSHKeyForUser(username: String, publicKey: String) async -> (success: Bool, message: String) {
        guard isConnected else { return (false, "Not connected") }
        guard sudoActive else { return (false, "Root / Sudo required") }
        let key = publicKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return (false, "Public key cannot be empty") }
        do {
            let cmd = """
            sudo mkdir -p /home/\(username)/.ssh &&
            sudo chmod 700 /home/\(username)/.ssh &&
            echo '\(key)' | sudo tee -a /home/\(username)/.ssh/authorized_keys >/dev/null &&
            sudo chmod 600 /home/\(username)/.ssh/authorized_keys &&
            sudo chown -R \(username):\(username) /home/\(username)/.ssh
            """
            _ = try await session.exec(cmd)
            showToast("Added SSH Key for \(username)")
            return (true, "Key added successfully")
        } catch {
            return (false, error.localizedDescription)
        }
    }

    func deleteRemoteUser(username: String, removeHome: Bool) async -> (success: Bool, message: String) {
        guard isConnected else { return (false, "Not connected") }
        guard sudoActive || username == "root" else { return (false, "Root / Sudo required") }
        let u = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !u.isEmpty, u != "root" else { return (false, "Cannot delete root user") }
        do {
            let flag = removeHome ? "-r" : ""
            let cmd = sudoActive ? "sudo userdel \(flag) '\(u)'" : "userdel \(flag) '\(u)'"
            _ = try await session.exec(cmd)
            showToast("User '\(u)' deleted successfully")
            log("Deleted user '\(u)'", status: .success)
            return (true, "User deleted successfully")
        } catch {
            showToast("Failed to delete user: \(error.localizedDescription)", isError: true)
            return (false, error.localizedDescription)
        }
    }

    func updateRemoteUser(username: String, newPassword: String?, changeSudo: Bool?, newShell: String?) async -> (success: Bool, message: String) {
        guard isConnected else { return (false, "Not connected") }
        guard sudoActive || username == "root" else { return (false, "Root / Sudo required") }
        let u = username.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            if let pass = newPassword, !pass.isEmpty {
                let passCmd = "echo '\(u):\(pass)' | chpasswd"
                _ = try await session.exec(sudoActive ? "sudo sh -c \"\(passCmd)\"" : passCmd)
            }
            if let grantSudo = changeSudo {
                if grantSudo {
                    let sudoCmd = "usermod -aG sudo '\(u)' 2>/dev/null || usermod -aG wheel '\(u)' 2>/dev/null || true"
                    _ = try await session.exec(sudoActive ? "sudo \(sudoCmd)" : sudoCmd)
                } else {
                    let remCmd = "gpasswd -d '\(u)' sudo 2>/dev/null || gpasswd -d '\(u)' wheel 2>/dev/null || true"
                    _ = try await session.exec(sudoActive ? "sudo \(remCmd)" : remCmd)
                }
            }
            if let shell = newShell, !shell.isEmpty {
                let shellCmd = "usermod -s '\(shell)' '\(u)'"
                _ = try await session.exec(sudoActive ? "sudo \(shellCmd)" : shellCmd)
            }
            showToast("Updated user '\(u)'")
            log("Updated user '\(u)'", status: .success)
            return (true, "User updated successfully")
        } catch {
            showToast("Failed to update user: \(error.localizedDescription)", isError: true)
            return (false, error.localizedDescription)
        }
    }

    // MARK: - Cron Jobs Management
    func loadCronJobs() async {
        guard isConnected else { return }
        loadingCronJobs = true
        do {
            let jobs = try await session.fetchCronJobs()
            self.cronJobs = jobs
            self.loadingCronJobs = false
        } catch {
            self.loadingCronJobs = false
            showToast("Failed to fetch cron jobs: \(error.localizedDescription)", isError: true)
        }
    }

    func addCronJob(schedule: String, command: String, comment: String) async -> Bool {
        guard isConnected else { return false }
        var updated = cronJobs
        let newJob = CronJob(
            id: UUID().uuidString,
            schedule: schedule.trimmingCharacters(in: .whitespaces),
            command: command.trimmingCharacters(in: .whitespaces),
            comment: comment.trimmingCharacters(in: .whitespaces),
            isEnabled: true,
            rawLine: "",
            isEnvVar: false
        )
        updated.append(newJob)
        do {
            try await session.saveCronJobs(updated)
            self.cronJobs = updated
            showToast("Added cron job")
            log("Added cron job: \(newJob.schedule) \(newJob.command)", status: .success)
            return true
        } catch {
            showToast("Failed to add cron job: \(error.localizedDescription)", isError: true)
            return false
        }
    }

    func updateCronJob(id: String, schedule: String, command: String, comment: String) async -> Bool {
        guard isConnected else { return false }
        var updated = cronJobs
        guard let idx = updated.firstIndex(where: { $0.id == id }) else { return false }
        updated[idx].schedule = schedule.trimmingCharacters(in: .whitespaces)
        updated[idx].command = command.trimmingCharacters(in: .whitespaces)
        updated[idx].comment = comment.trimmingCharacters(in: .whitespaces)
        do {
            try await session.saveCronJobs(updated)
            self.cronJobs = updated
            showToast("Updated cron job")
            log("Updated cron job", status: .success)
            return true
        } catch {
            showToast("Failed to update cron job: \(error.localizedDescription)", isError: true)
            return false
        }
    }

    func toggleCronJob(id: String) async {
        guard isConnected else { return }
        var updated = cronJobs
        guard let idx = updated.firstIndex(where: { $0.id == id }) else { return }
        updated[idx].isEnabled.toggle()
        do {
            try await session.saveCronJobs(updated)
            self.cronJobs = updated
            let state = updated[idx].isEnabled ? "enabled" : "disabled"
            showToast("Cron job \(state)")
            log("Toggled cron job to \(state)", status: .success)
        } catch {
            showToast("Failed to update cron job state: \(error.localizedDescription)", isError: true)
        }
    }

    func deleteCronJob(id: String) async {
        guard isConnected else { return }
        var updated = cronJobs
        updated.removeAll(where: { $0.id == id })
        do {
            try await session.saveCronJobs(updated)
            self.cronJobs = updated
            showToast("Deleted cron job")
            log("Deleted cron job", status: .success)
        } catch {
            showToast("Failed to delete cron job: \(error.localizedDescription)", isError: true)
        }
    }

    func runCronJobNow(command: String) async -> CronRunResult {
        guard isConnected else {
            return CronRunResult(command: command, durationMs: 0, exitCode: 1, output: "Not connected to server", timestamp: Date())
        }
        do {
            let res = try await session.runCronJobNow(command: command)
            return CronRunResult(command: command, durationMs: res.durationMs, exitCode: res.exitCode, output: res.output, timestamp: Date())
        } catch {
            return CronRunResult(command: command, durationMs: 0, exitCode: 1, output: "Execution failed: \(error.localizedDescription)", timestamp: Date())
        }
    }

    func fetchCronLogs() async {
        guard isConnected else { return }
        loadingCronLogs = true
        do {
            let logs = try await session.fetchCronLogs()
            self.cronLogs = logs
            self.loadingCronLogs = false
        } catch {
            self.loadingCronLogs = false
            showToast("Failed to fetch cron logs: \(error.localizedDescription)", isError: true)
        }
    }

    // MARK: - Security & Network Methods
    func fetchSecurityData() async {
        guard isConnected else { return }
        loadingSecurity = true
        defer { loadingSecurity = false }

        // 1. Fetch Listening Ports
        do {
            let cmd = "ss -tulpn 2>/dev/null || netstat -tulpn 2>/dev/null || lsof -i -P -n 2>/dev/null"
            let output = try await session.exec(cmd)
            var ports: [ListeningPortInfo] = []
            let lines = output.components(separatedBy: CharacterSet.newlines)
            for line in lines {
                if line.contains("LISTEN") || line.contains("udp") || line.contains("tcp") {
                    let parts = line.components(separatedBy: CharacterSet.whitespaces).filter { !$0.isEmpty }
                    if parts.count >= 4 {
                        let proto = parts.first?.lowercased().contains("udp") == true ? "UDP" : "TCP"
                        var portNum = 0
                        var bindAddr = "0.0.0.0"
                        let addrCol = parts.first(where: { $0.contains(":") || $0.contains("*") }) ?? ""
                        let subParts = addrCol.components(separatedBy: ":")
                        if let last = subParts.last, let p = Int(last) {
                            portNum = p
                            bindAddr = subParts.dropLast().joined(separator: ":")
                            if bindAddr.isEmpty { bindAddr = "*" }
                        }
                        let procName = parts.last ?? "unknown"
                        if portNum > 0 {
                            ports.append(ListeningPortInfo(port: portNum, protocolType: proto, processName: procName, pid: 0, user: "system", bindAddress: bindAddr))
                        }
                    }
                }
            }
            self.listeningPorts = Array(Set(ports)).sorted(by: { $0.port < $1.port })
        } catch {}

        // 2. Fetch UFW Status & Rules
        do {
            let ufwCmd = sudoActive ? "sudo ufw status numbered" : "ufw status numbered"
            let output = try await session.exec(ufwCmd)
            let outputLines = output.components(separatedBy: CharacterSet.newlines)
            self.ufwStatusText = outputLines.first ?? "Status: unknown"
            var rules: [UFWRuleInfo] = []
            for line in outputLines {
                if line.contains("[") && line.contains("]") {
                    let parts = line.components(separatedBy: CharacterSet.whitespaces).filter { !$0.isEmpty }
                    if parts.count >= 3 {
                        let numStr = parts[0].replacingOccurrences(of: "[", with: "").replacingOccurrences(of: "]", with: "")
                        let num = Int(numStr) ?? 0
                        let toP = parts[1]
                        let act = parts[2]
                        let fromP = parts.count > 3 ? parts[3] : "Anywhere"
                        rules.append(UFWRuleInfo(ruleNumber: num, toPort: toP, action: act, fromIP: fromP, v6: line.contains("(v6)")))
                    }
                }
            }
            self.ufwRules = rules
        } catch {
            self.ufwStatusText = "UFW not active / available"
        }

        // 3. Fetch SSL Certificates
        do {
            let certCmd = sudoActive ? "sudo certbot certificates 2>/dev/null || ls -la /etc/letsencrypt/live 2>/dev/null" : "certbot certificates 2>/dev/null"
            let output = try await session.exec(certCmd)
            var certs: [SSLCertInfo] = []
            var currentDomain = ""
            var days = 60

            let lines = output.components(separatedBy: CharacterSet.newlines)
            for line in lines {
                if line.contains("Certificate Name:") || line.contains("Domains:") {
                    let parts = line.components(separatedBy: ":")
                    if parts.count > 1 {
                        currentDomain = parts[1].trimmingCharacters(in: CharacterSet.whitespaces)
                    }
                } else if line.contains("Expiry Date:") || line.contains("VALID:") {
                    if line.contains("VALID:") {
                        let parts = line.components(separatedBy: "VALID:")
                        if parts.count > 1, let d = Int(parts[1].components(separatedBy: " ").first(where: { Int($0) != nil }) ?? "") {
                            days = d
                        }
                    }
                    if !currentDomain.isEmpty {
                        certs.append(SSLCertInfo(domain: currentDomain, issuer: "Let's Encrypt", expiryDate: Date().addingTimeInterval(Double(days * 86400)), daysRemaining: days, certPath: "/etc/letsencrypt/live/\(currentDomain)"))
                        currentDomain = ""
                    }
                }
            }
            self.sslCerts = certs
        } catch {}
    }

    func toggleUFWRule(addPort: String, action: String) async {
        guard isConnected else { return }
        do {
            let cmd = sudoActive ? "sudo ufw \(action.lowercased()) \(addPort)" : "ufw \(action.lowercased()) \(addPort)"
            _ = try await session.exec(cmd)
            showToast("UFW rule updated: \(action) \(addPort)")
            await fetchSecurityData()
        } catch {
            showToast("Failed to update UFW rule: \(error.localizedDescription)", isError: true)
        }
    }

    // MARK: - Redis Methods
    func fetchRedisData() async {
        guard isConnected else { return }
        loadingRedis = true
        defer { loadingRedis = false }

        let redisCmdPrefix = mongoContainerID != nil ? "docker exec \(mongoContainerID!) redis-cli" : "redis-cli"

        do {
            let infoRaw = try await session.exec("\(redisCmdPrefix) INFO 2>/dev/null || docker exec $(docker ps -q -f name=redis | head -n 1) redis-cli INFO 2>/dev/null")
            var info = RedisServerInfo(isRunning: true, rawInfo: infoRaw)
            for line in infoRaw.components(separatedBy: CharacterSet.newlines) {
                let parts = line.components(separatedBy: ":")
                if parts.count == 2 {
                    let k = parts[0].trimmingCharacters(in: CharacterSet.whitespaces)
                    let v = parts[1].trimmingCharacters(in: CharacterSet.whitespaces)
                    if k == "redis_version" { info.version = v }
                    else if k == "used_memory_human" { info.usedMemoryHuman = v }
                    else if k == "connected_clients", let c = Int(v) { info.connectedClients = c }
                    else if k == "instantaneous_ops_per_sec", let o = Int(v) { info.opsPerSec = o }
                    else if k == "uptime_in_days", let u = Int(v) { info.uptimeDays = u }
                    else if k == "role" { info.role = v }
                    else if k.starts(with: "db"), v.contains("keys=") {
                        let kParts = v.components(separatedBy: ",")
                        if let first = kParts.first, let num = Int(first.replacingOccurrences(of: "keys=", with: "")) {
                            info.totalKeys += num
                        }
                    }
                }
            }
            self.redisInfo = info
        } catch {
            self.redisInfo = RedisServerInfo(isRunning: false)
        }

        // Fetch Redis Keys
        do {
            let keysRaw = try await session.exec("\(redisCmdPrefix) KEYS \"*\" 2>/dev/null || true")
            var keyItems: [RedisKeyItem] = []
            let keyLines = keysRaw.components(separatedBy: CharacterSet.newlines).prefix(50)
            for key in keyLines where !key.trimmingCharacters(in: CharacterSet.whitespaces).isEmpty {
                let cleanKey = key.trimmingCharacters(in: CharacterSet.whitespaces)
                let typeStr = (try? await session.exec("\(redisCmdPrefix) TYPE \"\(cleanKey)\""))?.trimmingCharacters(in: CharacterSet.newlines) ?? "string"
                let valStr = (try? await session.exec("\(redisCmdPrefix) GET \"\(cleanKey)\" 2>/dev/null || \(redisCmdPrefix) HGETALL \"\(cleanKey)\" 2>/dev/null || echo \"[Complex Type]\""))?.trimmingCharacters(in: CharacterSet.newlines) ?? ""
                keyItems.append(RedisKeyItem(key: cleanKey, type: typeStr, ttl: -1, valueSummary: String(valStr.prefix(100)), sizeBytes: valStr.count))
            }
            self.redisKeys = keyItems
        } catch {}
    }

    func runRedisCommand(_ cmdLine: String) async {
        guard isConnected else { return }
        let trimmed = cmdLine.trimmingCharacters(in: CharacterSet.whitespaces)
        guard !trimmed.isEmpty else { return }
        redisCLILogs += "\n> \(trimmed)\n"
        do {
            let res = try await session.exec("redis-cli \(trimmed) 2>&1")
            redisCLILogs += res + "\n"
        } catch {
            redisCLILogs += "Error: \(error.localizedDescription)\n"
        }
    }

    // MARK: - Deployments Methods
    func runDeploymentPipeline(_ pipeline: DeploymentPipeline) async {
        guard isConnected else { return }
        isDeploying = true
        defer { isDeploying = false }

        let startTime = Date()
        let cmd = "cd \(pipeline.projectPath) && \(pipeline.deployScript)"
        showToast("Starting deployment for \(pipeline.name)...")
        NotificationManager.shared.sendNotification(
            title: "🚀 Deployment Started",
            body: "Pipeline '\(pipeline.name)' started for branch '\(pipeline.gitBranch)'."
        )

        do {
            let output = try await session.exec(cmd)
            let duration = Int(Date().timeIntervalSince(startTime))
            let commitSHA = (try? await session.exec("cd \(pipeline.projectPath) && git rev-parse --short HEAD"))?.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines) ?? "head"
            let commitMsg = (try? await session.exec("cd \(pipeline.projectPath) && git log -1 --pretty=%B"))?.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines) ?? "Deploy triggered"

            let record = DeploymentRecord(pipelineId: pipeline.id, pipelineName: pipeline.name, commitSHA: commitSHA, commitMessage: commitMsg, status: "success", durationSeconds: duration, logOutput: output)
            deploymentRecords.insert(record, at: 0)

            if let idx = deploymentPipelines.firstIndex(where: { $0.id == pipeline.id }) {
                deploymentPipelines[idx].lastStatus = "success"
                deploymentPipelines[idx].lastDeployedAt = Date()
                deploymentPipelines[idx].lastCommitSHA = commitSHA
            }
            showToast("Deployment for \(pipeline.name) succeeded!")
            log("Deployed \(pipeline.name)", status: .success)
            NotificationManager.shared.sendNotification(
                title: "✅ Deployment Succeeded",
                body: "Deployment for '\(pipeline.name)' (\(commitSHA)) completed in \(duration)s."
            )
        } catch {
            let duration = Int(Date().timeIntervalSince(startTime))
            let record = DeploymentRecord(pipelineId: pipeline.id, pipelineName: pipeline.name, commitSHA: "failed", commitMessage: "Deployment failed", status: "failed", durationSeconds: duration, logOutput: error.localizedDescription)
            deploymentRecords.insert(record, at: 0)

            if let idx = deploymentPipelines.firstIndex(where: { $0.id == pipeline.id }) {
                deploymentPipelines[idx].lastStatus = "failed"
            }
            showToast("Deployment for \(pipeline.name) failed", isError: true)
            log("Deployment failed for \(pipeline.name)", status: .failure)
            NotificationManager.shared.sendNotification(
                title: "❌ Deployment Failed",
                body: "Deployment for '\(pipeline.name)' failed: \(error.localizedDescription)"
            )
        }
    }

    // MARK: - Health & Uptime Methods
    func checkUptimeTargets() async {
        guard isConnected else { return }
        var updated = uptimeTargets
        for i in 0..<updated.count {
            let target = updated[i]
            let cmd = "curl -s -o /dev/null -w \"%{http_code}:%{time_total}\" --max-time 5 \"\(target.url)\" 2>/dev/null || echo \"000:0\""
            if let res = try? await session.exec(cmd) {
                let parts = res.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines).components(separatedBy: ":")
                if parts.count >= 2, let code = Int(parts[0]), let latencyDouble = Double(parts[1]) {
                    let wasUp = target.isUp
                    let nowUp = (code >= 200 && code < 400)
                    updated[i].statusCode = code
                    updated[i].latencyMs = Int(latencyDouble * 1000)
                    updated[i].isUp = nowUp
                    updated[i].lastChecked = Date()

                    if wasUp && !nowUp {
                        NotificationManager.shared.sendNotification(
                            title: "🚨 Uptime Alert: \(target.name) is DOWN",
                            body: "\(target.url) returned HTTP status \(code).",
                            identifierKey: "uptime_down_\(target.id)",
                            cooldownSeconds: 300
                        )
                    } else if !wasUp && nowUp {
                        NotificationManager.shared.sendNotification(
                            title: "🟢 Uptime Recovery: \(target.name) is UP",
                            body: "\(target.url) is back online (HTTP \(code)).",
                            identifierKey: "uptime_up_\(target.id)",
                            cooldownSeconds: 300
                        )
                    }
                }
            }
        }
        self.uptimeTargets = updated
    }

    func evaluateHealthTelemetry(cpu: Double, ram: Double, disk: Double) {
        if let cpuRule = healthAlertRules.first(where: { $0.metricName == "CPU Usage" }), cpuRule.isEnabled {
            if cpu > cpuRule.thresholdPercent {
                if let idx = healthAlertRules.firstIndex(where: { $0.metricName == "CPU Usage" }) {
                    healthAlertRules[idx].isTriggered = true
                    healthAlertRules[idx].lastTriggeredAt = Date()
                }
                NotificationManager.shared.sendNotification(
                    title: "🔥 High CPU Usage Alert",
                    body: String(format: "Server CPU load is at %.1f%% (threshold: %.0f%%)", cpu, cpuRule.thresholdPercent),
                    identifierKey: "alert_cpu_high",
                    cooldownSeconds: 300
                )
            } else if let idx = healthAlertRules.firstIndex(where: { $0.metricName == "CPU Usage" }) {
                healthAlertRules[idx].isTriggered = false
            }
        }

        if let ramRule = healthAlertRules.first(where: { $0.metricName == "Memory Usage" }), ramRule.isEnabled {
            if ram > ramRule.thresholdPercent {
                if let idx = healthAlertRules.firstIndex(where: { $0.metricName == "Memory Usage" }) {
                    healthAlertRules[idx].isTriggered = true
                    healthAlertRules[idx].lastTriggeredAt = Date()
                }
                NotificationManager.shared.sendNotification(
                    title: "🧠 High Memory Usage Alert",
                    body: String(format: "Server RAM usage is at %.1f%% (threshold: %.0f%%)", ram, ramRule.thresholdPercent),
                    identifierKey: "alert_ram_high",
                    cooldownSeconds: 300
                )
            } else if let idx = healthAlertRules.firstIndex(where: { $0.metricName == "Memory Usage" }) {
                healthAlertRules[idx].isTriggered = false
            }
        }

        if let diskRule = healthAlertRules.first(where: { $0.metricName == "Disk Usage" }), diskRule.isEnabled {
            if disk > diskRule.thresholdPercent {
                if let idx = healthAlertRules.firstIndex(where: { $0.metricName == "Disk Usage" }) {
                    healthAlertRules[idx].isTriggered = true
                    healthAlertRules[idx].lastTriggeredAt = Date()
                }
                NotificationManager.shared.sendNotification(
                    title: "💾 Storage Warning: Disk Full",
                    body: String(format: "Server disk usage is at %.1f%% (threshold: %.0f%%)", disk, diskRule.thresholdPercent),
                    identifierKey: "alert_disk_high",
                    cooldownSeconds: 300
                )
            } else if let idx = healthAlertRules.firstIndex(where: { $0.metricName == "Disk Usage" }) {
                healthAlertRules[idx].isTriggered = false
            }
        }
    }

    func pollBackgroundAlertsAndLogins() async {
        guard isConnected else { return }
        if let h = try? await session.fetchHealth() {
            await MainActor.run {
                self.evaluateHealthTelemetry(cpu: h.cpu, ram: h.ram, disk: h.disk)
            }
        }

        if let whoRaw = try? await session.exec("who 2>/dev/null || w -h 2>/dev/null") {
            let lines = whoRaw.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            for line in lines {
                let parts = line.split(separator: " ", omittingEmptySubsequences: true)
                if parts.count >= 2 {
                    let username = String(parts[0])
                    let tty = String(parts[1])
                    NotificationManager.shared.sendNotification(
                        title: "👤 New User Logged In",
                        body: "User '\(username)' logged in on \(tty).",
                        identifierKey: "user_login_\(username)_\(tty)",
                        cooldownSeconds: 600
                    )
                }
            }
        }
    }
}

struct RemoteUser: Identifiable {
    let id = UUID()
    let username: String
    let uid: String
    let gid: String
    let homeDir: String
    let shell: String
    let hasSudo: Bool
    let hasSSHKey: Bool
    let projectAccess: [String]
}

struct RemoteUserActivity: Identifiable {
    let id = UUID()
    let user: String
    let command: String
    let time: String
    let pid: String
}

struct InstalledServiceSpace: Identifiable {
    let id = UUID()
    let name: String
    let command: String
    let path: String
    let spaceUsage: String
    let isInstalled: Bool
}

struct AptUpdateInfo {
    let lastUpdateDate: String
    let upgradableCount: Int
    let upgradableSummary: String
}

struct ServerDiagnosticResult {
    let latencyMs: Int
    let osInfo: String
    let uptime: String
    let diskUsage: String
    let memoryUsage: String
    let sudoPrivilege: String
    let dockerVersion: String
}

struct ActivityItem: Identifiable {
    enum Status { case success, failure }
    let id = UUID()
    let action: String
    let projectName: String?
    let userName: String
    let status: Status
    let timestamp = Date()
}
