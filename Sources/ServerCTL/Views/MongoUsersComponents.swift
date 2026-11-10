import SwiftUI
import AppKit

// MARK: - Built-in MongoDB Roles Reference
struct MongoBuiltinRole: Identifiable, Hashable {
    var id: String { name }
    var name: String
    var description: String
    var isAdminOnly: Bool

    static let allRoles: [MongoBuiltinRole] = [
        // Database User Roles
        MongoBuiltinRole(name: "readWrite", description: "Read & modify data on the assigned database (Standard App User)", isAdminOnly: false),
        MongoBuiltinRole(name: "read", description: "Read-only access to all collections on the assigned database", isAdminOnly: false),
        MongoBuiltinRole(name: "dbAdmin", description: "Manage database indexes, statistics, and collections", isAdminOnly: false),
        MongoBuiltinRole(name: "userAdmin", description: "Create and manage users & custom roles on this database", isAdminOnly: false),
        MongoBuiltinRole(name: "dbOwner", description: "Complete database owner (combines readWrite, dbAdmin & userAdmin)", isAdminOnly: false),

        // Cluster & Superuser Roles (admin DB)
        MongoBuiltinRole(name: "root", description: "Complete superuser access with full cluster & database privileges", isAdminOnly: true),
        MongoBuiltinRole(name: "readWriteAnyDatabase", description: "Read and write across all databases on this MongoDB server", isAdminOnly: true),
        MongoBuiltinRole(name: "readAnyDatabase", description: "Read-only access across all databases on this MongoDB server", isAdminOnly: true),
        MongoBuiltinRole(name: "userAdminAnyDatabase", description: "Manage users and roles across all databases", isAdminOnly: true),
        MongoBuiltinRole(name: "dbAdminAnyDatabase", description: "Manage indexes & schemas across all databases", isAdminOnly: true),
        MongoBuiltinRole(name: "clusterAdmin", description: "Cluster management, profiling, replication & sharding", isAdminOnly: true)
    ]
}

// MARK: - MongoDB Users & Access Management View

struct MongoUsersPane: View {
    @EnvironmentObject var app: AppState
    let instance: MongoInstance?
    let databases: [MongoDatabase]
    let users: [MongoUser]
    let loading: Bool
    var isAuthError: Bool = false
    @Binding var username: String
    @Binding var password: String
    @Binding var authDB: String
    var onAuthenticate: (() -> Void)? = nil

    var onRefresh: () -> Void
    var onAddUser: () -> Void
    var onEditUser: (MongoUser) -> Void
    var onDeleteUser: (MongoUser) -> Void
    var onViewLogs: (MongoUser) -> Void
    var onShowConnection: (MongoUser) -> Void

    @State private var searchText = ""
    @State private var filterDB: String = "ALL"
    @State private var showSystemUsers = false
    @State private var revealedPasswords: Set<String> = []

    private var activeUsersCount: Int {
        users.filter { $0.isActive }.count
    }

    private var filteredUsers: [MongoUser] {
        users.filter { u in
            if !showSystemUsers && u.isSystem { return false }
            if filterDB != "ALL" {
                let matchesDB = u.db == filterDB || u.roles.contains(where: { $0.db == filterDB })
                if !matchesDB { return false }
            }
            if !searchText.isEmpty {
                let q = searchText.lowercased()
                let matchesUser = u.user.lowercased().contains(q)
                let matchesAuth = u.db.lowercased().contains(q)
                let matchesRoles = u.roles.contains(where: { $0.role.lowercased().contains(q) || $0.db.lowercased().contains(q) })
                return matchesUser || matchesAuth || matchesRoles
            }
            return true
        }
    }

