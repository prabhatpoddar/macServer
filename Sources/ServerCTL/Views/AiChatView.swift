import SwiftUI
import AppKit

struct AiChatView: View {
    @EnvironmentObject var app: AppState
    @ObservedObject var chat: AiChatController

    @State private var showExecConfirm = false
    @State private var showUsageSheet = false
    @State private var showHistorySidebar = true
    @State private var viewingLogTitle: String?
    @State private var viewingLogPath: String?
    @State private var viewingLogContent: String = ""
    @State private var loadingLogContent = false
    @FocusState private var inputFocused: Bool

    private var store: AiUserStore { chat.currentStore(app: app) }
    private var conversation: AiConversation { chat.currentConversation(app: app) }
    private var isExec: Bool { chat.executionMode == .executable }
    private var username: String { chat.activeUsername(app: app) }

    var body: some View {
        HStack(spacing: 0) {
            if showHistorySidebar {
                AiConversationSidebar(
                    store: store,
                    onSelect: { id in
                        chat.switchConversation(id: id, app: app)
                    },
                    onNewChat: {
                        chat.startNewConversation(app: app)
                    },
                    onDelete: { id in
                        chat.deleteConversation(id: id, app: app)
                    }
                )
            }

            VStack(spacing: 0) {
                headerBar
                contextBar
                statsBar
                messageList
                composerFooter
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(STT.bg)
        .task {
            chat.refreshSavedKeyFlags()
            chat.prepareStore(app: app)
            if app.isConnected {
                await chat.loadHistoryFromServer(app: app)
                if chat.lastHealthFetch == nil || Date().timeIntervalSince(chat.lastHealthFetch!) > 10 {
                    await chat.refreshSnapshot(app: app, silent: true)
                }
            }
            if chat.hasActiveApiKey() {
                inputFocused = true
            }
        }
        .alert("Enable Executable Mode?", isPresented: $showExecConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Enable Executable", role: .destructive) {
                chat.executionMode = .executable
                app.showToast("Executable mode enabled — AI can run server commands")
            }
        } message: {
            let target = app.isConnected ? app.serverTitle : "the connected server"
            let priv = app.sudoActive ? " as root (sudo)" : " as user \"\(username)\""
            Text("In Executable mode, the AI has FULL ACCESS and can execute ANY shell commands on \(target)\(priv) via SSH. Switch to Executable mode?")
        }
        .sheet(isPresented: $showUsageSheet) {
            AiUsageAndLogsSheet(
                chat: chat,
                onViewLog: { title, path in
                    showUsageSheet = false
                    openLogViewer(title: title, path: path)
                }
            )
            .environmentObject(app)
        }
        .sheet(isPresented: Binding(
            get: { viewingLogPath != nil },
            set: { if !$0 { viewingLogPath = nil; viewingLogTitle = nil } }
        )) {
            AiServerLogViewerSheet(
                title: viewingLogTitle ?? "AI Chat Log",
                path: viewingLogPath ?? "",
                content: viewingLogContent,
                loading: loadingLogContent,
                onRefresh: {
                    if let p = viewingLogPath, let t = viewingLogTitle {
                        openLogViewer(title: t, path: p)
                    }
                },
                onClose: { viewingLogPath = nil; viewingLogTitle = nil }
            )
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 12) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) { showHistorySidebar.toggle() }
            } label: {
                Image(systemName: showHistorySidebar ? "sidebar.left" : "sidebar.right")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(STT.zinc400)
                    .frame(width: 28, height: 28)
                    .background(STT.zinc900)
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(STT.zinc800, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 5))
            }
            .buttonStyle(.plain)
            .help(showHistorySidebar ? "Hide chat history sidebar" : "Show chat history sidebar")

            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(isExec ? STT.amber.opacity(0.18) : STT.cyan.opacity(0.16))
                    .frame(width: 30, height: 30)
                Image(systemName: isExec ? "terminal.fill" : "sparkles")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isExec ? STT.amber : STT.cyan)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text("Server AI")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(STT.zinc100)

                    Button(action: toggleMode) {
                        HStack(spacing: 4) {
                            Image(systemName: isExec ? "bolt.fill" : "lock.fill")
                                .font(.system(size: 8, weight: .bold))
                            Text(chat.executionMode.badgeText)
                                .font(STT.monoXs)
                                .fontWeight(.bold)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .foregroundStyle(isExec ? STT.amber : STT.emerald)
                        .background((isExec ? STT.amber : STT.emerald).opacity(0.14))
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke((isExec ? STT.amber : STT.emerald).opacity(0.35), lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                    }
                    .buttonStyle(.plain)
                    .help("Switch between Read-Only and Executable (full access) mode")
                }

                Text("\(chat.activeProvider.fullLabel) · \(chat.activeModel())\(app.isConnected ? " · \(username)" : "")")
                    .font(STT.monoXs)
                    .foregroundStyle(STT.zinc500)
                    .lineLimit(1)
            }

            Spacer()

            HStack(spacing: 6) {
                STTButton(title: "Logs & Cost", symbol: "doc.text", kind: .outline) {
                    showUsageSheet = true
                    Task { await chat.discoverServerUserLogs(app: app) }
                }

                STTButton(title: "", symbol: "arrow.clockwise", kind: .outline, loading: chat.isRefreshingContext) {
                    Task { await chat.refreshSnapshot(app: app) }
                }
                .help("Refresh live server snapshot")

                STTButton(title: "", symbol: "gearshape", kind: .outline) {
                    app.settingsTab = .gemini
                    app.page = .settings
                }
                .help("AI Provider, Model & API Key Settings")

                STTButton(title: "New Chat", symbol: "plus", kind: .normal) {
                    chat.startNewConversation(app: app)
                }

                FileConnectionsMenu()
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(STT.sidebar)
        .overlay(alignment: .bottom) { STT.border.frame(height: 1) }
    }

    // MARK: - Context & Mode Bar

    private var contextBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Circle()
                    .fill(app.isConnected ? STT.emerald : STT.zinc600)
                    .frame(width: 6, height: 6)
                Text(contextLabel)
                    .font(STT.monoXs)
                    .foregroundStyle(STT.zinc300)
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(STT.zinc900)
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.border, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 4))

            if app.sudoActive && isExec {
                HStack(spacing: 4) {
                    Image(systemName: "shield.checkered")
                        .font(.system(size: 9, weight: .bold))
                    Text("FULL ROOT ACCESS")
                        .font(STT.monoXs)
                        .fontWeight(.bold)
                }
                .foregroundStyle(STT.amber)
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(STT.amber.opacity(0.12))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.amber.opacity(0.3), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 4))
            }

            Spacer()

            Button(action: toggleMode) {
                HStack(spacing: 5) {
                    Image(systemName: isExec ? "terminal" : "lock")
                        .font(.system(size: 10, weight: .semibold))
                    Text(isExec ? "Executable (Full Access)" : "Read-Only")
                        .font(STT.monoXs)
                        .fontWeight(.semibold)
                }
                .foregroundStyle(isExec ? STT.amber : STT.zinc300)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(isExec ? STT.amber.opacity(0.14) : STT.zinc800)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(isExec ? STT.amber.opacity(0.4) : STT.zinc700, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(Color(red: 15 / 255, green: 15 / 255, blue: 18 / 255))
        .overlay(alignment: .bottom) { STT.border.frame(height: 1) }
    }

    private var contextLabel: String {
        guard app.isConnected else { return "No server connected · Local Q&A" }
        var parts = [app.serverTitle]
        if let h = chat.latestHealth {
            parts.append(String(format: "%.0f%% CPU", h.cpu))
            parts.append(String(format: "%.0f%% RAM", h.ram))
            parts.append(String(format: "%.0f%% Disk", h.disk))
        }
        return "Context: " + parts.joined(separator: " · ")
    }

    // MARK: - Stats Bar

    private var statsBar: some View {
        let ctxTok = chat.estimateContextTokens(app: app)
        let conv = conversation
        let st = store

        return Button {
            showUsageSheet = true
            Task { await chat.discoverServerUserLogs(app: app) }
        } label: {
            HStack(spacing: 8) {
                statPill("Ctx: ~\(AiChatService.formatCompactTokens(ctxTok)) tok", color: STT.zinc400)
                statPill("Conv Cost: \(AiChatService.formatCostUsd(conv.totalCostUsd)) · \(conv.turnCount) chat\(conv.turnCount == 1 ? "" : "s") · \(AiChatService.formatCompactTokens(conv.totalTokens)) tok", color: STT.cyan)
                statPill("All Convs: \(AiChatService.formatCostUsd(st.totals.totalCostUsd))", color: STT.violet)
                Spacer()
                logSyncPill(st.syncStatus)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 6)
            .background(Color(red: 12 / 255, green: 12 / 255, blue: 15 / 255))
            .overlay(alignment: .bottom) { STT.border.frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Click to inspect token usage, conversation history, and server user logs")
    }

    private func statPill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(STT.monoXs)
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(STT.zinc900)
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(STT.zinc800, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 3))
    }

    @ViewBuilder
    private func logSyncPill(_ status: AiLogSyncStatus) -> some View {
        let (label, color): (String, Color) = {
            if !app.isConnected { return ("Log: local", STT.zinc500) }
            switch status {
            case .local: return ("Log: local", STT.zinc500)
            case .pending: return ("Log: \(username)", STT.zinc400)
            case .syncing: return ("Log: syncing (\(username))…", STT.amber)
            case .synced: return ("Log: \(username) (synced)", STT.emerald)
            case .error: return ("Log: sync error", STT.red)
            }
        }()
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 5, height: 5)
            Text(label).font(STT.monoXs).foregroundStyle(color)
        }
    }

    // MARK: - Messages

    private var messageList: some View {
        let msgs = conversation.messages
        return ScrollViewReader { proxy in
            ScrollView {
                if msgs.isEmpty && !chat.isSending {
                    welcomeView
                        .frame(maxWidth: .infinity)
                        .padding(.top, 56)
                        .padding(.horizontal, 24)
                } else {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(Array(msgs.enumerated()), id: \.element.id) { idx, msg in
                            AiMessageRow(
                                msg: msg,
                                username: username,
                                isLast: idx == msgs.count - 1 && !chat.isSending,
                                onFollowUp: { fq in
                                    Task { await chat.sendMessage(fq, app: app) }
                                }
                            )
                            .id(msg.id)
                        }
                        if chat.isSending {
                            typingRow
                                .id("typing-indicator")
                        }
                    }
                    .padding(20)
                }
            }
            .onChange(of: msgs.count) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    if chat.isSending {
                        proxy.scrollTo("typing-indicator", anchor: .bottom)
                    } else if let last = msgs.last {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }
            .onChange(of: chat.isSending) { _, sending in
                if sending {
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo("typing-indicator", anchor: .bottom)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var welcomeView: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill((isExec ? STT.amber : STT.cyan).opacity(0.14))
                    .frame(width: 52, height: 52)
                Image(systemName: isExec ? "terminal.fill" : "sparkles")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(isExec ? STT.amber : STT.cyan)
            }

            Text("Ask or Manage Your Server")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(STT.zinc100)

            Text(isExec
                 ? "Currently in Executable mode — AI has full access to run shell commands directly on this server via SSH\(app.sudoActive ? " with sudo/root privileges" : ""). History & cost logs sync per user to ~/.serverctl/ai-chat-logs/\(username)/."
                 : "Currently in Read-Only mode — zero server command execution. Click the mode pill above to enable Executable mode for full SSH access.")
                .font(.system(size: 12))
                .foregroundStyle(STT.zinc400)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 520)

            if !isExec {
                STTButton(title: "Enable Executable Mode (Full Access)", symbol: "bolt.fill", kind: .outline) {
                    showExecConfirm = true
                }
            }

            if !chat.hasActiveApiKey() {
                VStack(spacing: 10) {
                    Text("No API key configured for \(chat.activeProvider.fullLabel). Add your Gemini, ChatGPT, or Claude API key in Settings to start chatting.")
                        .font(.system(size: 12))
                        .foregroundStyle(STT.zinc200)
                        .multilineTextAlignment(.center)
                    STTButton(title: "Configure API Key in Settings", symbol: "key.fill", kind: .primary) {
                        app.settingsTab = .gemini
                        app.page = .settings
                    }
                }
                .padding(16)
                .frame(maxWidth: 460)
                .background(STT.card)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(STT.amber.opacity(0.4), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .padding(.top, 6)
            }
        }
    }

    private var typingRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(chat.activeProvider.shortLabel)\(isExec ? " · Working & running commands..." : " · Thinking...")")
                .font(STT.monoXs)
                .foregroundStyle(STT.zinc500)
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text(isExec ? "Inspecting server state & executing commands..." : "Analyzing snapshot...")
                    .font(.system(size: 12))
                    .foregroundStyle(STT.zinc400)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(STT.card)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(STT.border, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    // MARK: - Composer

    private var composerFooter: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(quickChips, id: \.label) { chip in
                        Button {
                            Task { await chat.sendMessage(chip.prompt, app: app) }
                        } label: {
                            Text(chip.label)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(STT.zinc300)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(STT.zinc900)
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(STT.zinc700, lineWidth: 1))
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(chat.isSending)
                    }
                }
            }

            HStack(alignment: .bottom, spacing: 8) {
                TextField(
                    isExec
                        ? "Ask AI or tell it what command/task to execute on this server..."
                        : "Ask a read-only question about this server...",
                    text: $chat.draftText,
                    axis: .vertical
                )
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(STT.zinc100)
                .lineLimit(1...5)
                .focused($inputFocused)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(STT.zinc900)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(inputFocused ? (isExec ? STT.amber : STT.cyan) : STT.zinc700, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .onSubmit {
                    submitDraft()
                }

                Button(action: submitDraft) {
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(red: 9 / 255, green: 9 / 255, blue: 11 / 255))
                        .frame(width: 36, height: 36)
                        .background(isExec ? STT.amber : STT.cyan)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .disabled(chat.isSending || chat.draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .opacity(chat.isSending || chat.draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1)
                .keyboardShortcut(.return, modifiers: [.command])
                .help("Send message (Enter or ⌘Enter)")
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(STT.sidebar)
        .overlay(alignment: .top) { STT.border.frame(height: 1) }
    }

    private var quickChips: [(label: String, prompt: String)] {
        guard app.isConnected else {
            return [
                ("How can you help?", "What server tasks can you handle once I connect to a server?"),
                ("Diagnose 502 error", "How do I diagnose a 502 Bad Gateway between Nginx and a Node.js PM2 app?")
            ]
        }
        var chips: [(String, String)] = []
        if let badPm2 = app.cachedPM2Processes.first(where: { $0.status.lowercased() != "online" || $0.restarts >= 3 }) {
            chips.append(("Why is \(badPm2.name) \(badPm2.status)?", "Investigate why PM2 app \"\(badPm2.name)\" has status=\(badPm2.status) and \(badPm2.restarts) restarts."))
        }
        if let badDocker = app.cachedDockerContainers.first(where: {
            let st = $0.status.lowercased()
            return st != "running" && !st.hasPrefix("up")
        }) {
            chips.append(("Check \(badDocker.name)", "Investigate why Docker container \"\(badDocker.name)\" is in state \"\(badDocker.status)\"."))
        }
        if let h = chat.latestHealth, h.ram >= 75 {
            chips.append((String(format: "RAM at %.0f%%", h.ram), String(format: "RAM is at %.1f%%. Check which processes are using the most memory.", h.ram)))
        }
        chips.append(("Server health", "Summarize this server health, CPU, RAM, disk, and any current warnings."))
        chips.append(("Running apps", "Which PM2 processes or Docker containers are running and using resources right now?"))
        chips.append(("Ports & Nginx", "What Nginx sites and listening ports are configured on this server?"))
        chips.append(("Check bottlenecks", "Are there any warnings, high restarts, or resource bottlenecks?"))
        return Array(chips.prefix(5))
    }

    // MARK: - Actions

    private func toggleMode() {
        if isExec {
            chat.executionMode = .readOnly
            app.showToast("Switched to Read-Only mode (no commands)")
        } else {
            showExecConfirm = true
        }
    }

    private func submitDraft() {
        let text = chat.draftText
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !chat.isSending else { return }
        Task { await chat.sendMessage(text, app: app) }
    }

    private func openLogViewer(title: String, path: String) {
        viewingLogTitle = title
        viewingLogPath = path
        viewingLogContent = ""
        loadingLogContent = true
        Task {
            let text = await chat.readServerLogFile(path: path, app: app)
            loadingLogContent = false
            viewingLogContent = text
        }
    }
}

// MARK: - Message Row

private struct AiMessageRow: View {
    let msg: AiChatMessage
    let username: String
    let isLast: Bool
    let onFollowUp: (String) -> Void

    var body: some View {
        if msg.role == "user" {
            HStack {
                Spacer(minLength: 80)
                VStack(alignment: .trailing, spacing: 4) {
                    Text("You (\(username))")
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc500)
                    Text(msg.content)
                        .font(.system(size: 13))
                        .foregroundStyle(STT.zinc100)
                        .textSelection(.enabled)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(STT.cyan.opacity(0.18))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(STT.cyan.opacity(0.35), lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
        } else if msg.isError == true {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(msg.providerLabel ?? "AI Error")
                        .font(STT.monoXs)
                        .foregroundStyle(STT.red)
                    HStack(alignment: .top, spacing: 8) {
                        Text(msg.content)
                            .font(.system(size: 12))
                            .foregroundStyle(STT.red)
                            .textSelection(.enabled)
                        Spacer(minLength: 0)
                        STTCopyButton(text: msg.content)
                    }
                    .padding(12)
                    .background(Color(red: 69 / 255, green: 10 / 255, blue: 10 / 255))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(red: 153 / 255, green: 27 / 255, blue: 27 / 255), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                Spacer(minLength: 60)
            }
        } else {
            let modeTag = msg.mode == AiExecutionMode.executable.rawValue ? " · Executable" : " · Read-Only"
            let modelTag = (msg.model?.isEmpty == false) ? " · \(msg.model!)" : ""

            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(msg.providerLabel ?? "Assistant")\(modelTag)\(modeTag)")
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc500)

                    VStack(alignment: .leading, spacing: 8) {
                        if let cmds = msg.executedCommands, !cmds.isEmpty {
                            AiExecutedCommandsGroup(records: cmds)
                        }

                        AiMarkdownContent(text: msg.content)
                    }
                    .padding(12)
                    .background(STT.card)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(STT.border, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 8))

                    if let u = msg.usage {
                        HStack(spacing: 8) {
                            HStack(spacing: 4) {
                                Image(systemName: "dollarsign.circle.fill")
                                    .font(.system(size: 9))
                                Text("Chat: \(AiChatService.formatCostUsd(u.approxCostUsd))")
                                    .font(STT.monoXs)
                                    .fontWeight(.semibold)
                            }
                            .foregroundStyle(STT.cyan)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(STT.cyan.opacity(0.10))
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.cyan.opacity(0.28), lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 4))

                            Text("\(u.inputTokens) in · \(u.outputTokens) out · \(u.totalTokens) tok\(u.estimated ? " est." : "")")
                                .font(STT.monoXs)
                                .foregroundStyle(STT.zinc500)
                            Spacer()
                            STTCopyButton(text: msg.content, label: "Copy")
                        }
                    }

                    if isLast, let fqs = msg.followUps, !fqs.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(fqs, id: \.self) { fq in
                                Button {
                                    onFollowUp(fq)
                                } label: {
                                    Text(fq)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(STT.cyanDim)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5)
                                        .background(STT.cyan.opacity(0.08))
                                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.cyan.opacity(0.3), lineWidth: 1))
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.top, 2)
                    }
                }
                Spacer(minLength: 60)
            }
        }
    }
}

