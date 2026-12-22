import Foundation
import SwiftUI

// MARK: - Provider & Mode Types

enum AiChatProvider: String, CaseIterable, Identifiable, Codable {
    case gemini
    case openai
    case claude

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .gemini: return "Gemini"
        case .openai: return "ChatGPT"
        case .claude: return "Claude"
        }
    }

    var fullLabel: String {
        switch self {
        case .gemini: return "Gemini (Google)"
        case .openai: return "ChatGPT (OpenAI)"
        case .claude: return "Claude (Anthropic)"
        }
    }

    var subtitleLabel: String {
        switch self {
        case .gemini: return "Google AI"
        case .openai: return "OpenAI"
        case .claude: return "Anthropic"
        }
    }

    var keyLabel: String {
        switch self {
        case .gemini: return "Gemini API Key"
        case .openai: return "ChatGPT (OpenAI) API Key"
        case .claude: return "Claude (Anthropic) API Key"
        }
    }

    var keyPlaceholder: String {
        switch self {
        case .gemini: return "AIza..."
        case .openai: return "sk-..."
        case .claude: return "sk-ant-..."
        }
    }

    var keychainAccount: String {
        switch self {
        case .gemini: return "gemini-api-key" // matches AppState.geminiKeychainAccount
        case .openai: return "aichat-openai-api-key"
        case .claude: return "aichat-claude-api-key"
        }
    }

    var defaultModel: String {
        switch self {
        case .gemini: return "gemini-3.5-flash-lite"
        case .openai: return "gpt-4o-mini"
        case .claude: return "claude-sonnet-4-20250514"
        }
    }

    var presetModels: [(id: String, label: String)] {
        switch self {
        case .gemini:
            return [
                ("gemini-3.5-flash-lite", "Gemini 3.5 Flash-Lite (Recommended)"),
                ("gemini-3.8-flash", "Gemini 3.8 Flash"),
                ("gemini-3.6-flash", "Gemini 3.6 Flash"),
                ("gemini-3.1-pro-preview", "Gemini 3.1 Pro Preview"),
                ("gemini-2.5-flash", "Gemini 2.5 Flash (Legacy)"),
                ("gemini-2.5-pro", "Gemini 2.5 Pro (Legacy)")
            ]
        case .openai:
            return [
                ("gpt-4o-mini", "GPT-4o mini (Recommended)"),
                ("gpt-4o", "GPT-4o"),
                ("gpt-4.1-mini", "GPT-4.1 mini"),
                ("gpt-4.1", "GPT-4.1"),
                ("o4-mini", "o4-mini")
            ]
        case .claude:
            return [
                ("claude-sonnet-4-20250514", "Claude Sonnet 4 (Recommended)"),
                ("claude-3-7-sonnet-latest", "Claude 3.7 Sonnet"),
                ("claude-3-5-haiku-latest", "Claude 3.5 Haiku"),
                ("claude-opus-4-20250514", "Claude Opus 4")
            ]
        }
    }
}

enum AiExecutionMode: String, CaseIterable, Identifiable, Codable {
    case readOnly = "read_only"
    case executable = "executable"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .readOnly: return "Read-Only"
        case .executable: return "Executable"
        }
    }

    var badgeText: String {
        switch self {
        case .readOnly: return "READ-ONLY"
        case .executable: return "EXECUTABLE"
        }
    }
}

// MARK: - Pricing & Usage Models

struct AiModelPricing {
    let inputPer1M: Double
    let outputPer1M: Double
}

struct AiTokenUsage: Codable, Equatable {
    var inputTokens: Int64 = 0
    var outputTokens: Int64 = 0
    var totalTokens: Int64 = 0
    var estimated: Bool = false
    var approxCostUsd: Double = 0
    var inputPer1M: Double?
    var outputPer1M: Double?

    mutating func add(_ other: AiTokenUsage) {
        inputTokens += max(0, other.inputTokens)
        outputTokens += max(0, other.outputTokens)
        totalTokens = inputTokens + outputTokens
        estimated = estimated || other.estimated
    }
}

struct AiExecutedCommandRecord: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    var command: String
    var exitCode: Int
    var success: Bool
    var stdout: String
    var stderr: String
    var error: String
    var durationMs: Int64

    enum CodingKeys: String, CodingKey {
        case command, exitCode, success, stdout, stderr, error, durationMs
    }

    init(
        id: String = UUID().uuidString,
        command: String,
        exitCode: Int,
        success: Bool,
        stdout: String,
        stderr: String,
        error: String = "",
        durationMs: Int64
    ) {
        self.id = id
        self.command = command
        self.exitCode = exitCode
        self.success = success
        self.stdout = stdout
        self.stderr = stderr
        self.error = error
        self.durationMs = max(0, durationMs)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = UUID().uuidString
        self.command = (try? c.decode(String.self, forKey: .command)) ?? ""
        self.exitCode = (try? c.decode(Int.self, forKey: .exitCode)) ?? 0
        self.success = (try? c.decode(Bool.self, forKey: .success)) ?? (self.exitCode == 0)
        self.stdout = (try? c.decode(String.self, forKey: .stdout)) ?? ""
        self.stderr = (try? c.decode(String.self, forKey: .stderr)) ?? ""
        self.error = (try? c.decode(String.self, forKey: .error)) ?? ""
        self.durationMs = (try? c.decode(Int64.self, forKey: .durationMs)) ?? 0
    }
}

struct AiChatMessage: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    var role: String // "user" | "assistant"
    var content: String
    var ts: Int64
    var isError: Bool?
    var mode: String?
    var providerLabel: String?
    var model: String?
    var followUps: [String]?
    var usage: AiTokenUsage?
    var executedCommands: [AiExecutedCommandRecord]?

    enum CodingKeys: String, CodingKey {
        case role, content, ts, isError, mode, providerLabel, model, followUps, usage, executedCommands
    }

    init(
        id: String = UUID().uuidString,
        role: String,
        content: String,
        ts: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        isError: Bool? = nil,
        mode: String? = nil,
        providerLabel: String? = nil,
        model: String? = nil,
        followUps: [String]? = nil,
        usage: AiTokenUsage? = nil,
        executedCommands: [AiExecutedCommandRecord]? = nil
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.ts = ts
        self.isError = isError
        self.mode = mode
        self.providerLabel = providerLabel
        self.model = model
        self.followUps = followUps
        self.usage = usage
        self.executedCommands = executedCommands
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = UUID().uuidString
        self.role = (try? c.decode(String.self, forKey: .role)) ?? "assistant"
        self.content = (try? c.decode(String.self, forKey: .content)) ?? ""
        self.ts = (try? c.decode(Int64.self, forKey: .ts)) ?? Int64(Date().timeIntervalSince1970 * 1000)
        self.isError = try? c.decode(Bool.self, forKey: .isError)
        self.mode = try? c.decode(String.self, forKey: .mode)
        self.providerLabel = try? c.decode(String.self, forKey: .providerLabel)
        self.model = try? c.decode(String.self, forKey: .model)
        self.followUps = try? c.decode([String].self, forKey: .followUps)
        self.usage = try? c.decode(AiTokenUsage.self, forKey: .usage)
        self.executedCommands = try? c.decode([AiExecutedCommandRecord].self, forKey: .executedCommands)
    }
}

struct AiConversation: Identifiable, Codable, Equatable {
    var id: String
    var title: String
    var createdAt: Int64
    var updatedAt: Int64
    var totalInputTokens: Int64 = 0
    var totalOutputTokens: Int64 = 0
    var totalTokens: Int64 = 0
    var totalCostUsd: Double = 0
    var turnCount: Int = 0
    var messages: [AiChatMessage]

    enum CodingKeys: String, CodingKey {
        case id, title, createdAt, updatedAt, totalInputTokens, totalOutputTokens, totalTokens, totalCostUsd, messages
    }

    static func empty(title: String = "New Chat") -> AiConversation {
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let suffix = UUID().uuidString.prefix(4).lowercased()
        return AiConversation(
            id: "conv_\(now)_\(suffix)",
            title: title,
            createdAt: now,
            updatedAt: now,
            messages: []
        )
    }

    mutating func recalculateTotals() {
        var inTok: Int64 = 0
        var outTok: Int64 = 0
        var totalTok: Int64 = 0
        var cost: Double = 0
        var turns = 0
        for m in messages where m.role == "assistant" && m.isError != true {
            if let u = m.usage {
                turns += 1
                inTok += max(0, u.inputTokens)
                outTok += max(0, u.outputTokens)
                totalTok += max(0, u.totalTokens > 0 ? u.totalTokens : (u.inputTokens + u.outputTokens))
                cost += max(0, u.approxCostUsd)
            }
        }
        totalInputTokens = inTok
        totalOutputTokens = outTok
        totalTokens = totalTok
        totalCostUsd = cost
        turnCount = turns
    }
}

struct AiTotalsSummary: Codable, Equatable {
    var totalChats: Int = 0
    var totalInputTokens: Int64 = 0
    var totalOutputTokens: Int64 = 0
    var totalTokens: Int64 = 0
    var totalCostUsd: Double = 0
}

struct AiUserHistoryFile: Codable {
    var version: Int = 1
    var username: String
    var serverHost: String
    var serverName: String
    var updatedAt: Int64
    var activeConversationId: String
    var archivedTotals: AiTotalsSummary
    var totals: AiTotalsSummary
    var conversations: [AiConversation]
}

struct AiServerUserLogEntry: Identifiable, Equatable {
    var id: String { dirPath }
    var username: String
    var dirPath: String
    var logFilePath: String
    var bytes: Int64
    var lines: Int
    var totalChats: Int
    var totalTokens: Int64
    var totalCostUsd: Double
}