    var body: some View {
        if isAuthError && users.isEmpty {
            authRequiredView
        } else {
            VStack(spacing: 12) {
                // Header bar
                HStack(spacing: 12) {
                    HStack(spacing: 8) {
                        Image(systemName: "person.2.badge.key.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(app.accent)
                        Text("Database Users & Authentication")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(STT.zinc100)

                        HStack(spacing: 4) {
                            Circle()
                                .fill(activeUsersCount > 0 ? STT.emerald : STT.zinc500)
                                .frame(width: 6, height: 6)
                            Text("\(activeUsersCount) ACTIVE")
                                .font(STT.monoXs)
                                .fontWeight(.bold)
                                .foregroundStyle(activeUsersCount > 0 ? STT.emerald : STT.zinc400)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background((activeUsersCount > 0 ? STT.emerald : STT.zinc700).opacity(0.14))
                        .clipShape(Capsule())

                        Text("\(users.count) TOTAL")
                            .font(STT.monoXs)
                            .foregroundStyle(STT.zinc500)
                    }

                    Spacer()

                    // Actions
                    HStack(spacing: 8) {
                        STTButton(title: "Audit & Refresh", symbol: "arrow.clockwise", kind: .ghost, loading: loading) {
                            onRefresh()
                        }
                        STTButton(title: "+ Create DB User", symbol: "person.badge.plus", kind: .primary) {
                            onAddUser()
                        }
                    }
                }
                .padding(12)
                .background(STT.card)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.border, lineWidth: 1))

                // Filter Bar
                HStack(spacing: 12) {
                    // Search
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11))
                            .foregroundStyle(STT.zinc500)
                        TextField("Search users by username, database, or role…", text: $searchText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .foregroundStyle(STT.zinc100)
                        if !searchText.isEmpty {
                            Button { searchText = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(STT.zinc500)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 28)
                    .background(STT.zinc900)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(STT.border, lineWidth: 1))
                    .frame(maxWidth: 320)

                    // Filter by Database
                    HStack(spacing: 6) {
                        Text("Database:")
                            .font(STT.monoXs)
                            .foregroundStyle(STT.zinc500)
                        Picker("", selection: $filterDB) {
                            Text("All Databases").tag("ALL")
                            ForEach(databases) { db in
                                Text(db.name).tag(db.name)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 140)
                    }

                    Toggle("Show System Users", isOn: $showSystemUsers)
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc400)
                        .toggleStyle(.checkbox)

                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(STT.sidebar)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.border, lineWidth: 1))

                // Users List
                if loading && users.isEmpty {
                    VStack(spacing: 12) {
                        ProgressView().controlSize(.regular)
                        Text("Querying MongoDB users and active sessions…")
                            .font(STT.monoXs)
                            .foregroundStyle(STT.zinc400)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(40)
                } else if filteredUsers.isEmpty {
                    emptyUsersState
                } else {
                    ScrollView {
                        VStack(spacing: 12) {
                            ForEach(filteredUsers) { user in
                                userCard(user)
                            }
                        }
                        .padding(.bottom, 20)
                    }
                }
            }
        }
    }

    // MARK: - User Card

    private func userCard(_ user: MongoUser) -> some View {
        let isRevealed = revealedPasswords.contains(user.id)
        let isRoot = user.roles.contains { $0.role == "root" || $0.role.contains("AnyDatabase") }

        return VStack(alignment: .leading, spacing: 10) {
            // Top Row: User identity & Active Sessions
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(isRoot ? STT.amber.opacity(0.16) : (user.isActive ? STT.emerald.opacity(0.16) : STT.cyan.opacity(0.14)))
                        .frame(width: 32, height: 32)
                    Image(systemName: isRoot ? "shield.fill" : (user.isActive ? "bolt.fill" : "person.fill"))
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(isRoot ? STT.amber : (user.isActive ? STT.emerald : STT.cyan))
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(user.user)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(STT.zinc100)

                        HStack(spacing: 3) {
                            Text("authSource:")
                                .font(STT.monoXs)
                                .foregroundStyle(STT.zinc500)
                            Text(user.db)
                                .font(STT.monoXs)
                                .fontWeight(.bold)
                                .foregroundStyle(STT.zinc300)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(STT.zinc800)
                        .clipShape(RoundedRectangle(cornerRadius: 3))

                        if isRoot {
                            HStack(spacing: 2) {
                                Image(systemName: "crown.fill").font(.system(size: 7))
                                Text("SUPERUSER").font(STT.monoXs).fontWeight(.black)
                            }
                            .foregroundStyle(STT.amber)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(STT.amber.opacity(0.12))
                            .clipShape(Capsule())
                        }
                    }

                    if let desc = user.customData["description"], !desc.isEmpty {
                        Text(desc)
                            .font(STT.monoXs)
                            .foregroundStyle(STT.zinc500)
                    }
                }

                Spacer()

                // Live Active Status Badge
                if user.isActive {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(STT.emerald)
                            .frame(width: 7, height: 7)
                            .shadow(color: STT.emerald.opacity(0.8), radius: 3)
                        Text("ACTIVE NOW (\(user.activeConnections.count))")
                            .font(STT.monoXs)
                            .fontWeight(.bold)
                            .foregroundStyle(STT.emerald)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(STT.emerald.opacity(0.12))
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(STT.emerald.opacity(0.3), lineWidth: 1))
                } else {
                    HStack(spacing: 5) {
                        Circle().fill(STT.zinc600).frame(width: 6, height: 6)
                        Text("IDLE / NO SESSIONS")
                            .font(STT.monoXs)
                            .foregroundStyle(STT.zinc500)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(STT.zinc900)
                    .clipShape(Capsule())
                }
            }

            // Active Connections Breakdown (if running queries/sessions)
            if !user.activeConnections.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("LIVE ACTIVE CONNECTIONS & OPERATIONS:")
                        .font(STT.monoXs)
                        .fontWeight(.bold)
                        .foregroundStyle(STT.emerald)

                    ForEach(user.activeConnections) { conn in
                        HStack(spacing: 8) {
                            Circle().fill(STT.emerald).frame(width: 5, height: 5)
                            Text(conn.client)
                                .font(STT.monoXs)
                                .fontWeight(.semibold)
                                .foregroundStyle(STT.zinc300)
                            if !conn.appName.isEmpty {
                                Text(conn.appName)
                                    .font(STT.monoXs)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(STT.zinc800)
                                    .foregroundStyle(STT.cyan)
                                    .clipShape(RoundedRectangle(cornerRadius: 3))
                            }
                            if conn.active {
                                Text("Running \(conn.currentOp) on \(conn.ns.isEmpty ? "server" : conn.ns) (\(String(format: "%.1fs", conn.secsRunning)))")
                                    .font(STT.monoXs)
                                    .foregroundStyle(STT.amber)
                            } else {
                                Text("Idle in connection pool")
                                    .font(STT.monoXs)
                                    .foregroundStyle(STT.zinc500)
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(STT.zinc950)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                }
                .padding(8)
                .background(Color(red: 16 / 255, green: 28 / 255, blue: 22 / 255))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.emerald.opacity(0.3), lineWidth: 1))
            }

            // Middle Row: Assigned Databases & Roles
            VStack(alignment: .leading, spacing: 4) {
                Text("ASSIGNED ROLES & DATABASES:")
                    .font(STT.monoXs)
                    .fontWeight(.bold)
                    .foregroundStyle(STT.zinc500)

                if user.roles.isEmpty {
                    Text("No roles assigned (authentication only)")
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc500)
                } else {
                    WrapRolesHStack(roles: user.roles)
                }
            }

            // Bottom Row: Connection String Bar & Actions
            connectionStringStrip(user, isRevealed: isRevealed)

            // Action Buttons
            HStack(spacing: 8) {
                STTButton(title: "Connection Strings & Code", symbol: "link", kind: .primary) {
                    onShowConnection(user)
                }

                STTButton(title: "Activity Logs", symbol: "doc.text.magnifyingglass", kind: .ghost) {
                    onViewLogs(user)
                }

                STTButton(title: "Edit Roles / Password", symbol: "pencil", kind: .ghost) {
                    onEditUser(user)
                }

                Spacer()

                STTButton(title: "Delete", symbol: "trash", kind: .destructive) {
                    onDeleteUser(user)
                }
            }
            .padding(.top, 4)
        }
        .padding(14)
        .background(STT.card)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(user.isActive ? STT.emerald.opacity(0.35) : STT.border, lineWidth: 1)
        )
    }

    private func connectionStringStrip(_ user: MongoUser, isRevealed: Bool) -> some View {
        let firstDB = user.roles.first(where: { !$0.db.isEmpty && $0.db != "admin" })?.db ?? (user.db.isEmpty ? "admin" : user.db)
        let pass = (user.user == instance?.username) ? (instance?.password ?? "password") : "password"
        let displayPass = isRevealed ? pass : "••••••••"
        let host = app.host.isEmpty ? "localhost" : app.host
        let uri = "mongodb://\(user.user):\(displayPass)@\(host):27017/\(firstDB)?authSource=\(user.db)"
        let tunnelUri = "mongodb://\(user.user):\(pass)@127.0.0.1:27017/\(firstDB)?authSource=\(user.db)"

        return HStack(spacing: 8) {
            Image(systemName: "key.fill")
                .font(.system(size: 10))
                .foregroundStyle(STT.cyan)

            Text("URI:")
                .font(STT.monoXs)
                .fontWeight(.bold)
                .foregroundStyle(STT.zinc400)

            Text(uri)
                .font(STT.monoXs)
                .foregroundStyle(STT.zinc300)
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer()

            // Quick Copy Tunnel URI button
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(tunnelUri, forType: .string)
                app.showToast("Copied Tunnel URI for \(user.user)")
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "arrow.triangle.swap").font(.system(size: 9))
                    Text("Copy Tunnel URI").font(STT.monoXs).fontWeight(.semibold)
                }
                .foregroundStyle(STT.cyan)
                .padding(.horizontal, 6)
                .padding(.vertical, 2.5)
                .background(STT.cyan.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            .buttonStyle(.plain)
            .help("Copy URI for local PC access via SSH Tunnel (127.0.0.1:27017)")

            // Copy Standard Direct URI
            Button {
                let actualUri = "mongodb://\(user.user):\(pass)@\(host):27017/\(firstDB)?authSource=\(user.db)"
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(actualUri, forType: .string)
                app.showToast("Copied MongoDB Connection String")
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "doc.on.doc").font(.system(size: 9))
                    Text("Copy").font(STT.monoXs)
                }
                .foregroundStyle(STT.zinc300)
                .padding(.horizontal, 6)
                .padding(.vertical, 2.5)
                .background(STT.zinc800)
                .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(STT.zinc950)
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(STT.border, lineWidth: 0.5))
    }

    private var authRequiredView: some View {
        VStack(spacing: 20) {
            Spacer()

            VStack(spacing: 16) {
                ZStack {
                    Circle()
                        .fill(STT.amber.opacity(0.12))
                        .frame(width: 60, height: 60)
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 30))
                        .foregroundStyle(STT.amber)
                }

                VStack(spacing: 6) {
                    Text("Authentication Required to View Users")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(STT.zinc100)
                    Text("Accessing MongoDB user accounts requires administrative privileges (such as 'root' or 'userAdminAnyDatabase'). Enter your admin credentials below to authenticate and manage users.")
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc400)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 440)
                }

                VStack(spacing: 12) {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Admin User")
                                .font(STT.monoXs)
                                .foregroundStyle(username.isEmpty ? STT.amber : STT.zinc400)
                            TextField("e.g. root or admin", text: $username)
                                .textFieldStyle(.plain)
                                .font(STT.monoSm)
                                .padding(.horizontal, 8)
                                .frame(width: 150, height: 30)
                                .background(STT.zinc900)
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                                .overlay(RoundedRectangle(cornerRadius: 5).stroke(username.isEmpty ? STT.amber.opacity(0.7) : STT.zinc800, lineWidth: 1))
                                .onSubmit { onAuthenticate?() }
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Password")
                                .font(STT.monoXs)
                                .foregroundStyle(password.isEmpty ? STT.amber : STT.zinc400)
                            SecureField("Admin password", text: $password)
                                .textFieldStyle(.plain)
                                .font(STT.monoSm)
                                .padding(.horizontal, 8)
                                .frame(width: 150, height: 30)
                                .background(STT.zinc900)
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                                .overlay(RoundedRectangle(cornerRadius: 5).stroke(password.isEmpty ? STT.amber.opacity(0.7) : STT.zinc800, lineWidth: 1))
                                .onSubmit { onAuthenticate?() }
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Auth DB")
                                .font(STT.monoXs)
                                .foregroundStyle(STT.zinc400)
                            TextField("admin", text: $authDB)
                                .textFieldStyle(.plain)
                                .font(STT.monoSm)
                                .padding(.horizontal, 8)
                                .frame(width: 80, height: 30)
                                .background(STT.zinc900)
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                                .overlay(RoundedRectangle(cornerRadius: 5).stroke(STT.zinc800, lineWidth: 1))
                                .onSubmit { onAuthenticate?() }
                        }
                    }

                    HStack(spacing: 10) {
                        STTButton(title: "Authenticate & View Users", symbol: "bolt.fill", kind: .primary, loading: loading) {
                            onAuthenticate?()
                        }
                        STTButton(title: "Retry Audit", symbol: "arrow.clockwise", kind: .outline, loading: loading) {
                            onRefresh()
                        }
                    }
                    .padding(.top, 4)
                }
                .padding(18)
                .background(STT.zinc900.opacity(0.6))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(STT.border, lineWidth: 1))

                Text("Credentials are remembered for this container.")
                    .font(STT.monoXs)
                    .foregroundStyle(STT.zinc600)
            }
            .padding(28)
            .frame(maxWidth: 520)
            .background(STT.card)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(STT.amber.opacity(0.35), lineWidth: 1))

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyUsersState: some View {
        VStack(spacing: 14) {
            Image(systemName: "person.2.slash")
                .font(.system(size: 32))
                .foregroundStyle(STT.zinc600)
            VStack(spacing: 4) {
                Text(searchText.isEmpty ? "No MongoDB Users Found" : "No Users Match Filter")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(STT.zinc200)
                Text(searchText.isEmpty ? "Create dedicated database accounts with customized permissions (read, readWrite, dbAdmin, root) and generate connection strings." : "Try clearing your search query or database filter.")
                    .font(STT.monoXs)
                    .foregroundStyle(STT.zinc500)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 440)
            }

            if searchText.isEmpty {
                STTButton(title: "Create First DB User", symbol: "person.badge.plus", kind: .primary) {
                    onAddUser()
                }
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity)
        .background(STT.card)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(STT.border, lineWidth: 0.5))
    }
}