// MARK: - Compact Collapsible Executed Commands Group

private struct AiExecutedCommandsGroup: View {
    let records: [AiExecutedCommandRecord]
    @State private var groupExpanded = false

    private var okCount: Int { records.filter(\.success).count }
    private var failCount: Int { records.count - okCount }
    private var totalDurationMs: Int64 { records.reduce(0) { $0 + $1.durationMs } }

    private var durationLabel: String {
        if totalDurationMs >= 1000 {
            return String(format: "%.1fs", Double(totalDurationMs) / 1000.0)
        }
        return "\(totalDurationMs)ms"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) { groupExpanded.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: groupExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(STT.zinc500)
                    Image(systemName: "terminal")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(failCount > 0 ? STT.amber : STT.emerald)
                    Text("Ran \(records.count) command\(records.count == 1 ? "" : "s")")
                        .font(STT.monoXs)
                        .fontWeight(.semibold)
                        .foregroundStyle(STT.zinc300)
                    if okCount > 0 {
                        Text("\(okCount) ok")
                            .font(STT.monoXs)
                            .foregroundStyle(STT.emerald)
                    }
                    if failCount > 0 {
                        Text("· \(failCount) failed")
                            .font(STT.monoXs)
                            .foregroundStyle(STT.red)
                    }
                    if totalDurationMs > 0 {
                        Text("· \(durationLabel)")
                            .font(STT.monoXs)
                            .foregroundStyle(STT.zinc500)
                    }
                    Spacer(minLength: 8)
                    Text(groupExpanded ? "Hide" : "Show")
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc500)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(STT.zinc950)
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(STT.zinc800, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 5))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if groupExpanded {
                VStack(spacing: 4) {
                    ForEach(records) { cmd in
                        AiExecutedCommandCard(record: cmd)
                    }
                }
                .padding(.leading, 10)
            }
        }
    }
}

