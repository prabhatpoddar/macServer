import Foundation

struct GeminiFixSuggestion: Identifiable, Codable {
    var id: String = UUID().uuidString
    let summary: String
    let explanation: String
    let suggestedCommands: [GeminiCommand]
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
        request.timeoutInterval = 20.0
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

        let models = ["gemini-3.6-flash", "gemini-1.5-flash", "gemini-2.0-flash"]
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
    
    /// Analyzes build/deploy error logs and suggests fix commands.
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
        A deployment command for project "\(projectName)" (path: "\(projectPath)") failed.
        
        Below is the failure log output:
        --- LOG START ---
        \(recentLogs)
        --- LOG END ---
        
        Analyze the failure log, diagnose the root cause, and provide actionable resolution steps with exact shell commands to fix the issue on the server.
        
        Respond STRICTLY with valid JSON in the following exact format (no extra text, no markdown code block wrapping):
        {
          "summary": "Short title of the issue",
          "explanation": "Detailed explanation of why the build/deployment failed",
          "suggestedCommands": [
            {
              "command": "shell command to run, e.g. npm install --legacy-peer-deps",
              "description": "Short explanation of what this command will fix"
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

        let models = ["gemini-3.6-flash", "gemini-1.5-flash", "gemini-2.0-flash"]
        var data: Data?

        for model in models {
            if let (d, resp) = try? await postContent(model: model, key: trimmedKey, payload: payload), resp.statusCode == 200 {
                data = d
                break
            }
        }

        if data == nil {
            // Fallback attempt to get explicit error message from primary model
            let (d, resp) = try await postContent(model: "gemini-3.6-flash", key: trimmedKey, payload: payload)
            if resp.statusCode != 200 {
                let errorText = String(data: d, encoding: .utf8) ?? "HTTP status \(resp.statusCode)"
                throw GeminiError.apiError("API request failed: \(errorText)")
            }
            data = d
        }

        guard let responseData = data else {
            throw GeminiError.apiError("No response from Gemini API")
        }
        
        guard let jsonObject = try? JSONSerialization.jsonObject(with: responseData) as? [String: Any],
              let candidates = jsonObject["candidates"] as? [[String: Any]],
              let firstCandidate = candidates.first,
              let content = firstCandidate["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]],
              let responseText = parts.first?["text"] as? String else {
            throw GeminiError.invalidResponse("Could not parse response structure")
        }
        
        // Clean JSON formatting if model wrapped response in markdown code blocks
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
            throw GeminiError.invalidResponse("Invalid JSON string encoding")
        }
        
        do {
            let decoder = JSONDecoder()
            let result = try decoder.decode(GeminiFixSuggestion.self, from: jsonData)
            return result
        } catch {
            return GeminiFixSuggestion(
                summary: "Deployment Error Analysis",
                explanation: responseText,
                suggestedCommands: []
            )
        }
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
        
        let models = ["gemini-3.6-flash", "gemini-1.5-flash", "gemini-2.0-flash"]
        var data: Data?
        
        for model in models {
            if let (d, resp) = try? await postContent(model: model, key: trimmedKey, payload: payload), resp.statusCode == 200 {
                data = d
                break
            }
        }
        
        if data == nil {
            let (d, resp) = try await postContent(model: "gemini-3.6-flash", key: trimmedKey, payload: payload)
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