// MARK: - Wrap Roles View Helper

struct WrapRolesHStack: View {
    let roles: [MongoUserRole]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(roles) { r in
                roleChip(r)
            }
            Spacer(minLength: 0)
        }
    }

    private func roleChip(_ r: MongoUserRole) -> some View {
        let isSuper = r.role == "root" || r.role.contains("AnyDatabase")
        let isWrite = r.role == "readWrite" || r.role == "dbOwner"
        let color = isSuper ? STT.amber : (isWrite ? STT.emerald : STT.cyan)

        return HStack(spacing: 4) {
            Text(r.role)
                .font(STT.monoXs)
                .fontWeight(.bold)
                .foregroundStyle(color)
            Text("on")
                .font(STT.monoXs)
                .foregroundStyle(STT.zinc500)
            Text(r.db)
                .font(STT.monoXs)
                .fontWeight(.semibold)
                .foregroundStyle(STT.zinc200)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(color.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(color.opacity(0.3), lineWidth: 0.8))
    }
}

// MARK: - Add User Modal Sheet

struct MongoAddUserSheet: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var app: AppState

    let databases: [MongoDatabase]
    let onSave: (String, String, String, [MongoUserRole], [String: String]) -> Void

    @State private var username = ""
    @State private var password = ""
    @State private var authDB = "admin"
    @State private var description = ""
    @State private var assignedRoles: [MongoUserRole] = []

    // Quick builder row state
    @State private var newRoleDB = ""
    @State private var newRoleName = "readWrite"
    @State private var customRoleInput = ""
    @State private var showPassword = false

    var generatedURI: String {
        let u = username.isEmpty ? "myuser" : username
        let p = password.isEmpty ? "mypassword" : password
        let db = assignedRoles.first(where: { $0.db != "admin" })?.db ?? (newRoleDB.isEmpty ? "myapp" : newRoleDB)
        return "mongodb://\(u):\(p)@127.0.0.1:27017/\(db)?authSource=\(authDB)"
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Create MongoDB User")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(STT.zinc100)
                    Text("Add a customized database account with granular roles & connection string")
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc500)
                }
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(STT.zinc400)
                }
                .buttonStyle(.plain)
            }
            .padding(16)
            .background(STT.card)
            .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Credentials Section
                    VStack(alignment: .leading, spacing: 12) {
                        Text("USER CREDENTIALS")
                            .font(STT.monoXs)
                            .fontWeight(.bold)
                            .foregroundStyle(STT.zinc400)

                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("USERNAME")
                                    .font(STT.monoXs)
                                    .fontWeight(.bold)
                                    .foregroundStyle(STT.zinc400)
                                TextField("e.g. app_user, backend_api", text: $username)
                                    .textFieldStyle(.plain)
                                    .font(STT.monoSm)
                                    .padding(8)
                                    .background(STT.zinc900)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.border, lineWidth: 1))
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                Text("AUTH DATABASE (authSource)")
                                    .font(STT.monoXs)
                                    .fontWeight(.bold)
                                    .foregroundStyle(STT.zinc400)
                                Picker("", selection: $authDB) {
                                    Text("admin (Recommended)").tag("admin")
                                    ForEach(databases.filter { $0.name != "admin" }) { db in
                                        Text(db.name).tag(db.name)
                                    }
                                }
                                .labelsHidden()
                                .pickerStyle(.menu)
                                .frame(maxWidth: .infinity)
                                .padding(4)
                                .background(STT.zinc900)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.border, lineWidth: 1))
                            }
                        }

                        // Password Row
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("PASSWORD")
                                    .font(STT.monoXs)
                                    .fontWeight(.bold)
                                    .foregroundStyle(STT.zinc400)
                                Spacer()
                                Button {
                                    password = generateSecurePassword()
                                } label: {
                                    HStack(spacing: 3) {
                                        Image(systemName: "dice.fill").font(.system(size: 10))
                                        Text("Generate Secure Password").font(STT.monoXs)
                                    }
                                    .foregroundStyle(STT.cyan)
                                }
                                .buttonStyle(.plain)
                            }

                            HStack(spacing: 6) {
                                Group {
                                    if showPassword {
                                        TextField("Enter password or click Generate…", text: $password)
                                    } else {
                                        SecureField("Enter password or click Generate…", text: $password)
                                    }
                                }
                                .textFieldStyle(.plain)
                                .font(STT.monoSm)

                                Button {
                                    showPassword.toggle()
                                } label: {
                                    Image(systemName: showPassword ? "eye.slash" : "eye")
                                        .font(.system(size: 11))
                                        .foregroundStyle(STT.zinc400)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(8)
                            .background(STT.zinc900)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.border, lineWidth: 1))
                        }
                    }

                    // Role Presets
                    VStack(alignment: .leading, spacing: 8) {
                        Text("QUICK ROLE PRESETS")
                            .font(STT.monoXs)
                            .fontWeight(.bold)
                            .foregroundStyle(STT.zinc400)

                        HStack(spacing: 8) {
                            presetButton(title: "App Read/Write", role: "readWrite")
                            presetButton(title: "Read Only", role: "read")
                            presetButton(title: "DB Admin", role: "dbOwner")
                            presetButton(title: "Superuser (Root)", role: "root", db: "admin")
                        }
                    }

                    // Assigned Roles Builder
                    VStack(alignment: .leading, spacing: 8) {
                        Text("ASSIGNED ROLES & PERMISSIONS")
                            .font(STT.monoXs)
                            .fontWeight(.bold)
                            .foregroundStyle(STT.zinc400)

                        if assignedRoles.isEmpty {
                            Text("No roles added yet. Choose a preset above or add specific roles below.")
                                .font(STT.monoXs)
                                .foregroundStyle(STT.zinc500)
                                .padding(8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(STT.zinc950)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                        } else {
                            VStack(spacing: 6) {
                                ForEach(assignedRoles) { r in
                                    HStack(spacing: 8) {
                                        Image(systemName: "checkmark.shield.fill")
                                            .font(.system(size: 11))
                                            .foregroundStyle(r.role == "root" ? STT.amber : STT.emerald)
                                        Text(r.role)
                                            .font(STT.monoSmBold)
                                            .foregroundStyle(STT.zinc100)
                                        Text("on database:")
                                            .font(STT.monoXs)
                                            .foregroundStyle(STT.zinc500)
                                        Text(r.db)
                                            .font(STT.monoSm)
                                            .foregroundStyle(STT.cyan)
                                        Spacer()
                                        Button {
                                            assignedRoles.removeAll(where: { $0.id == r.id })
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.system(size: 10))
                                                .foregroundStyle(STT.zinc500)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(STT.zinc900)
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.border, lineWidth: 1))
                                }
                            }
                        }

                        // Add Role Row
                        HStack(spacing: 8) {
                            // Target DB Picker
                            Picker("DB", selection: $newRoleDB) {
                                Text("Select DB…").tag("")
                                ForEach(databases) { db in
                                    Text(db.name).tag(db.name)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .frame(maxWidth: .infinity)

                            // Role Picker
                            Picker("Role", selection: $newRoleName) {
                                ForEach(MongoBuiltinRole.allRoles) { r in
                                    Text("\(r.name) (\(r.isAdminOnly ? "admin only" : "per-db"))").tag(r.name)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .frame(maxWidth: .infinity)

                            STTButton(title: "Add Role", symbol: "plus", kind: .normal) {
                                let targetDB = newRoleDB.isEmpty ? (databases.first?.name ?? "admin") : newRoleDB
                                let r = MongoUserRole(role: newRoleName, db: targetDB)
                                if !assignedRoles.contains(where: { $0.id == r.id }) {
                                    assignedRoles.append(r)
                                }
                            }
                        }
                    }

                    // Description / Metadata
                    VStack(alignment: .leading, spacing: 6) {
                        Text("DESCRIPTION / PURPOSE (OPTIONAL)")
                            .font(STT.monoXs)
                            .fontWeight(.bold)
                            .foregroundStyle(STT.zinc400)
                        TextField("e.g. Read-write user for Next.js e-commerce production app", text: $description)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .padding(8)
                            .background(STT.zinc900)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.border, lineWidth: 1))
                    }

                    // Generated Connection String Preview
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("LIVE CONNECTION STRING PREVIEW")
                                .font(STT.monoXs)
                                .fontWeight(.bold)
                                .foregroundStyle(STT.cyan)
                            Spacer()
                            Button {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(generatedURI, forType: .string)
                                app.showToast("Copied connection string")
                            } label: {
                                HStack(spacing: 3) {
                                    Image(systemName: "doc.on.doc").font(.system(size: 10))
                                    Text("Copy").font(STT.monoXs)
                                }
                                .foregroundStyle(STT.cyan)
                            }
                            .buttonStyle(.plain)
                        }

                        Text(generatedURI)
                            .font(STT.monoXs)
                            .foregroundStyle(STT.zinc300)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(STT.zinc950)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.cyan.opacity(0.3), lineWidth: 1))
                    }
                }
                .padding(16)
            }

            // Bottom Actions
            HStack(spacing: 10) {
                Button("Cancel") { dismiss() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(STT.zinc400)

                Spacer()

                STTButton(title: "Create User & Copy URI", symbol: "checkmark", kind: .primary) {
                    saveUser(andCopy: true)
                }
            }
            .padding(16)
            .background(STT.card)
            .overlay(alignment: .top) { STT.border.frame(height: 1) }
        }
        .frame(width: 580, height: 640)
        .background(STT.bg)
        .onAppear {
            if let firstDB = databases.first(where: { $0.name != "admin" })?.name {
                newRoleDB = firstDB
                assignedRoles = [MongoUserRole(role: "readWrite", db: firstDB)]
            } else {
                newRoleDB = "admin"
                assignedRoles = [MongoUserRole(role: "readWrite", db: "admin")]
            }
            password = generateSecurePassword()
        }
    }

    private func presetButton(title: String, role: String, db: String? = nil) -> some View {
        Button {
            let targetDB = db ?? (newRoleDB.isEmpty ? (databases.first?.name ?? "admin") : newRoleDB)
            let r = MongoUserRole(role: role, db: targetDB)
            if !assignedRoles.contains(where: { $0.id == r.id }) {
                assignedRoles.append(r)
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "plus.circle")
                    .font(.system(size: 9))
                Text(title)
                    .font(STT.monoXs)
                    .fontWeight(.semibold)
            }
            .foregroundStyle(STT.zinc300)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(STT.zinc800)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func generateSecurePassword() -> String {
        let chars = "abcdefghjkmnpqrstuvwxyzABCDEFGHJKMNPQRSTUVWXYZ23456789!@#$%^&*"
        return String((0..<16).compactMap { _ in chars.randomElement() })
    }

    private func saveUser(andCopy: Bool) {
        let u = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !u.isEmpty else {
            app.showToast("Username cannot be empty", isError: true)
            return
        }
        guard !password.isEmpty else {
            app.showToast("Password cannot be empty", isError: true)
            return
        }
        guard !assignedRoles.isEmpty else {
            app.showToast("Please assign at least one database role", isError: true)
            return
        }

        var custom: [String: String] = [:]
        if !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            custom["description"] = description.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        custom["createdAt"] = ISO8601DateFormatter().string(from: Date())

        if andCopy {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(generatedURI, forType: .string)
        }

        onSave(u, password, authDB, assignedRoles, custom)
        dismiss()
    }
}