// MARK: - Executed Command Card

private struct AiExecutedCommandCard: View {
    let record: AiExecutedCommandRecord
    @State private var expanded = false

    private var combinedOutput: String {
        [record.stdout, record.stderr, record.error]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) { expanded.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: expanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(STT.zinc500)
                        Text("$ \(record.command)")
                            .font(STT.monoXs)
                            .foregroundStyle(STT.zinc200)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 4)
                        Text("exit \(record.exitCode)\(record.durationMs > 0 ? " · \(record.durationMs)ms" : "")")
                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .foregroundStyle(record.success ? STT.emerald : STT.red)
                            .background((record.success ? STT.emerald : STT.red).opacity(0.14))
                            .clipShape(RoundedRectangle(cornerRadius: 3))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if !combinedOutput.isEmpty {
                    STTCopyButton(text: combinedOutput, label: "Copy")
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(STT.zinc950)

            if expanded && !combinedOutput.isEmpty {
                ScrollView([.vertical, .horizontal]) {
                    Text(combinedOutput)
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc300)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                }
                .frame(maxHeight: 180)
                .background(Color.black.opacity(0.45))
                .overlay(alignment: .top) { STT.border.frame(height: 1) }
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(record.success ? STT.zinc800 : STT.red.opacity(0.4), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 5))
    }
}

