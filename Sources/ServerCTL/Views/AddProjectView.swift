import SwiftUI

struct AddProjectPlan: Equatable {
    var parent: String
    var folder: String
    var url: String
    var token: String
    var envText: String
    var runtime: Runtime
    var projectId: String
    var pm2Name: String
    var pm2Start: String

    enum Runtime: String { case docker, pm2 }
}

struct AddProjectWizard: View {
    @EnvironmentObject var app: AppState
    var destRoot: String
    var projectsRoot: String
    var onClose: () -> Void
    var onCreate: (AddProjectPlan) -> Void

    private enum Step: Int, CaseIterable, Identifiable {
        case git, token, env, runtime
        var id: Int { rawValue }
        var title: String {
            switch self {
            case .git: return "Git URL"
            case .token: return "Token"
            case .env: return "Environment"
            case .runtime: return "Runtime"
            }
        }
    }

    @State private var step: Step = .git
    @State private var gitURL = ""
    @State private var folder = ""
    @State private var token = ""
    @State private var selectedTokenId = ""
    @State private var useCustomToken = false
    @State private var envText = ""
    @State private var runtime: AddProjectPlan.Runtime = .pm2
    @State private var pm2Name = ""
    @State private var pm2Start = ""

    var body: some View {
        VStack(spacing: 0) {
            WizardStepper(steps: Step.allCases.map(\.title), current: step.rawValue)
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
                .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

            Group {
                switch step {
                case .git: gitStep
                case .token: tokenStep
                case .env: envStep
                case .runtime: runtimeStep
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            HStack {
                Button(step == .git ? "Cancel" : "Back") {
                    if step == .git { onClose() }
                    else if let prev = Step(rawValue: step.rawValue - 1) { step = prev }
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(STT.zinc400)
                Spacer()
                STTButton(
                    title: step == .runtime ? "Create project" : "Continue",
                    kind: .primary,
                    enabled: canContinue
                ) {
                    advance()
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .overlay(alignment: .top) { STT.border.frame(height: 1) }
        }
        .onAppear {
            if let def = app.defaultGitToken {
                selectedTokenId = def.id
                token = def.token
            } else if !app.githubToken.isEmpty {
                token = app.githubToken
            }
        }
    }

    private var gitStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            STTField(
                label: "Git repository URL",
                text: $gitURL,
                placeholder: "https://github.com/org/repo.git",
                hint: "HTTPS clone URL · lands in \(destRoot)"
            )
            STTField(
                label: "Folder name (optional)",
                text: $folder,
                placeholder: "auto from repo"
            )
        }
    }

    private var tokenStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !app.gitTokens.isEmpty && !useCustomToken {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Select saved token")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(STT.zinc400)

                    Picker("", selection: $selectedTokenId) {
                        ForEach(app.gitTokens) { tok in
                            Text("\(tok.name) (\(tok.masked))\(tok.isDefault ? " [Default]" : "")")
                                .tag(tok.id)
                        }
                    }
                    .labelsHidden()
                    .onChange(of: selectedTokenId) { _, newId in
                        if let found = app.gitTokens.first(where: { $0.id == newId }) {
                            token = found.token
                        }
                    }

                    HStack {
                        Badge(text: "Keychain Secured", kind: .success)
                        Spacer()
                        Button("+ Enter a different token") {
                            useCustomToken = true
                            token = ""
                        }
                        .buttonStyle(.plain)
                        .font(STT.monoXs)
                        .foregroundStyle(STT.cyan)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    STTField(
                        label: "Personal access token",
                        text: $token,
                        placeholder: "ghp_… or github_pat_…",
                        secure: true,
                        hint: "Needed for private GitHub repos. Stored on this Mac in Keychain — not written into remotes."
                    )
                    HStack(spacing: 8) {
                        if !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Badge(text: "Will save", kind: .success)
                        }
                        Spacer()
                        if !app.gitTokens.isEmpty {
                            Button("Use saved token instead") {
                                useCustomToken = false
                                if let def = app.defaultGitToken {
                                    selectedTokenId = def.id
                                    token = def.token
                                }
                            }
                            .buttonStyle(.plain)
                            .font(STT.monoXs)
                            .foregroundStyle(STT.zinc400)
                        }
                    }
                }
            }
            Text("Leave blank for public repos.")
                .font(.system(size: 11))
                .foregroundStyle(STT.zinc500)
        }
    }