// MARK: - Edit User Modal Sheet

struct MongoEditUserSheet: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var app: AppState

    let user: MongoUser
    let databases: [MongoDatabase]
    let onSave: (String?, [MongoUserRole], [String: String]) -> Void

    @State private var newPassword = ""
    @State private var showPassword = false
    @State private var description = ""
    @State private var assignedRoles: [MongoUserRole] = []
    @State private var newRoleDB = ""
    @State private var newRoleName = "readWrite"

    init(user: MongoUser, databases: [MongoDatabase], onSave: @escaping (String?, [MongoUserRole], [String: String]) -> Void) {
        self.user = user
        self.databases = databases
        self.onSave = onSave
        _assignedRoles = State(initialValue: user.roles)
        _description = State(initialValue: user.customData["description"] ?? "")
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Edit User: \(user.user)")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(STT.zinc100)
                    Text("Modify assigned database roles, password & access permissions")
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc500)
                }
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(STT.zinc400)
                }
                .buttonStyle(.plain)
            }
            .padding(16)
            .background(STT.card)
            .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Password update (optional)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("CHANGE PASSWORD (LEAVE BLANK TO KEEP CURRENT)")
                                .font(STT.monoXs)
                                .fontWeight(.bold)
                                .foregroundStyle(STT.zinc400)
                            Spacer()
                            Button {
                                newPassword = generateSecurePassword()
                            } label: {
                                Text("Generate New").font(STT.monoXs).foregroundStyle(STT.cyan)
                            }
                            .buttonStyle(.plain)
                        }

                        HStack(spacing: 6) {
                            Group {
                                if showPassword {
                                    TextField("Enter new password…", text: $newPassword)
                                } else {
                                    SecureField("Enter new password…", text: $newPassword)
                                }
                            }
                            .textFieldStyle(.plain)
                            .font(STT.monoSm)

                            Button { showPassword.toggle() } label: {
                                Image(systemName: showPassword ? "eye.slash" : "eye")
                                    .font(.system(size: 11))
                                    .foregroundStyle(STT.zinc400)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(8)
                        .background(STT.zinc900)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.border, lineWidth: 1))
                    }

                    // Assigned Roles
                    VStack(alignment: .leading, spacing: 8) {
                        Text("CURRENT ASSIGNED ROLES")
                            .font(STT.monoXs)
                            .fontWeight(.bold)
                            .foregroundStyle(STT.zinc400)

                        VStack(spacing: 6) {
                            ForEach(assignedRoles) { r in
                                HStack(spacing: 8) {
                                    Image(systemName: "checkmark.shield.fill")
                                        .font(.system(size: 11))
                                        .foregroundStyle(r.role == "root" ? STT.amber : STT.emerald)
                                    Text(r.role)
                                        .font(STT.monoSmBold)
                                        .foregroundStyle(STT.zinc100)
                                    Text("on database:")
                                        .font(STT.monoXs)
                                        .foregroundStyle(STT.zinc500)
                                    Text(r.db)
                                        .font(STT.monoSm)
                                        .foregroundStyle(STT.cyan)
                                    Spacer()
                                    Button {
                                        assignedRoles.removeAll(where: { $0.id == r.id })
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 10))
                                            .foregroundStyle(STT.red)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(STT.zinc900)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                                .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.border, lineWidth: 1))
                            }
                        }

                        // Add Role Row
                        HStack(spacing: 8) {
                            Picker("DB", selection: $newRoleDB) {
                                Text("Select DB…").tag("")
                                ForEach(databases) { db in
                                    Text(db.name).tag(db.name)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .frame(maxWidth: .infinity)

                            Picker("Role", selection: $newRoleName) {
                                ForEach(MongoBuiltinRole.allRoles) { r in
                                    Text("\(r.name) (\(r.isAdminOnly ? "admin only" : "per-db"))").tag(r.name)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .frame(maxWidth: .infinity)

                            STTButton(title: "Add", symbol: "plus", kind: .normal) {
                                let targetDB = newRoleDB.isEmpty ? (databases.first?.name ?? "admin") : newRoleDB
                                let r = MongoUserRole(role: newRoleName, db: targetDB)
                                if !assignedRoles.contains(where: { $0.id == r.id }) {
                                    assignedRoles.append(r)
                                }
                            }
                        }
                    }

                    // Description
                    VStack(alignment: .leading, spacing: 6) {
                        Text("DESCRIPTION")
                            .font(STT.monoXs)
                            .fontWeight(.bold)
                            .foregroundStyle(STT.zinc400)
                        TextField("Description / Purpose", text: $description)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .padding(8)
                            .background(STT.zinc900)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.border, lineWidth: 1))
                    }
                }
                .padding(16)
            }

            // Bottom Actions
            HStack(spacing: 10) {
                Button("Cancel") { dismiss() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(STT.zinc400)

                Spacer()

                STTButton(title: "Save Changes", symbol: "checkmark", kind: .primary) {
                    var custom = user.customData
                    custom["description"] = description.trimmingCharacters(in: .whitespacesAndNewlines)
                    custom["updatedAt"] = ISO8601DateFormatter().string(from: Date())
                    let pass = newPassword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : newPassword.trimmingCharacters(in: .whitespacesAndNewlines)
                    onSave(pass, assignedRoles, custom)
                    dismiss()
                }
            }
            .padding(16)
            .background(STT.card)
            .overlay(alignment: .top) { STT.border.frame(height: 1) }
        }
        .frame(width: 560, height: 560)
        .background(STT.bg)
    }

    private func generateSecurePassword() -> String {
        let chars = "abcdefghjkmnpqrstuvwxyzABCDEFGHJKMNPQRSTUVWXYZ23456789!@#$%^&*"
        return String((0..<16).compactMap { _ in chars.randomElement() })
    }
}