// MARK: - Markdown Content Renderer

private struct AiMarkdownContent: View {
    let text: String

    private enum Segment: Identifiable {
        case text(String, id: Int)
        case code(lang: String, code: String, id: Int)

        var id: Int {
            switch self {
            case .text(_, let id): return id
            case .code(_, _, let id): return id
            }
        }
    }

    private var segments: [Segment] {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        let pattern = "```([a-zA-Z0-9_-]*)\\n([\\s\\S]*?)```"
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return [.text(normalized, id: 0)]
        }
        let ns = normalized as NSString
        let matches = regex.matches(in: normalized, range: NSRange(location: 0, length: ns.length))
        var result: [Segment] = []
        var cursor = 0
        var idCounter = 0

        for m in matches {
            if m.range.location > cursor {
                let before = ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !before.isEmpty {
                    result.append(.text(before, id: idCounter))
                    idCounter += 1
                }
            }
            let lang = m.range(at: 1).location != NSNotFound ? ns.substring(with: m.range(at: 1)) : ""
            let code = ns.substring(with: m.range(at: 2)).replacingOccurrences(of: "\n$", with: "", options: .regularExpression)
            result.append(.code(lang: lang.isEmpty ? "text" : lang, code: code, id: idCounter))
            idCounter += 1
            cursor = m.range.location + m.range.length
        }

