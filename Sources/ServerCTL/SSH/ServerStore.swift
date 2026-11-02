import Foundation

enum SSHAuthMethod: String, Codable, CaseIterable, Identifiable {
    case password = "password"
    case pemKey = "pemKey"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .password: return "Password"
        case .pemKey: return "Private Key (.pem)"
        }
    }

    var icon: String {
        switch self {
        case .password: return "key.fill"
        case .pemKey: return "doc.text.fill"
        }
    }
}

struct SavedServer: Codable, Identifiable, Equatable, Hashable {
    var name: String
    var host: String
    var port: String
    var username: String
    var authMethod: SSHAuthMethod
    var keyPath: String?
    var useSudo: Bool
    var lastConnected: Date
    var color: ServerColor

    var id: String { "\(username)@\(host):\(port)" }
    var account: String { id }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? host : trimmed
    }

    var title: String { displayName }

    var subtitle: String {
        var parts = ["\(username)@\(host)", "port \(port)"]
        if authMethod == .pemKey {
            if let keyPath, !keyPath.isEmpty {
                let fname = URL(fileURLWithPath: keyPath).lastPathComponent
                parts.append(fname.isEmpty ? ".pem" : fname)
            } else {
                parts.append(".pem")
            }
        }
        if useSudo { parts.append("sudo") }
        return parts.joined(separator: " · ")
    }

    var sshCommand: String {
        let u = username.trimmingCharacters(in: .whitespacesAndNewlines)
        var h = host.trimmingCharacters(in: .whitespacesAndNewlines)
        var finalUser = u.isEmpty ? "user" : u
        if h.contains("@") {
            let parts = h.split(separator: "@", maxSplits: 1).map(String.init)
            if parts.count == 2 {
                if u.isEmpty { finalUser = parts[0] }
                h = parts[1]
            }
        }
        let targetHost = h.isEmpty ? "host" : h
        let p = port.trimmingCharacters(in: .whitespacesAndNewlines)
        let portFlag = (!p.isEmpty && p != "22") ? "-p \(p) " : ""
        let target = "\(finalUser)@\(targetHost)"
        if authMethod == .pemKey, let kp = keyPath, !kp.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let key = kp.trimmingCharacters(in: .whitespacesAndNewlines)
            let formattedKey = key.contains(" ") ? "\"\(key)\"" : key
            return "ssh -i \(formattedKey) \(portFlag)\(target)"
        }
        return "ssh \(portFlag)\(target)"
    }

    // hasPassword check removed from view computed property to avoid repeated Keychain security prompts
    var initials: String {
        let parts = username.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        if parts.count >= 2 {
            return String((parts[0].prefix(1) + parts[1].prefix(1))).uppercased()
        }
        let trimmed = displayName.trimmingCharacters(in: .whitespaces)
        return String(trimmed.prefix(2)).uppercased()
    }

    enum CodingKeys: String, CodingKey {
        case name, host, port, username, authMethod, keyPath, useSudo, lastConnected, color
    }

    init(
        name: String,
        host: String,
        port: String,
        username: String,
        authMethod: SSHAuthMethod = .password,
        keyPath: String? = nil,
        useSudo: Bool,
        lastConnected: Date,
        color: ServerColor = .slate
    ) {
        self.name = name
        self.host = host
        self.port = port
        self.username = username
        self.authMethod = authMethod
        self.keyPath = keyPath
        self.useSudo = useSudo
        self.lastConnected = lastConnected
        self.color = color
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        host = try c.decode(String.self, forKey: .host)
        port = try c.decode(String.self, forKey: .port)
        username = try c.decode(String.self, forKey: .username)
        keyPath = try c.decodeIfPresent(String.self, forKey: .keyPath)
        if let decodedMethod = try c.decodeIfPresent(SSHAuthMethod.self, forKey: .authMethod) {
            authMethod = decodedMethod
        } else if let kp = keyPath, !kp.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            authMethod = .pemKey
        } else {
            authMethod = .password
        }
        useSudo = try c.decodeIfPresent(Bool.self, forKey: .useSudo) ?? false
        lastConnected = try c.decodeIfPresent(Date.self, forKey: .lastConnected) ?? Date()
        if let decodedColor = try c.decodeIfPresent(ServerColor.self, forKey: .color) {
            color = decodedColor
        } else if let rawColor = try c.decodeIfPresent(String.self, forKey: .color),
                  let resolved = ServerColor(rawValue: rawColor) {
            color = resolved
        } else {
            color = .slate
        }
    }
}

enum ServerStore {
    private static let key = "stt.savedServers"

    static func load() -> [SavedServer] {
        guard let data = UserDefaults.standard.data(forKey: key),
              var list = try? JSONDecoder().decode([SavedServer].self, from: data) else {
            return migrateLegacy()
        }
        list.sort { $0.lastConnected > $1.lastConnected }
        return list
    }

    static func save(_ list: [SavedServer]) {
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    static func upsert(_ server: SavedServer) -> [SavedServer] {
        var list = load().filter { $0.id != server.id }
        list.insert(server, at: 0)
        if list.count > 40 { list = Array(list.prefix(40)) }
        save(list)
        return list
    }

    static func remove(id: String) -> [SavedServer] {
        let list = load().filter { $0.id != id }
        save(list)
        Keychain.delete(account: id)
        Keychain.delete(account: "sudo:\(id)")
        return list
    }

    private static func migrateLegacy() -> [SavedServer] {
        guard let host = UserDefaults.standard.string(forKey: "stt.host"), !host.isEmpty else {
            return []
        }
        let server = SavedServer(
            name: host,
            host: host,
            port: UserDefaults.standard.string(forKey: "stt.port") ?? "22",
            username: UserDefaults.standard.string(forKey: "stt.user") ?? "",
            authMethod: .password,
            keyPath: nil,
            useSudo: UserDefaults.standard.bool(forKey: "stt.sudo"),
            lastConnected: Date()
        )
        save([server])
        return [server]
    }
}
