import SwiftUI

struct ServerSetupView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var terminalJobs: TerminalJobCenter

    @State private var selectedCategory: SetupCategory = .all
    @State private var searchText: String = ""
    @State private var customPackageName: String = ""
    @State private var installingCustomPackage: Bool = false
    @State private var showConfirmFullStack: Bool = false
    @State private var expandedCommandId: String? = nil
    @State private var showFullStackScriptModal: Bool = false

    private var filteredItems: [ServerSetupItem] {
        let items = app.serverSetupItems.isEmpty ? app.defaultServerSetupItems() : app.serverSetupItems
        return items.filter { item in
            let matchesCategory = (selectedCategory == .all || item.category == selectedCategory)
            let matchesSearch = searchText.isEmpty ||
                item.name.localizedCaseInsensitiveContains(searchText) ||
                item.summary.localizedCaseInsensitiveContains(searchText) ||
                item.installCommand.localizedCaseInsensitiveContains(searchText)
            return matchesCategory && matchesSearch
        }
    }

    private var installedCount: Int {
        let items = app.serverSetupItems.isEmpty ? app.defaultServerSetupItems() : app.serverSetupItems
        return items.filter { $0.isInstalled }.count
    }

    private var totalCount: Int {
        let items = app.serverSetupItems.isEmpty ? app.defaultServerSetupItems() : app.serverSetupItems
        return items.count
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            headerBar

            ScrollView {
                VStack(spacing: 16) {
                    // System Environment Overview Tiles
                    overviewTiles

                    // 1-Click Full Web Stack Setup Banner
                    fullStackBanner

                    // Category Filter Pills & Search
                    filterAndSearchBar

                    // Tool Cards
                    if filteredItems.isEmpty {
                        emptyFilterState
                    } else {
                        LazyVStack(spacing: 12) {
                            ForEach(filteredItems) { item in
                                toolCard(item)
                            }
                        }
                    }

                    // Custom Package Installer
                    customPackageCard
                }
                .padding(20)
                .frame(maxWidth: 900, alignment: .leading)
            }
        }
        .task {
            if app.serverSetupItems.isEmpty && app.isConnected {
                await app.fetchServerSetupStatus()
            }
        }
        .confirmationDialog(
            "Install Recommended Web Stack?",
            isPresented: $showConfirmFullStack,
            titleVisibility: .visible
        ) {
            Button("Run Full Stack Setup", role: .none) {
                runFullStackSetup()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will execute an automated setup sequence over SSH: updating APT, upgrading packages, installing Git, Curl, Build Tools, UFW Firewall (with SSH allowed), Nginx, Node.js LTS via NVM, PM2, and Docker Engine with Compose.")
        }
        .sheet(isPresented: $showFullStackScriptModal) {
            fullStackScriptSheet
        }
    }

    // MARK: - Header Bar
    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Image(systemName: "wrench.and.screwdriver.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(app.accent)
                    Text("Server Setup & Package Center")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(STT.zinc100)
                }
                Text("One-click installation and configuration for runtime environments, web servers, toolchains, and packages")
                    .font(STT.monoXs)
                    .foregroundStyle(STT.zinc500)
            }
            Spacer()

            HStack(spacing: 10) {
                if let lastScan = app.lastSetupScanDate {
                    Text("Last scanned: \(lastScan.formatted(date: .omitted, time: .standard))")
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc500)
                }

                STTButton(
                    title: app.loadingServerSetup ? "Scanning…" : "Scan Status",
                    symbol: "arrow.clockwise",
                    kind: .outline,
                    loading: app.loadingServerSetup
                ) {
                    Task { await app.fetchServerSetupStatus() }
                }

                STTButton(
                    title: "1-Click Full Stack",
                    symbol: "bolt.fill",
                    kind: .primary
                ) {
                    showConfirmFullStack = true
                }
            }
        }
        .padding(16)
        .background(STT.card)
        .overlay(alignment: .bottom) { STT.border.frame(height: 1) }
    }

    // MARK: - Overview Tiles
    private var overviewTiles: some View {
        HStack(spacing: 12) {
            // Overall Readiness
            overviewTile(
                title: "TOOLS INSTALLED",
                value: "\(installedCount) / \(totalCount)",
                subtitle: "\(Int((Double(installedCount) / Double(max(1, totalCount))) * 100))% configured",
                icon: "checkmark.seal.fill",
                color: installedCount > (totalCount / 2) ? STT.emerald : STT.cyan
            )

            // Nginx Status
            let nginxItem = app.serverSetupItems.first(where: { $0.id == "nginx" })
            let nginxActive = nginxItem?.serviceStatus?.lowercased().contains("active") == true
            overviewTile(
                title: "WEB & PROXY",
                value: nginxItem?.isInstalled == true ? "Nginx Ready" : "Not Installed",
                subtitle: nginxActive ? "systemd: active" : (nginxItem?.isInstalled == true ? "systemd: stopped" : "Click to install"),
                icon: "globe.europe.africa.fill",
                color: nginxActive ? STT.emerald : (nginxItem?.isInstalled == true ? STT.amber : STT.zinc500)
            )

            // Node / NVM Status
            let nodeItem = app.serverSetupItems.first(where: { $0.id == "node_nvm" })
            overviewTile(
                title: "NODE.JS RUNTIME",
                value: nodeItem?.isInstalled == true ? "Node & NVM" : "Not Installed",
                subtitle: nodeItem?.isInstalled == true ? (nodeItem?.versionString.components(separatedBy: " · ").first ?? "Installed") : "Via NVM manager",
                icon: "hexagon.fill",
                color: nodeItem?.isInstalled == true ? STT.emerald : STT.zinc500
            )

            // Docker Status
            let dockerItem = app.serverSetupItems.first(where: { $0.id == "docker" })
            let dockerActive = dockerItem?.serviceStatus?.lowercased().contains("active") == true
            overviewTile(
                title: "CONTAINERS",
                value: dockerItem?.isInstalled == true ? "Docker Engine" : "Not Installed",
                subtitle: dockerActive ? "daemon: running" : (dockerItem?.isInstalled == true ? "daemon: stopped" : "Docker & Compose"),
                icon: "shippingbox.fill",
                color: dockerActive ? STT.emerald : (dockerItem?.isInstalled == true ? STT.amber : STT.zinc500)
            )
        }
    }

    private func overviewTile(title: String, value: String, subtitle: String, icon: String, color: Color) -> some View {
        STTCard(padding: 12) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(color.opacity(0.12))
                        .frame(width: 36, height: 36)
                    Image(systemName: icon)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(color)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc500)
                    Text(value)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(STT.zinc100)
                    Text(subtitle)
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc400)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        }
    }

    // MARK: - 1-Click Full Web Stack Setup Banner
    private var fullStackBanner: some View {
        STTCard(padding: 16) {
            HStack(alignment: .top, spacing: 16) {
                ZStack {
                    Circle()
                        .fill(STT.cyan.opacity(0.15))
                        .frame(width: 44, height: 44)
                    Image(systemName: "sparkles")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(STT.cyan)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text("Recommended Web Stack (1-Click Automated Setup)")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(STT.zinc100)
                        Badge(text: "RECOMMENDED", kind: .info)
                    }

                    Text("Instantly provision a complete production environment: Updates APT packages, sets up UFW Firewall (whitelisting SSH to prevent lockout), installs Git, essential build compilers, Nginx reverse proxy, Node.js LTS via NVM, PM2 process manager, and Docker Engine with Compose plugin.")
                        .font(.system(size: 12))
                        .foregroundStyle(STT.zinc400)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineSpacing(2)

                    HStack(spacing: 10) {
                        STTButton(
                            title: "Setup Full Web Stack",
                            symbol: "bolt.fill",
                            kind: .primary
                        ) {
                            showConfirmFullStack = true
                        }

                        STTButton(
                            title: "Inspect Setup Script",
                            symbol: "doc.text.magnifyingglass",
                            kind: .outline
                        ) {
                            showFullStackScriptModal = true
                        }
                    }
                    .padding(.top, 6)
                }
            }
        }
    }

    // MARK: - Filters & Search
    private var filterAndSearchBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                ForEach(SetupCategory.allCases) { cat in
                    let isSelected = selectedCategory == cat
                    let count = countForCategory(cat)

                    Button {
                        selectedCategory = cat
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: cat.symbol)
                                .font(.system(size: 11))
                            Text(cat.rawValue)
                                .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                            if count > 0 {
                                Text("\(count)")
                                    .font(STT.monoXs)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(isSelected ? STT.cyan.opacity(0.3) : STT.zinc800)
                                    .clipShape(Capsule())
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .foregroundStyle(isSelected ? STT.zinc100 : STT.zinc400)
                        .background(isSelected ? STT.zinc800 : Color.clear)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(isSelected ? STT.cyan.opacity(0.4) : STT.border, lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }

            // Search Bar
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(STT.zinc500)
                TextField("Filter setup packages by name, description or command…", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(STT.monoSm)
                    .foregroundStyle(STT.zinc100)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(STT.zinc500)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(STT.zinc900)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.border, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
    }

    private func countForCategory(_ cat: SetupCategory) -> Int {
        let items = app.serverSetupItems.isEmpty ? app.defaultServerSetupItems() : app.serverSetupItems
        if cat == .all {
            return items.filter { $0.isInstalled }.count
        }
        return items.filter { $0.category == cat && $0.isInstalled }.count
    }

    // MARK: - Tool Card
    private func toolCard(_ item: ServerSetupItem) -> some View {
        STTCard(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                // Top line: Icon, Name, Category, Badges, Action Button
                HStack(alignment: .center, spacing: 12) {
                    // Category-colored Icon Box
                    ZStack {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(categoryColor(item.category).opacity(0.12))
                            .frame(width: 38, height: 38)
                        Image(systemName: item.icon)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(categoryColor(item.category))
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Text(item.name)
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(STT.zinc100)

                            if item.isInstalled {
                                Badge(text: "INSTALLED", kind: .success)
                            } else {
                                Badge(text: "NOT INSTALLED", kind: .muted)
                            }

                            if let svc = item.serviceStatus {
                                if svc.lowercased().contains("active") {
                                    Badge(text: "SERVICE ACTIVE", kind: .info)
                                } else {
                                    Badge(text: "SERVICE \(svc.uppercased())", kind: .warning)
                                }
                            }
                        }

                        Text(item.summary)
                            .font(.system(size: 11))
                            .foregroundStyle(STT.zinc400)
                            .lineLimit(2)
                    }

                    Spacer()

                    // Action buttons
                    HStack(spacing: 8) {
                        if item.id == "apt_upgrade" {
                            STTButton(
                                title: "apt update",
                                symbol: "arrow.triangle.2.circlepath",
                                kind: .outline
                            ) {
                                executeSetupCommand(title: "APT Update", command: "SUDO=\"\"; if [ \"$(id -u)\" -ne 0 ]; then SUDO=\"sudo \"; fi; $SUDO apt-get update")
                            }

                            STTButton(
                                title: "apt upgrade",
                                symbol: "arrow.up.circle.fill",
                                kind: .primary
                            ) {
                                executeSetupCommand(title: "APT Upgrade", command: "SUDO=\"\"; if [ \"$(id -u)\" -ne 0 ]; then SUDO=\"sudo \"; fi; $SUDO DEBIAN_FRONTEND=noninteractive apt-get upgrade -y")
                            }
                        } else {
                            if !item.isInstalled {
                                STTButton(
                                    title: "Install \(item.name)",
                                    symbol: "arrow.down.circle.fill",
                                    kind: .primary
                                ) {
                                    executeSetupCommand(title: "Install \(item.name)", command: item.installCommand)
                                }
                            } else {
                                STTButton(
                                    title: "Reinstall / Upgrade",
                                    symbol: "arrow.clockwise",
                                    kind: .outline
                                ) {
                                    executeSetupCommand(title: "Update \(item.name)", command: item.updateCommand ?? item.installCommand)
                                }

                                if item.id == "nginx" {
                                    STTButton(
                                        title: "Manage Nginx",
                                        symbol: "arrow.right.circle",
                                        kind: .ghost
                                    ) {
                                        app.page = .nginx
                                    }
                                } else if item.id == "docker" {
                                    STTButton(
                                        title: "Manage Docker",
                                        symbol: "arrow.right.circle",
                                        kind: .ghost
                                    ) {
                                        app.page = .docker
                                    }
                                } else if item.id == "pm2" {
                                    STTButton(
                                        title: "Manage PM2",
                                        symbol: "arrow.right.circle",
                                        kind: .ghost
                                    ) {
                                        app.page = .pm2
                                    }
                                }
                            }
                        }
                    }
                }

                // Middle: Detected version details if available
                if item.isInstalled && !item.versionString.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(STT.emerald)
                        Text("Detected:")
                            .font(STT.monoXs)
                            .foregroundStyle(STT.zinc500)
                        Text(item.versionString)
                            .font(STT.monoSm)
                            .foregroundStyle(STT.emerald)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color(red: 6 / 255, green: 78 / 255, blue: 59 / 255).opacity(0.2))
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                }

                // Bottom: Expandable command preview
                let isExpanded = expandedCommandId == item.id
                VStack(alignment: .leading, spacing: 6) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            expandedCommandId = isExpanded ? nil : item.id
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                                .font(.system(size: 10, weight: .bold))
                            Text(isExpanded ? "Hide Execution Command" : "View Command")
                                .font(STT.monoXs)
                        }
                        .foregroundStyle(STT.zinc500)
                    }
                    .buttonStyle(.plain)

                    if isExpanded {
                        HStack(alignment: .top, spacing: 8) {
                            Text(item.installCommand)
                                .font(STT.monoXs)
                                .foregroundStyle(STT.zinc300)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            Button {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(item.installCommand, forType: .string)
                                app.showToast("Command copied to clipboard")
                            } label: {
                                Image(systemName: "doc.on.doc")
                                    .font(.system(size: 11))
                                    .foregroundStyle(STT.zinc400)
                            }
                            .buttonStyle(.plain)
                            .help("Copy command")
                        }
                        .padding(10)
                        .background(STT.zinc950)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.border, lineWidth: 1))
                    }
                }
            }
        }
    }

    private func categoryColor(_ cat: SetupCategory) -> Color {
        switch cat {
        case .all: return STT.cyan
        case .maintenance: return STT.amber
        case .devtools: return STT.cyan
        case .web: return STT.sky
        case .runtimes: return STT.emerald
        case .databases: return STT.violet
        }
    }

    // MARK: - Custom Package Installer Card
    private var customPackageCard: some View {
        STTCard(padding: 16) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "shippingbox.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(STT.cyan)
                    Text("Install Custom APT Package")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(STT.zinc100)
                }

                Text("Install any standard Linux binary or library from Ubuntu/Debian official repositories directly over SSH.")
                    .font(.system(size: 11))
                    .foregroundStyle(STT.zinc400)

                HStack(spacing: 10) {
                    STTField(
                        label: "",
                        text: $customPackageName,
                        placeholder: "e.g. fail2ban, ffmpeg, zsh, mariadb-server, postgresql, net-tools…"
                    )

                    STTButton(
                        title: installingCustomPackage ? "Installing…" : "Install Package",
                        symbol: "arrow.down.to.line.compact",
                        kind: .primary,
                        enabled: !customPackageName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                        loading: installingCustomPackage
                    ) {
                        installCustomPackage()
                    }
                }

                // Quick Suggestions Chips
                HStack(spacing: 6) {
                    Text("Common:")
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc500)
                    quickChip("fail2ban")
                    quickChip("ffmpeg")
                    quickChip("zsh")
                    quickChip("mariadb-server")
                    quickChip("postgresql")
                    quickChip("certbot")
                }
                .padding(.top, 4)
            }
        }
    }

    private func quickChip(_ pkg: String) -> some View {
        Button {
            customPackageName = pkg
        } label: {
            Text(pkg)
                .font(STT.monoXs)
                .foregroundStyle(STT.cyan)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(STT.zinc800)
                .clipShape(RoundedRectangle(cornerRadius: 4))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Empty State
    private var emptyFilterState: some View {
        VStack(spacing: 12) {
            Image(systemName: "tray")
                .font(.system(size: 32))
                .foregroundStyle(STT.zinc600)
            Text("No packages match the current filter")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(STT.zinc400)
            Button("Reset Filters") {
                selectedCategory = .all
                searchText = ""
            }
            .buttonStyle(.plain)
            .foregroundStyle(STT.cyan)
            .font(STT.monoSm)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }

    // MARK: - Actions
    private func executeSetupCommand(title: String, command: String) {
        _ = terminalJobs.start(
            session: app.session,
            title: title,
            project: "Server Setup",
            projectPath: nil,
            pm2Target: nil,
            kind: "setup",
            command: command
        )
    }

    private func runFullStackSetup() {
        let cmd = app.fullWebStackSetupCommand()
        executeSetupCommand(title: "Full Web Stack Setup", command: cmd)
    }

    private func installCustomPackage() {
        let pkg = customPackageName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pkg.isEmpty else { return }
        let cmd = "SUDO=\"\"; if [ \"$(id -u)\" -ne 0 ]; then SUDO=\"sudo \"; fi; $SUDO apt-get update && $SUDO DEBIAN_FRONTEND=noninteractive apt-get install -y \(pkg)"
        customPackageName = ""
        executeSetupCommand(title: "Install Package: \(pkg)", command: cmd)
    }

    // MARK: - Full Stack Script Modal
    private var fullStackScriptSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Automated Web Stack Script")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(STT.zinc100)
                    Text("The exact shell commands executed during 1-Click Full Stack setup")
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc500)
                }
                Spacer()
                Button {
                    showFullStackScriptModal = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(STT.zinc400)
                }
                .buttonStyle(.plain)
            }

            ScrollView {
                Text(app.fullWebStackSetupCommand())
                    .font(STT.monoSm)
                    .foregroundStyle(STT.zinc300)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(STT.zinc950)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.border, lineWidth: 1))
                    .textSelection(.enabled)
            }

            HStack {
                STTButton(
                    title: "Copy Script",
                    symbol: "doc.on.doc",
                    kind: .outline
                ) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(app.fullWebStackSetupCommand(), forType: .string)
                    app.showToast("Full setup script copied to clipboard")
                }

                Spacer()

                STTButton(
                    title: "Close",
                    kind: .normal
                ) {
                    showFullStackScriptModal = false
                }

                STTButton(
                    title: "Run This Setup",
                    symbol: "bolt.fill",
                    kind: .primary
                ) {
                    showFullStackScriptModal = false
                    runFullStackSetup()
                }
            }
        }
        .padding(20)
        .frame(width: 720, height: 500)
        .background(STT.bg)
    }
}