        if cursor < ns.length {
            let tail = ns.substring(from: cursor).trimmingCharacters(in: .whitespacesAndNewlines)
            if !tail.isEmpty {
                result.append(.text(tail, id: idCounter))
            }
        }
        return result.isEmpty ? [.text(normalized, id: 0)] : result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(segments) { seg in
                switch seg {
                case .text(let chunk, _):
                    if let attr = try? AttributedString(markdown: chunk, options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
                        Text(attr)
                            .font(.system(size: 13))
                            .foregroundStyle(STT.zinc200)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text(chunk)
                            .font(.system(size: 13))
                            .foregroundStyle(STT.zinc200)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                case .code(let lang, let code, _):
                    VStack(alignment: .leading, spacing: 0) {
                        HStack {
                            Text(lang)
                                .font(STT.monoXs)
                                .foregroundStyle(STT.zinc400)
                            Spacer()
                            STTCopyButton(text: code, label: "Copy")
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(STT.zinc800.opacity(0.6))
                        ScrollView(.horizontal, showsIndicators: false) {
                            Text(code)
                                .font(STT.monoSm)
                                .foregroundStyle(STT.cyanDim)
                                .textSelection(.enabled)
                                .padding(10)
                        }
                        .background(Color.black.opacity(0.5))
                    }
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.zinc700, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }
            }
        }
    }
}

// MARK: - Usage, Cost & Server User Logs Sheet

private struct AiUsageAndLogsSheet: View {
    @EnvironmentObject var app: AppState
    @ObservedObject var chat: AiChatController
    @Environment(\.dismiss) private var dismiss
    let onViewLog: (String, String) -> Void

    var body: some View {
        let store = chat.currentStore(app: app)
        let conv = chat.currentConversation(app: app)
        let pricing = AiChatService.pricing(for: chat.activeProvider, model: chat.activeModel())
        let ctxTok = chat.estimateContextTokens(app: app)
        let paths = chat.userLogPaths(username: store.username)

        VStack(spacing: 0) {
            HStack {
                Text("AI Tokens, Cost & User Logs")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(STT.zinc100)
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(STT.zinc400)
                        .frame(width: 26, height: 26)
                        .background(STT.zinc800)
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)
            }
            .padding(16)
            .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        usageCard(
                            title: "NEXT TURN CONTEXT",
                            value: "~\(ctxTok) tok",
                            sub: String(format: "In $%.2f / Out $%.2f per 1M", pricing.inputPer1M, pricing.outputPer1M),
                            color: STT.zinc100
                        )
                        usageCard(
                            title: "CURRENT CONV COST",
                            value: AiChatService.formatCostUsd(conv.totalCostUsd),
                            sub: "\(conv.totalInputTokens) in · \(conv.totalOutputTokens) out",
                            color: STT.cyan
                        )
                        usageCard(
                            title: "USER TOTAL (\(store.username))",
                            value: AiChatService.formatCostUsd(store.totals.totalCostUsd),
                            sub: "\(store.totals.totalChats) chats · \(store.totals.totalTokens) tok",
                            color: STT.violet
                        )
                        usageCard(
                            title: "ACTIVE MODE",
                            value: chat.executionMode.label,
                            sub: chat.activeModel(),
                            color: chat.executionMode == .executable ? STT.amber : STT.emerald
                        )
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("SERVER LOG STORAGE")
                            .font(STT.monoXs)
                            .foregroundStyle(STT.zinc400)
                        Text(app.isConnected ? "Saved on server at \(paths.displayLogPath)" : "Not connected to a server (stored locally)")
                            .font(STT.monoSm)
                            .foregroundStyle(app.isConnected ? STT.emerald : STT.zinc500)
                        if app.isConnected {
                            HStack(spacing: 8) {
                                STTButton(title: "View chat.log", symbol: "doc.text", kind: .outline) {
                                    onViewLog("AI Chat Log (\(store.username))", paths.logPath)
                                }
                                STTButton(title: "Reload Server History", symbol: "arrow.clockwise", kind: .outline) {
                                    Task { await chat.loadHistoryFromServer(app: app, force: true) }
                                }
                                STTButton(title: "New Chat", symbol: "plus", kind: .primary) {
                                    dismiss()
                                    chat.startNewConversation(app: app)
                                }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("CONVERSATIONS (\(store.username))")
                            .font(STT.monoXs)
                            .foregroundStyle(STT.zinc400)
                        ForEach(Array(store.conversations.reversed())) { c in
                            let active = c.id == store.activeConversationId
                            HStack(spacing: 8) {
                                Button {
                                    chat.switchConversation(id: c.id, app: app)
                                    dismiss()
                                } label: {
                                    HStack(spacing: 10) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("\(c.title)\(active ? " · Active" : "")")
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundStyle(active ? STT.cyan : STT.zinc200)
                                                .lineLimit(1)
                                            Text("\(c.turnCount) chat\(c.turnCount == 1 ? "" : "s") · \(c.totalTokens) tok · \(AiChatService.formatCostUsd(c.totalCostUsd))")
                                                .font(STT.monoXs)
                                                .foregroundStyle(STT.zinc500)
                                        }
                                        Spacer()
                                        Text(AiChatService.formatCostUsd(c.totalCostUsd))
                                            .font(STT.monoSmBold)
                                            .foregroundStyle(active ? STT.cyan : STT.emerald)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 3)
                                            .background((active ? STT.cyan : STT.emerald).opacity(0.12))
                                            .clipShape(RoundedRectangle(cornerRadius: 4))
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                Button {
                                    chat.deleteConversation(id: c.id, app: app)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 11))
                                        .foregroundStyle(STT.zinc500)
                                        .frame(width: 24, height: 24)
                                }
                                .buttonStyle(.plain)
                                .help("Delete conversation")
                            }
                            .padding(10)
                            .background(active ? STT.cyan.opacity(0.08) : STT.zinc900)
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(active ? STT.cyan.opacity(0.4) : STT.zinc800, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("USER-WISE LOGS ON SERVER")
                                .font(STT.monoXs)
                                .foregroundStyle(STT.zinc400)
                            Spacer()
                            if chat.loadingUserLogs {
                                ProgressView().controlSize(.mini)
                            }
                        }
                        if !app.isConnected {
                            Text("Connect to a server to scan user-wise logs.")
                                .font(.system(size: 11))
                                .foregroundStyle(STT.zinc500)
                        } else if chat.discoveredUserLogs.isEmpty && !chat.loadingUserLogs {
                            Text("No saved chat logs found on this server yet.")
                                .font(.system(size: 11))
                                .foregroundStyle(STT.zinc500)
                        } else {
                            ForEach(chat.discoveredUserLogs) { entry in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text("User: \(entry.username)")
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundStyle(STT.zinc200)
                                            Badge(text: AiChatService.formatCostUsd(entry.totalCostUsd), kind: .success)
                                        }
                                        Text("\(entry.totalChats) chats · \(entry.totalTokens) tok · \(entry.lines) lines (\(Formatters.bytes(entry.bytes)))")
                                            .font(STT.monoXs)
                                            .foregroundStyle(STT.zinc500)
                                        Text(entry.logFilePath)
                                            .font(STT.monoXs)
                                            .foregroundStyle(STT.zinc600)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                    Spacer()
                                    STTButton(title: "View Log", symbol: "doc.text", kind: .outline) {
                                        onViewLog("AI Chat Log (\(entry.username))", entry.logFilePath)
                                    }
                                }
                                .padding(10)
                                .background(STT.zinc900)
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.zinc800, lineWidth: 1))
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                            }
                        }
                    }
                }
                .padding(16)
            }
        }
        .frame(width: 640, height: 560)
        .background(STT.card)
    }

    private func usageCard(title: String, value: String, sub: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(STT.monoXs)
                .foregroundStyle(STT.zinc500)
            Text(value)
                .font(.system(size: 17, weight: .semibold, design: .monospaced))
                .foregroundStyle(color)
            Text(sub)
                .font(STT.monoXs)
                .foregroundStyle(STT.zinc400)
                .lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(STT.zinc900)
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.zinc800, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

// MARK: - Server Log File Viewer Sheet

private struct AiServerLogViewerSheet: View {
    let title: String
    let path: String
    let content: String
    let loading: Bool
    let onRefresh: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(STT.zinc100)
                    Text(path)
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc500)
                }
                Spacer()
                STTButton(title: "Refresh", symbol: "arrow.clockwise", kind: .outline, loading: loading) {
                    onRefresh()
                }
                STTCopyButton(text: content, label: "Copy")
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(STT.zinc400)
                        .frame(width: 26, height: 26)
                        .background(STT.zinc800)
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)
            }
            .padding(14)
            .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

            if loading {
                ProgressView("Loading chat.log...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    Text(content)
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc300)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                }
                .background(Color.black.opacity(0.6))
            }
        }
        .frame(width: 780, height: 540)
        .background(STT.card)
    }
}