    private var envStep: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(".env (optional)")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(STT.zinc400)
            TextEditor(text: $envText)
                .font(STT.mono)
                .foregroundStyle(STT.zinc200)
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(STT.zinc900)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.zinc800, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 6))
            Text("Written to \(resolvedFolder)/.env after clone. KEY=value, one per line.")
                .font(.system(size: 11))
                .foregroundStyle(STT.zinc500)
        }
    }

    private var runtimeStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("How should this project run?")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(STT.zinc300)
            HStack(spacing: 10) {
                runtimeCard(
                    .docker,
                    title: "Docker",
                    subtitle: "compose up or Dockerfile",
                    symbol: "shippingbox"
                )
                runtimeCard(
                    .pm2,
                    title: "PM2",
                    subtitle: "install deps and start",
                    symbol: "terminal"
                )
            }
            if runtime == .pm2 {
                HStack(spacing: 10) {
                    STTField(label: "Process name", text: $pm2Name, placeholder: resolvedFolder)
                    STTField(label: "Start command (optional)", text: $pm2Start, placeholder: "auto from package.json")
                }
            } else {
                Text("Uses docker compose if the repo has a compose file, otherwise builds a Dockerfile. .env is passed through.")
                    .font(.system(size: 11))
                    .foregroundStyle(STT.zinc500)
            }
        }
    }

    private func runtimeCard(_ value: AddProjectPlan.Runtime, title: String, subtitle: String, symbol: String) -> some View {
        Button {
            runtime = value
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(runtime == value ? STT.cyan : STT.zinc500)
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(STT.zinc100)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(STT.zinc500)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(STT.zinc900)
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(runtime == value ? STT.cyan : STT.zinc800, lineWidth: runtime == value ? 1.5 : 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
    }

    private var canContinue: Bool {
        switch step {
        case .git: return Self.isGitURL(gitURL) && !resolvedFolder.isEmpty
        case .token, .env, .runtime: return true
        }
    }

    private var resolvedFolder: String {
        let typed = Self.sanitizeFolder(folder)
        if !typed.isEmpty { return typed }
        return Self.folderFromGitURL(gitURL)
    }

    private func advance() {
        guard canContinue else { return }
        if step != .runtime, let next = Step(rawValue: step.rawValue + 1) {
            if step == .token {
                let t = token.trimmingCharacters(in: .whitespacesAndNewlines)
                if useCustomToken && !t.isEmpty {
                    app.addGitToken(name: "Token for \(resolvedFolder)", token: t, setAsDefault: app.gitTokens.isEmpty)
                }
            }
            step = next
            if step == .runtime, pm2Name.isEmpty {
                pm2Name = resolvedFolder
            }
            return
        }
        submit()
    }

    private func submit() {
        let t = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if useCustomToken && !t.isEmpty {
            app.addGitToken(name: "Token for \(resolvedFolder)", token: t, setAsDefault: app.gitTokens.isEmpty)
        }
        let name = pm2Name.trimmingCharacters(in: .whitespacesAndNewlines)
        let rel: String
        if destRoot == projectsRoot || destRoot == projectsRoot + "/" {
            rel = resolvedFolder
        } else {
            let prefix = projectsRoot.hasSuffix("/") ? projectsRoot : projectsRoot + "/"
            if destRoot.hasPrefix(prefix) {
                let rest = String(destRoot.dropFirst(prefix.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                rel = rest.isEmpty ? resolvedFolder : "\(rest)/\(resolvedFolder)"
            } else {
                rel = resolvedFolder
            }
        }
        onCreate(
            AddProjectPlan(
                parent: destRoot,
                folder: resolvedFolder,
                url: gitURL.trimmingCharacters(in: .whitespacesAndNewlines),
                token: t.isEmpty ? app.githubToken : t,
                envText: envText,
                runtime: runtime,
                projectId: rel.replacingOccurrences(of: "/", with: "--"),
                pm2Name: name.isEmpty ? resolvedFolder : name,
                pm2Start: pm2Start.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        )
    }

    static func isGitURL(_ url: String) -> Bool {
        let s = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, s.count < 400, !s.contains("\n"), !s.contains("..") else { return false }
        let lower = s.lowercased()
        return lower.hasPrefix("https://") || lower.hasPrefix("http://") || lower.hasPrefix("git@") || lower.hasPrefix("ssh://")
    }

    static func folderFromGitURL(_ url: String) -> String {
        var s = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasSuffix("/") { s.removeLast() }
        if s.lowercased().hasSuffix(".git") { s = String(s.dropLast(4)) }
        if let slash = s.lastIndex(of: "/") {
            s = String(s[s.index(after: slash)...])
        } else if let colon = s.lastIndex(of: ":") {
            s = String(s[s.index(after: colon)...])
            if let slash = s.lastIndex(of: "/") {
                s = String(s[s.index(after: slash)...])
            }
        }
        return sanitizeFolder(s)
    }

    static func sanitizeFolder(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-_"))
        let filtered = String(trimmed.unicodeScalars.filter { allowed.contains($0) })
        if filtered.isEmpty || filtered == "." || filtered == ".." { return "" }
        return filtered
    }
}
