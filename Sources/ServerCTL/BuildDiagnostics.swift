import Foundation

struct BuildDiagnostics {
    static func analyzeBuildLog(_ log: String) -> [BuildDiagnosticIssue] {
        var issues: [BuildDiagnosticIssue] = []

        // 1. Missing Module / Package
        if let moduleMatch = findMissingModule(log) {
            issues.append(BuildDiagnosticIssue(
                title: "Missing Dependency: '\(moduleMatch)'",
                description: "The build failed because NPM package or module '\(moduleMatch)' could not be resolved.",
                suggestedFix: "Run 'npm install \(moduleMatch)' on the server or add it to package.json.",
                fixAction: .installPackage(moduleMatch),
                snippet: extractSnippet(log, keyword: moduleMatch)
            ))
        }

        // 2. JavaScript Heap Out of Memory
        if log.contains("JavaScript heap out of memory") || log.contains("Allocation failed") {
            issues.append(BuildDiagnosticIssue(
                title: "Node.js Heap Out of Memory",
                description: "The build process exceeded default Node.js V8 memory allocation limit.",
                suggestedFix: "Increase Node memory limit using NODE_OPTIONS=--max-old-space-size=4096 during build.",
                fixAction: .increaseNodeMemory,
                snippet: extractSnippet(log, keyword: "heap out of memory")
            ))
        }

        // 3. ERESOLVE / Peer Dependency Conflict
        if log.contains("ERESOLVE") || log.contains("Could not resolve dependency") {
            issues.append(BuildDiagnosticIssue(
                title: "NPM Dependency Resolution Conflict (ERESOLVE)",
                description: "NPM could not resolve conflicting peer dependency trees.",
                suggestedFix: "Clean node_modules & lockfile and reinstall with --legacy-peer-deps.",
                fixAction: .cleanCacheAndReinstall,
                snippet: extractSnippet(log, keyword: "ERESOLVE")
            ))
        }

        // 4. TypeScript Compile Error
        if log.contains("error TS") || log.contains("Type error:") {
            issues.append(BuildDiagnosticIssue(
                title: "TypeScript Compilation Failure",
                description: "Type checking failed during build step.",
                suggestedFix: "Fix type errors indicated in output or inspect local compiler config.",
                fixAction: .none,
                snippet: extractSnippet(log, keyword: "TS")
            ))
        }

        // 5. Missing Environment Variables
        if log.contains("process.env") || log.contains("Environment variable") || log.contains(".env") {
            if log.contains("is missing") || log.contains("not defined") || log.contains("required") {
                issues.append(BuildDiagnosticIssue(
                    title: "Missing Environment Variable",
                    description: "Application configuration relies on environment variables missing from .env.",
                    suggestedFix: "Open project Environment tab and verify required .env keys.",
                    fixAction: .editEnv,
                    snippet: extractSnippet(log, keyword: "env")
                ))
            }
        }

        // Fallback generic issue if build failed but no specific pattern matched
        if issues.isEmpty {
            issues.append(BuildDiagnosticIssue(
                title: "Build Command Exit Error",
                description: "Build execution stopped with non-zero exit status.",
                suggestedFix: "Clean node_modules and retry build with fresh installation.",
                fixAction: .cleanCacheAndReinstall,
                snippet: extractSnippet(log, keyword: "ERR!")
            ))
        }

        return issues
    }

    static func analyzeContainerCrash(name: String, type: String, status: String, restarts: Int, logs: String) -> ContainerCrashDiagnostic {
        var cause = "Unknown runtime crash or early exit."
        var recFix = "Inspect stderr log output and application environment variables."

        if logs.contains("EADDRINUSE") {
            cause = "Port conflict (EADDRINUSE): Another service is already listening on the configured port."
            recFix = "Change application PORT environment variable or stop conflicting process."
        } else if logs.contains("ERR_MODULE_NOT_FOUND") || logs.contains("Cannot find module") {
            cause = "Missing Node.js module or entrypoint script file."
            recFix = "Run 'npm install' or verify start script file path."
        } else if logs.contains("ECONNREFUSED") {
            cause = "Database / Service Connection Failure (ECONNREFUSED)."
            recFix = "Ensure target database container/service (Mongo/Postgres/Redis) is running and accessible."
        } else if logs.contains("JavaScript heap out of memory") || logs.contains("SIGKILL") {
            cause = "Out of Memory (OOM) crash or SIGKILL by kernel."
            recFix = "Increase container memory limit or optimize memory leaks."
        } else if logs.contains("EACCES") || logs.contains("Permission denied") {
            cause = "Permission Denied (EACCES) accessing file system path."
            recFix = "Adjust directory ownership (chown/chmod) or check service user rights."
        } else if logs.contains("UnhandledPromiseRejection") || logs.contains("Uncaught Exception") {
            cause = "Unhandled exception or promise rejection during startup."
            recFix = "Check application error stack trace below and review global exception handlers."
        }

        let tail = logs.split(separator: "\n").suffix(20).joined(separator: "\n")

        return ContainerCrashDiagnostic(
            id: name,
            name: name,
            type: type,
            status: status,
            restarts: restarts,
            exitCode: extractExitCode(logs),
            lastLogTail: tail.isEmpty ? "No recent log output recorded." : tail,
            possibleCause: cause,
            recommendedFix: recFix
        )
    }

    private static func findMissingModule(_ log: String) -> String? {
        let patterns = [
            "Cannot find module ['\"]([^'\"]+)['\"]",
            "Can't resolve ['\"]([^'\"]+)['\"]",
            "Module not found: Error: Can't resolve '([^']+)'"
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: []),
               let match = regex.firstMatch(in: log, options: [], range: NSRange(log.startIndex..., in: log)),
               let range = Range(match.range(at: 1), in: log) {
                let pkg = String(log[range])
                if !pkg.hasPrefix(".") && !pkg.hasPrefix("/") {
                    return pkg
                }
            }
        }
        return nil
    }

    private static func extractSnippet(_ log: String, keyword: String) -> String {
        let lines = log.split(separator: "\n")
        var matched: [String] = []
        for line in lines {
            if line.localizedCaseInsensitiveContains(keyword) || line.contains("ERR!") || line.contains("Error") {
                matched.append(String(line))
                if matched.count >= 6 { break }
            }
        }
        if matched.isEmpty {
            return String(lines.suffix(6).joined(separator: "\n"))
        }
        return matched.joined(separator: "\n")
    }

    private static func extractExitCode(_ logs: String) -> String {
        if let regex = try? NSRegularExpression(pattern: "exit (code |status )?(\\d+)", options: [.caseInsensitive]),
           let match = regex.firstMatch(in: logs, options: [], range: NSRange(logs.startIndex..., in: logs)),
           let range = Range(match.range(at: 2), in: logs) {
            return String(logs[range])
        }
        return "1"
    }
}