// MARK: - Conversation History Sidebar

private struct AiConversationSidebar: View {
    let store: AiUserStore
    let onSelect: (String) -> Void
    let onNewChat: () -> Void
    let onDelete: (String) -> Void

    @State private var hoveredId: String?

    private var sortedConversations: [AiConversation] {
        store.conversations.sorted { $0.updatedAt > $1.updatedAt }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text("HISTORY")
                    .font(STT.monoXs)
                    .tracking(0.8)
                    .foregroundStyle(STT.zinc400)
                Text("(\(store.conversations.count))")
                    .font(STT.monoXs)
                    .foregroundStyle(STT.zinc600)
                Spacer()
                Button(action: onNewChat) {
                    HStack(spacing: 3) {
                        Image(systemName: "plus")
                            .font(.system(size: 9, weight: .bold))
                        Text("New")
                            .font(STT.monoXs)
                            .fontWeight(.semibold)
                    }
                    .foregroundStyle(STT.cyan)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(STT.cyan.opacity(0.12))
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.cyan.opacity(0.3), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                .buttonStyle(.plain)
                .help("Start a new conversation")
            }
            .padding(.horizontal, 12)
            .frame(height: 54)
            .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

            ScrollView {
                LazyVStack(spacing: 5) {
                    ForEach(sortedConversations) { conv in
                        let isActive = conv.id == store.activeConversationId
                        let isHovered = hoveredId == conv.id
                        HStack(spacing: 4) {
                            Button {
                                onSelect(conv.id)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(alignment: .top, spacing: 6) {
                                        Text(conv.title.isEmpty ? "New Chat" : conv.title)
                                            .font(.system(size: 12, weight: isActive ? .semibold : .medium))
                                            .foregroundStyle(isActive ? STT.zinc100 : STT.zinc300)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                        Spacer(minLength: 2)
                                        Text(AiChatService.formatCostUsd(conv.totalCostUsd))
                                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                                            .foregroundStyle(conv.totalCostUsd > 0 ? (isActive ? STT.cyan : STT.emerald) : STT.zinc600)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1.5)
                                            .background((conv.totalCostUsd > 0 ? (isActive ? STT.cyan : STT.emerald) : STT.zinc700).opacity(0.14))
                                            .clipShape(RoundedRectangle(cornerRadius: 3))
                                    }

                                    HStack(spacing: 5) {
                                        Text("\(conv.turnCount) chat\(conv.turnCount == 1 ? "" : "s")")
                                            .font(.system(size: 9, design: .monospaced))
                                            .foregroundStyle(STT.zinc500)
                                        Text("·")
                                            .font(.system(size: 9))
                                            .foregroundStyle(STT.zinc700)
                                        Text("\(AiChatService.formatCompactTokens(conv.totalTokens)) tok")
                                            .font(.system(size: 9, design: .monospaced))
                                            .foregroundStyle(STT.zinc500)
                                        Spacer(minLength: 2)
                                        Text(Self.shortDate(conv.updatedAt))
                                            .font(.system(size: 9, design: .monospaced))
                                            .foregroundStyle(STT.zinc600)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if isHovered && (store.conversations.count > 1 || !conv.messages.isEmpty) {
                                Button {
                                    onDelete(conv.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 10))
                                        .foregroundStyle(STT.red.opacity(0.85))
                                        .frame(width: 20, height: 20)
                                }
                                .buttonStyle(.plain)
                                .help("Delete conversation")
                            }
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 8)
                        .background(isActive ? STT.cyan.opacity(0.10) : (isHovered ? STT.zinc900 : Color.clear))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(isActive ? STT.cyan.opacity(0.42) : (isHovered ? STT.zinc800 : Color.clear), lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .onHover { hovering in
                            hoveredId = hovering ? conv.id : (hoveredId == conv.id ? nil : hoveredId)
                        }
                    }
                }
                .padding(8)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("TOTAL CHARGES")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .tracking(0.6)
                        .foregroundStyle(STT.zinc500)
                    Spacer()
                    Text(AiChatService.formatCostUsd(store.totals.totalCostUsd))
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(STT.violet)
                }
                Text("\(store.totals.totalChats) chat\(store.totals.totalChats == 1 ? "" : "s") · \(AiChatService.formatCompactTokens(store.totals.totalTokens)) tok · user: \(store.username)")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(STT.zinc500)
                    .lineLimit(1)
            }
            .padding(10)
            .background(Color(red: 15 / 255, green: 15 / 255, blue: 19 / 255))
            .overlay(alignment: .top) { STT.border.frame(height: 1) }
        }
        .frame(width: 248)
        .background(Color(red: 11 / 255, green: 11 / 255, blue: 14 / 255))
        .overlay(alignment: .trailing) { STT.border.frame(width: 1) }
    }

    private static let timeFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let dayFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MMM d"
        return f
    }()

    private static func shortDate(_ tsMs: Int64) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(tsMs) / 1000.0)
        if Calendar.current.isDateInToday(date) {
            return timeFmt.string(from: date)
        }
        return dayFmt.string(from: date)
    }
}

