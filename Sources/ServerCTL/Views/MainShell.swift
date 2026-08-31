import SwiftUI

struct MainShell: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        VStack(spacing: 0) {
            if app.sudoActive {
                RootTopSafetyBanner()
            }
            HStack(spacing: 0) {
                SidebarView()
                Group {
                    switch app.page {
                    case .dashboard: DashboardView()
                    case .files: FilesView()
                    case .projects: ProjectsView()
                    case .pm2: PM2View()
                    case .benchmark: BenchmarkView()
                    case .docker: DockerView()
                    case .mongo: MongoView()
                    case .nginx: NginxView()
                    case .redis: RedisView()
                    case .security: SecurityView()
                    case .deployments: DeploymentsView()
                    case .health: HealthView()
                    case .terminal: TerminalScreen()
                    case .settings: SettingsView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(STT.bg)
            }
        }
        .background(STT.bg)
    }
}

struct RootTopSafetyBanner: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "shield.checkered")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(STT.amber)
            Text("ROOT PRIVILEGES ACTIVE")
                .font(STT.monoXs)
                .fontWeight(.bold)
                .tracking(1)
                .foregroundStyle(STT.amber)
            Text("· Full system & root directory access enabled")
                .font(.system(size: 11))
                .foregroundStyle(STT.zinc400)
                .lineLimit(1)
            Spacer()
            HStack(spacing: 5) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(STT.amber)
                Text("sudo: root")
                    .font(STT.monoXs)
                    .foregroundStyle(STT.amber)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(STT.amber.opacity(0.12))
            .clipShape(Capsule())
            .overlay(Capsule().stroke(STT.amber.opacity(0.3), lineWidth: 1))
        }
        .padding(.horizontal, 14)
        .frame(height: 28)
        .background(Color(red: 24 / 255, green: 20 / 255, blue: 12 / 255))
        .overlay(alignment: .bottom) { STT.amber.opacity(0.25).frame(height: 1) }
    }
}

struct SidebarView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var dockerTasks: DockerTaskCenter

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 4).fill(app.sudoActive ? STT.amber : STT.cyan).frame(width: 22, height: 22)
                    Image(systemName: app.sudoActive ? "shield.fill" : "bolt.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color(red: 9 / 255, green: 9 / 255, blue: 11 / 255))
                }
                if !app.sidebarCollapsed {
                    Text("ServerCTL").font(.system(size: 13, weight: .semibold)).foregroundStyle(STT.zinc100)
                    if app.sudoActive {
                        HStack(spacing: 3) {
                            Image(systemName: "shield.fill").font(.system(size: 8))
                            Text("ROOT").font(STT.monoXs).fontWeight(.bold)
                        }
                        .foregroundStyle(STT.amber)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(STT.amber.opacity(0.12))
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(STT.amber.opacity(0.3), lineWidth: 1))
                    }
                }
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) { app.sidebarCollapsed.toggle() }
                } label: {
                    Image(systemName: app.sidebarCollapsed ? "sidebar.left" : "sidebar.right")
                        .font(.system(size: 12))
                        .foregroundStyle(STT.zinc600)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .frame(height: 44)
            .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

            ScrollView {
                VStack(spacing: 2) {
                    ForEach(navPages) { page in
                        navRow(page)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 12)
            }

            VStack(alignment: .leading, spacing: 8) {
                if !app.sidebarCollapsed {
                    Text(app.connectionLabel)
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc500)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                HStack(spacing: 8) {
                    Circle().fill(app.sudoActive ? STT.amber : STT.emerald).frame(width: 7, height: 7)
                    if !app.sidebarCollapsed {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(app.displayUser)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(STT.zinc200)
                                .lineLimit(1)
                            if app.sudoActive {
                                HStack(spacing: 3) {
                                    Image(systemName: "shield.checkered").font(.system(size: 8))
                                    Text("root (sudo)").font(STT.monoXs).fontWeight(.semibold)
                                }
                                .foregroundStyle(STT.amber)
                            }
                        }
                    }
                    Spacer()
                    Button {
                        app.disconnect()
                    } label: {
                        Image(systemName: "rectangle.portrait.and.arrow.right")
                            .font(.system(size: 12))
                            .foregroundStyle(STT.zinc600)
                    }
                    .buttonStyle(.plain)
                    .help("Disconnect")
                }
            }
            .padding(12)
            .overlay(alignment: .top) { STT.border.frame(height: 1) }
        }
        .frame(width: app.sidebarCollapsed ? 56 : 210)
        .background(STT.sidebar)
        .overlay(alignment: .trailing) { STT.border.frame(width: 1) }
    }

    private var navPages: [Page] {
        Page.allCases.filter { $0 != .mongo || app.mongoAvailable }
    }

    private func navRow(_ page: Page) -> some View {
        let active = app.page == page
        return Button {
            app.page = page
        } label: {
            HStack(spacing: 10) {
                Image(systemName: page.symbol)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 16)
                if !app.sidebarCollapsed {
                    Text(page.title).font(.system(size: 13, weight: .medium))
                }
                if page == .docker, dockerTasks.hasRunning {
                    Circle()
                        .fill(STT.amber)
                        .frame(width: 6, height: 6)
                        .shadow(color: STT.amber.opacity(0.85), radius: 3)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(active ? app.accent : STT.zinc500)
            .padding(.horizontal, 8)
            .frame(height: 32)
            .background(active ? STT.zinc800 : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(page.title)
    }
}
