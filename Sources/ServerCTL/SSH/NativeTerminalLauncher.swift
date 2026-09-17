import Foundation
import AppKit

struct NativeTerminalLauncher {
    static func launch(
        host: String,
        port: String,
        username: String,
        workingDirectory: String? = nil,
        controlPath: String? = nil,
        keyPath: String? = nil
    ) {
        let cleanHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanPort = port.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "22" : port.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
        
        guard !cleanHost.isEmpty, !cleanUser.isEmpty else { return }

        var sshOpts = "-t -p \(cleanPort)"
        if let controlPath, !controlPath.isEmpty, FileManager.default.fileExists(atPath: controlPath) {
            sshOpts += " -o ControlPath='\(controlPath)'"
        } else if let keyPath, !keyPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let expanded = (keyPath.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).expandingTildeInPath
            sshOpts += " -i '\(expanded)' -o IdentitiesOnly=yes"
        }

        let dir = workingDirectory?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let targetCmd: String
        if !dir.isEmpty {
            let safeDir = dir.replacingOccurrences(of: "'", with: "'\\''")
            targetCmd = "cd '\(safeDir)' 2>/dev/null || true; exec ${SHELL:-/bin/bash} -l"
        } else {
            targetCmd = "exec ${SHELL:-/bin/bash} -l"
        }

        let fullSSHCommand = "ssh \(sshOpts) \(cleanUser)@\(cleanHost) \"\(targetCmd)\""
        
        let safeAppleScriptCmd = fullSSHCommand
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")

        let appleScript = """
        tell application "Terminal"
            do script "\(safeAppleScriptCmd)"
            activate
        end tell
        """

        DispatchQueue.global(qos: .userInitiated).async {
            var error: NSDictionary?
            if let scriptObject = NSAppleScript(source: appleScript) {
                scriptObject.executeAndReturnError(&error)
                if let error = error {
                    print("[NativeTerminalLauncher] AppleScript Error: \(error)")
                }
            }
        }
    }
}
