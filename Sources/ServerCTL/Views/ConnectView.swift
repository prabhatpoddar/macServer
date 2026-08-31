import SwiftUI
import AppKit

struct ConnectView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.openWindow) private var openWindow
    @FocusState private var focused: Field?
    enum Field { case name, host, port, user, password, sudoPassword }

    var body: some View {
        ZStack {
            SceneBackdrop(dim: 0.42, vignette: true)
            VStack(spacing: 20) {
                header
                panel
            }
            .frame(width: 860)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            focused = .name
            if app.selectedServerID == nil, let first = app.savedServers.first {
                app.apply(server: first)
            }
        }
        .onSubmit {
            Task { await app.connect() }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(STT.cyan).frame(width: 34, height: 34)
                Image(systemName: "bolt.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color(red: 9 / 255, green: 9 / 255, blue: 11 / 255))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("ServerCTL")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.6), radius: 8, y: 1)
                Text("SSH into your servers")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.white.opacity(0.7))
                    .shadow(color: .black.opacity(0.6), radius: 8, y: 1)
            }
            Spacer()
            FileConnectionsMenu()
        }
    }

    private var panel: some View {
        HStack(spacing: 0) {
            savedColumn
                .frame(width: 300)
            Rectangle().fill(STT.border).frame(width: 1)
            formColumn
                .frame(maxWidth: .infinity)
        }
        .frame(height: 600)
        .background(STT.card.opacity(0.92))
        .background(.ultraThinMaterial)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(STT.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .shadow(color: Color.black.opacity(0.45), radius: 30, y: 12)
    }

    private var savedColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Saved servers")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(STT.zinc300)
                Spacer()
                Button {
                    app.clearForm()
                    focused = .name
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus").font(.system(size: 9, weight: .bold))
                        Text("New")
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(STT.cyan)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .frame(height: 44)
            .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

            if app.savedServers.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "server.rack")
                        .font(.system(size: 22))
                        .foregroundStyle(STT.zinc700)
                    Text("No saved logins yet")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(STT.zinc400)
                    Text("Connect once and the server will appear here.")
                        .font(.system(size: 11))
                        .foregroundStyle(STT.zinc600)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(20)
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(app.savedServers) { server in
                            savedRow(server)
                        }
                    }
                    .padding(12)
                }
            }
        }
        .background(STT.zinc900.opacity(0.45))
    }

    private var formColumn: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("SSH connect").font(.system(size: 15, weight: .semibold)).foregroundStyle(STT.zinc100)
                Text("ssh -p PORT user@host")
                    .font(STT.monoXs)
                    .foregroundStyle(STT.zinc500)
            }

            STTField(label: "Server name", text: $app.serverName, placeholder: "RnD / Production")
                .focused($focused, equals: .name)
            HStack(spacing: 10) {
                STTField(label: "Host", text: $app.host, placeholder: "010-p")
                    .focused($focused, equals: .host)
                STTField(label: "Port", text: $app.port, placeholder: "49779")
                    .frame(width: 110)
                    .focused($focused, equals: .port)
            }
            STTField(label: "Username", text: $app.username, placeholder: "prabhat_stt")
                .focused($focused, equals: .user)
            STTField(label: "Password", text: $app.password, placeholder: "leave blank for SSH key", secure: true)
                .focused($focused, equals: .password)

            Toggle(isOn: $app.useSudo) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Become sudo user").font(.system(size: 12, weight: .medium)).foregroundStyle(STT.zinc200)
                    Text("Run dashboard, files, and terminal as root")
                        .font(.system(size: 11))
                        .foregroundStyle(STT.zinc500)
                }
            }
            .toggleStyle(.checkbox)

            if app.useSudo {
                STTField(
                    label: "Sudo password",
                    text: $app.sudoPassword,
                    placeholder: "blank = SSH password / NOPASSWD",
                    secure: true
                )
                .focused($focused, equals: .sudoPassword)
            }

            Toggle(isOn: $app.rememberPassword) {
                Text("Save passwords in Keychain").font(.system(size: 11)).foregroundStyle(STT.zinc400)
            }
            .toggleStyle(.checkbox)

            Spacer(minLength: 0)

            if !app.connectError.isEmpty {
                ErrorBanner(text: app.connectError)
            }

            Button {
                Task { await app.connect() }
            } label: {
                HStack(spacing: 8) {
                    if app.connecting {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "lock.fill").font(.system(size: 12, weight: .semibold))
                    }
                    Text(app.connecting ? "Connecting…" : "Connect")
                        .font(.system(size: 13, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .foregroundStyle(Color(red: 9 / 255, green: 9 / 255, blue: 11 / 255))
                .background(STT.cyan)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
            .disabled(app.connecting)
            .opacity(app.connecting ? 0.7 : 1)
        }
        .padding(24)
    }

    private func savedRow(_ server: SavedServer) -> some View {
        let selected = app.selectedServerID == server.id
        return HStack(spacing: 10) {
            Image(systemName: server.useSudo ? "bolt.shield.fill" : "server.rack")
                .font(.system(size: 12))
                .foregroundStyle(selected ? STT.cyan : STT.zinc500)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(server.displayName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(STT.zinc100)
                    .lineLimit(1)
                Text(server.subtitle)
                    .font(STT.monoXs)
                    .foregroundStyle(STT.zinc500)
                    .lineLimit(1)
                Text(Formatters.relative(server.lastConnected))
                    .font(STT.monoXs)
                    .foregroundStyle(STT.zinc600)
            }
            Spacer(minLength: 0)
            if server.hasPassword {
                Image(systemName: "key.fill").font(.system(size: 8)).foregroundStyle(STT.zinc600)
            }
            Button {
                openWindow(value: server.id)
            } label: {
                Image(systemName: "square.on.square")
                    .font(.system(size: 13))
                    .foregroundStyle(STT.zinc400)
            }
            .buttonStyle(.plain)
            .help("Open in New Window (Multiwindow)")
            Button {
                Task { await app.connect(to: server) }
            } label: {
                Image(systemName: "arrow.right.circle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(STT.cyan)
            }
            .buttonStyle(.plain)
            .help("Connect")
            .disabled(app.connecting)
            Button {
                app.removeServer(server)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(STT.zinc600)
            }
            .buttonStyle(.plain)
            .help("Remove")
        }
        .padding(.horizontal, 10)
        .frame(height: 58)
        .background(selected ? STT.zinc800 : Color.clear)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(selected ? STT.cyan.opacity(0.55) : Color.clear, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
        .onTapGesture { app.apply(server: server) }
        .contextMenu {
            Button("Fill details") { app.apply(server: server) }
            Button("Connect") { Task { await app.connect(to: server) } }
            Button("Connect in New Window") { openWindow(value: server.id) }
            Divider()
            Button("Remove", role: .destructive) { app.removeServer(server) }
        }
    }
}