// MARK: - Direct DB Connection Strings Modal

struct MongoConnectionStringsModal: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var app: AppState

    let user: MongoUser
    let instance: MongoInstance?
    let databases: [MongoDatabase]

    @State private var selectedDB: String = ""
    @State private var customPassword = ""
    @State private var showPassword = false
    @State private var selectedTab: ConnectionTab = .direct

    enum ConnectionTab: String, CaseIterable, Identifiable {
        case direct = "Direct URI"
        case tunnel = "SSH Tunnel (Local PC)"
        case compass = "MongoDB Compass"
        case code = "Code Snippets"
        case env = ".env / Docker"
        var id: String { rawValue }
    }

    init(user: MongoUser, instance: MongoInstance?, databases: [MongoDatabase]) {
        self.user = user
        self.instance = instance
        self.databases = databases
        let initialDB = user.roles.first(where: { $0.db != "admin" })?.db ?? (user.db.isEmpty ? "admin" : user.db)
        _selectedDB = State(initialValue: initialDB)
        let pass = (user.user == instance?.username) ? (instance?.password ?? "password") : "password"
        _customPassword = State(initialValue: pass)
    }

    var serverHost: String {
        let h = app.host.trimmingCharacters(in: .whitespacesAndNewlines)
        return h.isEmpty ? "localhost" : h
    }

    var directURI: String {
        "mongodb://\(user.user):\(customPassword)@\(serverHost):27017/\(selectedDB)?authSource=\(user.db)"
    }

    var tunnelURI: String {
        "mongodb://\(user.user):\(customPassword)@127.0.0.1:27017/\(selectedDB)?authSource=\(user.db)"
    }

    var compassURI: String {
        "mongodb://\(user.user):\(customPassword)@127.0.0.1:27017/\(selectedDB)?authSource=\(user.db)&directConnection=true"
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Image(systemName: "link.circle.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(app.accent)
                        Text("MongoDB Connection String: \(user.user)")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(STT.zinc100)
                    }
                    Text("Direct copy-paste connection URIs, SSH tunnel links, and application code snippets")
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc500)
                }
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(STT.zinc400)
                }
                .buttonStyle(.plain)
            }
            .padding(16)
            .background(STT.card)
            .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

            // Config bar (Target Database & Password)
            HStack(spacing: 14) {
                HStack(spacing: 6) {
                    Text("Target DB:")
                        .font(STT.monoXs)
                        .fontWeight(.bold)
                        .foregroundStyle(STT.zinc400)
                    Picker("", selection: $selectedDB) {
                        ForEach(databases) { db in
                            Text(db.name).tag(db.name)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 140)
                }

                HStack(spacing: 6) {
                    Text("Password:")
                        .font(STT.monoXs)
                        .fontWeight(.bold)
                        .foregroundStyle(STT.zinc400)

                    Group {
                        if showPassword {
                            TextField("password", text: $customPassword)
                        } else {
                            SecureField("password", text: $customPassword)
                        }
                    }
                    .textFieldStyle(.plain)
                    .font(STT.monoXs)
                    .frame(width: 130)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(STT.zinc900)
                    .clipShape(RoundedRectangle(cornerRadius: 4))

                    Button { showPassword.toggle() } label: {
                        Image(systemName: showPassword ? "eye.slash" : "eye")
                            .font(.system(size: 11))
                            .foregroundStyle(STT.zinc400)
                    }
                    .buttonStyle(.plain)
                }

                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(STT.sidebar)
            .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

            // Tabs
            HStack(spacing: 12) {
                ForEach(ConnectionTab.allCases) { tab in
                    Button {
                        selectedTab = tab
                    } label: {
                        Text(tab.rawValue)
                            .font(.system(size: 11, weight: selectedTab == tab ? .bold : .medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(selectedTab == tab ? STT.zinc800 : Color.clear)
                            .foregroundStyle(selectedTab == tab ? STT.zinc100 : STT.zinc400)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(STT.card)
            .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

            // Content
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch selectedTab {
                    case .direct:
                        directSection
                    case .tunnel:
                        tunnelSection
                    case .compass:
                        compassSection
                    case .code:
                        codeSnippetsSection
                    case .env:
                        envSection
                    }
                }
                .padding(16)
            }

            // Bottom bar
            HStack {
                Text("Authentication source: \(user.db) · Database: \(selectedDB)")
                    .font(STT.monoXs)
                    .foregroundStyle(STT.zinc500)
                Spacer()
                STTButton(title: "Done", kind: .primary) {
                    dismiss()
                }
            }
            .padding(16)
            .background(STT.card)
            .overlay(alignment: .top) { STT.border.frame(height: 1) }
        }
        .frame(width: 620, height: 540)
        .background(STT.bg)
    }

    private var directSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("DIRECT REMOTE MONGODB URI")
                .font(STT.monoXs)
                .fontWeight(.bold)
                .foregroundStyle(STT.zinc400)

            codeSnippetCard(directURI, label: "Standard Remote URI")

            Text("Use this connection string when connecting directly to the server host and port. Ensure port 27017 is open in your firewall or you are on the same VPN.")
                .font(STT.monoXs)
                .foregroundStyle(STT.zinc500)
        }
    }

    private var tunnelSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("SSH TUNNEL LOCAL URI (RECOMMENDED FOR LOCAL PC)")
                    .font(STT.monoXs)
                    .fontWeight(.bold)
                    .foregroundStyle(STT.emerald)
                Spacer()
                Button {
                    app.openTunnelForPort(27017, name: "MongoDB Compass")
                    app.showToast("Ensured SSH Tunnel on port 27017")
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "bolt.fill").font(.system(size: 9))
                        Text("Ensure Tunnel Active").font(STT.monoXs)
                    }
                    .foregroundStyle(STT.emerald)
                }
                .buttonStyle(.plain)
            }

            codeSnippetCard(tunnelURI, label: "Local PC SSH Tunnel URI")

            Text("Connects your local Mac apps (Compass, TablePlus, local dev server) through the secure SSH tunnel directly to the production database without exposing port 27017 publicly.")
                .font(STT.monoXs)
                .foregroundStyle(STT.zinc500)
        }
    }

    private var compassSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("MONGODB COMPASS ONE-CLICK")
                .font(STT.monoXs)
                .fontWeight(.bold)
                .foregroundStyle(STT.cyan)

            codeSnippetCard(compassURI, label: "Compass Direct URI")

            HStack(spacing: 10) {
                STTButton(title: "Open in MongoDB Compass", symbol: "arrow.up.right.square", kind: .primary) {
                    if let url = URL(string: compassURI) {
                        NSWorkspace.shared.open(url)
                    }
                }

                STTButton(title: "Copy URI for Compass", symbol: "doc.on.doc", kind: .normal) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(compassURI, forType: .string)
                    app.showToast("Copied Compass connection string")
                }
            }

            Text("Make sure your SSH Tunnel is active in the 'SSH Tunnels' tab so localhost:27017 forwards to the server.")
                .font(STT.monoXs)
                .foregroundStyle(STT.zinc500)
        }
    }

    private var codeSnippetsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Node / Mongoose
            VStack(alignment: .leading, spacing: 4) {
                Text("NODE.JS (MONGOOSE)")
                    .font(STT.monoXs)
                    .fontWeight(.bold)
                    .foregroundStyle(STT.zinc400)
                codeSnippetCard("""
                const mongoose = require('mongoose');

                await mongoose.connect('\(tunnelURI)');
                console.log('MongoDB connected successfully');
                """, label: "Node.js Mongoose")
            }

            // Python PyMongo
            VStack(alignment: .leading, spacing: 4) {
                Text("PYTHON (PYMONGO)")
                    .font(STT.monoXs)
                    .fontWeight(.bold)
                    .foregroundStyle(STT.zinc400)
                codeSnippetCard("""
                from pymongo import MongoClient

                client = MongoClient('\(tunnelURI)')
                db = client['\(selectedDB)']
                print(db.list_collection_names())
                """, label: "Python PyMongo")
            }
        }
    }

    private var envSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(".ENV ENVIRONMENT VARIABLE")
                .font(STT.monoXs)
                .fontWeight(.bold)
                .foregroundStyle(STT.zinc400)

            codeSnippetCard("DATABASE_URL=\"\(tunnelURI)\"\nMONGODB_URI=\"\(tunnelURI)\"", label: ".env File")
        }
    }

    private func codeSnippetCard(_ code: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label)
                    .font(STT.monoXs)
                    .foregroundStyle(STT.zinc500)
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                    app.showToast("Copied \(label)")
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "doc.on.doc").font(.system(size: 9))
                        Text("Copy").font(STT.monoXs)
                    }
                    .foregroundStyle(STT.cyan)
                }
                .buttonStyle(.plain)
            }

            Text(code)
                .font(STT.monoSm)
                .foregroundStyle(STT.zinc200)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(STT.zinc950)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.border, lineWidth: 1))
        }
    }
}

