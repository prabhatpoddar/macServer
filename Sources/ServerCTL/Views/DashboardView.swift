import SwiftUI

struct DashboardView: View {
    @EnvironmentObject var app: AppState
    @State private var health: ServerHealth?
    @State private var healthError: String?
    @State private var pm2: [PM2Process] = []
    @State private var pm2Error = false
    @State private var docker: [DockerContainer] = []
    @State private var dockerError = false
    @State private var projects: [ProjectEntry] = []
    @State private var taskSnapshot: TaskManagerSnapshot?
    @State private var loading = true
    @State private var actionBusy = false

    // Historical resource trend history (up to 20 samples)
    @State private var cpuHistory: [Double] = []
    @State private var ramHistory: [Double] = []

    var body: some View {
        ZStack {
            SceneBackdrop(dim: 0.64, vignette: true)
            dashboardBody
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var dashboardBody: some View {
        VStack(spacing: 0) {
            PageHeader(
                title: "Dashboard",
                subtitle: app.sudoActive ? "Root session · \(app.username)" : "Welcome back, \(app.username)",
                actions: AnyView(
                    HStack(spacing: 12) {
                        if actionBusy {
                            ProgressView()
                                .controlSize(.small)
                        }

                        if app.sudoActive {
                            HStack(spacing: 4) {
                                Image(systemName: "shield.fill")
                                    .font(.system(size: 10))
                                Text("ROOT SESSION")
                                    .font(STT.monoXs)
                                    .fontWeight(.bold)
                                    .tracking(1)
                            }
                            .foregroundStyle(STT.amber)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(STT.amber.opacity(0.15))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.amber.opacity(0.35), lineWidth: 1))
                        }
                    }
                )
            )

            overviewContent
        }
        .task { await refresh() }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                await refreshHealth()
                await refreshTasks()
            }
        }
    }

    private var overviewContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Stat Grid
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 6), spacing: 12) {
                    stat("Total Projects", "\(projects.filter { $0.kind == "project" }.count)", "server.rack", app.accent)
                    stat("Projects Running", "\(projects.filter { $0.status == "running" && $0.kind == "project" }.count)", "checkmark.circle", STT.emerald)
                    stat("PM2 Online", pm2Error ? "—" : "\(pm2.filter { $0.status == "online" }.count)", "terminal", app.accent)
                    stat("Docker Running", dockerError ? "—" : "\(docker.filter { $0.status == "running" }.count)", "shippingbox", STT.sky)
                    stat("Processes / Zombies", taskSnapshot.map { "\($0.totalProcessesCount) (\($0.zombieCount) Z)" } ?? "—", "cpu", taskSnapshot?.zombieCount ?? 0 > 0 ? STT.red : STT.amber)
                    stat("TCP Connections", health.map { "\($0.connections)" } ?? "—", "wifi", STT.violet)
                }

                // Zombie Alert Banner on Dashboard if zombies exist
                if let taskSnapshot, taskSnapshot.zombieCount > 0 {
                    STTCard {
                        HStack(spacing: 12) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 20))
                                .foregroundStyle(STT.red)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(taskSnapshot.zombieCount) Zombie (Defunct) Process\(taskSnapshot.zombieCount == 1 ? "" : "es") Detected!")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(STT.red)
                                Text("Zombie processes are dead processes lingering in your server's process table. Use Task Manager to kill them.")
                                    .font(.system(size: 11))
                                    .foregroundStyle(STT.zinc400)
                            }
                            Spacer()
                            STTButton(title: "Kill Zombies", symbol: "bolt.fill", kind: .destructive) {
                                app.openTaskManager()
                            }
                        }
                    }
                }

                // Essential Daemons & Quick Actions Bar
                HStack(alignment: .top, spacing: 14) {
                    // Daemons / Services Health Badges
                    STTCard {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("SYSTEM DAEMONS").font(STT.monoXs).tracking(1).foregroundStyle(STT.zinc400)
                                Spacer()
                            }

                            if let health {
                                HStack(spacing: 12) {
                                    daemonBadge("Nginx", active: health.overview.nginxRunning, icon: "globe")
                                    daemonBadge("MongoDB", active: health.overview.mongoRunning, icon: "cylinder.split.1x2")
                                    daemonBadge("Docker", active: health.overview.dockerRunning, icon: "shippingbox")
                                    daemonBadge("PM2", active: health.overview.pm2Running, icon: "terminal")
                                    daemonBadge("UFW Firewall", active: health.overview.ufwActive, icon: "shield")
                                }
                            } else {
                                ProgressView().frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)

                    // Quick Actions Controls Widget
                    STTCard {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("QUICK MAINTENANCE ACTIONS").font(STT.monoXs).tracking(1).foregroundStyle(STT.zinc400)
                                Spacer()
                            }

                            HStack(spacing: 8) {
                                STTButton(title: "Flush PM2 Logs", symbol: "trash.fill", kind: .normal) {
                                    runQuickAction("Flush PM2 Logs") {
                                        _ = try await app.session.flushPM2Logs()
                                    }
                                }
                                STTButton(title: "Docker Prune", symbol: "shippingbox.circle.fill", kind: .normal) {
                                    _ = app.dockerTasks.startPrune(session: app.session)
                                }
                                STTButton(title: "Nginx Reload", symbol: "arrow.clockwise", kind: .normal) {
                                    runQuickAction("Reload Nginx") {
                                        _ = try await app.session.nginxReload()
                                    }
                                }
                                STTButton(title: "Terminal Shell", symbol: "terminal.fill", kind: .primary) {
                                    app.page = .terminal
                                }
                            }
                        }
                    }
                }

                HStack(alignment: .top, spacing: 14) {
                    // Server Health Card with Resource Trends
                    STTCard {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("SERVER HEALTH & REALTIME TRENDS").font(STT.monoXs).tracking(1).foregroundStyle(STT.zinc300)
                                Spacer()
                                if healthError != nil {
                                    Badge(text: "Offline", kind: .error)
                                } else {
                                    HStack(spacing: 4) {
                                        StatusDot(status: "running")
                                        Text("Live · 5s").font(STT.monoXs).foregroundStyle(STT.emerald)
                                    }
                                }
                            }

                            if let health {
                                MetricBar(value: health.cpu, label: "CPU", tint: app.accent)
                                MetricBar(value: health.ram, label: "RAM", tint: STT.violet)
                                    .padding(.top, 4)
                                MetricBar(value: health.disk, label: "Disk", tint: STT.emerald)
                                    .padding(.top, 4)

                                // Resource History Sparkline
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text("CPU / RAM HISTORICAL TREND (LAST 20 SAMPLES)").font(STT.monoXs).foregroundStyle(STT.zinc500)
                                        Spacer()
                                    }
                                    HStack(spacing: 12) {
                                        sparklineChart(data: cpuHistory, color: app.accent, label: "CPU History")
                                        sparklineChart(data: ramHistory, color: STT.violet, label: "RAM History")
                                    }
                                    .frame(height: 44)
                                }
                                .padding(.top, 8)

                                Divider().background(STT.border).padding(.vertical, 4)

                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("UPTIME").font(STT.monoXs).foregroundStyle(STT.zinc600)
                                        Text(health.uptime).font(STT.mono).foregroundStyle(STT.zinc300)
                                    }
                                    Spacer()
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("LOAD AVG").font(STT.monoXs).foregroundStyle(STT.zinc600)
                                        Text(health.load.map { String(format: "%.2f", $0) }.joined(separator: " "))
                                            .font(STT.mono).foregroundStyle(STT.zinc300)
                                    }
                                }
                            } else if let healthError {
                                Text(healthError).font(STT.mono).foregroundStyle(STT.red).frame(maxWidth: .infinity).padding(.vertical, 20)
                            } else {
                                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 24)
                            }
                        }
                    }
                    .frame(minWidth: 320, maxWidth: 440, maxHeight: .infinity, alignment: .topLeading)

                    // System Overview & Port Info Card
                    STTCard {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Image(systemName: "info.circle.fill").font(.system(size: 12)).foregroundStyle(app.accent)
                                Text("SYSTEM & LISTENING PORTS").font(STT.monoXs).tracking(1).foregroundStyle(STT.zinc300)
                                Spacer()
                            }

                            if let health {
                                VStack(spacing: 8) {
                                    infoRow("Operating System", health.overview.osName, symbol: "desktopcomputer")
                                    infoRow("Kernel Version", health.overview.kernel, symbol: "gearshape")
                                    infoRow("Architecture", health.overview.arch, symbol: "cpu")
                                    infoRow("Public IP", health.overview.publicIP, symbol: "network")
                                }

                                Divider().background(STT.border).padding(.vertical, 2)

                                VStack(alignment: .leading, spacing: 6) {
                                    Text("OPEN LISTENING PORTS").font(STT.monoXs).foregroundStyle(STT.zinc500)

                                    if health.overview.listeningPorts.isEmpty {
                                        Text("No active listening ports detected").font(STT.monoXs).foregroundStyle(STT.zinc600)
                                    } else {
                                        ScrollView(.horizontal, showsIndicators: false) {
                                            HStack(spacing: 6) {
                                                ForEach(health.overview.listeningPorts, id: \.self) { port in
                                                    Text(port)
                                                        .font(STT.monoXs)
                                                        .padding(.horizontal, 6)
                                                        .padding(.vertical, 3)
                                                        .background(STT.zinc800)
                                                        .foregroundStyle(app.accent)
                                                        .clipShape(RoundedRectangle(cornerRadius: 4))
                                                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(app.accent.opacity(0.3), lineWidth: 1))
                                                }
                                            }
                                        }
                                    }
                                }
                            } else {
                                ProgressView().frame(maxWidth: .infinity).padding(20)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }

                HStack(alignment: .top, spacing: 14) {
                    // Task Manager Top Consuming Processes Preview Card
                    STTCard(padding: 0) {
                        HStack {
                            HStack(spacing: 6) {
                                Image(systemName: "cpu").font(.system(size: 12)).foregroundStyle(app.accent)
                                Text("TOP CONSUMING PROCESSES").font(STT.monoXs).tracking(1).foregroundStyle(STT.zinc300)
                            }
                            Spacer()
                            Button("Task Manager ➔") { app.openTaskManager() }
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(app.accent)
                                .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

                        if let taskSnapshot {
                            ForEach(taskSnapshot.processes.sorted(by: { $0.cpu > $1.cpu }).prefix(5)) { p in
                                HStack {
                                    Image(systemName: p.isZombie ? "exclamationmark.triangle.fill" : "gearshape.fill")
                                        .font(.system(size: 10))
                                        .foregroundStyle(p.isZombie ? STT.red : STT.cyan)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(p.name).font(STT.mono).foregroundStyle(p.isZombie ? STT.red : STT.zinc200).lineLimit(1)
                                        Text("PID \(p.pid) · \(p.user)").font(.system(size: 11)).foregroundStyle(STT.zinc500).lineLimit(1)
                                    }
                                    Spacer()
                                    VStack(alignment: .trailing, spacing: 2) {
                                        Text(String(format: "%.1f%% CPU", p.cpu))
                                            .font(STT.monoXs)
                                            .foregroundStyle(p.cpu > 20 ? STT.amber : STT.zinc300)
                                        Text(Formatters.bytes(p.rssBytes))
                                            .font(STT.monoXs)
                                            .foregroundStyle(STT.violet)
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                            }
                        } else {
                            ProgressView().frame(maxWidth: .infinity).padding(20)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                    // Projects List Card
                    STTCard(padding: 0) {
                        HStack {
                            Text("PROJECTS").font(STT.monoXs).tracking(1).foregroundStyle(STT.zinc300)
                            Spacer()
                            Button("Open") { app.page = .projects }
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(STT.zinc400)
                                .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

                        if projects.isEmpty && !loading {
                            Text("No projects found").font(STT.mono).foregroundStyle(STT.zinc600).padding(20)
                        }
                        ForEach(projects.filter { $0.kind == "project" }.prefix(5)) { p in
                            Button { app.page = .projects } label: {
                                HStack(spacing: 10) {
                                    StatusDot(status: p.status)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(p.name).font(STT.mono).foregroundStyle(STT.zinc200)
                                        Text(p.branch ?? p.relativePath).font(.system(size: 11)).foregroundStyle(STT.zinc600)
                                    }
                                    Spacer()
                                    Badge(text: p.type)
                                    Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(STT.zinc700)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }

                // Recent Activity Card
                STTCard(padding: 0) {
                    HStack {
                        Text("RECENT ACTIVITY").font(STT.monoXs).tracking(1).foregroundStyle(STT.zinc300)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

                    if app.activity.isEmpty {
                        Text("Actions you run this session show up here")
                            .font(STT.mono)
                            .foregroundStyle(STT.zinc600)
                            .padding(18)
                    }
                    ForEach(app.activity.prefix(6)) { item in
                        HStack(spacing: 10) {
                            Circle().fill(item.status == .success ? STT.emerald : STT.red).frame(width: 6, height: 6)
                            Text(item.action).font(.system(size: 12)).foregroundStyle(STT.zinc300)
                            if let project = item.projectName {
                                Text("· \(project)").font(.system(size: 12)).foregroundStyle(STT.zinc600)
                            }
                            Spacer()
                            Text(item.userName).font(STT.monoXs).foregroundStyle(STT.zinc600)
                            Text(Formatters.relative(item.timestamp)).font(STT.monoXs).foregroundStyle(STT.zinc600)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                    }
                }
            }
            .padding(24)
        }
    }

    private func stat(_ label: String, _ value: String, _ symbol: String, _ color: Color) -> some View {
        STTCard {
            HStack {
                Text(label).font(STT.monoXs).foregroundStyle(STT.zinc500).lineLimit(1)
                Spacer()
                Image(systemName: symbol).font(.system(size: 12)).foregroundStyle(color)
            }
            Text(value).font(.system(size: 22, weight: .semibold, design: .monospaced)).foregroundStyle(STT.zinc100).padding(.top, 6).lineLimit(1)
        }
        .frame(maxHeight: .infinity)
    }

    private func daemonBadge(_ title: String, active: Bool, icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 10))
                .foregroundStyle(active ? STT.emerald : STT.zinc500)
            Text(title)
                .font(STT.monoXs)
                .foregroundStyle(active ? STT.zinc200 : STT.zinc500)
            Circle()
                .fill(active ? STT.emerald : STT.zinc600)
                .frame(width: 5, height: 5)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(active ? STT.emerald.opacity(0.12) : STT.zinc800.opacity(0.5))
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(active ? STT.emerald.opacity(0.3) : STT.border, lineWidth: 1)
        )
    }

    private func infoRow(_ label: String, _ value: String, symbol: String) -> some View {
        HStack {
            Image(systemName: symbol)
                .font(.system(size: 10))
                .foregroundStyle(STT.zinc500)
                .frame(width: 14)
            Text(label)
                .font(STT.monoXs)
                .foregroundStyle(STT.zinc400)
            Spacer()
            Text(value)
                .font(STT.monoXs)
                .foregroundStyle(STT.zinc200)
                .lineLimit(1)
        }
    }

    private func sparklineChart(data: [Double], color: Color, label: String) -> some View {
        GeometryReader { geo in
            let points = data.isEmpty ? [0.0] : data
            let maxVal = max(100.0, points.max() ?? 1.0)

            Path { path in
                guard points.count > 1 else { return }
                let step = geo.size.width / CGFloat(points.count - 1)
                for (idx, val) in points.enumerated() {
                    let x = CGFloat(idx) * step
                    let y = geo.size.height - (CGFloat(val / maxVal) * geo.size.height)
                    if idx == 0 {
                        path.move(to: CGPoint(x: x, y: y))
                    } else {
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                }
            }
            .stroke(color, lineWidth: 1.5)
            .background(color.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.border, lineWidth: 1))
        }
    }

    private func runQuickAction(_ name: String, block: @escaping () async throws -> Void) {
        actionBusy = true
        Task {
            defer { actionBusy = false }
            do {
                try await block()
                app.log(name, status: .success)
                app.showToast("\(name) completed successfully")
                await refresh()
            } catch {
                app.log(name, status: .failure)
                app.showToast(error.localizedDescription, isError: true)
            }
        }
    }

    private func refresh() async {
        loading = true
        await refreshHealth()
        await refreshTasks()
        do { projects = try await app.session.browseProjects(root: app.projectsRoot, path: "").entries }
        catch { projects = [] }
        do { pm2 = try await app.session.fetchPM2(); pm2Error = false }
        catch { pm2Error = true; pm2 = [] }
        do {
            docker = try await app.session.fetchDocker()
            dockerError = false
            app.setMongoAvailable(from: docker)
        } catch {
            dockerError = true
            docker = []
        }
        loading = false
    }

    private func refreshHealth() async {
        do {
            let h = try await app.session.fetchHealth()
            health = h
            healthError = nil

            // Record history sparklines
            cpuHistory.append(h.cpu)
            if cpuHistory.count > 20 { cpuHistory.removeFirst() }

            ramHistory.append(h.ram)
            if ramHistory.count > 20 { ramHistory.removeFirst() }
        } catch {
            healthError = error.localizedDescription
        }
    }

    private func refreshTasks() async {
        do {
            taskSnapshot = try await app.session.fetchTaskManagerSnapshot()
        } catch {
            // Keep previous snapshot if available
        }
    }
}