// MARK: - Settings Card (Gemini, ChatGPT, Claude + Read-Only / Executable)

struct AiChatbotSettingsCard: View {
    @EnvironmentObject var app: AppState
    @ObservedObject var chat: AiChatController
    @Binding var geminiKeyInput: String
    @Binding var geminiKeyStatus: (valid: Bool, message: String)?
    @Binding var testingGeminiKey: Bool

    @State private var keyInput = ""
    @State private var selectedModelOption = ""
    @State private var customModelId = ""
    @State private var revealKey = false
    @State private var testingKey = false
    @State private var testStatus: (valid: Bool, message: String)?

    private var provider: AiChatProvider { chat.activeProvider }
    private var hasKey: Bool { chat.hasApiKey(for: provider) }

    var body: some View {
        STTCard {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("AI CHATBOT & MODELS")
                            .font(STT.monoXs)
                            .tracking(1)
                            .foregroundStyle(STT.zinc400)
                        Text("Choose Gemini, ChatGPT, or Claude and add your API key. Supports Read-Only Q&A or Executable mode (full SSH command access) with per-user server chat logs and token/cost tracking.")
                            .font(.system(size: 11))
                            .foregroundStyle(STT.zinc500)
                    }
                    Spacer()
                    Badge(text: hasKey ? "\(provider.shortLabel) Ready" : "Key Required", kind: hasKey ? .success : .warning)
                }

