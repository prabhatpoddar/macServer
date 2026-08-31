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
}
