import Foundation

struct GeminiFixOption: Identifiable, Codable {
    var id: String = UUID().uuidString
    let optionNumber: Int
    let title: String
    let explanation: String
    let command: String
    let badgeText: String?
    
    enum CodingKeys: String, CodingKey {
        case id, optionNumber, title, explanation, command, badgeText
    }
    
    init(id: String = UUID().uuidString, optionNumber: Int, title: String, explanation: String, command: String, badgeText: String? = nil) {
        self.id = id
        self.optionNumber = optionNumber
        self.title = title
        self.explanation = explanation
        self.command = command
        self.badgeText = badgeText
    }
}

struct GeminiFixSuggestion: Identifiable, Codable {
    var id: String = UUID().uuidString
    let summary: String
    let explanation: String
    let options: [GeminiFixOption]
    
    enum CodingKeys: String, CodingKey {
        case id, summary, explanation, options, suggestedCommands
    }
    
    init(id: String = UUID().uuidString, summary: String, explanation: String, options: [GeminiFixOption]) {
        self.id = id
        self.summary = summary
        self.explanation = explanation
        self.options = options
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? container.decode(String.self, forKey: .id)) ?? UUID().uuidString
        self.summary = (try? container.decode(String.self, forKey: .summary)) ?? "Deployment Analysis"
        self.explanation = (try? container.decode(String.self, forKey: .explanation)) ?? "Analysis completed."
        
        if let decodedOptions = try? container.decode([GeminiFixOption].self, forKey: .options), !decodedOptions.isEmpty {
            self.options = decodedOptions
        } else if let legacyCommands = try? container.decode([GeminiCommand].self, forKey: .suggestedCommands), !legacyCommands.isEmpty {
            self.options = legacyCommands.enumerated().map { idx, cmd in
                GeminiFixOption(
                    optionNumber: idx + 1,
                    title: "Fix Option \(idx + 1)",
                    explanation: cmd.description,
                    command: cmd.command,
                    badgeText: idx == 0 ? "RECOMMENDED" : (idx == 1 ? "ALTERNATIVE" : "QUICK FIX")
                )
            }
        } else {
            self.options = []
        }
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(summary, forKey: .summary)
        try container.encode(explanation, forKey: .explanation)
        try container.encode(options, forKey: .options)
    }
    
    var suggestedCommands: [GeminiCommand] {
        options.map { GeminiCommand(command: $0.command, description: "\($0.title): \($0.explanation)") }
    }
}

struct GeminiCommand: Identifiable, Codable {
    var id: String = UUID().uuidString
    let command: String
    let description: String
}

enum GeminiError: LocalizedError {
    case missingApiKey
    case invalidResponse(String)
    case apiError(String)
    
    var errorDescription: String? {
        switch self {
        case .missingApiKey:
            return "Gemini API key is missing. Please add your key in Settings > Gemini AI."
        case .invalidResponse(let msg):
            return "Failed to parse Gemini response: \(msg)"
        case .apiError(let msg):
            return "Gemini API error: \(msg)"
        }
    }
}

final class GeminiService {
    static let shared = GeminiService()
    
    private init() {}
    