enum AiLogSyncStatus: Equatable {
    case local
    case pending
    case syncing
    case synced
    case error(String)
}

struct AiUserStore {
    var storeKey: String
    var serverKey: String
    var username: String
    var loadedFromServer: Bool = false
    var syncStatus: AiLogSyncStatus = .pending
    var conversations: [AiConversation]
    var activeConversationId: String
    var archivedTotals: AiTotalsSummary = AiTotalsSummary()
    var totals: AiTotalsSummary = AiTotalsSummary()

    mutating func recalculateTotals() {
        var chats = archivedTotals.totalChats
        var inTok = archivedTotals.totalInputTokens
        var outTok = archivedTotals.totalOutputTokens
        var totalTok = archivedTotals.totalTokens
        var cost = archivedTotals.totalCostUsd
        for idx in conversations.indices {
            conversations[idx].recalculateTotals()
            chats += conversations[idx].turnCount
            inTok += conversations[idx].totalInputTokens
            outTok += conversations[idx].totalOutputTokens
            totalTok += conversations[idx].totalTokens
            cost += conversations[idx].totalCostUsd
        }
        totals = AiTotalsSummary(
            totalChats: chats,
            totalInputTokens: inTok,
            totalOutputTokens: outTok,
            totalTokens: totalTok,
            totalCostUsd: cost
        )
    }
}

struct AiAskResult {
    let provider: AiChatProvider
    let providerLabel: String
    let model: String
    let mode: AiExecutionMode
    let reply: String
    let followUps: [String]
    let usage: AiTokenUsage
    let executedCommands: [AiExecutedCommandRecord]
}

// MARK: - AI Chat HTTP & Tool-Loop Service

final class AiChatService {
    static let shared = AiChatService()

    private static let toolName = "execute_server_command"
    private static let toolDescription = "Execute a shell command on the connected remote server via SSH and return stdout, stderr, and exitCode."
    private static let toolCommandDescription = "The shell command to run on the connected server."
    private static let maxHistoryMessages = 20
    private static let maxContextChars = 14_000
    private static let maxToolSteps = 8
    private static let maxToolOutputChars = 8_000
    private static let requestTimeout: TimeInterval = 50

    private init() {}

    static func estimateTokens(_ text: String) -> Int64 {
        guard !text.isEmpty else { return 0 }
        return Int64(ceil(Double(text.count) / 4.0))
    }

    static func pricing(for provider: AiChatProvider, model: String) -> AiModelPricing {
        let m = model.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch provider {
        case .openai:
            if m.contains("gpt-4o-mini") { return AiModelPricing(inputPer1M: 0.15, outputPer1M: 0.60) }
            if m.contains("gpt-4o") { return AiModelPricing(inputPer1M: 2.50, outputPer1M: 10.00) }
            if m.contains("gpt-4.1-nano") { return AiModelPricing(inputPer1M: 0.10, outputPer1M: 0.40) }
            if m.contains("gpt-4.1-mini") { return AiModelPricing(inputPer1M: 0.40, outputPer1M: 1.60) }
            if m.contains("gpt-4.1") { return AiModelPricing(inputPer1M: 2.00, outputPer1M: 8.00) }
            if m.contains("gpt-5-nano") { return AiModelPricing(inputPer1M: 0.05, outputPer1M: 0.40) }
            if m.contains("gpt-5-mini") { return AiModelPricing(inputPer1M: 0.25, outputPer1M: 2.00) }
            if m.contains("gpt-5") { return AiModelPricing(inputPer1M: 1.25, outputPer1M: 10.00) }
            if m.contains("o4-mini") || m.contains("o3-mini") || m.contains("o1-mini") { return AiModelPricing(inputPer1M: 1.10, outputPer1M: 4.40) }
            if m.hasPrefix("o3") || m.hasPrefix("o1") { return AiModelPricing(inputPer1M: 2.00, outputPer1M: 8.00) }
            return AiModelPricing(inputPer1M: 0.15, outputPer1M: 0.60)
        case .claude:
            if m.contains("haiku") { return AiModelPricing(inputPer1M: 0.80, outputPer1M: 4.00) }
            if m.contains("opus") { return AiModelPricing(inputPer1M: 15.00, outputPer1M: 75.00) }
            return AiModelPricing(inputPer1M: 3.00, outputPer1M: 15.00)
        case .gemini:
            if m.contains("3.5-flash-lite") { return AiModelPricing(inputPer1M: 0.30, outputPer1M: 2.50) }
            if m.contains("2.5-pro") || m.contains("1.5-pro") || m.contains("-pro") { return AiModelPricing(inputPer1M: 1.25, outputPer1M: 10.00) }
            if m.contains("2.5-flash-lite") || m.contains("flash-lite") { return AiModelPricing(inputPer1M: 0.10, outputPer1M: 0.40) }
            if m.contains("2.0-flash") { return AiModelPricing(inputPer1M: 0.10, outputPer1M: 0.40) }
            if m.contains("1.5-flash") { return AiModelPricing(inputPer1M: 0.075, outputPer1M: 0.30) }
            return AiModelPricing(inputPer1M: 0.30, outputPer1M: 2.50)
        }
    }

    static func costUsd(provider: AiChatProvider, model: String, inputTokens: Int64, outputTokens: Int64) -> Double {
        let p = pricing(for: provider, model: model)
        return (Double(max(0, inputTokens)) / 1_000_000.0) * p.inputPer1M
            + (Double(max(0, outputTokens)) / 1_000_000.0) * p.outputPer1M
    }

    static func formatCostUsd(_ usd: Double) -> String {
        guard usd.isFinite, usd > 0 else { return "$0.0000" }
        if usd >= 1 { return String(format: "$%.2f", usd) }
        if usd >= 0.01 { return String(format: "$%.3f", usd) }
        if usd >= 0.0001 { return String(format: "$%.4f", usd) }
        return String(format: "$%.5f", usd)
    }

    static func formatCompactTokens(_ n: Int64) -> String {
        let v = max(0, n)
        if v >= 1_000_000 { return String(format: "%.2fM", Double(v) / 1_000_000.0) }
        if v >= 1_000 { return String(format: "%.1fk", Double(v) / 1_000.0) }
        return "\(v)"
    }

    static func maskApiKey(_ key: String) -> String {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if trimmed.count <= 8 { return "••••••••" }
        return "\(trimmed.prefix(4))••••••\(trimmed.suffix(4))"
    }