                // Execution Mode
                VStack(alignment: .leading, spacing: 6) {
                    Text("Default Execution Mode")
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc400)
                    HStack(spacing: 8) {
                        modeCard(.readOnly, tag: "Safe", subtitle: "Zero command execution", color: STT.emerald)
                        modeCard(.executable, tag: "Full Access", subtitle: "Run any SSH cmd on server", color: STT.amber)
                    }
                }

                // Provider Picker
                VStack(alignment: .leading, spacing: 6) {
                    Text("AI Provider")
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc400)
                    HStack(spacing: 8) {
                        ForEach(AiChatProvider.allCases) { p in
                            providerCard(p)
                        }
                    }
                }

                // Model Selector
                VStack(alignment: .leading, spacing: 6) {
                    Text("Model")
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc400)
                    Picker("", selection: $selectedModelOption) {
                        ForEach(provider.presetModels, id: \.id) { item in
                            Text(item.label).tag(item.id)
                        }
                        Text("Custom model ID...").tag("__custom__")
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(maxWidth: 360, alignment: .leading)
                    .onChange(of: selectedModelOption) { _, newVal in
                        if newVal != "__custom__" && !newVal.isEmpty {
                            chat.setModel(newVal, for: provider)
                        }
                    }

                    if selectedModelOption == "__custom__" {
                        TextField("e.g. \(provider.defaultModel)", text: $customModelId)
                            .textFieldStyle(.plain)
                            .font(STT.monoSm)
                            .padding(.horizontal, 10)
                            .frame(height: 32)
                            .background(STT.zinc900)
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.zinc800, lineWidth: 1))
                            .frame(maxWidth: 360)
                    }
                }

                // API Key Input
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(provider.keyLabel)
                            .font(STT.monoXs)
                            .foregroundStyle(STT.zinc400)
                        Spacer()
                        Text(hasKey ? "Saved: \(chat.maskedApiKey(for: provider))" : "Not saved")
                            .font(STT.monoXs)
                            .foregroundStyle(hasKey ? STT.emerald : STT.zinc500)
                    }

                    HStack(spacing: 6) {
                        Group {
                            if revealKey {
                                TextField(hasKey ? "Saved — enter new key to replace" : provider.keyPlaceholder, text: $keyInput)
                            } else {
                                SecureField(hasKey ? "Saved — enter new key to replace" : provider.keyPlaceholder, text: $keyInput)
                            }
                        }
                        .textFieldStyle(.plain)
                        .font(STT.monoSm)
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .background(STT.zinc900)
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.zinc800, lineWidth: 1))

                        Button {
                            revealKey.toggle()
                        } label: {
                            Image(systemName: revealKey ? "eye.slash" : "eye")
                                .font(.system(size: 12))
                                .foregroundStyle(STT.zinc400)
                                .frame(width: 32, height: 32)
                                .background(STT.zinc900)
                                .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.zinc800, lineWidth: 1))
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                        .buttonStyle(.plain)
                        .help(revealKey ? "Hide API key" : "Show API key")
                    }
                }

                // Action Buttons
                HStack(spacing: 8) {
                    STTButton(title: "Save AI Settings", symbol: "checkmark", kind: .primary) {
                        saveSettings()
                    }
                    STTButton(title: testingKey ? "Testing…" : "Test Key", symbol: "sparkles", kind: .outline, loading: testingKey) {
                        testCurrentKey()
                    }
                    if hasKey {
                        STTButton(title: "Clear Key", symbol: "trash", kind: .ghost) {
                            chat.clearApiKey(for: provider, app: app)
                            keyInput = ""
                            testStatus = nil
                            if provider == .gemini { geminiKeyInput = ""; geminiKeyStatus = nil }
                            app.showToast("Removed \(provider.fullLabel) API key")
                        }
                    }
                    Spacer()
                    STTButton(title: "Open Chatbot", symbol: "bubble.left.and.text.bubble.right", kind: .normal) {
                        app.page = .aiChat
                    }
                }

                if let status = testStatus {
                    HStack(spacing: 6) {
                        Image(systemName: status.valid ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(status.valid ? STT.emerald : STT.red)
                        Text(status.message)
                            .font(STT.monoSm)
                            .foregroundStyle(status.valid ? STT.emerald : STT.red)
                            .textSelection(.enabled)
                        if !status.valid {
                            STTCopyButton(text: status.message)
                        }
                    }
                }

                // Keychain / Info Banner
                HStack(spacing: 8) {
                    Image(systemName: "info.circle")
                        .foregroundStyle(STT.cyan)
                    Text("Keys are stored securely in macOS Keychain. The Gemini key is also shared with Deployment Fix, Nginx Wizard, Terminal Assistant, Security Audit, and Health Insights.")
                        .font(.system(size: 11))
                        .foregroundStyle(STT.zinc400)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(STT.cyan.opacity(0.08))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.cyan.opacity(0.2), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 4))
            }
        }
        .onAppear {
            chat.refreshSavedKeyFlags()
            syncModelSelection(for: provider)
        }
    }

    private func modeCard(_ mode: AiExecutionMode, tag: String, subtitle: String, color: Color) -> some View {
        let active = chat.executionMode == mode
        return Button {
            chat.executionMode = mode
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(mode.label)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(active ? color : STT.zinc200)
                    Spacer()
                    Text(tag)
                        .font(STT.monoXs)
                        .foregroundStyle(active ? color : STT.zinc500)
                }
                Text(subtitle)
                    .font(.system(size: 10))
                    .foregroundStyle(STT.zinc500)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(active ? color.opacity(0.10) : STT.zinc900)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(active ? color.opacity(0.55) : STT.zinc800, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
    }

    private func providerCard(_ p: AiChatProvider) -> some View {
        let active = provider == p
        let saved = chat.hasApiKey(for: p)
        return Button {
            chat.activeProvider = p
            keyInput = ""
            testStatus = nil
            syncModelSelection(for: p)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(p.shortLabel)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(active ? STT.cyan : STT.zinc200)
                    Spacer()
                    Text(saved ? "Key Saved" : "No Key")
                        .font(STT.monoXs)
                        .foregroundStyle(saved ? STT.emerald : STT.zinc500)
                }
                Text(p.subtitleLabel)
                    .font(.system(size: 10))
                    .foregroundStyle(STT.zinc500)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(active ? STT.cyan.opacity(0.10) : STT.zinc900)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(active ? STT.cyan.opacity(0.55) : STT.zinc800, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
    }

    private func syncModelSelection(for p: AiChatProvider) {
        let current = chat.activeModel(for: p)
        if p.presetModels.contains(where: { $0.id == current }) {
            selectedModelOption = current
            customModelId = ""
        } else {
            selectedModelOption = "__custom__"
            customModelId = current
        }
    }

    private func saveSettings() {
        let modelToSave: String
        if selectedModelOption == "__custom__" {
            let trimmed = customModelId.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                app.showToast("Enter a custom model ID or choose a preset model", isError: true)
                return
            }
            modelToSave = trimmed
        } else {
            modelToSave = selectedModelOption.isEmpty ? provider.defaultModel : selectedModelOption
        }

        let trimmedKey = keyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedKey.isEmpty && !hasKey {
            app.showToast("Enter your \(provider.keyLabel) first", isError: true)
            return
        }

        chat.setModel(modelToSave, for: provider)
        if !trimmedKey.isEmpty {
            chat.saveApiKey(trimmedKey, for: provider, app: app)
            if provider == .gemini {
                geminiKeyInput = trimmedKey
                geminiKeyStatus = nil
            }
            keyInput = ""
        }
        testStatus = nil
        app.showToast("\(provider.shortLabel) (\(modelToSave)) settings saved")
    }

    private func testCurrentKey() {
        let candidate = keyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let effective = candidate.isEmpty ? chat.apiKey(for: provider) : candidate
        guard !effective.isEmpty else {
            app.showToast("Enter or save an API key for \(provider.fullLabel) first", isError: true)
            return
        }
        testingKey = true
        testStatus = nil
        let targetProvider = provider
        Task {
            do {
                let msg = try await AiChatService.shared.testApiKey(provider: targetProvider, candidateKey: effective)
                await MainActor.run {
                    testingKey = false
                    testStatus = (true, msg)
                }
            } catch {
                await MainActor.run {
                    testingKey = false
                    testStatus = (false, error.localizedDescription)
                }
            }
        }
    }
}