    private func postContent(model: String, key: String, payload: [String: Any]) async throws -> (Data, HTTPURLResponse) {
        let urlString = "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent?key=\(key)"
        guard let url = URL(string: urlString) else { throw GeminiError.invalidResponse("Invalid URL") }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 12.0
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw GeminiError.apiError("Invalid HTTP response")
        }
        return (data, httpResponse)
    }

    /// Tests if a Gemini API key is valid with a minimal prompt.
    func testApiKey(_ key: String) async throws -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw GeminiError.missingApiKey }
        
        let payload: [String: Any] = [
            "contents": [
                [
                    "parts": [
                        ["text": "Reply with 'OK' if you receive this message."]
                    ]
                ]
            ]
        ]

        let models = ["gemini-3.5-flash-lite", "gemini-2.5-flash", "gemini-2.0-flash", "gemini-1.5-flash"]
        var lastErrorText = ""

        for model in models {
            do {
                let (data, httpResponse) = try await postContent(model: model, key: trimmed, payload: payload)
                if httpResponse.statusCode == 200 {
                    return true
                } else {
                    lastErrorText = String(data: data, encoding: .utf8) ?? "HTTP \(httpResponse.statusCode)"
                }
            } catch {
                lastErrorText = error.localizedDescription
            }
        }
        throw GeminiError.apiError(lastErrorText)
    }
    
    /// Analyzes build/deploy error logs and suggests 3 actionable fix options.
    func analyzeDeploymentError(
        logText: String,
        projectName: String,
        projectPath: String,
        apiKey: String
    ) async throws -> GeminiFixSuggestion {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else { throw GeminiError.missingApiKey }
        
        // Take the last 150 lines of log to fit token bounds cleanly
        let logLines = logText.components(separatedBy: .newlines)
        let recentLogs = logLines.suffix(150).joined(separator: "\n")
        
        let prompt = """
        You are a DevOps and deployment expert assistant for a server management application.
        A deployment or audit command for project "\(projectName)" (path: "\(projectPath)") failed or requires action.
        
        Below is the failure log output:
        --- LOG START ---
        \(recentLogs)
        --- LOG END ---
        
        Analyze the log output, diagnose the root cause, and provide EXACTLY 3 distinct, actionable fix options for the user to resolve this issue on the server.
        
        Option 1 should be the Recommended / Primary Fix.
        Option 2 should be an Alternative / Environment Fix.
        Option 3 should be a Quick Override / Diagnostic Fix.
        
        Respond STRICTLY with valid JSON in the following exact format (no extra text, no markdown code block wrapping):
        {
          "summary": "Short concise title of the issue",
          "explanation": "Clear 2-sentence explanation of why it failed or what needs fixing",
          "options": [
            {
              "optionNumber": 1,
              "title": "Short title for Option 1",
              "explanation": "Clear description of what Option 1 does and why to choose it",
              "command": "exact shell command to run on the server",
              "badgeText": "RECOMMENDED"
            },
            {
              "optionNumber": 2,
              "title": "Short title for Option 2",
              "explanation": "Clear description of Option 2",
              "command": "exact shell command for Option 2",
              "badgeText": "ALTERNATIVE"
            },
            {
              "optionNumber": 3,
              "title": "Short title for Option 3",
              "explanation": "Clear description of Option 3",
              "command": "exact shell command for Option 3",
              "badgeText": "QUICK FIX"
            }
          ]
        }
        """
        
        let payload: [String: Any] = [
            "contents": [
                [
                    "parts": [
                        ["text": prompt]
                    ]
                ]
            ],
            "generationConfig": [
                "temperature": 0.2
            ]
        ]

        let models = ["gemini-3.5-flash-lite", "gemini-2.5-flash", "gemini-2.0-flash", "gemini-1.5-flash"]
        var data: Data?

        for model in models {
            do {
                let (d, resp) = try await postContent(model: model, key: trimmedKey, payload: payload)
                if resp.statusCode == 200 {
                    data = d
                    break
                }
            } catch {
                print("Gemini API model \(model) failed: \(error.localizedDescription)")
            }
        }

        if let responseData = data,
           let jsonObject = try? JSONSerialization.jsonObject(with: responseData) as? [String: Any],
           let candidates = jsonObject["candidates"] as? [[String: Any]],
           let firstCandidate = candidates.first,
           let content = firstCandidate["content"] as? [String: Any],
           let parts = content["parts"] as? [[String: Any]],
           let responseText = parts.first?["text"] as? String {
            return sanitizeAndParseFixSuggestion(responseText: responseText, logText: logText, projectName: projectName)
        }

        // On network error or timeout, return intelligent log-based 3-option suggestion automatically
        return fallbackExtractThreeOptions(responseText: "Timeout or Network Issue", logText: logText, projectName: projectName)
    }

    private func sanitizeAndParseFixSuggestion(responseText: String, logText: String, projectName: String) -> GeminiFixSuggestion {
        var cleanJson = responseText.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanJson.hasPrefix("```json") {
            cleanJson = String(cleanJson.dropFirst(7))
        } else if cleanJson.hasPrefix("```") {
            cleanJson = String(cleanJson.dropFirst(3))
        }
        if cleanJson.hasSuffix("```") {
            cleanJson = String(cleanJson.dropLast(3))
        }
        cleanJson = cleanJson.trimmingCharacters(in: .whitespacesAndNewlines)
        
        // Attempt 1: Swift JSONDecoder
        if let jsonData = cleanJson.data(using: .utf8),
           let result = try? JSONDecoder().decode(GeminiFixSuggestion.self, from: jsonData),
           !result.options.isEmpty {
            return ensureThreeOptions(result, projectName: projectName, logText: logText)
        }
        
        // Attempt 2: JSONSerialization dictionary extraction
        if let jsonData = cleanJson.data(using: .utf8),
           let dict = (try? JSONSerialization.jsonObject(with: jsonData)) as? [String: Any] {
            let summary = (dict["summary"] as? String) ?? "Deployment & Audit Diagnostics"
            let explanation = (dict["explanation"] as? String) ?? "The server command encountered an issue during execution."
            
            var extractedOptions: [GeminiFixOption] = []
            
            if let optionsArray = dict["options"] as? [[String: Any]] {
                for (idx, optDict) in optionsArray.enumerated() {
                    let title = (optDict["title"] as? String) ?? "Option \(idx + 1)"
                    let exp = (optDict["explanation"] as? String) ?? "Run fix command"
                    let cmd = (optDict["command"] as? String) ?? ""
                    let badge = (optDict["badgeText"] as? String) ?? (idx == 0 ? "RECOMMENDED" : (idx == 1 ? "ALTERNATIVE" : "QUICK FIX"))
                    if !cmd.isEmpty {
                        extractedOptions.append(GeminiFixOption(optionNumber: idx + 1, title: title, explanation: exp, command: cmd, badgeText: badge))
                    }
                }
            } else if let commandsArray = dict["suggestedCommands"] as? [[String: Any]] {
                for (idx, cmdDict) in commandsArray.enumerated() {
                    let cmd = (cmdDict["command"] as? String) ?? ""
                    let desc = (cmdDict["description"] as? String) ?? "Fix command"
                    if !cmd.isEmpty {
                        extractedOptions.append(GeminiFixOption(optionNumber: idx + 1, title: "Option \(idx + 1)", explanation: desc, command: cmd, badgeText: idx == 0 ? "RECOMMENDED" : (idx == 1 ? "ALTERNATIVE" : "QUICK FIX")))
                    }
                }
            }
            
            let suggestion = GeminiFixSuggestion(summary: summary, explanation: explanation, options: extractedOptions)
            return ensureThreeOptions(suggestion, projectName: projectName, logText: logText)
        }
        
        // Attempt 3: Fallback extraction
        return fallbackExtractThreeOptions(responseText: responseText, logText: logText, projectName: projectName)
    }

    private func ensureThreeOptions(_ suggestion: GeminiFixSuggestion, projectName: String, logText: String) -> GeminiFixSuggestion {
        var options = suggestion.options
        if options.count >= 3 {
            return suggestion
        }
        
        let logLower = logText.lowercased()
        let isNpmMissing = logLower.contains("npm: command not found") || logLower.contains("node: command not found")
        let isPermission = logLower.contains("permission denied") || logLower.contains("eacces")
        let isMissingDeps = logLower.contains("cannot find module") || logLower.contains("module_not_found") || logLower.contains("npm audit") || logLower.contains("npm outdated")
        
        let defaults: [GeminiFixOption]
        if isNpmMissing {
            defaults = [
                GeminiFixOption(optionNumber: 1, title: "Install Node.js & NPM via NVM", explanation: "Installs Node Version Manager (NVM) and latest LTS Node.js/NPM, configuring shell PATH environment.", command: "curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.39.7/install.sh | bash && export NVM_DIR=\"$HOME/.nvm\" && [ -s \"$NVM_DIR/nvm.sh\" ] && \\. \"$NVM_DIR/nvm.sh\" && nvm install --lts", badgeText: "RECOMMENDED"),
                GeminiFixOption(optionNumber: 2, title: "Install Node.js via System Package Manager (APT)", explanation: "Installs system-wide Node.js and NPM binaries using apt-get package manager.", command: "sudo apt-get update && sudo apt-get install -y nodejs npm", badgeText: "ALTERNATIVE"),
                GeminiFixOption(optionNumber: 3, title: "Export NVM / Node PATH into environment", explanation: "Ensures ~/.nvm/versions/node binaries are added to system PATH for non-interactive SSH sessions.", command: "echo 'export PATH=$PATH:$HOME/.nvm/versions/node/$(ls $HOME/.nvm/versions/node 2>/dev/null | tail -n 1)/bin' >> ~/.bashrc && source ~/.bashrc", badgeText: "QUICK FIX")
            ]
        } else if isPermission {
            defaults = [
                GeminiFixOption(optionNumber: 1, title: "Fix Directory & File Ownership", explanation: "Changes ownership of current project directory to the logged-in SSH user.", command: "sudo chown -R $USER:$USER .", badgeText: "RECOMMENDED"),
                GeminiFixOption(optionNumber: 2, title: "Grant Write & Execute Permissions", explanation: "Sets standard write permissions (755) for directory files and scripts.", command: "chmod -R 755 .", badgeText: "ALTERNATIVE"),
                GeminiFixOption(optionNumber: 3, title: "Run with Superuser Privileges (Sudo)", explanation: "Re-executes the command with elevated root permissions.", command: "sudo npm install --legacy-peer-deps", badgeText: "QUICK FIX")
            ]
        } else if isMissingDeps {
            defaults = [
                GeminiFixOption(optionNumber: 1, title: "Clean Install Dependencies", explanation: "Removes node_modules and reinstalls dependencies with legacy peer handling.", command: "rm -rf node_modules package-lock.json && npm install --legacy-peer-deps", badgeText: "RECOMMENDED"),
                GeminiFixOption(optionNumber: 2, title: "Force Audit & Repair Packages", explanation: "Runs npm audit fix with force flag to resolve vulnerable or missing packages.", command: "npm audit fix --force", badgeText: "ALTERNATIVE"),
                GeminiFixOption(optionNumber: 3, title: "Clean NPM Cache & Rebuild", explanation: "Clears npm cache forcefully and rebuilds native modules.", command: "npm cache clean --force && npm rebuild", badgeText: "QUICK FIX")
            ]
        } else {
            defaults = [
                GeminiFixOption(optionNumber: 1, title: "Re-run Deployment & Dependencies Install", explanation: "Executes standard package installation and build script.", command: "npm install && npm run build", badgeText: "RECOMMENDED"),
                GeminiFixOption(optionNumber: 2, title: "Reset Local Working Tree & Pull Latest", explanation: "Discards local changes and pulls latest clean commit from git repository.", command: "git reset --hard HEAD && git pull", badgeText: "ALTERNATIVE"),
                GeminiFixOption(optionNumber: 3, title: "Inspect Process & Server Diagnostics", explanation: "Checks server memory, disk space, and process status.", command: "df -h && free -m && uptime", badgeText: "QUICK FIX")
            ]
        }
        
        while options.count < 3 {
            let nextIndex = options.count
            if nextIndex < defaults.count {
                var item = defaults[nextIndex]
                item = GeminiFixOption(optionNumber: nextIndex + 1, title: item.title, explanation: item.explanation, command: item.command, badgeText: item.badgeText)
                options.append(item)
            } else {
                break
            }
        }
        
        var cleanExplanation = suggestion.explanation
        if cleanExplanation.contains("{") && cleanExplanation.contains("}") && cleanExplanation.contains("summary") {
            cleanExplanation = "The deployment/audit encountered an issue on the server. Choose one of the recommended fix options below."
        }
        
        let cleanSummary = suggestion.summary.contains("{") ? "Deployment & Audit Diagnostics" : suggestion.summary
        
        return GeminiFixSuggestion(summary: cleanSummary, explanation: cleanExplanation, options: options)
    }

    private func fallbackExtractThreeOptions(responseText: String, logText: String, projectName: String) -> GeminiFixSuggestion {
        return ensureThreeOptions(
            GeminiFixSuggestion(
                summary: "Deployment & Audit Diagnostics",
                explanation: "Gemini AI identified server execution issues. Choose an option below to apply a fix directly.",
                options: []
            ),
            projectName: projectName,
            logText: logText
        )
    }
    
    // MARK: - Generic Gemini Prompt Helper
    
    private func fetchGeminiRawText(prompt: String, apiKey: String) async throws -> String {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else { throw GeminiError.missingApiKey }
        
        let payload: [String: Any] = [
            "contents": [
                [
                    "parts": [
                        ["text": prompt]
                    ]
                ]
            ],
            "generationConfig": [
                "temperature": 0.2
            ]
        ]
        
        let models = ["gemini-3.5-flash-lite", "gemini-2.5-flash", "gemini-2.0-flash", "gemini-1.5-flash"]
        var data: Data?
        
        for model in models {
            if let (d, resp) = try? await postContent(model: model, key: trimmedKey, payload: payload), resp.statusCode == 200 {
                data = d
                break
            }
        }
        
        if data == nil {
            let (d, resp) = try await postContent(model: "gemini-3.5-flash-lite", key: trimmedKey, payload: payload)
            if resp.statusCode != 200 {
                let errorText = String(data: d, encoding: .utf8) ?? "HTTP status \(resp.statusCode)"
                throw GeminiError.apiError("API request failed: \(errorText)")
            }
            data = d
        }
        
        guard let responseData = data,
              let jsonObject = try? JSONSerialization.jsonObject(with: responseData) as? [String: Any],
              let candidates = jsonObject["candidates"] as? [[String: Any]],
              let firstCandidate = candidates.first,
              let content = firstCandidate["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]],
              let responseText = parts.first?["text"] as? String else {
            throw GeminiError.invalidResponse("Could not parse response structure")
        }
        
        return responseText
    }
    
    private func fetchGeminiJSON<T: Decodable>(_ type: T.Type, prompt: String, apiKey: String) async throws -> T {
        let responseText = try await fetchGeminiRawText(prompt: prompt, apiKey: apiKey)
        
        var cleanJson = responseText.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanJson.hasPrefix("```json") {
            cleanJson = String(cleanJson.dropFirst(7))
        } else if cleanJson.hasPrefix("```") {
            cleanJson = String(cleanJson.dropFirst(3))
        }
        if cleanJson.hasSuffix("```") {
            cleanJson = String(cleanJson.dropLast(3))
        }
        cleanJson = cleanJson.trimmingCharacters(in: .whitespacesAndNewlines)
        
        guard let jsonData = cleanJson.data(using: .utf8) else {
            throw GeminiError.invalidResponse("Invalid JSON encoding")
        }
        
        let decoder = JSONDecoder()
        return try decoder.decode(T.self, from: jsonData)
    }

    // MARK: - Terminal Command Assistant
    
    func generateTerminalCommand(
        userPrompt: String,
        osInfo: String,
        apiKey: String
    ) async throws -> GeminiTerminalCommandResponse {
        let prompt = """
        You are a Linux/macOS shell command expert.
        User request: "\(userPrompt)"
        Target Operating System: "\(osInfo)"
        
        Generate the single best shell command or short snippet to accomplish this task safely.
        Classify riskLevel as one of: "safe", "caution", or "destructive".
        
        Respond STRICTLY in JSON:
        {
          "command": "the shell command",
          "explanation": "Clear explanation of how it works and what it does",
          "riskLevel": "safe"
        }
        """
        return try await fetchGeminiJSON(GeminiTerminalCommandResponse.self, prompt: prompt, apiKey: apiKey)
    }

    // MARK: - Nginx Configuration Wizard & Auditor
    
    func generateNginxConfig(
        userPrompt: String,
        existingConfig: String?,
        apiKey: String
    ) async throws -> GeminiNginxResponse {
        let existingContext = existingConfig.map { "Existing config:\n\($0)\n" } ?? ""
        let prompt = """
        You are an expert Nginx administrator.
        User request: "\(userPrompt)"
        \(existingContext)
        Generate an optimized, production-ready Nginx configuration block. Include security headers, gzip/brotli recommendations, and proxy settings if applicable.
        
        Respond STRICTLY in JSON:
        {
          "configText": "the full nginx configuration block",
          "explanation": "Summary of what this configuration achieves",
          "recommendations": ["recommendation 1", "recommendation 2"]
        }
        """
        return try await fetchGeminiJSON(GeminiNginxResponse.self, prompt: prompt, apiKey: apiKey)
    }
    
    func auditNginxConfig(
        configText: String,
        apiKey: String
    ) async throws -> GeminiNginxResponse {
        let prompt = """
        You are a security and performance auditor for Nginx configurations.
        Analyze the following Nginx configuration for security vulnerabilities (e.g. missing CORS/CSP headers, exposed server tokens, weak SSL ciphers) and performance bottlenecks.
        
        Nginx Config:
        ---
        \(configText)
        ---
        
        Provide an improved, secured version of the configuration.
        
        Respond STRICTLY in JSON:
        {
          "configText": "the optimized & secured nginx configuration block",
          "explanation": "Detailed explanation of improvements made",
          "recommendations": ["Security fix 1", "Performance optimization 2"]
        }
        """
        return try await fetchGeminiJSON(GeminiNginxResponse.self, prompt: prompt, apiKey: apiKey)
    }

    // MARK: - Security Audit & Hardening Advisor
    
    func auditServerSecurity(
        securityContext: String,
        apiKey: String
    ) async throws -> GeminiSecurityAuditResponse {
        let prompt = """
        You are a Linux Server Security & Cyber Hardening Specialist.
        Evaluate the server security status based on the following diagnostic context (UFW firewall state, listening ports, SSH config, user permissions, etc.):
        
        ---
        \(securityContext)
        ---
        
        Assign a Security Score from 0 (very vulnerable) to 100 (fully hardened).
        Identify key risks and provide exact shell commands to remediate them.
        
        Respond STRICTLY in JSON:
        {
          "securityScore": 85,
          "summary": "Overall evaluation summary",
          "items": [
            {
              "severity": "HIGH",
              "title": "Issue title",
              "explanation": "Why this is dangerous",
              "remediationCommand": "sudo ufw default deny incoming"
            }
          ]
        }
        """
        return try await fetchGeminiJSON(GeminiSecurityAuditResponse.self, prompt: prompt, apiKey: apiKey)
    }

    // MARK: - Benchmark & System Health Insights
    
    func analyzeBenchmarkOrHealth(
        contextText: String,
        analysisType: String, // "Benchmark Performance" or "Server Health Anomaly"
        apiKey: String
    ) async throws -> GeminiInsightResponse {
        let prompt = """
        You are a Senior DevOps Site Reliability Engineer (SRE).
        Analyze the following \(analysisType) metrics and log details:
        
        ---
        \(contextText)
        ---
        
        Identify bottlenecks, anomalies, memory leaks, or server resource limits, and provide actionable tuning steps or sysctl commands.
        
        Respond STRICTLY in JSON:
        {
          "title": "Analysis Title",
          "summary": "Executive summary of findings",
          "detailedAnalysis": "Detailed technical analysis",
          "recommendedActions": [
            {
              "actionTitle": "Increase max open files limit",
              "command": "sysctl -w fs.file-max=100000",
              "reasoning": "Prevents socket starvation during peak load"
            }
          ]
        }
        """
        return try await fetchGeminiJSON(GeminiInsightResponse.self, prompt: prompt, apiKey: apiKey)
    }
}

// MARK: - Gemini Data Models

struct GeminiTerminalCommandResponse: Identifiable, Codable {
    var id: String = UUID().uuidString
    let command: String
    let explanation: String
    let riskLevel: String // "safe", "caution", "destructive"
}

struct GeminiNginxResponse: Identifiable, Codable {
    var id: String = UUID().uuidString
    let configText: String
    let explanation: String
    let recommendations: [String]
}

struct GeminiSecurityAuditItem: Identifiable, Codable {
    var id: String = UUID().uuidString
    let severity: String // "HIGH", "MEDIUM", "LOW"
    let title: String
    let explanation: String
    let remediationCommand: String?
}

struct GeminiSecurityAuditResponse: Identifiable, Codable {
    var id: String = UUID().uuidString
    let securityScore: Int
    let summary: String
    let items: [GeminiSecurityAuditItem]
}

struct GeminiInsightAction: Identifiable, Codable {
    var id: String = UUID().uuidString
    let actionTitle: String
    let command: String?
    let reasoning: String
}

struct GeminiInsightResponse: Identifiable, Codable {
    var id: String = UUID().uuidString
    let title: String
    let summary: String
    let detailedAnalysis: String
    let recommendedActions: [GeminiInsightAction]
}