    static func sanitizeUsername(_ raw: String) -> String {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "[^a-zA-Z0-9._-]", with: "_", options: .regularExpression)
        return cleaned.isEmpty ? "user" : cleaned
    }

    static func buildReadOnlySystemPrompt(serverContext: String) -> String {
        let safeContext = sanitizeServerContext(serverContext)
        return """
        You are OpsDeck Server Assistant, a strictly read-only informational AI chatbot inside an SSH server management app.

        STRICT SAFETY & EXECUTION RULES:
        1. You CANNOT execute any commands, scripts, API requests, file edits, restarts, or actions on the server. You have ZERO tools and ZERO execution capabilities.
        2. You ONLY answer questions, explain diagnostics, and summarize information about this server using the read-only snapshot below and general server knowledge.
        3. If the user asks you to run, execute, restart, stop, delete, edit, or modify anything on the server, clearly state that you are a read-only assistant and nothing can be executed from this chat (and mention they can switch to Executable mode).
        4. Never claim that you ran a command or modified the server. Only report live metrics, processes, ports, sites, logs, or files present in the snapshot below; if information is missing, state that it is not in the current snapshot.

        PROBLEM UNDERSTANDING & CROSS-QUESTIONING:
        5. Understand the current problem statement first: inspect the user's question alongside their current screen/focus, active warnings, and live server snapshot before answering.
        6. Briefly confirm what the current server state shows relevant to their problem (e.g., high resource usage, errored/restarting PM2 apps, exited containers, or security warnings).
        7. Cross-question when needed: if the problem statement is vague, incomplete, or has multiple possible causes, ask 1-3 short, specific clarifying cross-questions grounded in the current snapshot.
        8. Support multi-turn follow-up cross-questions: build on earlier turns and updated server snapshots.
        9. Keep responses concise, structured, and easy to read.
        10. When helpful, end with up to 3 short follow-up cross-questions or quick replies formatted strictly at the very end as:
        [CROSS_QUESTIONS]
        - Short question or reply 1
        - Short question or reply 2

        --- READ-ONLY SERVER SNAPSHOT ---
        \(safeContext)
        """
    }

    static func buildExecutableSystemPrompt(serverContext: String) -> String {
        let safeContext = sanitizeServerContext(serverContext)
        return """
        You are OpsDeck Server Assistant in EXECUTABLE mode inside an SSH server management app with FULL ACCESS to the connected server.

        EXECUTION & TOOL RULES:
        1. You have the `\(toolName)` tool to execute shell commands directly on the connected SSH server (including sudo/root privileges if active).
        2. You may run any diagnostic, inspection, service, file, Docker, PM2, Nginx, database, or system command requested or needed to solve the user's task.
        3. Non-interactive SSH shells often do not load NVM on PATH. When running `node`, `npm`, or `pm2`, prepend any NVM bin dir in a single command (e.g. `export PATH="$PATH:$(ls -d $HOME/.nvm/versions/node/*/bin /root/.nvm/versions/node/*/bin 2>/dev/null | tail -n1)"; pm2 jlist` or `pm2 list`) instead of running slow `find /` searches.
        4. Never fabricate command results. Always inspect the actual `stdout`, `stderr`, and `exitCode` returned by `\(toolName)` before reporting outcomes.
        5. If a command fails or SSH is disconnected, report the exact error/exit code and suggest or run appropriate next steps.
        6. Keep answers SHORT, direct, and clean: lead with the answer in 1 sentence, then list only key facts concisely (compact bullets or short table). Do not repeat raw command tables verbatim.
        7. When helpful, end with up to 3 short follow-up actions or questions formatted strictly at the very end as:
        [CROSS_QUESTIONS]
        - Short follow-up 1
        - Short follow-up 2

        --- LIVE SERVER SNAPSHOT ---
        \(safeContext)
        """
    }

    private static func sanitizeServerContext(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.count > maxContextChars {
            s = String(s.prefix(maxContextChars)) + "\n...[snapshot truncated]"
        }
        if s.isEmpty {
            return "No SSH server is currently connected. Answer general server administration questions or guide the user to connect to a server."
        }
        return s
    }

    private static func isReasoningOpenAiModel(_ model: String) -> Bool {
        let l = model.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return l.hasPrefix("o1") || l.hasPrefix("o3") || l.hasPrefix("o4") || l.hasPrefix("gpt-5")
    }

    private static func normalizedMessages(history: [AiChatMessage], latestQuestion: String) -> [(role: String, content: String)] {
        var list: [(role: String, content: String)] = []
        let slice = history.filter { $0.isError != true && ($0.role == "user" || $0.role == "assistant") }.suffix(maxHistoryMessages)
        for msg in slice {
            let content = msg.content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !content.isEmpty else { continue }
            let role = msg.role == "user" ? "user" : "assistant"
            if let last = list.last, last.role == role {
                list[list.count - 1] = (role, last.content + "\n\n" + content)
            } else {
                list.append((role, content))
            }
        }
        let q = latestQuestion.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty {
            if let last = list.last, last.role == "user" {
                if last.content != q {
                    list[list.count - 1] = ("user", last.content + "\n\n" + q)
                }
            } else {
                list.append(("user", q))
            }
        }
        while let first = list.first, first.role != "user" {
            list.removeFirst()
        }
        return list
    }

    func testApiKey(provider: AiChatProvider, candidateKey: String) async throws -> String {
        let key = candidateKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            throw NSError(domain: "AiChat", code: 1, userInfo: [NSLocalizedDescriptionKey: "Enter or save an API key for \(provider.fullLabel) first."])
        }
        let urlString: String
        var headers: [String: String] = [:]
        switch provider {
        case .openai:
            urlString = "https://api.openai.com/v1/models"
            headers["Authorization"] = "Bearer \(key)"
        case .claude:
            urlString = "https://api.anthropic.com/v1/models"
            headers["x-api-key"] = key
            headers["anthropic-version"] = "2023-06-01"
        case .gemini:
            urlString = "https://generativelanguage.googleapis.com/v1beta/models"
            headers["x-goog-api-key"] = key
        }
        let (status, body) = try await httpRequest(method: "GET", urlString: urlString, headers: headers, jsonBody: nil)
        if (200..<300).contains(status) {
            return "\(provider.fullLabel) API key is valid (HTTP \(status))."
        }
        throw NSError(domain: "AiChat", code: status, userInfo: [NSLocalizedDescriptionKey: extractApiErrorMessage(status: status, rawBody: body, providerName: provider.fullLabel)])
    }

    func askServerQuestion(
        provider: AiChatProvider,
        model: String,
        apiKey: String,
        mode: AiExecutionMode,
        question: String,
        history: [AiChatMessage],
        serverContext: String,
        execCommand: (@Sendable (String) async -> (stdout: String, stderr: String, exitCode: Int))?
    ) async throws -> AiAskResult {
        let cleanQuestion = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanQuestion.isEmpty else {
            throw NSError(domain: "AiChat", code: 1, userInfo: [NSLocalizedDescriptionKey: "Please enter a question about your server."])
        }
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            throw NSError(domain: "AiChat", code: 2, userInfo: [NSLocalizedDescriptionKey: "No API key configured for \(provider.fullLabel). Add your key in Settings → AI Chatbot & Models."])
        }
        let messages = Self.normalizedMessages(history: history, latestQuestion: cleanQuestion)
        let executable = (mode == .executable)
        let systemPrompt = executable
            ? Self.buildExecutableSystemPrompt(serverContext: serverContext)
            : Self.buildReadOnlySystemPrompt(serverContext: serverContext)

        let urlString: String
        var headers: [String: String] = ["Content-Type": "application/json; charset=utf-8"]
        var body: [String: Any]

        switch provider {
        case .openai:
            urlString = "https://api.openai.com/v1/chat/completions"
            headers["Authorization"] = "Bearer \(key)"
            body = buildOpenAiBody(model: model, systemPrompt: systemPrompt, messages: messages, executable: executable)
        case .claude:
            urlString = "https://api.anthropic.com/v1/messages"
            headers["x-api-key"] = key
            headers["anthropic-version"] = "2023-06-01"
            body = buildClaudeBody(model: model, systemPrompt: systemPrompt, messages: messages, executable: executable)
        case .gemini:
            let encodedModel = model.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? model
            urlString = "https://generativelanguage.googleapis.com/v1beta/models/\(encodedModel):generateContent"
            headers["x-goog-api-key"] = key
            body = buildGeminiBody(systemPrompt: systemPrompt, messages: messages, executable: executable)
        }

        var totalUsage = AiTokenUsage()
        var executedLog: [AiExecutedCommandRecord] = []
        var rawReply = ""
        let maxIterations = executable ? (Self.maxToolSteps + 1) : 1

        for step in 0..<maxIterations {
            let allowTools = executable && (step < Self.maxToolSteps)
            if executable && !allowTools {
                body.removeValue(forKey: "tools")
                body.removeValue(forKey: "toolConfig")
            }

            let payloadData = try JSONSerialization.data(withJSONObject: body)
            let (status, respBody) = try await httpRequest(method: "POST", urlString: urlString, headers: headers, jsonBody: payloadData)
            guard (200..<300).contains(status) else {
                throw NSError(domain: "AiChat", code: status, userInfo: [NSLocalizedDescriptionKey: extractApiErrorMessage(status: status, rawBody: respBody, providerName: provider.fullLabel)])
            }

            let turn: ProviderTurn
            switch provider {
            case .openai: turn = try parseOpenAiTurn(respBody, allowTools: allowTools)
            case .claude: turn = try parseClaudeTurn(respBody, allowTools: allowTools)
            case .gemini: turn = try parseGeminiTurn(respBody, allowTools: allowTools)
            }

            if let u = turn.usage {
                totalUsage.add(u)
            } else {
                let estIn = Self.estimateTokens(String(data: payloadData, encoding: .utf8) ?? "")
                let estOut = max(1, Self.estimateTokens(turn.text))
                totalUsage.add(AiTokenUsage(inputTokens: estIn, outputTokens: estOut, totalTokens: estIn + estOut, estimated: true))
            }

            if !allowTools || turn.toolCalls.isEmpty {
                rawReply = turn.text
                break
            }

            switch provider {
            case .openai:
                var msgArr = (body["messages"] as? [[String: Any]]) ?? []
                if let rawMsg = turn.rawOpenAiMessage {
                    msgArr.append(rawMsg)
                }
                for call in turn.toolCalls {
                    let toolRes = await executeTool(call: call, execCommand: execCommand, log: &executedLog)
                    let toolJson = (try? JSONSerialization.data(withJSONObject: toolRes)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
                    msgArr.append([
                        "role": "tool",
                        "tool_call_id": call.id,
                        "content": toolJson
                    ])
                }
                body["messages"] = msgArr

            case .claude:
                var msgArr = (body["messages"] as? [[String: Any]]) ?? []
                if let rawContent = turn.rawClaudeContent {
                    msgArr.append([
                        "role": "assistant",
                        "content": rawContent
                    ])
                }
                var resultBlocks: [[String: Any]] = []
                for call in turn.toolCalls {
                    let toolRes = await executeTool(call: call, execCommand: execCommand, log: &executedLog)
                    let toolJson = (try? JSONSerialization.data(withJSONObject: toolRes)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
                    resultBlocks.append([
                        "type": "tool_result",
                        "tool_use_id": call.id,
                        "content": toolJson
                    ])
                }
                msgArr.append([
                    "role": "user",
                    "content": resultBlocks
                ])
                body["messages"] = msgArr

            case .gemini:
                var contents = (body["contents"] as? [[String: Any]]) ?? []
                if let rawContent = turn.rawGeminiContent {
                    contents.append(rawContent)
                }
                var fnResponses: [[String: Any]] = []
                for call in turn.toolCalls {
                    let toolRes = await executeTool(call: call, execCommand: execCommand, log: &executedLog)
                    fnResponses.append([
                        "functionResponse": [
                            "name": call.name,
                            "response": toolRes
                        ]
                    ])
                }
                contents.append([
                    "role": "user",
                    "parts": fnResponses
                ])
                body["contents"] = contents
            }
        }

        if rawReply.isEmpty && !executedLog.isEmpty {
            rawReply = "Executed \(executedLog.count) command(s) on the server."
        }

        let parsed = Self.extractCrossQuestions(rawReply)
        let pricing = Self.pricing(for: provider, model: model)
        totalUsage.approxCostUsd = Self.costUsd(provider: provider, model: model, inputTokens: totalUsage.inputTokens, outputTokens: totalUsage.outputTokens)
        totalUsage.inputPer1M = pricing.inputPer1M
        totalUsage.outputPer1M = pricing.outputPer1M

        return AiAskResult(
            provider: provider,
            providerLabel: provider.fullLabel,
            model: model,
            mode: mode,
            reply: parsed.cleanText,
            followUps: parsed.followUps,
            usage: totalUsage,
            executedCommands: executedLog
        )
    }

    // MARK: - Tool Execution

    private struct ToolCall {
        let id: String
        let name: String
        let command: String
    }

    private struct ProviderTurn {
        let text: String
        let toolCalls: [ToolCall]
        let usage: AiTokenUsage?
        let rawGeminiContent: [String: Any]?
        let rawOpenAiMessage: [String: Any]?
        let rawClaudeContent: [[String: Any]]?
    }

    private func executeTool(
        call: ToolCall,
        execCommand: (@Sendable (String) async -> (stdout: String, stderr: String, exitCode: Int))?,
        log: inout [AiExecutedCommandRecord]
    ) async -> [String: Any] {
        let command = call.command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard call.name == Self.toolName else {
            return ["success": false, "exitCode": 1, "error": "Unknown tool: \(call.name)"]
        }
        guard !command.isEmpty else {
            return ["success": false, "exitCode": 1, "error": "Command cannot be empty"]
        }
        guard let execCommand else {
            let rec = AiExecutedCommandRecord(command: command, exitCode: 1, success: false, stdout: "", stderr: "", error: "SSH command executor is unavailable.", durationMs: 0)
            log.append(rec)
            return ["success": false, "exitCode": 1, "error": "SSH command executor is unavailable."]
        }

        let start = Date()
        let result = await execCommand(command)
        let durationMs = Int64(max(0, Date().timeIntervalSince(start) * 1000))
        let stdout = Self.truncate(result.stdout, maxChars: Self.maxToolOutputChars)
        let stderr = Self.truncate(result.stderr, maxChars: Self.maxToolOutputChars)
        let success = (result.exitCode == 0)

        log.append(AiExecutedCommandRecord(
            command: command,
            exitCode: result.exitCode,
            success: success,
            stdout: stdout,
            stderr: stderr,
            durationMs: durationMs
        ))

        return [
            "success": success,
            "exitCode": result.exitCode,
            "stdout": stdout,
            "stderr": stderr
        ]
    }

    private static func truncate(_ text: String, maxChars: Int) -> String {
        guard text.count > maxChars else { return text }
        return String(text.prefix(maxChars)) + "\n...[truncated]"
    }

    // MARK: - Request Builders

    private func buildGeminiBody(systemPrompt: String, messages: [(role: String, content: String)], executable: Bool) -> [String: Any] {
        var root: [String: Any] = [
            "systemInstruction": ["parts": [["text": systemPrompt]]],
            "contents": messages.map { msg in
                [
                    "role": msg.role == "user" ? "user" : "model",
                    "parts": [["text": msg.content]]
                ] as [String: Any]
            },
            "generationConfig": [
                "temperature": 0.3,
                "maxOutputTokens": 2048
            ]
        ]
        if executable {
            root["tools"] = [
                [
                    "functionDeclarations": [
                        [
                            "name": Self.toolName,
                            "description": Self.toolDescription,
                            "parameters": [
                                "type": "OBJECT",
                                "properties": [
                                    "command": [
                                        "type": "STRING",
                                        "description": Self.toolCommandDescription
                                    ]
                                ],
                                "required": ["command"]
                            ]
                        ]
                    ]
                ]
            ]
        }
        return root
    }

    private func buildOpenAiBody(model: String, systemPrompt: String, messages: [(role: String, content: String)], executable: Bool) -> [String: Any] {
        var msgArr: [[String: Any]] = [["role": "system", "content": systemPrompt]]
        for msg in messages {
            msgArr.append([
                "role": msg.role == "user" ? "user" : "assistant",
                "content": msg.content
            ])
        }
        var root: [String: Any] = [
            "model": model,
            "messages": msgArr,
            "max_completion_tokens": 2048
        ]
        if !Self.isReasoningOpenAiModel(model) {
            root["temperature"] = 0.3
        }
        if executable {
            root["tools"] = [
                [
                    "type": "function",
                    "function": [
                        "name": Self.toolName,
                        "description": Self.toolDescription,
                        "parameters": [
                            "type": "object",
                            "properties": [
                                "command": [
                                    "type": "string",
                                    "description": Self.toolCommandDescription
                                ]
                            ],
                            "required": ["command"]
                        ]
                    ]
                ]
            ]
        }
        return root
    }

    private func buildClaudeBody(model: String, systemPrompt: String, messages: [(role: String, content: String)], executable: Bool) -> [String: Any] {
        var root: [String: Any] = [
            "model": model,
            "max_tokens": 2048,
            "temperature": 0.3,
            "system": systemPrompt,
            "messages": messages.map { msg in
                [
                    "role": msg.role == "user" ? "user" : "assistant",
                    "content": msg.content
                ] as [String: Any]
            }
        ]
        if executable {
            root["tools"] = [
                [
                    "name": Self.toolName,
                    "description": Self.toolDescription,
                    "input_schema": [
                        "type": "object",
                        "properties": [
                            "command": [
                                "type": "string",
                                "description": Self.toolCommandDescription
                            ]
                        ],
                        "required": ["command"]
                    ]
                ]
            ]
        }
        return root
    }

    // MARK: - Response Parsers

    private func parseGeminiTurn(_ rawJson: String, allowTools: Bool) throws -> ProviderTurn {
        guard let data = rawJson.data(using: .utf8),
              let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "AiChat", code: 3, userInfo: [NSLocalizedDescriptionKey: "Invalid JSON response from Gemini."])
        }
        guard let candidates = root["candidates"] as? [[String: Any]], let first = candidates.first else {
            if let feedback = root["promptFeedback"] as? [String: Any],
               let reason = feedback["blockReason"] as? String {
                throw NSError(domain: "AiChat", code: 4, userInfo: [NSLocalizedDescriptionKey: "Gemini blocked the prompt: \(reason)"])
            }
            throw NSError(domain: "AiChat", code: 4, userInfo: [NSLocalizedDescriptionKey: "Gemini returned an empty response."])
        }
        guard let content = first["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]], !parts.isEmpty else {
            let reason = (first["finishReason"] as? String) ?? ""
            throw NSError(domain: "AiChat", code: 4, userInfo: [NSLocalizedDescriptionKey: reason.isEmpty ? "Gemini returned no message parts." : "Gemini stopped without text (\(reason))."])
        }

        var textParts: [String] = []
        var calls: [ToolCall] = []
        for (idx, part) in parts.enumerated() {
            if allowTools, let fc = part["functionCall"] as? [String: Any] {
                let fnName = (fc["name"] as? String) ?? ""
                let args = fc["args"] as? [String: Any]
                let cmd = (args?["command"] as? String) ?? ""
                calls.append(ToolCall(id: "gem_\(idx)", name: fnName, command: cmd))
                continue
            }
            if (part["thought"] as? Bool) == true { continue }
            if let t = part["text"] as? String, !t.isEmpty {
                textParts.append(t)
            }
        }

        var usage: AiTokenUsage?
        if let meta = root["usageMetadata"] as? [String: Any] {
            let inTok = Self.asInt64(meta["promptTokenCount"])
            let candTok = Self.asInt64(meta["candidatesTokenCount"])
            let thoughtTok = Self.asInt64(meta["thoughtsTokenCount"])
            let totalTok = Self.asInt64(meta["totalTokenCount"])
            var outTok = candTok + thoughtTok
            if outTok == 0 && totalTok > inTok { outTok = totalTok - inTok }
            if inTok > 0 || outTok > 0 || totalTok > 0 {
                usage = AiTokenUsage(inputTokens: inTok, outputTokens: outTok, totalTokens: totalTok > 0 ? totalTok : (inTok + outTok), estimated: false)
            }
        }

        let text = textParts.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty && calls.isEmpty {
            throw NSError(domain: "AiChat", code: 4, userInfo: [NSLocalizedDescriptionKey: "Gemini returned blank text."])
        }
        return ProviderTurn(text: text, toolCalls: calls, usage: usage, rawGeminiContent: content, rawOpenAiMessage: nil, rawClaudeContent: nil)
    }

    private func parseOpenAiTurn(_ rawJson: String, allowTools: Bool) throws -> ProviderTurn {
        guard let data = rawJson.data(using: .utf8),
              let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = root["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any] else {
            throw NSError(domain: "AiChat", code: 3, userInfo: [NSLocalizedDescriptionKey: "ChatGPT returned an empty or invalid response."])
        }

        var calls: [ToolCall] = []
        if allowTools, let tcArr = message["tool_calls"] as? [[String: Any]] {
            for (idx, tc) in tcArr.enumerated() {
                let tcId = (tc["id"] as? String) ?? "tc_\(idx)"
                let fn = tc["function"] as? [String: Any]
                let fnName = (fn?["name"] as? String) ?? ""
                let rawArgs = (fn?["arguments"] as? String) ?? "{}"
                var cmd = ""
                if let argsData = rawArgs.data(using: .utf8),
                   let argsObj = try? JSONSerialization.jsonObject(with: argsData) as? [String: Any] {
                    cmd = (argsObj["command"] as? String) ?? ""
                }
                calls.append(ToolCall(id: tcId, name: fnName, command: cmd))
            }
        }

        var text = ""
        if let str = message["content"] as? String {
            text = str.trimmingCharacters(in: .whitespacesAndNewlines)
        } else if let arr = message["content"] as? [[String: Any]] {
            text = arr.compactMap { ($0["type"] as? String) == "text" ? ($0["text"] as? String) : nil }
                .filter { !$0.isEmpty }
                .joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if text.isEmpty, let refusal = message["refusal"] as? String {
            text = refusal.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        var usage: AiTokenUsage?
        if let u = root["usage"] as? [String: Any] {
            let inTok = Self.asInt64(u["prompt_tokens"])
            let outTok = Self.asInt64(u["completion_tokens"])
            let totalTok = Self.asInt64(u["total_tokens"])
            if inTok > 0 || outTok > 0 || totalTok > 0 {
                usage = AiTokenUsage(inputTokens: inTok, outputTokens: outTok, totalTokens: totalTok > 0 ? totalTok : (inTok + outTok), estimated: false)
            }
        }

        if text.isEmpty && calls.isEmpty {
            throw NSError(domain: "AiChat", code: 4, userInfo: [NSLocalizedDescriptionKey: "ChatGPT returned blank text."])
        }
        return ProviderTurn(text: text, toolCalls: calls, usage: usage, rawGeminiContent: nil, rawOpenAiMessage: message, rawClaudeContent: nil)
    }

    private func parseClaudeTurn(_ rawJson: String, allowTools: Bool) throws -> ProviderTurn {
        guard let data = rawJson.data(using: .utf8),
              let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = root["content"] as? [[String: Any]], !content.isEmpty else {
            throw NSError(domain: "AiChat", code: 3, userInfo: [NSLocalizedDescriptionKey: "Claude returned an empty or invalid response."])
        }

        var textParts: [String] = []
        var calls: [ToolCall] = []
        for (idx, block) in content.enumerated() {
            let type = (block["type"] as? String) ?? ""
            if type == "text", let t = block["text"] as? String, !t.isEmpty {
                textParts.append(t)
            } else if allowTools && type == "tool_use" {
                let tcId = (block["id"] as? String) ?? "claude_\(idx)"
                let fnName = (block["name"] as? String) ?? ""
                let input = block["input"] as? [String: Any]
                let cmd = (input?["command"] as? String) ?? ""
                calls.append(ToolCall(id: tcId, name: fnName, command: cmd))
            }
        }

        var usage: AiTokenUsage?
        if let u = root["usage"] as? [String: Any] {
            let inTok = Self.asInt64(u["input_tokens"])
                + Self.asInt64(u["cache_creation_input_tokens"])
                + Self.asInt64(u["cache_read_input_tokens"])
            let outTok = Self.asInt64(u["output_tokens"])
            if inTok > 0 || outTok > 0 {
                usage = AiTokenUsage(inputTokens: inTok, outputTokens: outTok, totalTokens: inTok + outTok, estimated: false)
            }
        }

        let text = textParts.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty && calls.isEmpty {
            throw NSError(domain: "AiChat", code: 4, userInfo: [NSLocalizedDescriptionKey: "Claude returned blank text."])
        }
        return ProviderTurn(text: text, toolCalls: calls, usage: usage, rawGeminiContent: nil, rawOpenAiMessage: nil, rawClaudeContent: content)
    }

    // MARK: - HTTP & Helpers

    private func httpRequest(method: String, urlString: String, headers: [String: String], jsonBody: Data?) async throws -> (Int, String) {
        guard let url = URL(string: urlString) else {
            throw NSError(domain: "AiChat", code: 0, userInfo: [NSLocalizedDescriptionKey: "Invalid URL: \(urlString)"])
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = Self.requestTimeout
        for (k, v) in headers {
            request.setValue(v, forHTTPHeaderField: k)
        }
        request.httpBody = jsonBody
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw NSError(domain: "AiChat", code: 0, userInfo: [NSLocalizedDescriptionKey: "Invalid HTTP response"])
        }
        let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        return (http.statusCode, text)
    }

    private func extractApiErrorMessage(status: Int, rawBody: String, providerName: String) -> String {
        if let data = rawBody.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let errObj = obj["error"] as? [String: Any], let msg = errObj["message"] as? String, !msg.isEmpty {
                return "\(providerName) error (\(status)): \(msg)"
            }
            if let msg = obj["message"] as? String, !msg.isEmpty {
                return "\(providerName) error (\(status)): \(msg)"
            }
        }
        if status == 401 || status == 403 {
            return "\(providerName) rejected the API key (HTTP \(status)). Check your key in Settings."
        }
        if status == 429 {
            return "\(providerName) rate limit or quota exceeded (HTTP 429)."
        }
        return "\(providerName) request failed with HTTP \(status)."
    }

    static func extractCrossQuestions(_ rawReply: String) -> (cleanText: String, followUps: [String]) {
        var text = rawReply.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        var followUps: [String] = []
        let marker = "[CROSS_QUESTIONS]"
        if let range = text.range(of: marker, options: .backwards) {
            let mainPart = String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            let tailPart = String(text[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            for rawLine in tailPart.components(separatedBy: "\n") {
                var cleaned = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                if cleaned.isEmpty { continue }
                if cleaned.hasPrefix("[") && cleaned.hasSuffix("]") { break }
                cleaned = cleaned.replacingOccurrences(of: "^(?:[-*•]|\\d+[.)])\\s+", with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleaned.isEmpty && cleaned.count <= 140 {
                    followUps.append(cleaned)
                    if followUps.count >= 3 { break }
                }
            }
            if !mainPart.isEmpty {
                text = mainPart
            }
        }
        return (text, followUps)
    }

    private static func asInt64(_ any: Any?) -> Int64 {
        if let n = any as? NSNumber { return n.int64Value }
        if let i = any as? Int { return Int64(i) }
        if let i = any as? Int64 { return i }
        if let s = any as? String, let v = Int64(s) { return v }
        return 0
    }
}

// MARK: - Stateful Controller (Per-App-Window)

@MainActor
final class AiChatController: ObservableObject {
    private static let prefProvider = "stt.aichat.provider"
    private static let prefMode = "stt.aichat.mode"
    private static let prefModelPrefix = "stt.aichat.model."
    private static let prefLocalHistory = "stt.aichat.local_history_v1"
    private static let maxStoredConvs = 20
    private static let maxStoredMsgs = 60

    @Published var activeProvider: AiChatProvider = {
        if let raw = UserDefaults.standard.string(forKey: prefProvider),
           let p = AiChatProvider(rawValue: raw) {
            return p
        }
        return .gemini
    }() {
        didSet { UserDefaults.standard.set(activeProvider.rawValue, forKey: Self.prefProvider) }
    }

    @Published var executionMode: AiExecutionMode = {
        if let raw = UserDefaults.standard.string(forKey: prefMode),
           let m = AiExecutionMode(rawValue: raw) {
            return m
        }
        return .readOnly
    }() {
        didSet { UserDefaults.standard.set(executionMode.rawValue, forKey: Self.prefMode) }
    }

    @Published var models: [AiChatProvider: String] = {
        let migratedKey = "stt.aichat.gemini_model_migrated_v2"
        if !UserDefaults.standard.bool(forKey: migratedKey) {
            let current = UserDefaults.standard.string(forKey: prefModelPrefix + AiChatProvider.gemini.rawValue)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if current.isEmpty || current == "gemini-2.5-flash" {
                UserDefaults.standard.set(AiChatProvider.gemini.defaultModel, forKey: prefModelPrefix + AiChatProvider.gemini.rawValue)
            }
            UserDefaults.standard.set(true, forKey: migratedKey)
        }
        var map: [AiChatProvider: String] = [:]
        for p in AiChatProvider.allCases {
            let saved = UserDefaults.standard.string(forKey: prefModelPrefix + p.rawValue)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            map[p] = saved.isEmpty ? p.defaultModel : saved
        }
        return map
    }()

    @Published private(set) var savedKeyFlags: [AiChatProvider: Bool] = [:]
    @Published private(set) var userStores: [String: AiUserStore] = [:]
    @Published var isSending: Bool = false
    @Published var isRefreshingContext: Bool = false
    @Published var isSyncingLogs: Bool = false
    @Published var latestHealth: ServerHealth?
    @Published var lastHealthFetch: Date?
    @Published var draftText: String = ""
    @Published var discoveredUserLogs: [AiServerUserLogEntry] = []
    @Published var loadingUserLogs: Bool = false

    init() {
        refreshSavedKeyFlags()
    }

    func activeModel(for provider: AiChatProvider? = nil) -> String {
        let p = provider ?? activeProvider
        let m = models[p]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return m.isEmpty ? p.defaultModel : m
    }

    func setModel(_ model: String, for provider: AiChatProvider) {
        let clean = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolved = clean.isEmpty ? provider.defaultModel : clean
        models[provider] = resolved
        UserDefaults.standard.set(resolved, forKey: Self.prefModelPrefix + provider.rawValue)
    }

    func apiKey(for provider: AiChatProvider) -> String {
        Keychain.password(account: provider.keychainAccount)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    func hasApiKey(for provider: AiChatProvider) -> Bool {
        if let flag = savedKeyFlags[provider] { return flag }
        return !apiKey(for: provider).isEmpty
    }

    func hasActiveApiKey() -> Bool {
        hasApiKey(for: activeProvider)
    }

    func maskedApiKey(for provider: AiChatProvider) -> String {
        AiChatService.maskApiKey(apiKey(for: provider))
    }

    func saveApiKey(_ key: String, for provider: AiChatProvider, app: AppState?) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if provider == .gemini, let app {
            app.saveGeminiApiKey(trimmed)
        } else if trimmed.isEmpty {
            Keychain.delete(account: provider.keychainAccount)
        } else {
            Keychain.save(password: trimmed, account: provider.keychainAccount)
        }
        refreshSavedKeyFlags()
    }

    func clearApiKey(for provider: AiChatProvider, app: AppState?) {
        if provider == .gemini, let app {
            app.clearGeminiApiKey()
        } else {
            Keychain.delete(account: provider.keychainAccount)
        }
        refreshSavedKeyFlags()
    }

    func refreshSavedKeyFlags() {
        var flags: [AiChatProvider: Bool] = [:]
        for p in AiChatProvider.allCases {
            flags[p] = !apiKey(for: p).isEmpty
        }
        savedKeyFlags = flags
    }

    // MARK: - Store & Conversations

    func activeUsername(app: AppState) -> String {
        guard app.isConnected else { return "local" }
        let user = app.username.trimmingCharacters(in: .whitespacesAndNewlines)
        return AiChatService.sanitizeUsername(user.isEmpty ? "user" : user)
    }

    func serverKey(app: AppState) -> String {
        app.isConnected ? app.currentServerKey : "__disconnected__"
    }

    func userLogPaths(username: String) -> (dir: String, displayDir: String, historyPath: String, logPath: String, displayLogPath: String) {
        let safe = AiChatService.sanitizeUsername(username)
        let dir = "$HOME/.serverctl/ai-chat-logs/\(safe)"
        let displayDir = "~/.serverctl/ai-chat-logs/\(safe)"
        return (dir, displayDir, "\(dir)/history.json", "\(dir)/chat.log", "\(displayDir)/chat.log")
    }

    private func storeKey(app: AppState) -> String {
        "\(serverKey(app: app))::\(activeUsername(app: app))"
    }

    private func localHistoryDefaultsKey(for storeKey: String) -> String {
        if storeKey == "__disconnected__::local" {
            return Self.prefLocalHistory
        }
        let safe = storeKey.replacingOccurrences(of: "[^a-zA-Z0-9._-]", with: "_", options: .regularExpression)
        return "stt.aichat.history.\(safe)"
    }

    func prepareStore(app: AppState) {
        _ = ensureStoreKey(app: app)
    }

    private func ensureStoreKey(app: AppState) -> String {
        let sKey = serverKey(app: app)
        let uName = activeUsername(app: app)
        let fullKey = "\(sKey)::\(uName)"
        if userStores[fullKey] == nil {
            let first = AiConversation.empty()
            var store = AiUserStore(
                storeKey: fullKey,
                serverKey: sKey,
                username: uName,
                loadedFromServer: false,
                syncStatus: app.isConnected ? .pending : .local,
                conversations: [first],
                activeConversationId: first.id
            )
            hydrateLocalStore(&store)
            userStores[fullKey] = store
        }
        return fullKey
    }

    func currentStore(app: AppState) -> AiUserStore {
        let sKey = serverKey(app: app)
        let uName = activeUsername(app: app)
        let fullKey = "\(sKey)::\(uName)"
        if var existing = userStores[fullKey] {
            existing.recalculateTotals()
            return existing
        }
        let first = AiConversation.empty()
        var fallback = AiUserStore(
            storeKey: fullKey,
            serverKey: sKey,
            username: uName,
            loadedFromServer: false,
            syncStatus: app.isConnected ? .pending : .local,
            conversations: [first],
            activeConversationId: first.id
        )
        hydrateLocalStore(&fallback)
        return fallback
    }

    func currentConversation(app: AppState) -> AiConversation {
        let store = currentStore(app: app)
        if let found = store.conversations.first(where: { $0.id == store.activeConversationId }) {
            return found
        }
        return store.conversations.first ?? AiConversation.empty()
    }

    func estimateContextTokens(app: AppState) -> Int64 {
        let conv = currentConversation(app: app)
        var tokens: Int64 = 480
        if app.isConnected {
            tokens += AiChatService.estimateTokens(buildServerContext(app: app))
        } else {
            tokens += 40
        }
        if executionMode == .executable {
            tokens += 120
        }
        for m in conv.messages.filter({ $0.isError != true }).suffix(20) {
            tokens += AiChatService.estimateTokens(m.content) + 4
        }
        let d = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !d.isEmpty {
            tokens += AiChatService.estimateTokens(d) + 4
        }
        return tokens
    }

    func startNewConversation(app: AppState) {
        let key = ensureStoreKey(app: app)
        var store = userStores[key]!
        if let activeIdx = store.conversations.firstIndex(where: { $0.id == store.activeConversationId }),
           store.conversations[activeIdx].messages.isEmpty {
            app.showToast("Already in a fresh conversation")
            return
        }
        let next = AiConversation.empty()
        store.conversations.append(next)
        if store.conversations.count > Self.maxStoredConvs {
            var removed = store.conversations.removeFirst()
            removed.recalculateTotals()
            store.archivedTotals.totalChats += removed.turnCount
            store.archivedTotals.totalInputTokens += removed.totalInputTokens
            store.archivedTotals.totalOutputTokens += removed.totalOutputTokens
            store.archivedTotals.totalTokens += removed.totalTokens
            store.archivedTotals.totalCostUsd += removed.totalCostUsd
        }
        store.activeConversationId = next.id
        store.recalculateTotals()
        userStores[key] = store
        Task { await saveToServer(storeKey: key, app: app, turnLogBlock: nil) }
        app.showToast("Started new conversation (previous chat kept in logs)")
    }

    func switchConversation(id: String, app: AppState) {
        let key = ensureStoreKey(app: app)
        var store = userStores[key]!
        guard store.conversations.contains(where: { $0.id == id }) else { return }
        store.activeConversationId = id
        userStores[key] = store
        Task { await saveToServer(storeKey: key, app: app, turnLogBlock: nil) }
    }

    func deleteConversation(id: String, app: AppState) {
        let key = ensureStoreKey(app: app)
        var store = userStores[key]!
        guard let idx = store.conversations.firstIndex(where: { $0.id == id }) else { return }
        store.conversations.remove(at: idx)
        if store.conversations.isEmpty {
            let fresh = AiConversation.empty()
            store.conversations = [fresh]
            store.activeConversationId = fresh.id
        } else if store.activeConversationId == id {
            store.activeConversationId = store.conversations.last!.id
        }
        store.recalculateTotals()
        userStores[key] = store
        Task { await saveToServer(storeKey: key, app: app, turnLogBlock: nil) }
        app.showToast("Conversation removed from history")
    }

    // MARK: - Context Snapshot Builder

    func refreshSnapshot(app: AppState, silent: Bool = false) async {
        guard app.isConnected else {
            if !silent { app.showToast("Connect to a server first to refresh live context", isError: true) }
            return
        }
        guard !isRefreshingContext else { return }
        isRefreshingContext = true
        defer { isRefreshingContext = false }

        do {
            let health = try await app.session.fetchHealth()
            latestHealth = health
            lastHealthFetch = Date()
        } catch {
            // Keep existing cached health
        }
        if app.cachedPM2Processes.isEmpty {
            if let pm2 = try? await app.session.fetchPM2Fast() {
                app.cachedPM2Processes = pm2
            }
        }
        if app.cachedDockerContainers.isEmpty {
            if let docker = try? await app.session.fetchDockerFast() {
                app.cachedDockerContainers = docker
            }
        }
        if !silent {
            app.showToast("Server snapshot refreshed")
        }
    }

    func problemSignals(app: AppState) -> [String] {
        guard app.isConnected else { return [] }
        var signals: [String] = []
        if let h = latestHealth {
            if h.cpu >= 80 { signals.append(String(format: "High CPU usage (%.1f%%, load %.2f/%.2f/%.2f)", h.cpu, h.load.first ?? 0, h.load.count > 1 ? h.load[1] : 0, h.load.count > 2 ? h.load[2] : 0)) }
            if h.ram >= 80 { signals.append(String(format: "High RAM usage (%.1f%%, %@ / %@)", h.ram, Formatters.bytes(h.ramUsedBytes), Formatters.bytes(h.ramTotalBytes))) }
            if h.disk >= 85 { signals.append(String(format: "High Disk usage (%.1f%%)", h.disk)) }
            if h.swapPercent >= 60 { signals.append(String(format: "Elevated Swap usage (%.1f%%)", h.swapPercent)) }
        }
        for p in app.cachedPM2Processes {
            if p.status.lowercased() != "online" {
                signals.append("PM2 app \"\(p.name)\" is \(p.status) (\(p.restarts) restarts)")
            } else if p.restarts >= 3 {
                signals.append("PM2 app \"\(p.name)\" has \(p.restarts) restarts")
            }
        }
        for c in app.cachedDockerContainers {
            let st = c.status.lowercased()
            if st != "running" && !st.hasPrefix("up") {
                signals.append("Docker container \"\(c.name)\" is \(c.status)")
            }
        }
        for cert in app.sslCerts {
            if cert.isExpired {
                signals.append("SSL cert expired for \(cert.domain)")
            } else if cert.isWarning {
                signals.append("SSL cert for \(cert.domain) expires in \(cert.daysRemaining) day(s)")
            }
        }
        return signals
    }

    func buildServerContext(app: AppState) -> String {
        guard app.isConnected else {
            return "Connection Status: Disconnected (no active SSH server connected)."
        }
        var lines: [String] = []
        lines.append("Current App Page: \(app.page.title)")
        lines.append("Sudo / Root Mode: \(app.sudoActive ? "ACTIVE (full root access via sudo)" : "standard SSH user")")

        let signals = problemSignals(app: app)
        if signals.isEmpty {
            lines.append("Detected Problem Signals: None in current cached state.")
        } else {
            lines.append("Detected Problem Signals / Warnings:")
            for s in signals.prefix(12) { lines.append("- \(s)") }
        }

        lines.append("Server Label: \(app.serverTitle)")
        lines.append("Host / Port / User: \(app.host):\(app.port) (user: \(app.username))")

        if let h = latestHealth {
            if !h.hostname.isEmpty { lines.append("Hostname: \(h.hostname)") }
            lines.append("OS: \(h.overview.osName) · Kernel: \(h.overview.kernel) · Arch: \(h.overview.arch)")
            if h.overview.publicIP != "—" && !h.overview.publicIP.isEmpty {
                lines.append("Public IP: \(h.overview.publicIP)")
            }
            lines.append("Uptime: \(h.uptime)")
            lines.append("Load Average: \(h.load.map { String(format: "%.2f", $0) }.joined(separator: ", "))")
            lines.append(String(format: "CPU: %.1f%% across %d core(s)", h.cpu, h.overview.cpuCores))
            lines.append(String(format: "RAM: %.1f%% (%@ / %@)", h.ram, Formatters.bytes(h.ramUsedBytes), Formatters.bytes(h.ramTotalBytes)))
            if h.swapTotalBytes > 0 {
                lines.append(String(format: "Swap: %.1f%% (%@ / %@)", h.swapPercent, Formatters.bytes(h.swapUsedBytes), Formatters.bytes(h.swapTotalBytes)))
            }
            lines.append(String(format: "Disk (/): %.1f%%", h.disk))
            lines.append("Services: nginx=\(h.overview.nginxRunning), docker=\(h.overview.dockerRunning), pm2=\(h.overview.pm2Running), mongo=\(h.overview.mongoRunning), redis=\(h.overview.redisRunning), ufw=\(h.overview.ufwActive)")
        }

        if !app.cachedPM2Processes.isEmpty {
            lines.append("PM2 Processes (\(app.cachedPM2Processes.count)):")
            for p in app.cachedPM2Processes.prefix(25) {
                lines.append("- [\(p.id)] \(p.name): status=\(p.status), cpu=\(String(format: "%.1f", p.cpu))%, mem=\(p.memory)MB, restarts=\(p.restarts), mode=\(p.execMode)x\(p.instances), port=\(p.port.isEmpty ? "—" : p.port), cwd=\(p.cwd.isEmpty ? "—" : p.cwd)")
            }
        }

        if !app.cachedDockerContainers.isEmpty {
            lines.append("Docker Containers (\(app.cachedDockerContainers.count)):")
            for c in app.cachedDockerContainers.prefix(25) {
                let ports = c.ports.isEmpty ? "none" : c.ports.joined(separator: ", ")
                lines.append("- \(c.name) (\(c.image)): status=\(c.status), cpu=\(String(format: "%.1f", c.cpu))%, mem=\(c.memory)MB, ports=\(ports)")
            }
        }

        if !app.cachedDockerImages.isEmpty {
            let imgs = app.cachedDockerImages.prefix(12).map { "\($0.ref) (\($0.size))" }.joined(separator: ", ")
            lines.append("Docker Images (\(app.cachedDockerImages.count)): \(imgs)")
        }

        if !app.listeningPorts.isEmpty {
            lines.append("Listening Ports (\(app.listeningPorts.count)):")
            for p in app.listeningPorts.prefix(30) {
                lines.append("- \(p.protocolType) \(p.bindAddress):\(p.port) (\(p.processName), pid=\(p.pid), user=\(p.user))")
            }
        }

        if !app.sslCerts.isEmpty {
            lines.append("SSL Certificates (\(app.sslCerts.count)):")
            for c in app.sslCerts.prefix(15) {
                lines.append("- \(c.domain): \(c.daysRemaining)d remaining (issuer: \(c.issuer))")
            }
        }

        if !app.activeSessions.isEmpty {
            lines.append("Active SSH/Login Sessions (\(app.activeSessions.count)):")
            for s in app.activeSessions.prefix(15) {
                lines.append("- \(s.user) from \(s.fromHost) on \(s.tty) running \(s.what)")
            }
        }

        let allProjects = app.cachedProjectsByPath.values.flatMap { $0.entries }
        if !allProjects.isEmpty {
            var seen = Set<String>()
            let unique = allProjects.filter { seen.insert($0.path).inserted }
            lines.append("Git Projects (\(unique.count)):")
            for pr in unique.prefix(20) {
                lines.append("- \(pr.name) at \(pr.path) (branch: \(pr.branch ?? "—"), stack: \(pr.stack))")
            }
        }

        return lines.joined(separator: "\n")
    }

    // MARK: - Sending Messages

    func sendMessage(_ rawText: String, app: AppState) async {
        let question = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isSending else { return }

        refreshSavedKeyFlags()
        let provider = activeProvider
        let model = activeModel(for: provider)
        let mode = executionMode
        let key = apiKey(for: provider)

        guard !key.isEmpty else {
            app.showToast("Add your \(provider.keyLabel) in Settings first", isError: true)
            return
        }

        let storeKey = ensureStoreKey(app: app)
        var store = userStores[storeKey]!
        var convIdx = store.conversations.firstIndex(where: { $0.id == store.activeConversationId }) ?? 0
        if store.conversations.isEmpty {
            store.conversations.append(AiConversation.empty())
            store.activeConversationId = store.conversations[0].id
            convIdx = 0
        }

        let priorHistory = store.conversations[convIdx].messages
        if store.conversations[convIdx].title.isEmpty || store.conversations[convIdx].title == "New Chat" {
            store.conversations[convIdx].title = question.count > 44 ? String(question.prefix(44)) + "..." : question
        }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        store.conversations[convIdx].updatedAt = nowMs
        store.conversations[convIdx].messages.append(AiChatMessage(role: "user", content: question, ts: nowMs))
        if store.conversations[convIdx].messages.count > Self.maxStoredMsgs {
            let extra = store.conversations[convIdx].messages.count - Self.maxStoredMsgs
            store.conversations[convIdx].messages.removeFirst(extra)
        }
        userStores[storeKey] = store
        draftText = ""
        isSending = true

        if app.isConnected && (lastHealthFetch == nil || Date().timeIntervalSince(lastHealthFetch!) > 8) {
            await refreshSnapshot(app: app, silent: true)
        }

        let serverContext = buildServerContext(app: app)
        let sessionRef = app.session
        let execClosure: (@Sendable (String) async -> (stdout: String, stderr: String, exitCode: Int))?
        if app.isConnected {
            execClosure = { cmd in
                let res = await sessionRef.execAllowFail(cmd, timeout: 60)
                return (stdout: res.stdout, stderr: res.stderr, exitCode: Int(res.status))
            }
        } else {
            execClosure = nil
        }

        var turnLogBlock: String?
        do {
            let result = try await AiChatService.shared.askServerQuestion(
                provider: provider,
                model: model,
                apiKey: key,
                mode: mode,
                question: question,
                history: priorHistory,
                serverContext: serverContext,
                execCommand: execClosure
            )

            let assistantMsg = AiChatMessage(
                role: "assistant",
                content: result.reply,
                ts: Int64(Date().timeIntervalSince1970 * 1000),
                mode: result.mode.rawValue,
                providerLabel: result.providerLabel,
                model: result.model,
                followUps: result.followUps,
                usage: result.usage,
                executedCommands: result.executedCommands
            )

            var updatedStore = userStores[storeKey] ?? store
            if let idx = updatedStore.conversations.firstIndex(where: { $0.id == updatedStore.activeConversationId }) {
                updatedStore.conversations[idx].messages.append(assistantMsg)
                updatedStore.conversations[idx].updatedAt = assistantMsg.ts
                if updatedStore.conversations[idx].messages.count > Self.maxStoredMsgs {
                    let extra = updatedStore.conversations[idx].messages.count - Self.maxStoredMsgs
                    updatedStore.conversations[idx].messages.removeFirst(extra)
                }
                updatedStore.recalculateTotals()
                turnLogBlock = buildTurnLogBlock(store: updatedStore, conv: updatedStore.conversations[idx], userText: question, assistantMsg: assistantMsg, app: app)
            }
            userStores[storeKey] = updatedStore

            if !result.executedCommands.isEmpty && app.isConnected {
                Task { await refreshSnapshot(app: app, silent: true) }
            }
        } catch {
            var updatedStore = userStores[storeKey] ?? store
            if let idx = updatedStore.conversations.firstIndex(where: { $0.id == updatedStore.activeConversationId }) {
                updatedStore.conversations[idx].messages.append(AiChatMessage(
                    role: "assistant",
                    content: error.localizedDescription,
                    isError: true,
                    providerLabel: provider.fullLabel
                ))
            }
            userStores[storeKey] = updatedStore
        }

        isSending = false
        await saveToServer(storeKey: storeKey, app: app, turnLogBlock: turnLogBlock)
    }

    // MARK: - Persistence (Matches Android ~/.serverctl/ai-chat-logs/<user>/)

    func loadHistoryFromServer(app: AppState, force: Bool = false) async {
        guard app.isConnected else { return }
        let key = ensureStoreKey(app: app)
        guard var store = userStores[key] else { return }
        if store.loadedFromServer && !force { return }

        let paths = userLogPaths(username: store.username)
        store.syncStatus = .syncing
        userStores[key] = store

        let cmd = "if [ -f \(paths.historyPath) ]; then cat \(paths.historyPath); fi"
        let res = await app.session.execAllowFailNoSudo(cmd, timeout: 20)

        guard var freshStore = userStores[key] else { return }
        if res.status == 0 {
            let raw = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            if !raw.isEmpty, let data = raw.data(using: .utf8),
               let parsed = try? JSONDecoder().decode(AiUserHistoryFile.self, from: data) {
                let localMsgCount = freshStore.conversations.reduce(0) { $0 + $1.messages.count }
                let localLatest = freshStore.conversations.map(\.updatedAt).max() ?? 0
                if localMsgCount == 0 || force || parsed.updatedAt >= localLatest {
                    applyHistoryFile(parsed, to: &freshStore)
                    UserDefaults.standard.set(data, forKey: localHistoryDefaultsKey(for: key))
                }
            }
            freshStore.loadedFromServer = true
            freshStore.syncStatus = .synced
        } else {
            let errText = res.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            freshStore.syncStatus = .error(errText.isEmpty ? "Unable to read server chat log" : errText)
        }
        userStores[key] = freshStore
    }

    private func saveToServer(storeKey: String, app: AppState, turnLogBlock: String?) async {
        guard var store = userStores[storeKey] else { return }
        store.recalculateTotals()
        userStores[storeKey] = store

        let historyFile = makeHistoryFile(store: store, app: app)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(historyFile),
              let jsonString = String(data: data, encoding: .utf8) else { return }

        // Always persist locally first so chat history & costs survive restarts and SSH drops
        UserDefaults.standard.set(data, forKey: localHistoryDefaultsKey(for: storeKey))

        if !app.isConnected {
            store.syncStatus = .local
            userStores[storeKey] = store
            return
        }

        let paths = userLogPaths(username: store.username)
        let histMarker = safeHeredocMarker(for: jsonString, prefix: "__SRVCTL_HIST_EOF_")
        var cmd = "mkdir -p \(paths.dir) && cat << '\(histMarker)' > \(paths.historyPath).tmp\n\(jsonString)\n\(histMarker)\nmv \(paths.historyPath).tmp \(paths.historyPath)"
        if let block = turnLogBlock {
            let logMarker = safeHeredocMarker(for: block, prefix: "__SRVCTL_LOG_EOF_")
            cmd += " && cat << '\(logMarker)' >> \(paths.logPath)\n\(block)\n\(logMarker)"
        }

        isSyncingLogs = true
        store.syncStatus = .syncing
        userStores[storeKey] = store

        let res = await app.session.execAllowFailNoSudo(cmd, timeout: 25)
        isSyncingLogs = false
        guard var updated = userStores[storeKey] else { return }
        if res.status == 0 {
            updated.loadedFromServer = true
            updated.syncStatus = .synced
        } else {
            let msg = res.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            updated.syncStatus = .error(msg.isEmpty ? "SSH exit \(res.status)" : msg)
        }
        userStores[storeKey] = updated
    }

    func discoverServerUserLogs(app: AppState) async {
        guard app.isConnected else {
            discoveredUserLogs = []
            return
        }
        loadingUserLogs = true
        defer { loadingUserLogs = false }

        let script = """
        seen=""
        for base in "$HOME/.serverctl/ai-chat-logs" /root/.serverctl/ai-chat-logs /home/*/.serverctl/ai-chat-logs /Users/*/.serverctl/ai-chat-logs; do
          [ -d "$base" ] || continue
          for udir in "$base"/*; do
            [ -d "$udir" ] || continue
            rdir=$(cd "$udir" 2>/dev/null && pwd -P || echo "$udir")
            case "$seen" in *"|$rdir|"*) continue;; esac
            seen="$seen|$rdir|"
            uname=$(basename "$udir")
            lfile="$rdir/chat.log"
            hfile="$rdir/history.json"
            lbytes=0; llines=0
            if [ -f "$lfile" ]; then
              lbytes=$(wc -c < "$lfile" 2>/dev/null | tr -d ' ')
              llines=$(wc -l < "$lfile" 2>/dev/null | tr -d ' ')
            fi
            hmeta=""
            if [ -f "$hfile" ]; then
              hmeta=$(tr -d '\\n\\r' < "$hfile" 2>/dev/null | sed -n 's/.*"totals"[[:space:]]*:[[:space:]]*{\\([^}]*\\)}.*/\\1/p')
            fi
            printf '%s\\t%s\\t%s\\t%s\\t%s\\n' "$uname" "$rdir" "$lbytes" "$llines" "$hmeta"
          done
        done
        """
        let res = await app.session.execAllowFailNoSudo(script, timeout: 15)
        var found: [AiServerUserLogEntry] = []
        for rawLine in res.stdout.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let parts = line.components(separatedBy: "\t")
            guard parts.count >= 4 else { continue }
            let uname = parts[0]
            let rdir = parts[1]
            let bytes = Int64(parts[2]) ?? 0
            let lines = Int(parts[3]) ?? 0
            let hmeta = parts.count > 4 ? parts[4] : ""
            found.append(AiServerUserLogEntry(
                username: uname,
                dirPath: rdir,
                logFilePath: "\(rdir)/chat.log",
                bytes: bytes,
                lines: lines,
                totalChats: Self.extractInt(key: "totalChats", from: hmeta),
                totalTokens: Int64(Self.extractInt(key: "totalTokens", from: hmeta)),
                totalCostUsd: Self.extractDouble(key: "totalCostUsd", from: hmeta)
            ))
        }
        discoveredUserLogs = found
    }

    func readServerLogFile(path: String, app: AppState) async -> String {
        guard app.isConnected else { return "Connect to a server to view logs." }
        let safe = path.replacingOccurrences(of: "'", with: "'\\''")
        let res = await app.session.execAllowFailNoSudo("if [ -f '\(safe)' ]; then tail -n 500 '\(safe)'; else echo 'Log file not found.'; fi", timeout: 15)
        if !res.stdout.isEmpty { return res.stdout }
        return res.stderr.isEmpty ? "(Empty log file)" : res.stderr
    }

    private func makeHistoryFile(store: AiUserStore, app: AppState) -> AiUserHistoryFile {
        let trimmedConvs = Array(store.conversations.suffix(Self.maxStoredConvs)).map { conv -> AiConversation in
            var copy = conv
            copy.messages = Array(conv.messages.suffix(Self.maxStoredMsgs)).map { m in
                var mc = m
                if let cmds = m.executedCommands {
                    mc.executedCommands = Array(cmds.prefix(10)).map { ec in
                        var c = ec
                        c.stdout = String(ec.stdout.prefix(1500))
                        c.stderr = String(ec.stderr.prefix(1500))
                        c.error = String(ec.error.prefix(500))
                        return c
                    }
                }
                return mc
            }
            copy.recalculateTotals()
            return copy
        }
        return AiUserHistoryFile(
            version: 1,
            username: store.username,
            serverHost: app.isConnected ? app.host : "local",
            serverName: app.isConnected ? app.serverTitle : "Local",
            updatedAt: Int64(Date().timeIntervalSince1970 * 1000),
            activeConversationId: store.activeConversationId,
            archivedTotals: store.archivedTotals,
            totals: store.totals,
            conversations: trimmedConvs
        )
    }

    private func hydrateLocalStore(_ store: inout AiUserStore) {
        let key = localHistoryDefaultsKey(for: store.storeKey)
        guard let data = UserDefaults.standard.data(forKey: key),
              let parsed = try? JSONDecoder().decode(AiUserHistoryFile.self, from: data) else { return }
        applyHistoryFile(parsed, to: &store)
    }

    private func applyHistoryFile(_ file: AiUserHistoryFile, to store: inout AiUserStore) {
        store.archivedTotals = file.archivedTotals
        if !file.conversations.isEmpty {
            store.conversations = file.conversations.map { c in
                var copy = c
                copy.recalculateTotals()
                return copy
            }
            if file.conversations.contains(where: { $0.id == file.activeConversationId }) {
                store.activeConversationId = file.activeConversationId
            } else {
                store.activeConversationId = store.conversations.last!.id
            }
        }
        store.recalculateTotals()
    }

    private func buildTurnLogBlock(store: AiUserStore, conv: AiConversation, userText: String, assistantMsg: AiChatMessage, app: AppState) -> String {
        let iso = ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: TimeInterval(assistantMsg.ts) / 1000.0))
        let srvHost = app.isConnected ? app.host : "local"
        let u = assistantMsg.usage ?? AiTokenUsage()
        let modeStr = assistantMsg.mode == AiExecutionMode.executable.rawValue ? "executable" : "read_only"
        let exactTag = u.estimated ? "estimated" : "exact"
        var lines: [String] = [
            "========================================================================",
            "[\(iso)] USER=\(store.username) HOST=\(srvHost) CONV=\(conv.id)",
            "PROVIDER=\(assistantMsg.providerLabel ?? "") MODEL=\(assistantMsg.model ?? "") MODE=\(modeStr)",
            "TOKENS: input=\(u.inputTokens) output=\(u.outputTokens) total=\(u.totalTokens) (\(exactTag))",
            "COST: chat=\(AiChatService.formatCostUsd(u.approxCostUsd)) | conv_total=\(AiChatService.formatCostUsd(conv.totalCostUsd)) | user_total=\(AiChatService.formatCostUsd(store.totals.totalCostUsd))",
            "PROMPT:",
            userText.trimmingCharacters(in: .whitespacesAndNewlines)
        ]
        if let cmds = assistantMsg.executedCommands, !cmds.isEmpty {
            lines.append("COMMANDS_EXECUTED (\(cmds.count)):")
            for c in cmds {
                lines.append("$ \(c.command)  [exit=\(c.exitCode), \(c.durationMs)ms]")
                let out = [c.stdout, c.stderr, c.error].filter { !$0.isEmpty }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                if !out.isEmpty {
                    lines.append(String(out.prefix(1200)))
                }
            }
        }
        lines.append("REPLY:")
        lines.append(assistantMsg.content.trimmingCharacters(in: .whitespacesAndNewlines))
        lines.append("========================================================================")
        return lines.joined(separator: "\n")
    }

    private func safeHeredocMarker(for content: String, prefix: String) -> String {
        var marker = "\(prefix)\(Int64(Date().timeIntervalSince1970 * 1000))_\(UUID().uuidString.prefix(6))"
        while content.contains(marker) { marker += "_X" }
        return marker
    }

    private static func extractInt(key: String, from jsonFragment: String) -> Int {
        let pattern = "\"\(key)\"\\s*:\\s*(\\d+)"
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: jsonFragment, range: NSRange(jsonFragment.startIndex..., in: jsonFragment)),
              let range = Range(match.range(at: 1), in: jsonFragment) else { return 0 }
        return Int(jsonFragment[range]) ?? 0
    }

    private static func extractDouble(key: String, from jsonFragment: String) -> Double {
        let pattern = "\"\(key)\"\\s*:\\s*([0-9.eE+-]+)"
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: jsonFragment, range: NSRange(jsonFragment.startIndex..., in: jsonFragment)),
              let range = Range(match.range(at: 1), in: jsonFragment) else { return 0 }
        return Double(jsonFragment[range]) ?? 0
    }
}