// MARK: - User Activity Logs Sheet

struct MongoUserLogsSheet: View {
    @Environment(\.dismiss) var dismiss
    let user: MongoUser
    let logs: [MongoLogItem]
    let loading: Bool
    var onRefresh: () -> Void

    @State private var filterQuery = ""

    private var filteredLogs: [MongoLogItem] {
        if filterQuery.isEmpty { return logs }
        let q = filterQuery.lowercased()
        return logs.filter { $0.raw.lowercased().contains(q) || $0.severity.lowercased().contains(q) }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(STT.cyan)
                        Text("Activity Logs for User: \(user.user)")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(STT.zinc100)
                    }
                    Text("Audit authentication events, client connections, and database operations")
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc500)
                }
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(STT.zinc400)
                }
                .buttonStyle(.plain)
            }
            .padding(16)
            .background(STT.card)
            .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

            // Filter Bar
            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(STT.zinc500)
                    TextField("Filter user log lines…", text: $filterQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(STT.zinc100)
                }
                .padding(.horizontal, 8)
                .frame(height: 28)
                .background(STT.zinc900)
                .clipShape(RoundedRectangle(cornerRadius: 5))

                Spacer()

                STTButton(title: "Refresh", symbol: "arrow.clockwise", kind: .ghost, loading: loading) {
                    onRefresh()
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(STT.sidebar)
            .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

            // Logs Content
            if loading && logs.isEmpty {
                VStack(spacing: 12) {
                    ProgressView().controlSize(.regular)
                    Text("Retrieving MongoDB log records for \(user.user)…")
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc400)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(40)
            } else if filteredLogs.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 32))
                        .foregroundStyle(STT.zinc600)
                    Text("No log entries found for user '\(user.user)'")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(STT.zinc300)
                    Text("Either no authentication or query operations were logged recently, or logging verbosity is at default level.")
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc500)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 420)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(40)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(filteredLogs) { log in
                            HStack(alignment: .top, spacing: 8) {
                                Text(log.severity)
                                    .font(STT.monoXs)
                                    .fontWeight(.bold)
                                    .foregroundStyle(severityColor(log.severity))
                                    .frame(width: 20)

                                if !log.timestamp.isEmpty {
                                    Text(log.timestamp)
                                        .font(STT.monoXs)
                                        .foregroundStyle(STT.zinc500)
                                }

                                Text(log.message)
                                    .font(STT.monoSm)
                                    .foregroundStyle(STT.zinc200)
                                    .textSelection(.enabled)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(STT.zinc950)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                    }
                    .padding(16)
                }
            }
        }
        .frame(width: 720, height: 520)
        .background(STT.bg)
    }

    private func severityColor(_ sev: String) -> Color {
        switch sev.uppercased() {
        case "E", "FATAL": return STT.red
        case "W", "WARN": return STT.amber
        default: return STT.cyan
        }
    }
}

