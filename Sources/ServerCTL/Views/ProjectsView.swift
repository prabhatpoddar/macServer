import SwiftUI

struct ProjectsView: View {
    @EnvironmentObject var app: AppState
    @StateObject private var jobLogs = LogStreamController()
    @State private var path = ""
    @State private var parent: String?
    @State private var entries: [ProjectEntry] = []
    @State private var error: String?
    @State private var loading = true
    @State private var busy: String?
    @State private var showToken = false
    @State private var showAdd = false
    @State private var job: ProjectJob?
    @State private var selected: ProjectEntry?
    @State private var pendingDelete: ProjectEntry?
    @State private var openInTerminal = false
    @State private var searchQuery = ""
    @State private var filterKind: ProjectFilter = .all
    @State private var viewMode: ViewMode = .grid

    enum ProjectFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case projects = "Projects"
        case folders = "Folders"
        case running = "Running"
        var id: String { rawValue }
    }

    enum ViewMode: String, CaseIterable, Identifiable {
        case grid, list
        var id: String { rawValue }
    }

    private struct ProjectJob: Equatable {
        var title: String
        var project: String
        var projectPath: String?
        var kind: Kind
        enum Kind: String { case pull, push, deploy, create }
    }

    private var cloneParent: String {
        path.isEmpty ? app.projectsRoot : "\(app.projectsRoot)/\(path)"
    }

    var crumbs: [String] {
        path.split(separator: "/").map(String.init)
    }

    private var filteredEntries: [ProjectEntry] {
        entries.filter { entry in
            let matchesSearch = searchQuery.isEmpty
                || entry.name.lowercased().contains(searchQuery.lowercased())
                || entry.stack.lowercased().contains(searchQuery.lowercased())
                || (entry.branch ?? "").lowercased().contains(searchQuery.lowercased())
                || (entry.shortRemote ?? "").lowercased().contains(searchQuery.lowercased())

            let matchesKind: Bool
            switch filterKind {
            case .all: matchesKind = true
            case .projects: matchesKind = entry.kind == "project"
            case .folders: matchesKind = entry.kind == "folder"
            case .running: matchesKind = entry.status == "running"
            }
            return matchesSearch && matchesKind
        }
    }

    private var totalProjects: Int {
        entries.filter { $0.kind == "project" }.count
    }

    private var runningCount: Int {
        entries.filter { $0.status == "running" }.count
    }

    private var gitRepoCount: Int {
        entries.filter { $0.branch != nil || $0.remote != nil }.count
    }

    var body: some View {
        ZStack {
            if let selected {
                ProjectDetailView(
                    project: selected,
                    onBack: {
                        self.selected = nil
                        openInTerminal = false
                    },
                    onRun: { title, name, command in
                        let kind: ProjectJob.Kind
                        let lower = title.lowercased()
                        if lower.contains("push") { kind = .push }
                        else if lower.contains("pull") && !lower.contains("deploy") { kind = .pull }
                        else { kind = .deploy }
                        startCommand(title: title, project: name, kind: kind, command: command)
                    },
                    onRefresh: { Task { await load() } },
                    onDelete: { pendingDelete = selected },
                    initialTab: openInTerminal ? .terminal : .overview
                )
            } else {
                listBody
            }

            if showAdd {
                STTModal(
                    title: "Add project",
                    width: 560,
                    height: 540,
                    onClose: { showAdd = false }
                ) {
                    AddProjectWizard(
                        destRoot: cloneParent,
                        projectsRoot: app.projectsRoot,
                        onClose: { showAdd = false },
                        onCreate: startCreate
                    )
                }
                .zIndex(25)
            }

            if showToken {
                STTModal(
                    title: "GitHub token",
                    subtitle: "Saved in Keychain and used for git pull, push, and deploy",
                    width: 480,
                    height: 320,
                    onClose: { showToken = false }
                ) {
                    GitHubTokenEditor()
                        .padding(20)
                }
                .zIndex(20)
            }

            if let job {
                STTModal(
                    title: job.title,
                    subtitle: job.project,
                    width: 860,
                    height: 560,
                    onClose: closeJob
                ) {
                    JobTerminalPane(
                        controller: jobLogs,
                        projectPath: job.projectPath ?? selected?.path ?? cloneParent,
                        projectName: job.project,
                        onCancel: {
                            jobLogs.stop()
                            busy = nil
                        }
                    )
                    .padding(12)
                }
                .zIndex(30)
            }
        }
        .task { await load() }
        .alert("Delete project?", isPresented: Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        )) {
            Button("Delete", role: .destructive) {
                if let entry = pendingDelete {
                    Task { await deleteProject(entry) }
                }
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: {
            if let entry = pendingDelete {
                Text("Permanently removes \(entry.path) on the server, including files and git history. This cannot be undone.")
            }
        }
        .onChange(of: jobLogs.exitCode) { _, code in
            guard let code, let job else { return }
            busy = nil
            let action: String
            switch job.kind {
            case .pull: action = "git pull"
            case .push: action = "git push"
            case .deploy: action = "deploy"
            case .create: action = "add project"
            }
            if jobLogs.cancelled {
                app.log("\(action) cancelled", status: .failure, project: job.project)
                return
            }
            if code == 78 {
                app.showToast("Choose a PM2 process for this project", isError: true)
                return
            }
            if code == 0 {
                app.log(action, project: job.project)
                app.showToast("\(job.title) finished for \(job.project)")
                if job.kind == .create || job.kind == .pull || job.kind == .deploy {
                    Task { await load() }
                }
            } else {
                app.log(action, status: .failure, project: job.project)
                app.showToast("\(job.title) failed (exit \(code))", isError: true)
            }
        }
    }

    private var listBody: some View {
        VStack(spacing: 0) {
            PageHeader(
                title: "Projects Hub",
                subtitle: path.isEmpty ? app.projectsRoot : "\(app.projectsRoot)/\(path)",
                actions: AnyView(
                    HStack(spacing: 8) {
                        STTButton(
                            title: app.hasGitHubToken ? "Token \(app.githubTokenMasked)" : "Add GitHub token",
                            symbol: "key.fill",
                            kind: .outline
                        ) {
                            showToken = true
                        }
                        STTButton(title: "Refresh", symbol: "arrow.clockwise", kind: .ghost, loading: loading) {
                            Task { await load() }
                        }
                        STTButton(title: "Add project", symbol: "plus", kind: .primary) {
                            showAdd = true
                        }
                    }
                )
            )
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    statsOverviewGrid

                    breadcrumbsBar

                    toolbar

                    if !app.hasGitHubToken {
                        githubTokenBanner
                    }

                    if let error { ErrorBanner(text: error) { Task { await load() } } }

                    if filteredEntries.isEmpty && !loading {
                        emptyState
                    } else if viewMode == .grid {
                        gridView
                    } else {
                        listView
                    }
                }
                .padding(24)
            }
        }
    }

    private var statsOverviewGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
            STTStatCard(
                title: "Total Projects",
                value: "\(totalProjects)",
                symbol: "shippingbox",
                subtitle: "\(entries.count) items",
                accentColor: STT.cyan
            )
            STTStatCard(
                title: "Running Apps",
                value: "\(runningCount)",
                symbol: "bolt.fill",
                subtitle: runningCount > 0 ? "Active runtime" : "None active",
                accentColor: runningCount > 0 ? STT.emerald : STT.zinc400
            )
            STTStatCard(
                title: "Git Repositories",
                value: "\(gitRepoCount)",
                symbol: "arrow.triangle.pull",
                subtitle: "Source controlled",
                accentColor: STT.cyan
            )
            STTStatCard(
                title: "GitHub Access",
                value: app.hasGitHubToken ? "Configured" : "Missing",
                symbol: "key.fill",
                subtitle: app.hasGitHubToken ? "Token active" : "Token required for private repos",
                accentColor: app.hasGitHubToken ? STT.emerald : STT.amber,
                action: { showToken = true }
            )
        }
    }

    private var breadcrumbsBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "folder.fill")
                .font(.system(size: 12))
                .foregroundStyle(STT.amber)
            Button(app.projectsRoot) { path = ""; Task { await load() } }
                .buttonStyle(.plain)
                .font(STT.monoSm)
                .foregroundStyle(path.isEmpty ? STT.cyan : STT.zinc400)
            ForEach(Array(crumbs.enumerated()), id: \.offset) { i, crumb in
                Image(systemName: "chevron.right").font(.system(size: 9)).foregroundStyle(STT.zinc700)
                Button(crumb) {
                    path = crumbs.prefix(i + 1).joined(separator: "/")
                    Task { await load() }
                }
                .buttonStyle(.plain)
                .font(STT.monoSm)
                .foregroundStyle(i == crumbs.count - 1 ? STT.cyan : STT.zinc400)
            }
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(STT.zinc900)
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    private var toolbar: some View {
        HStack(spacing: 12) {
            STTSearchField(text: $searchQuery, placeholder: "Search projects or stacks…", width: 240)

            HStack(spacing: 2) {
                ForEach(ProjectFilter.allCases) { item in
                    Button {
                        filterKind = item
                    } label: {
                        Text(item.rawValue)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(filterKind == item ? STT.cyan : STT.zinc500)
                            .padding(.horizontal, 10)
                            .frame(height: 28)
                            .background(filterKind == item ? STT.zinc800 : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(STT.zinc900)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.border, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 6))

            Spacer()

            HStack(spacing: 2) {
                Button {
                    viewMode = .grid
                } label: {
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(viewMode == .grid ? STT.cyan : STT.zinc500)
                        .frame(width: 28, height: 28)
                        .background(viewMode == .grid ? STT.zinc800 : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                .buttonStyle(.plain)
                .help("Grid view")

                Button {
                    viewMode = .list
                } label: {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(viewMode == .list ? STT.cyan : STT.zinc500)
                        .frame(width: 28, height: 28)
                        .background(viewMode == .list ? STT.zinc800 : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                .buttonStyle(.plain)
                .help("List view")
            }
            .padding(2)
            .background(STT.zinc900)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.border, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
    }

    private var githubTokenBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "key.fill").foregroundStyle(STT.amber)
            VStack(alignment: .leading, spacing: 2) {
                Text("GitHub token recommended for private repos")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(STT.zinc200)
                Text("Git pull, push, and deploy actions require a PAT token stored securely in your macOS Keychain.")
                    .font(.system(size: 11))
                    .foregroundStyle(STT.zinc500)
            }
            Spacer()
            STTButton(title: "Add token", symbol: "plus", kind: .primary) {
                showToken = true
            }
        }
        .padding(12)
        .background(Color(red: 66 / 255, green: 32 / 255, blue: 6 / 255).opacity(0.4))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.amber.opacity(0.35), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "folder.badge.plus")
                .font(.system(size: 32))
                .foregroundStyle(STT.zinc600)
            Text(searchQuery.isEmpty ? "No projects or folders in this path" : "No projects match “\(searchQuery)”")
                .font(STT.mono)
                .foregroundStyle(STT.zinc400)
            if searchQuery.isEmpty {
                STTButton(title: "Add a new project", symbol: "plus", kind: .primary) {
                    showAdd = true
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(48)
        .background(STT.card)
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private var gridView: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 14)], spacing: 14) {
            ForEach(filteredEntries) { entry in
                STTCard {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .top, spacing: 10) {
                            Button {
                                if entry.kind == "folder" {
                                    path = entry.relativePath
                                    Task { await load() }
                                } else {
                                    selected = entry
                                }
                            } label: {
                                HStack(alignment: .top, spacing: 10) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 6)
                                            .fill(entry.kind == "folder" ? STT.amber.opacity(0.12) : STT.cyan.opacity(0.12))
                                            .frame(width: 32, height: 32)
                                        Image(systemName: entry.kind == "folder" ? "folder.fill" : "shippingbox")
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(entry.kind == "folder" ? STT.amber : STT.cyan)
                                    }
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(entry.name)
                                            .font(.system(size: 14, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(STT.zinc100)
                                            .lineLimit(1)
                                        Text(entry.kind == "folder" ? "\(entry.childCount) sub-items" : (entry.shortRemote ?? entry.path))
                                            .font(.system(size: 11))
                                            .foregroundStyle(STT.zinc500)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if entry.kind == "project" {
                                Button {
                                    pendingDelete = entry
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(STT.red.opacity(0.85))
                                        .frame(width: 22, height: 22)
                                        .background(STT.zinc800.opacity(0.5))
                                        .clipShape(RoundedRectangle(cornerRadius: 4))
                                }
                                .buttonStyle(.plain)
                                .disabled(busy != nil)
                                .help("Delete project")
                            }
                        }

                        HStack(spacing: 6) {
                            if entry.kind == "project" {
                                StackBadge(stack: entry.stack)

                                if let branch = entry.branch {
                                    HStack(spacing: 4) {
                                        Image(systemName: "arrow.triangle.pull")
                                            .font(.system(size: 9))
                                            .foregroundStyle(STT.zinc500)
                                        Text(branch)
                                            .font(STT.monoXs)
                                            .foregroundStyle(STT.zinc400)
                                    }
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(STT.zinc900)
                                    .clipShape(RoundedRectangle(cornerRadius: 3))
                                }

                                Spacer()

                                HStack(spacing: 4) {
                                    StatusDot(status: entry.status)
                                    Badge(text: entry.status, kind: entry.status == "running" ? .success : (entry.status == "errored" ? .error : .outline))
                                }
                            } else {
                                Badge(text: "Folder", kind: .outline)
                                Badge(text: "\(entry.childCount) items", kind: .outline)
                                Spacer()
                                HStack(spacing: 4) {
                                    StatusDot(status: "running")
                                    Text("Directory").font(STT.monoXs).foregroundStyle(STT.zinc500)
                                }
                            }
                        }

                        Spacer(minLength: 0)

                        HStack(spacing: 8) {
                            if entry.kind == "project" {
                                STTButton(title: "Open", symbol: "arrow.up.right", kind: .outline) {
                                    openInTerminal = false
                                    selected = entry
                                }
                                STTButton(title: "Terminal", symbol: "terminal", kind: .ghost) {
                                    openInTerminal = true
                                    selected = entry
                                }
                                STTButton(title: "Pull", symbol: "arrow.down", kind: .ghost, enabled: busy == nil, loading: busy == "\(entry.id)-pull") {
                                    startJob(.pull, entry)
                                }
                                STTButton(title: "Deploy", symbol: "bolt.fill", kind: .primary, enabled: busy == nil, loading: busy == "\(entry.id)-deploy") {
                                    startJob(.deploy, entry)
                                }
                            } else {
                                STTButton(title: "Browse folder", symbol: "folder.fill", kind: .primary) {
                                    path = entry.relativePath
                                    Task { await load() }
                                }
                            }
                        }
                        .padding(.top, 4)
                    }
                    .frame(minHeight: 145, alignment: .top)
                }
            }
        }
    }

    private var listView: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text("Name").font(STT.monoXs).foregroundStyle(STT.zinc600).frame(width: 220, alignment: .leading)
                Text("Type / Stack").font(STT.monoXs).foregroundStyle(STT.zinc600).frame(width: 140, alignment: .leading)
                Text("Branch / Remote").font(STT.monoXs).foregroundStyle(STT.zinc600).frame(width: 180, alignment: .leading)
                Text("Status").font(STT.monoXs).foregroundStyle(STT.zinc600).frame(width: 110, alignment: .leading)
                Spacer()
                Text("Actions").font(STT.monoXs).foregroundStyle(STT.zinc600).frame(width: 200, alignment: .leading)
            }
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(STT.zinc900.opacity(0.6))
            .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

            ForEach(filteredEntries) { entry in
                HStack(spacing: 0) {
                    HStack(spacing: 8) {
                        Image(systemName: entry.kind == "folder" ? "folder.fill" : "shippingbox")
                            .foregroundStyle(entry.kind == "folder" ? STT.amber : STT.cyan)
                            .frame(width: 16)
                        Text(entry.name)
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(STT.zinc100)
                            .lineLimit(1)
                    }
                    .frame(width: 220, alignment: .leading)

                    Group {
                        if entry.kind == "project" {
                            StackBadge(stack: entry.stack)
                        } else {
                            Badge(text: "folder", kind: .outline)
                        }
                    }
                    .frame(width: 140, alignment: .leading)

                    Text(entry.branch ?? entry.shortRemote ?? "—")
                        .font(STT.monoSm)
                        .foregroundStyle(STT.zinc400)
                        .lineLimit(1)
                        .frame(width: 180, alignment: .leading)

                    HStack(spacing: 6) {
                        StatusDot(status: entry.status)
                        Badge(text: entry.status, kind: entry.status == "running" ? .success : .outline)
                    }
                    .frame(width: 110, alignment: .leading)

                    Spacer()

                    HStack(spacing: 6) {
                        if entry.kind == "project" {
                            STTButton(title: "Open", symbol: "arrow.up.right", kind: .outline) {
                                openInTerminal = false
                                selected = entry
                            }
                            STTButton(title: "Pull", symbol: "arrow.down", kind: .ghost, enabled: busy == nil, loading: busy == "\(entry.id)-pull") {
                                startJob(.pull, entry)
                            }
                            STTButton(title: "Deploy", symbol: "bolt.fill", kind: .primary, enabled: busy == nil, loading: busy == "\(entry.id)-deploy") {
                                startJob(.deploy, entry)
                            }
                        } else {
                            STTButton(title: "Browse", symbol: "folder", kind: .ghost) {
                                path = entry.relativePath
                                Task { await load() }
                            }
                        }
                    }
                    .frame(width: 200, alignment: .leading)
                }
                .padding(.horizontal, 12)
                .frame(height: 42)
                .overlay(alignment: .bottom) { STT.border.frame(height: 1) }
            }
        }
        .background(STT.card)
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            let result = try await app.session.browseProjects(root: app.projectsRoot, path: path)
            parent = result.parent
            var list = result.entries
            let pm2 = (try? await app.session.fetchPM2()) ?? []
            let docker = (try? await app.session.fetchDocker()) ?? []
            for i in list.indices {
                list[i].applyRuntime(pm2: pm2, docker: docker)
            }
            entries = list
            error = nil
            if let selected, let updated = list.first(where: { $0.id == selected.id }) {
                self.selected = updated
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func startJob(_ kind: ProjectJob.Kind, _ entry: ProjectEntry) {
        if kind == .deploy, entry.needsPm2, entry.pm2Target == nil {
            selected = entry
            app.showToast("Open the project and assign a PM2 process first", isError: true)
            return
        }
        let command: String
        switch kind {
        case .pull:
            command = app.session.gitPullCommand(path: entry.path, githubToken: app.githubToken)
        case .push:
            command = app.session.gitPushCommand(path: entry.path, githubToken: app.githubToken)
        case .deploy:
            command = app.session.deployCommand(
                path: entry.path,
                stack: entry.stack,
                pm2Target: entry.pm2Target,
                githubToken: app.githubToken
            )
        case .create:
            return
        }
        startCommand(title: kind == .pull ? "git pull" : (kind == .push ? "git push" : entry.deployLabel), project: entry.name, projectPath: entry.path, kind: kind, command: command)
        busy = "\(entry.id)-\(kind.rawValue)"
    }

    private func deleteProject(_ entry: ProjectEntry) async {
        pendingDelete = nil
        busy = "\(entry.id)-delete"
        defer { busy = nil }
        do {
            try await app.session.deleteProject(path: entry.path, id: entry.id, projectsRoot: app.projectsRoot)
            if selected?.id == entry.id { selected = nil }
            app.log("delete project", project: entry.name)
            app.showToast("Deleted \(entry.name)")
            await load()
        } catch {
            app.log("delete project", status: .failure, project: entry.name)
            app.showToast(error.localizedDescription, isError: true)
        }
    }

    private func startCreate(_ plan: AddProjectPlan) {
        showAdd = false
        let command = app.session.cloneProjectCommand(
            parent: plan.parent,
            folder: plan.folder,
            url: plan.url,
            githubToken: plan.token,
            envContent: plan.envText,
            runtime: plan.runtime.rawValue,
            projectId: plan.projectId,
            pm2Name: plan.pm2Name,
            pm2Start: plan.pm2Start
        )
        let createdPath = "\(plan.parent)/\(plan.folder)"
        startCommand(title: "Add project", project: plan.folder, projectPath: createdPath, kind: .create, command: command)
        busy = "create-\(plan.folder)"
    }

    private func startCommand(title: String, project: String, projectPath: String? = nil, kind: ProjectJob.Kind, command: String) {
        job = ProjectJob(title: title, project: project, projectPath: projectPath, kind: kind)
        jobLogs.clear()
        jobLogs.start(session: app.session, command: command)
    }

    private func closeJob() {
        jobLogs.stop()
        busy = nil
        job = nil
    }
}


