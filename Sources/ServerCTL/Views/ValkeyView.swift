import SwiftUI

struct ValkeyView: View {
    @EnvironmentObject var app: AppState

    enum Pane: String, CaseIterable, Identifiable {
        case browser = "Keys Browser"
        case cli = "CLI Console"
        case telemetry = "Server Telemetry"
        var id: String { rawValue }
    }

    @State private var instances: [ValkeyInstance] = []
    @State private var selectedID: String = ""
    @State private var password: String = ""
    @State private var databases: [ValkeyDBInfo] = []
    @State private var selectedDB: Int = 0

    @State private var keys: [ValkeyKeyItem] = []
    @State private var selectedKeyName: String? = nil
    @State private var keyDetail: ValkeyKeyDetail? = nil
    @State private var serverInfo: ValkeyServerInfo? = nil

    @State private var nextCursor: String = "0"
    @State private var filterText: String = ""
    @State private var typeFilter: String = "ALL"
    @State private var pane: Pane = .browser

    @State private var loadingInstances = false
    @State private var loadingKeys = false
    @State private var loadingDetail = false
    @State private var loadingMore = false
    @State private var loadingServerInfo = false
    @State private var isConnected = false
    @State private var isConnecting = false
    @State private var error: String? = nil

    private var isPasswordSaved: Bool {
        guard let sel = selectedInstance else { return false }
        if let saved = ValkeyPasswordStore.get(serverId: app.currentServerKey, instanceId: sel.id), !saved.isEmpty {
            return true
        }
        return false
    }

    private var serverKey: String {
        "\(app.username)@\(app.host):\(app.port)"
    }

    private var isAuthError: Bool {
        guard let err = error else { return false }
        let lower = err.lowercased()
        return lower.contains("authentication required") ||
               lower.contains("requires authentication") ||
               lower.contains("noauth") ||
               lower.contains("invalid password") ||
               lower.contains("wrongpass") ||
               lower.contains("authentication failed") ||
               lower.contains("not authorized") ||
               lower.contains("unauthorized")
    }

    private func friendlyErrorMessage(_ raw: String) -> String {
        let lower = raw.lowercased()
        if lower.contains("rejected the provided password") {
            return "Authentication Failed: Valkey/Redis rejected the provided password. Please check your password in the toolbar."
        }
        if lower.contains("invalid password") || lower.contains("wrongpass") || lower.contains("authentication failed") {
            return "Authentication Failed: Invalid password for Valkey/Redis instance. Please check your password in the toolbar."
        }
        if lower.contains("authentication required") || lower.contains("requires authentication") || lower.contains("noauth") {
            if password.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "Authentication Required: Access control is enabled on this Valkey/Redis instance. Please enter password in toolbar."
            } else {
                return "Authentication Failed: Valkey/Redis rejected the provided password. Please check your password in the toolbar."
            }
        }
        return raw
    }

    // Editing State
    @State private var editingStringValue: String = ""
    @State private var isEditingString: Bool = false
    @State private var savingString: Bool = false
    @State private var showJsonFormatted: Bool = true

    // Modals
    @State private var showAddKeyModal: Bool = false
    @State private var showSetTTLModal: Bool = false
    @State private var showRenameModal: Bool = false
    @State private var showFlushAlert: Bool = false
    @State private var showDeleteKeyAlert: Bool = false
    @State private var showAddHashFieldModal: Bool = false
    @State private var showAddMemberModal: Bool = false

    // Modal Inputs
    @State private var newKeyName: String = ""
    @State private var newKeyType: String = "string"
    @State private var newKeyValue: String = ""
    @State private var newKeyTTL: String = ""
    @State private var newTTLSeconds: String = ""
    @State private var renameTargetKey: String = ""
    @State private var newHashField: String = ""
    @State private var newHashValue: String = ""
    @State private var newMemberValue: String = ""
    @State private var newMemberScore: String = "0.0"

    // Hash Field Inline Search
    @State private var hashFieldFilter: String = ""

    // CLI Console State
    @State private var cliInput: String = ""
    @State private var cliOutput: String = "Valkey / Redis interactive CLI ready. Type commands below (e.g. INFO, DBSIZE, KEYS *).\n"
    @State private var cliBusy: Bool = false
    @State private var cliHistory: [ValkeyHistoryItem] = []
    @State private var cliHistoryIndex: Int = -1

    private var selectedInstance: ValkeyInstance? {
        instances.first(where: { $0.id == selectedID })
    }

    private var currentDBInfo: ValkeyDBInfo? {
        databases.first(where: { $0.index == selectedDB })
    }

    private var filteredKeys: [ValkeyKeyItem] {
        let needle = filterText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return keys.filter { item in
            let matchesType = (typeFilter == "ALL") || (item.type.lowercased() == typeFilter.lowercased())
            if !matchesType { return false }
            if needle.isEmpty { return true }
            return item.key.lowercased().contains(needle)
        }
    }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                header
                VStack(alignment: .leading, spacing: 10) {
                    if isAuthError && password.isEmpty {
                        HStack(spacing: 12) {
                            Image(systemName: "lock.shield.fill")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(STT.amber)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Authentication Required")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(STT.amber)
                                Text("Authentication required. Please enter password in toolbar.")
                                    .font(STT.monoXs)
                                    .foregroundStyle(STT.zinc300)
                            }
                            Spacer()
                            STTButton(title: "Connect", symbol: "bolt.fill", kind: .primary, enabled: !selectedID.isEmpty, loading: isConnecting) {
                                Task { await connect() }
                            }
                        }
                        .padding(10)
                        .background(Color(red: 45 / 255, green: 30 / 255, blue: 10 / 255))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.amber.opacity(0.4), lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                    } else if let error {
                        ErrorBanner(text: friendlyErrorMessage(error)) {
                            Task { await connect() }
                        }
                    }
                    toolbar
                    tabs
                }
                .padding(.horizontal, 24)
                .padding(.top, 14)

                Group {
                    switch pane {
                    case .browser:
                        browserPane
                    case .cli:
                        cliPane
                    case .telemetry:
                        telemetryPane
                    }
                }
                .padding(16)
            }

            // Modals
            if showAddKeyModal { addKeyModal }
            if showSetTTLModal { setTTLModal }
            if showRenameModal { renameKeyModal }
            if showFlushAlert { flushAlertModal }
            if showDeleteKeyAlert { deleteKeyAlertModal }
            if showAddHashFieldModal { addHashFieldModal }
            if showAddMemberModal { addMemberModal }
        }
        .task {
            await bootstrap()
        }
        .onChange(of: app.valkeyContainerID) { _, id in
            if let id, !id.isEmpty {
                Task { await selectContainer(id) }
            }
        }
    }

    // MARK: - Header & Toolbar

    private var header: some View {
        PageHeader(
            title: "Valkey / Redis Data Browser",
            subtitle: selectedInstance.map { "\($0.name) · \($0.image)" } ?? "Fast in-memory key-value data explorer",
            actions: AnyView(
                HStack(spacing: 8) {
                    // Connection Status Badge
                    HStack(spacing: 6) {
                        if isConnecting {
                            Circle().fill(STT.amber).frame(width: 7, height: 7)
                            Text("Connecting…")
                                .font(STT.monoXs)
                                .foregroundStyle(STT.amber)
                        } else if isConnected {
                            Circle().fill(STT.emerald).frame(width: 7, height: 7)
                            Text("Connected")
                                .font(STT.monoXs)
                                .foregroundStyle(STT.emerald)
                            if let ver = serverInfo?.version, !ver.isEmpty {
                                Text("· \(ver)")
                                    .font(STT.monoXs)
                                    .foregroundStyle(STT.zinc400)
                            }
                        } else if isAuthError {
                            Circle().fill(STT.amber).frame(width: 7, height: 7)
                            Text("Auth Required")
                                .font(STT.monoXs)
                                .foregroundStyle(STT.amber)
                        } else {
                            Circle().fill(STT.zinc500).frame(width: 7, height: 7)
                            Text("Disconnected")
                                .font(STT.monoXs)
                                .foregroundStyle(STT.zinc500)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(STT.zinc900)
                    .clipShape(Capsule())
                    .overlay(
                        Capsule()
                            .stroke(isConnected ? STT.emerald.opacity(0.35) : ((isConnecting || isAuthError) ? STT.amber.opacity(0.35) : STT.border), lineWidth: 1)
                    )

                    STTButton(title: "SSH Tunnel", symbol: "arrow.triangle.swap", kind: .outline) {
                        app.openTunnelForPort(6379, name: "Redis / Valkey")
                    }
                    STTButton(title: "CLI", symbol: "terminal", kind: pane == .cli ? .primary : .outline) {
                        pane = .cli
                    }
                    STTButton(title: "Telemetry", symbol: "gauge.with.needle", kind: pane == .telemetry ? .primary : .outline) {
                        pane = .telemetry
                    }
                    STTButton(title: "Refresh", symbol: "arrow.clockwise", kind: .ghost, loading: loadingKeys || loadingInstances || isConnecting) {
                        Task { await reloadAll() }
                    }
                }
            )
        )
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            Picker("Instance", selection: $selectedID) {
                if instances.isEmpty {
                    Text("No Valkey / Redis found").tag("")
                }
                ForEach(instances) { inst in
                    Text("\(inst.name) (\(inst.image))").tag(inst.id)
                }
            }
            .pickerStyle(.menu)
            .frame(maxWidth: 240)
            .onChange(of: selectedID) { _, _ in
                applyInstanceDefaults()
                Task { await connect() }
            }

            if !selectedID.isEmpty {
                if isConnected {
                    HStack(spacing: 4) {
                        Circle().fill(STT.emerald).frame(width: 6, height: 6)
                        Text("Connected")
                            .font(STT.monoXs)
                            .foregroundStyle(STT.emerald)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(STT.emerald.opacity(0.12))
                    .clipShape(Capsule())
                } else if isAuthError {
                    HStack(spacing: 4) {
                        Circle().fill(STT.amber).frame(width: 6, height: 6)
                        Text("Auth Required")
                            .font(STT.monoXs)
                            .foregroundStyle(STT.amber)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(STT.amber.opacity(0.12))
                    .clipShape(Capsule())
                }
            }

            HStack(spacing: 5) {
                secureField("Password", text: $password, width: 140, placeholder: "Password", isHighlighted: isAuthError)
                if isPasswordSaved && !password.isEmpty {
                    Image(systemName: "checkmark.shield.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(STT.emerald)
                        .help("Password saved automatically for this server")
                }
            }

            STTButton(
                title: isConnected ? "Reconnect" : "Connect",
                symbol: isConnected ? "arrow.clockwise" : "bolt.fill",
                kind: isConnected ? .ghost : .primary,
                enabled: !selectedID.isEmpty,
                loading: isConnecting || loadingKeys
            ) {
                Task { await connect() }
            }

            Divider().frame(height: 18)

            // Database Selector
            HStack(spacing: 6) {
                Text("DB").font(STT.monoXs).foregroundStyle(STT.zinc500)
                Picker("", selection: $selectedDB) {
                    ForEach(databases) { db in
                        Text("\(db.name) (\(db.keysCount) keys)").tag(db.index)
                    }
                }
                .pickerStyle(.menu)
                .frame(width: 140)
                .onChange(of: selectedDB) { _, _ in
                    Task { await loadKeysForDB(resetCursor: true) }
                }
            }

            Spacer()

            STTButton(title: "+ Add Key", symbol: "plus", kind: .primary, enabled: !selectedID.isEmpty && isConnected) {
                newKeyName = ""
                newKeyType = "string"
                newKeyValue = ""
                newKeyTTL = ""
                showAddKeyModal = true
            }

            STTButton(title: "Flush DB", symbol: "trash", kind: .destructive, enabled: !selectedID.isEmpty && isConnected) {
                showFlushAlert = true
            }
        }
    }

    private var tabs: some View {
        HStack(spacing: 0) {
            ForEach(Pane.allCases) { item in
                Button {
                    pane = item
                } label: {
                    VStack(spacing: 6) {
                        Text(item.rawValue)
                            .font(.system(size: 12, weight: pane == item ? .semibold : .medium))
                            .foregroundStyle(pane == item ? STT.red : STT.zinc500)
                        (pane == item ? STT.red : Color.clear).frame(height: 2)
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 4)
                }
                .buttonStyle(.plain)
            }
            Spacer()
            if let dbInfo = currentDBInfo {
                Text("db\(dbInfo.index) · \(dbInfo.keysCount) total keys")
                    .font(STT.monoXs)
                    .foregroundStyle(STT.zinc600)
            }
        }
        .overlay(alignment: .bottom) { STT.border.frame(height: 1) }
    }

    // MARK: - Browser Split View

    private var browserPane: some View {
        HSplitView {
            keysSidebar
                .frame(minWidth: 260, idealWidth: 320, maxWidth: 440)
            keyWorkbench
                .frame(minWidth: 420)
        }
    }

    // MARK: - Keys Sidebar

    private var keysSidebar: some View {
        STTCard(padding: 0) {
            VStack(spacing: 0) {
                // Search bar
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(STT.zinc500)
                    TextField("Filter keys or match *", text: $filterText)
                        .textFieldStyle(.plain)
                        .font(STT.monoSm)
                        .onSubmit {
                            Task { await loadKeysForDB(resetCursor: true) }
                        }
                    if !filterText.isEmpty {
                        Button {
                            filterText = ""
                            Task { await loadKeysForDB(resetCursor: true) }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(STT.zinc500)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(10)
                .background(STT.zinc900.opacity(0.6))
                .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

                // Type filter pills
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        let types = ["ALL", "string", "hash", "list", "set", "zset", "stream"]
                        ForEach(types, id: \.self) { t in
                            Button {
                                typeFilter = t
                            } label: {
                                Text(t.uppercased())
                                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 3)
                                    .foregroundStyle(typeFilter == t ? STT.zinc100 : STT.zinc500)
                                    .background(typeFilter == t ? typeBadgeColor(t).opacity(0.3) : Color.clear)
                                    .clipShape(RoundedRectangle(cornerRadius: 3))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                }
                .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

                // Keys list
                if loadingKeys && keys.isEmpty {
                    Spacer()
                    ProgressView().controlSize(.small)
                    Text("Scanning database...").font(STT.monoXs).foregroundStyle(STT.zinc500).padding(.top, 4)
                    Spacer()
                } else if filteredKeys.isEmpty {
                    Spacer()
                    VStack(spacing: 8) {
                        Image(systemName: isAuthError ? "lock.shield.fill" : (isConnected ? "tray" : "exclamationmark.triangle"))
                            .font(.system(size: 26))
                            .foregroundStyle(isAuthError ? STT.amber : (isConnected ? STT.zinc700 : STT.amber))
                        Text(
                            isAuthError ? "Authentication required" :
                            (!isConnected ? "Not connected to Valkey/Redis" :
                            (keys.isEmpty ? "No keys in db\(selectedDB)" : "No matching keys"))
                        )
                        .font(STT.monoSm)
                        .foregroundStyle(isAuthError ? STT.amber : STT.zinc400)

                        if isAuthError {
                            Text("Please enter password in toolbar.")
                                .font(STT.monoXs)
                                .foregroundStyle(STT.zinc500)
                            STTButton(title: "Connect", symbol: "bolt.fill", kind: .primary, loading: isConnecting) {
                                Task { await connect() }
                            }
                            .padding(.top, 4)
                        } else if !isConnected {
                            STTButton(title: "Connect Now", symbol: "bolt.fill", kind: .primary, loading: isConnecting) {
                                Task { await connect() }
                            }
                            .padding(.top, 4)
                        } else {
                            if let otherDB = databases.first(where: { $0.keysCount > 0 && $0.index != selectedDB }) {
                                Button {
                                    selectedDB = otherDB.index
                                    Task { await loadKeysForDB(db: otherDB.index, resetCursor: true) }
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: "arrow.right.circle.fill")
                                        Text("Switch to db\(otherDB.index) (\(otherDB.keysCount) keys)")
                                    }
                                }
                                .font(STT.monoXs)
                                .buttonStyle(.borderedProminent)
                                .tint(STT.cyan)
                                .padding(.top, 4)
                            }

                            Button("+ Add Key") {
                                newKeyName = ""
                                newKeyType = "string"
                                newKeyValue = ""
                                newKeyTTL = ""
                                showAddKeyModal = true
                            }
                            .font(STT.monoXs)
                            .buttonStyle(.link)
                            .padding(.top, 2)
                        }
                    }
                    Spacer()
                } else {
                    List(selection: $selectedKeyName) {
                        ForEach(filteredKeys) { item in
                            keyRow(item)
                                .tag(item.key)
                        }
                    }
                    .listStyle(.plain)
                    .onChange(of: selectedKeyName) { _, key in
                        if let key {
                            Task { await loadKeyDetail(key) }
                        }
                    }
                }

                // Footer pagination / scan more
                HStack {
                    Text("\(filteredKeys.count) loaded")
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc600)
                    Spacer()
                    if nextCursor != "0" {
                        STTButton(title: "Scan More", symbol: "arrow.down.circle", kind: .ghost, loading: loadingMore) {
                            Task { await scanMoreKeys() }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(STT.zinc900.opacity(0.6))
                .overlay(alignment: .top) { STT.border.frame(height: 1) }
            }
        }
    }

    private func keyRow(_ item: ValkeyKeyItem) -> some View {
        HStack(spacing: 8) {
            // Type badge
            Text(item.type.uppercased())
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
                .foregroundStyle(typeBadgeColor(item.type))
                .background(typeBadgeColor(item.type).opacity(0.15))
                .clipShape(RoundedRectangle(cornerRadius: 3))

            // Key name
            Text(item.key)
                .font(STT.monoSm)
                .foregroundStyle(selectedKeyName == item.key ? STT.zinc100 : STT.zinc300)
                .lineLimit(1)

            Spacer()

            // Memory size if available
            if let mem = item.memoryUsage {
                Text(formatBytes(mem))
                    .font(STT.monoXs)
                    .foregroundStyle(STT.zinc600)
            }

            // TTL label
            Text(formatTTLShort(item.ttl))
                .font(STT.monoXs)
                .foregroundStyle(item.ttl > 0 ? STT.amber : STT.zinc600)

            // Delete key button
            Button {
                selectedKeyName = item.key
                showDeleteKeyAlert = true
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 10))
                    .foregroundStyle(STT.zinc600)
            }
            .buttonStyle(.plain)
            .help("Delete key")
        }
        .padding(.vertical, 3)
    }

    // MARK: - Key Workbench

    private var keyWorkbench: some View {
        STTCard(padding: 0) {
            if isAuthError && !isConnected {
                authRequiredWorkbench
            } else if loadingDetail {
                VStack(spacing: 8) {
                    Spacer()
                    ProgressView().controlSize(.small)
                    Text("Loading key details...").font(STT.monoXs).foregroundStyle(STT.zinc500)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let detail = keyDetail {
                VStack(spacing: 0) {
                    keyDetailHeader(detail)
                    keyDetailBody(detail)
                }
            } else {
                emptyWorkbench
            }
        }
    }

    private var authRequiredWorkbench: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 40))
                .foregroundStyle(STT.amber)
            VStack(spacing: 6) {
                Text("Valkey / Redis Authentication Required")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(STT.zinc100)
                Text("This Valkey / Redis instance has access control enabled (`requirepass`). Please enter password in toolbar.")
                    .font(STT.monoXs)
                    .foregroundStyle(STT.zinc400)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
            }

            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    secureField("Password", text: $password, width: 180, placeholder: "Enter password", isHighlighted: password.isEmpty)
                    STTButton(title: "Connect & Authenticate", symbol: "bolt.fill", kind: .primary, enabled: !selectedID.isEmpty, loading: isConnecting) {
                        Task { await connect() }
                    }
                }
            }
            .padding(16)
            .background(STT.zinc900)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.border, lineWidth: 1))

            Text("Password will be saved securely for this server so you won't need to re-enter it.")
                .font(STT.monoXs)
                .foregroundStyle(STT.zinc600)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
    }

    private var emptyWorkbench: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "bolt.horizontal.fill")
                .font(.system(size: 40))
                .foregroundStyle(STT.red.opacity(0.6))
            Text("Select a key to view its value")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(STT.zinc200)
            Text("Browse strings, hashes, lists, sets, and sorted sets in db\(selectedDB)")
                .font(STT.monoXs)
                .foregroundStyle(STT.zinc500)
            Button("+ Add New Key") {
                newKeyName = ""
                newKeyType = "string"
                newKeyValue = ""
                newKeyTTL = ""
                showAddKeyModal = true
            }
            .buttonStyle(.borderedProminent)
            .tint(STT.red)
            .controlSize(.regular)
            .padding(.top, 4)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func keyDetailHeader(_ detail: ValkeyKeyDetail) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                // Type badge
                Text(detail.type.uppercased())
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .foregroundStyle(typeBadgeColor(detail.type))
                    .background(typeBadgeColor(detail.type).opacity(0.15))
                    .clipShape(RoundedRectangle(cornerRadius: 3))

                // Key Title
                Text(detail.key)
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundStyle(STT.zinc100)
                    .lineLimit(1)

                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(detail.key, forType: .string)
                    app.showToast("Copied key name to clipboard")
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 11))
                        .foregroundStyle(STT.zinc500)
                }
                .buttonStyle(.plain)
                .help("Copy key name")

                Spacer()

                // Actions
                STTButton(title: "Rename", symbol: "pencil", kind: .outline) {
                    renameTargetKey = detail.key
                    showRenameModal = true
                }

                STTButton(title: "Delete", symbol: "trash", kind: .destructive) {
                    showDeleteKeyAlert = true
                }
            }

            // Metadata bar
            HStack(spacing: 16) {
                // TTL
                HStack(spacing: 4) {
                    Image(systemName: "clock")
                        .font(.system(size: 10))
                        .foregroundStyle(detail.ttl > 0 ? STT.amber : STT.zinc500)
                    Text("TTL: \(formatTTL(detail.ttl))")
                        .font(STT.monoXs)
                        .foregroundStyle(detail.ttl > 0 ? STT.amber : STT.zinc400)
                    Button("Edit") {
                        newTTLSeconds = detail.ttl > 0 ? "\(detail.ttl)" : "3600"
                        showSetTTLModal = true
                    }
                    .font(STT.monoXs)
                    .buttonStyle(.link)

                    if detail.ttl > 0 {
                        Button("Persist") {
                            Task { await persistCurrentKey() }
                        }
                        .font(STT.monoXs)
                        .buttonStyle(.link)
                    }
                }

                // Memory
                if let mem = detail.memoryUsage {
                    HStack(spacing: 4) {
                        Image(systemName: "memorychip")
                            .font(.system(size: 10))
                            .foregroundStyle(STT.zinc500)
                        Text("Size: \(formatBytes(mem))")
                            .font(STT.monoXs)
                            .foregroundStyle(STT.zinc400)
                    }
                }

                // Item count
                HStack(spacing: 4) {
                    Image(systemName: "number")
                        .font(.system(size: 10))
                        .foregroundStyle(STT.zinc500)
                    Text("\(lengthLabel(detail))")
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc400)
                }

                Spacer()
            }
        }
        .padding(12)
        .background(STT.zinc900.opacity(0.8))
        .overlay(alignment: .bottom) { STT.border.frame(height: 1) }
    }

    private func keyDetailBody(_ detail: ValkeyKeyDetail) -> some View {
        VStack(spacing: 0) {
            switch detail.type.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "string":
                stringEditorView(detail)
            case "hash":
                hashTableView(detail)
            case "list":
                listTableView(detail)
            case "set":
                setMembersView(detail)
            case "zset":
                zsetTableView(detail)
            default:
                rawTextView(detail.stringValue ?? detail.rawOutput ?? "No displayable value")
            }
        }
    }

    // MARK: - String Editor

    private func stringEditorView(_ detail: ValkeyKeyDetail) -> some View {
        let raw = detail.stringValue ?? detail.rawOutput ?? ""
        let (isJSON, pretty) = formatIfJSON(raw)

        return VStack(spacing: 0) {
            HStack {
                if isJSON {
                    Badge(text: "JSON", kind: .success)
                    Toggle("Formatted", isOn: $showJsonFormatted)
                        .toggleStyle(.checkbox)
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc400)
                }
                Text("\(raw.count) chars · \(raw.utf8.count) bytes")
                    .font(STT.monoXs)
                    .foregroundStyle(STT.zinc600)
                Spacer()
                if !isEditingString {
                    STTButton(title: "Edit Value", symbol: "pencil", kind: .outline) {
                        editingStringValue = raw
                        isEditingString = true
                    }
                } else {
                    STTButton(title: "Cancel", symbol: "xmark", kind: .ghost) {
                        isEditingString = false
                    }
                    STTButton(title: "Save Changes", symbol: "checkmark", kind: .primary, loading: savingString) {
                        Task { await saveStringChanges() }
                    }
                }
                STTButton(title: "Copy", symbol: "doc.on.doc", kind: .ghost) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(raw, forType: .string)
                    app.showToast("Copied value to clipboard")
                }
            }
            .padding(10)
            .background(STT.zinc950)
            .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

            if isEditingString {
                TextEditor(text: $editingStringValue)
                    .font(STT.monoSm)
                    .padding(10)
                    .scrollContentBackground(.hidden)
                    .background(STT.bg)
            } else if raw.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "doc.text")
                        .font(.system(size: 24))
                        .foregroundStyle(STT.zinc700)
                    Text("(empty string)")
                        .font(STT.monoSm)
                        .foregroundStyle(STT.zinc500)
                        .italic()
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(STT.bg)
            } else {
                ScrollView {
                    Text(showJsonFormatted && isJSON ? pretty : raw)
                        .font(STT.monoSm)
                        .foregroundStyle(STT.zinc100)
                        .textSelection(.enabled)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .background(STT.bg)
            }
        }
    }

    // MARK: - Hash Table View

    private func hashTableView(_ detail: ValkeyKeyDetail) -> some View {
        let entries = detail.hashFields ?? []
        let filtered = hashFieldFilter.isEmpty ? entries : entries.filter {
            $0.field.localizedCaseInsensitiveContains(hashFieldFilter) ||
            $0.value.localizedCaseInsensitiveContains(hashFieldFilter)
        }

        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(STT.zinc500)
                TextField("Search fields & values...", text: $hashFieldFilter)
                    .textFieldStyle(.plain)
                    .font(STT.monoSm)
                Spacer()
                Text("\(entries.count) fields").font(STT.monoXs).foregroundStyle(STT.zinc500)
                STTButton(title: "+ Add Field", symbol: "plus", kind: .outline) {
                    newHashField = ""
                    newHashValue = ""
                    showAddHashFieldModal = true
                }
            }
            .padding(10)
            .background(STT.zinc950)
            .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

            if entries.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 24))
                        .foregroundStyle(STT.zinc700)
                    Text("No fields in this hash")
                        .font(STT.monoSm)
                        .foregroundStyle(STT.zinc500)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(STT.bg)
            } else {
                ScrollView {
                    LazyVStack(spacing: 1) {
                        HStack {
                            Text("FIELD").font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(STT.zinc500).frame(width: 180, alignment: .leading)
                            Text("VALUE").font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(STT.zinc500).frame(maxWidth: .infinity, alignment: .leading)
                            Text("ACTIONS").font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(STT.zinc500).frame(width: 60, alignment: .trailing)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(STT.zinc900.opacity(0.4))

                        ForEach(filtered) { entry in
                            HStack(alignment: .top, spacing: 8) {
                                Text(entry.field)
                                    .font(STT.monoSmBold)
                                    .foregroundStyle(STT.violet)
                                    .frame(width: 180, alignment: .leading)
                                    .lineLimit(2)
                                    .textSelection(.enabled)

                                Text(entry.value)
                                    .font(STT.monoSm)
                                    .foregroundStyle(STT.zinc200)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .textSelection(.enabled)

                                HStack(spacing: 6) {
                                    Button {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(entry.value, forType: .string)
                                        app.showToast("Copied value to clipboard")
                                    } label: {
                                        Image(systemName: "doc.on.doc").font(.system(size: 10)).foregroundStyle(STT.zinc500)
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        Task { await deleteHashField(entry.field) }
                                    } label: {
                                        Image(systemName: "trash").font(.system(size: 10)).foregroundStyle(STT.zinc500)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .frame(width: 60, alignment: .trailing)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(STT.bg)
                            .overlay(alignment: .bottom) { STT.border.opacity(0.5).frame(height: 1) }
                        }
                    }
                }
            }
        }
    }

    // MARK: - List Table View

    private func listTableView(_ detail: ValkeyKeyDetail) -> some View {
        let items = detail.listItems ?? []

        return VStack(spacing: 0) {
            HStack {
                Text("\(items.count) elements in list").font(STT.monoXs).foregroundStyle(STT.zinc400)
                Spacer()
                STTButton(title: "+ Push Item", symbol: "plus", kind: .outline) {
                    newMemberValue = ""
                    showAddMemberModal = true
                }
            }
            .padding(10)
            .background(STT.zinc950)
            .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

            if items.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "list.bullet")
                        .font(.system(size: 24))
                        .foregroundStyle(STT.zinc700)
                    Text("No elements in this list")
                        .font(STT.monoSm)
                        .foregroundStyle(STT.zinc500)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(STT.bg)
            } else {
                ScrollView {
                    LazyVStack(spacing: 1) {
                        ForEach(items) { item in
                            HStack(alignment: .top, spacing: 10) {
                                Text("[\(item.index)]")
                                    .font(STT.monoXs)
                                    .foregroundStyle(STT.sky)
                                    .frame(width: 44, alignment: .leading)

                                Text(item.value)
                                    .font(STT.monoSm)
                                    .foregroundStyle(STT.zinc200)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .textSelection(.enabled)

                                Button {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(item.value, forType: .string)
                                    app.showToast("Copied element to clipboard")
                                } label: {
                                    Image(systemName: "doc.on.doc").font(.system(size: 10)).foregroundStyle(STT.zinc500)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(STT.bg)
                            .overlay(alignment: .bottom) { STT.border.opacity(0.5).frame(height: 1) }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Set Members View

    private func setMembersView(_ detail: ValkeyKeyDetail) -> some View {
        let members = detail.setMembers ?? []

        return VStack(spacing: 0) {
            HStack {
                Text("\(members.count) members in set").font(STT.monoXs).foregroundStyle(STT.zinc400)
                Spacer()
                STTButton(title: "+ Add Member", symbol: "plus", kind: .outline) {
                    newMemberValue = ""
                    showAddMemberModal = true
                }
            }
            .padding(10)
            .background(STT.zinc950)
            .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

            if members.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "circle.grid.2x1.left.filled")
                        .font(.system(size: 24))
                        .foregroundStyle(STT.zinc700)
                    Text("No members in this set")
                        .font(STT.monoSm)
                        .foregroundStyle(STT.zinc500)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(STT.bg)
            } else {
                ScrollView {
                    LazyVStack(spacing: 1) {
                        ForEach(members, id: \.self) { member in
                            HStack(spacing: 10) {
                                Text(member)
                                    .font(STT.monoSm)
                                    .foregroundStyle(STT.zinc200)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .textSelection(.enabled)

                                Button {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(member, forType: .string)
                                    app.showToast("Copied member to clipboard")
                                } label: {
                                    Image(systemName: "doc.on.doc").font(.system(size: 10)).foregroundStyle(STT.zinc500)
                                }
                                .buttonStyle(.plain)

                                Button {
                                    Task { await removeSetMember(member) }
                                } label: {
                                    Image(systemName: "trash").font(.system(size: 10)).foregroundStyle(STT.zinc500)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(STT.bg)
                            .overlay(alignment: .bottom) { STT.border.opacity(0.5).frame(height: 1) }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Sorted Set View

    private func zsetTableView(_ detail: ValkeyKeyDetail) -> some View {
        let entries = detail.zsetMembers ?? []

        return VStack(spacing: 0) {
            HStack {
                Text("\(entries.count) members with scores").font(STT.monoXs).foregroundStyle(STT.zinc400)
                Spacer()
                STTButton(title: "+ Add with Score", symbol: "plus", kind: .outline) {
                    newMemberValue = ""
                    newMemberScore = "0.0"
                    showAddMemberModal = true
                }
            }
            .padding(10)
            .background(STT.zinc950)
            .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

            if entries.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "arrow.up.and.down.circle")
                        .font(.system(size: 24))
                        .foregroundStyle(STT.zinc700)
                    Text("No members in this sorted set")
                        .font(STT.monoSm)
                        .foregroundStyle(STT.zinc500)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(STT.bg)
            } else {
                ScrollView {
                    LazyVStack(spacing: 1) {
                        HStack {
                            Text("SCORE").font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(STT.zinc500).frame(width: 90, alignment: .leading)
                            Text("MEMBER").font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(STT.zinc500).frame(maxWidth: .infinity, alignment: .leading)
                            Text("ACTIONS").font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(STT.zinc500).frame(width: 60, alignment: .trailing)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(STT.zinc900.opacity(0.4))

                        ForEach(entries) { entry in
                            HStack(spacing: 8) {
                                Text(String(format: "%.2f", entry.score))
                                    .font(STT.monoSmBold)
                                    .foregroundStyle(STT.emerald)
                                    .frame(width: 90, alignment: .leading)

                                Text(entry.member)
                                    .font(STT.monoSm)
                                    .foregroundStyle(STT.zinc200)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .textSelection(.enabled)

                                HStack(spacing: 6) {
                                    Button {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(entry.member, forType: .string)
                                        app.showToast("Copied member to clipboard")
                                    } label: {
                                        Image(systemName: "doc.on.doc").font(.system(size: 10)).foregroundStyle(STT.zinc500)
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        Task { await removeZSetMember(entry.member) }
                                    } label: {
                                        Image(systemName: "trash").font(.system(size: 10)).foregroundStyle(STT.zinc500)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .frame(width: 60, alignment: .trailing)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(STT.bg)
                            .overlay(alignment: .bottom) { STT.border.opacity(0.5).frame(height: 1) }
                        }
                    }
                }
            }
        }
    }

    private func rawTextView(_ text: String) -> some View {
        ScrollView {
            Text(text)
                .font(STT.monoSm)
                .foregroundStyle(STT.zinc200)
                .textSelection(.enabled)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .background(STT.bg)
    }

    // MARK: - CLI Console Pane

    private var cliPane: some View {
        STTCard(padding: 0) {
            VStack(spacing: 0) {
                // Console toolbar & Snippets
                HStack(spacing: 8) {
                    Text("Interactive Console").font(.system(size: 12, weight: .semibold)).foregroundStyle(STT.zinc200)
                    Spacer()
                    let chips = ["PING", "INFO", "DBSIZE", "KEYS *", "CLIENT LIST", "MEMORY STATS"]
                    ForEach(chips, id: \.self) { cmd in
                        Button(cmd) {
                            cliInput = cmd
                            Task { await runCLICommand() }
                        }
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .buttonStyle(.plain)
                        .foregroundStyle(STT.cyan)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(STT.cyan.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                    }
                    STTButton(title: "Clear", symbol: "xmark", kind: .ghost) {
                        cliOutput = ""
                    }
                }
                .padding(10)
                .background(STT.zinc950)
                .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

                // Console Output Window
                ScrollViewReader { proxy in
                    ScrollView {
                        Text(cliOutput)
                            .font(STT.monoSm)
                            .foregroundStyle(STT.zinc300)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                            .textSelection(.enabled)
                            .padding(12)
                            .id("bottom")
                    }
                    .background(Color.black.opacity(0.4))
                    .onChange(of: cliOutput) { _, _ in
                        withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
                    }
                }

                // Command Input Box
                HStack(spacing: 8) {
                    Text("db\(selectedDB)>").font(STT.monoXs).foregroundStyle(STT.red)
                    TextField("Enter Valkey / Redis command...", text: $cliInput)
                        .textFieldStyle(.plain)
                        .font(STT.monoSm)
                        .onSubmit {
                            Task { await runCLICommand() }
                        }
                    STTButton(title: "Send", symbol: "arrow.right", kind: .primary, loading: cliBusy) {
                        Task { await runCLICommand() }
                    }
                }
                .padding(10)
                .background(STT.zinc900)
                .overlay(alignment: .top) { STT.border.frame(height: 1) }
            }
        }
    }

    // MARK: - Telemetry Pane

    private var telemetryPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if isAuthError && !isConnected {
                    VStack(spacing: 16) {
                        Spacer().frame(height: 40)
                        Image(systemName: "lock.shield.fill")
                            .font(.system(size: 36))
                            .foregroundStyle(STT.amber)
                        VStack(spacing: 6) {
                            Text("Authentication Required for Telemetry")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(STT.zinc100)
                            Text("Accessing Valkey / Redis server INFO and telemetry requires authentication. Please enter password in toolbar.")
                                .font(STT.monoXs)
                                .foregroundStyle(STT.zinc400)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: 440)
                        }
                        STTButton(title: "Connect & Refresh", symbol: "bolt.fill", kind: .primary, loading: isConnecting) {
                            Task { await connect() }
                        }
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(32)
                } else if let info = serverInfo {
                    // Metric cards
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 180))], spacing: 10) {
                        telemetryCard(title: "Engine & Version", value: info.version.isEmpty ? "Valkey / Redis" : info.version, icon: "bolt.fill", tint: STT.red)
                        telemetryCard(title: "Uptime", value: "\(info.uptimeDays) days", icon: "clock", tint: STT.cyan)
                        telemetryCard(title: "Connected Clients", value: "\(info.connectedClients)", icon: "person.2", tint: STT.emerald)
                        telemetryCard(title: "Used Memory", value: info.usedMemoryHuman.isEmpty ? "—" : info.usedMemoryHuman, icon: "memorychip", tint: STT.violet)
                        telemetryCard(title: "Peak Memory", value: info.peakMemoryHuman.isEmpty ? "—" : info.peakMemoryHuman, icon: "chart.line.uptrend.xyaxis", tint: STT.amber)
                        telemetryCard(title: "Total Keys", value: "\(info.totalKeys)", icon: "key.fill", tint: STT.rose)
                        telemetryCard(title: "Commands Processed", value: "\(info.totalCommands)", icon: "arrow.triangle.2.circlepath", tint: STT.sky)
                        telemetryCard(title: "Hit Rate", value: info.hitRatePercentage.map { String(format: "%.1f%%", $0) } ?? "N/A", icon: "target", tint: STT.emerald)
                    }

                    // Raw INFO categories
                    ForEach(info.rawSections.keys.sorted(), id: \.self) { sectionName in
                        if let items = info.rawSections[sectionName], !items.isEmpty {
                            STTCard(padding: 12) {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(sectionName)
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundStyle(STT.zinc100)
                                    Divider()
                                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                                        ForEach(items, id: \.key) { kv in
                                            HStack {
                                                Text(kv.key).font(STT.monoXs).foregroundStyle(STT.zinc500)
                                                Spacer()
                                                Text(kv.value).font(STT.monoXs).foregroundStyle(STT.zinc200).lineLimit(1).textSelection(.enabled)
                                            }
                                            .padding(.horizontal, 4)
                                        }
                                    }
                                }
                            }
                        }
                    }
                } else if loadingServerInfo {
                    HStack {
                        Spacer()
                        ProgressView().controlSize(.small)
                        Text("Gathering telemetry...").font(STT.monoXs).foregroundStyle(STT.zinc500)
                        Spacer()
                    }
                    .padding(40)
                }
            }
        }
    }

    private func telemetryCard(title: String, value: String, icon: String, tint: Color) -> some View {
        STTCard(padding: 10) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: icon).font(.system(size: 12)).foregroundStyle(tint)
                    Text(title).font(STT.monoXs).foregroundStyle(STT.zinc500)
                }
                Text(value)
                    .font(.system(size: 16, weight: .bold, design: .monospaced))
                    .foregroundStyle(STT.zinc100)
            }
        }
    }

    // MARK: - Modals Implementation

    private var addKeyModal: some View {
        STTModal(title: "Add New Key to db\(selectedDB)", width: 480, height: 420, onClose: { showAddKeyModal = false }) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Key Name").font(STT.monoXs).foregroundStyle(STT.zinc400)
                    TextField("e.g. user:1001 or session:token", text: $newKeyName)
                        .textFieldStyle(.plain)
                        .font(STT.monoSm)
                        .padding(8)
                        .background(STT.zinc900)
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.zinc800, lineWidth: 1))
                }

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Data Type").font(STT.monoXs).foregroundStyle(STT.zinc400)
                        Picker("", selection: $newKeyType) {
                            Text("String").tag("string")
                            Text("Hash").tag("hash")
                            Text("List").tag("list")
                            Text("Set").tag("set")
                            Text("Sorted Set (ZSet)").tag("zset")
                        }
                        .pickerStyle(.menu)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Optional TTL (seconds)").font(STT.monoXs).foregroundStyle(STT.zinc400)
                        TextField("e.g. 3600 (leave blank for ∞)", text: $newKeyTTL)
                            .textFieldStyle(.plain)
                            .font(STT.monoSm)
                            .padding(8)
                            .background(STT.zinc900)
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.zinc800, lineWidth: 1))
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(newKeyType == "hash" ? "Initial Field & Value (field:value)" : "Initial Value").font(STT.monoXs).foregroundStyle(STT.zinc400)
                    TextEditor(text: $newKeyValue)
                        .font(STT.monoSm)
                        .frame(height: 110)
                        .padding(6)
                        .scrollContentBackground(.hidden)
                        .background(STT.zinc900)
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.zinc800, lineWidth: 1))
                }

                Spacer()

                HStack {
                    STTButton(title: "Cancel", symbol: "xmark", kind: .ghost) {
                        showAddKeyModal = false
                    }
                    Spacer()
                    STTButton(title: "Create Key", symbol: "checkmark", kind: .primary, enabled: !newKeyName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                        Task { await createNewKey() }
                    }
                }
            }
            .padding(16)
        }
    }

    private var setTTLModal: some View {
        STTModal(title: "Set TTL for \(selectedKeyName ?? "")", width: 420, height: 260, onClose: { showSetTTLModal = false }) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Enter expiration in seconds:").font(STT.monoXs).foregroundStyle(STT.zinc400)
                TextField("Seconds (e.g. 3600)", text: $newTTLSeconds)
                    .textFieldStyle(.plain)
                    .font(STT.monoSm)
                    .padding(8)
                    .background(STT.zinc900)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.zinc800, lineWidth: 1))

                HStack(spacing: 6) {
                    let presets = [("1m", 60), ("5m", 300), ("1h", 3600), ("24h", 86400), ("7d", 604800)]
                    ForEach(presets, id: \.0) { p in
                        Button(p.0) {
                            newTTLSeconds = "\(p.1)"
                        }
                        .font(STT.monoXs)
                        .buttonStyle(.bordered)
                    }
                }

                Spacer()

                HStack {
                    STTButton(title: "Cancel", symbol: "xmark", kind: .ghost) {
                        showSetTTLModal = false
                    }
                    Spacer()
                    STTButton(title: "Apply TTL", symbol: "clock", kind: .primary) {
                        Task { await applyTTL() }
                    }
                }
            }
            .padding(16)
        }
    }

    private var renameKeyModal: some View {
        STTModal(title: "Rename Key", width: 420, height: 220, onClose: { showRenameModal = false }) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Current key: \(renameTargetKey)").font(STT.monoXs).foregroundStyle(STT.zinc500)
                TextField("New key name", text: $newKeyName)
                    .textFieldStyle(.plain)
                    .font(STT.monoSm)
                    .padding(8)
                    .background(STT.zinc900)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.zinc800, lineWidth: 1))

                Spacer()

                HStack {
                    STTButton(title: "Cancel", symbol: "xmark", kind: .ghost) {
                        showRenameModal = false
                    }
                    Spacer()
                    STTButton(title: "Rename", symbol: "checkmark", kind: .primary, enabled: !newKeyName.isEmpty) {
                        Task { await executeRenameKey() }
                    }
                }
            }
            .padding(16)
        }
    }

    private var flushAlertModal: some View {
        STTModal(title: "Flush Database db\(selectedDB)?", width: 420, height: 220, onClose: { showFlushAlert = false }) {
            VStack(alignment: .leading, spacing: 14) {
                Text("⚠️ CAUTION: This will delete all keys inside db\(selectedDB). This action cannot be undone.")
                    .font(STT.monoSm)
                    .foregroundStyle(STT.red)

                Spacer()

                HStack {
                    STTButton(title: "Cancel", symbol: "xmark", kind: .ghost) {
                        showFlushAlert = false
                    }
                    Spacer()
                    STTButton(title: "Yes, Flush db\(selectedDB)", symbol: "trash.fill", kind: .destructive) {
                        Task { await executeFlushDB() }
                    }
                }
            }
            .padding(16)
        }
    }

    private var deleteKeyAlertModal: some View {
        STTModal(title: "Delete Key?", width: 420, height: 200, onClose: { showDeleteKeyAlert = false }) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Are you sure you want to delete '\(selectedKeyName ?? "")'?").font(STT.monoSm).foregroundStyle(STT.zinc200)

                Spacer()

                HStack {
                    STTButton(title: "Cancel", symbol: "xmark", kind: .ghost) {
                        showDeleteKeyAlert = false
                    }
                    Spacer()
                    STTButton(title: "Delete", symbol: "trash", kind: .destructive) {
                        Task { await executeDeleteKey() }
                    }
                }
            }
            .padding(16)
        }
    }

    private var addHashFieldModal: some View {
        STTModal(title: "Add Hash Field", width: 440, height: 260, onClose: { showAddHashFieldModal = false }) {
            VStack(alignment: .leading, spacing: 12) {
                TextField("Field name (e.g. email, age)", text: $newHashField)
                    .textFieldStyle(.plain)
                    .font(STT.monoSm)
                    .padding(8)
                    .background(STT.zinc900)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.zinc800, lineWidth: 1))

                TextField("Field value", text: $newHashValue)
                    .textFieldStyle(.plain)
                    .font(STT.monoSm)
                    .padding(8)
                    .background(STT.zinc900)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.zinc800, lineWidth: 1))

                Spacer()

                HStack {
                    STTButton(title: "Cancel", symbol: "xmark", kind: .ghost) {
                        showAddHashFieldModal = false
                    }
                    Spacer()
                    STTButton(title: "Save Field", symbol: "checkmark", kind: .primary, enabled: !newHashField.isEmpty) {
                        Task { await addHashField() }
                    }
                }
            }
            .padding(16)
        }
    }

    private var addMemberModal: some View {
        STTModal(title: "Add Member", width: 440, height: 260, onClose: { showAddMemberModal = false }) {
            VStack(alignment: .leading, spacing: 12) {
                if keyDetail?.type.lowercased() == "zset" {
                    TextField("Score (floating point)", text: $newMemberScore)
                        .textFieldStyle(.plain)
                        .font(STT.monoSm)
                        .padding(8)
                        .background(STT.zinc900)
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.zinc800, lineWidth: 1))
                }

                TextField("Member value", text: $newMemberValue)
                    .textFieldStyle(.plain)
                    .font(STT.monoSm)
                    .padding(8)
                    .background(STT.zinc900)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.zinc800, lineWidth: 1))

                Spacer()

                HStack {
                    STTButton(title: "Cancel", symbol: "xmark", kind: .ghost) {
                        showAddMemberModal = false
                    }
                    Spacer()
                    STTButton(title: "Add", symbol: "checkmark", kind: .primary, enabled: !newMemberValue.isEmpty) {
                        Task { await addMember() }
                    }
                }
            }
            .padding(16)
        }
    }

    // MARK: - Actions & Async Operations

    private func bootstrap() async {
        loadingInstances = true
        defer { loadingInstances = false }
        do {
            instances = try await app.session.fetchValkeyInstances()
            error = nil
            if let pref = app.valkeyContainerID, let found = instances.first(where: { $0.id == pref }) {
                selectedID = found.id
            } else if let first = instances.first {
                selectedID = first.id
            }
            applyInstanceDefaults()
            if !selectedID.isEmpty {
                await connect()
            }
        } catch {
            isConnected = false
            self.error = error.localizedDescription
        }
    }

    private func selectContainer(_ id: String) async {
        if instances.isEmpty {
            instances = (try? await app.session.fetchValkeyInstances()) ?? []
        }
        if let found = instances.first(where: { $0.id == id }) {
            selectedID = found.id
            applyInstanceDefaults()
            await connect()
        }
    }

    private func applyInstanceDefaults(keepCreds: Bool = false) {
        guard let sel = selectedInstance else { return }
        let srvKey = app.currentServerKey
        if let saved = ValkeyPasswordStore.get(serverId: srvKey, instanceId: sel.id), !saved.isEmpty {
            password = parseRedisPassword(from: saved)
        } else if !sel.password.isEmpty {
            let clean = parseRedisPassword(from: sel.password)
            password = clean
            ValkeyPasswordStore.save(password: clean, serverId: srvKey, instanceId: sel.id)
        } else if !keepCreds {
            password = ""
        }
    }

    private func reloadAll() async {
        await bootstrap()
    }

    private func connect() async {
        guard let inst = selectedInstance else { return }
        let cleanPass = parseRedisPassword(from: password)
        if cleanPass != password {
            password = cleanPass
        }
        var currentInst = inst
        currentInst.password = cleanPass
        let targetInst = currentInst
        error = nil
        isConnecting = true
        defer { isConnecting = false }

        async let dbTask = app.session.valkeyListDatabases(instance: targetInst)
        async let infoTask = app.session.valkeyGetServerInfo(instance: targetInst)

        do {
            databases = try await dbTask
            serverInfo = try await infoTask
            isConnected = true
            error = nil

            // Save password in persistent store so the user is never asked again
            if !cleanPass.isEmpty {
                ValkeyPasswordStore.save(password: cleanPass, serverId: app.currentServerKey, instanceId: inst.id)
            }

            // Auto-select first database that contains keys if currently selected DB has 0 keys
            var targetDB = selectedDB
            if let current = databases.first(where: { $0.index == selectedDB }), current.keysCount == 0 {
                if let firstWithKeys = databases.first(where: { $0.keysCount > 0 }) {
                    targetDB = firstWithKeys.index
                    selectedDB = firstWithKeys.index
                }
            }

            await loadKeysForDB(db: targetDB, resetCursor: true)
        } catch {
            isConnected = false
            databases = []
            keys = []
            keyDetail = nil
            serverInfo = nil
            self.error = error.localizedDescription
        }
    }

    private func loadKeysForDB(db: Int? = nil, resetCursor: Bool = false) async {
        guard let inst = selectedInstance else { return }
        var currentInst = inst
        currentInst.password = parseRedisPassword(from: password)
        loadingKeys = true
        defer { loadingKeys = false }

        let activeDB = db ?? selectedDB
        let cur = resetCursor ? "0" : nextCursor
        do {
            let pat = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
            let result = try await app.session.valkeyScanKeys(
                instance: currentInst,
                db: activeDB,
                match: pat.isEmpty ? "*" : pat,
                count: 150,
                cursor: cur
            )
            nextCursor = result.nextCursor
            if resetCursor {
                keys = result.keys
                selectedKeyName = keys.first?.key
                if let firstKey = selectedKeyName {
                    await loadKeyDetail(firstKey, db: activeDB)
                } else {
                    keyDetail = nil
                }
            } else {
                keys.append(contentsOf: result.keys)
            }
            isConnected = true
            error = nil
        } catch {
            self.error = error.localizedDescription
            if error.localizedDescription.contains("Authentication") || error.localizedDescription.contains("password") || error.localizedDescription.contains("NOAUTH") {
                isConnected = false
            }
        }
    }

    private func scanMoreKeys() async {
        guard nextCursor != "0" else { return }
        loadingMore = true
        defer { loadingMore = false }
        await loadKeysForDB(db: selectedDB, resetCursor: false)
    }

    private func loadKeyDetail(_ key: String, db: Int? = nil) async {
        guard let inst = selectedInstance else { return }
        var currentInst = inst
        currentInst.password = password
        loadingDetail = true
        defer { loadingDetail = false }
        isEditingString = false

        let activeDB = db ?? selectedDB
        do {
            let detail = try await app.session.valkeyGetKeyDetail(
                instance: currentInst,
                db: activeDB,
                key: key
            )
            keyDetail = detail
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func saveStringChanges() async {
        guard let inst = selectedInstance, let key = selectedKeyName else { return }
        var currentInst = inst
        currentInst.password = password
        savingString = true
        defer { savingString = false }

        do {
            try await app.session.valkeySetString(
                instance: currentInst,
                db: selectedDB,
                key: key,
                value: editingStringValue,
                ttl: keyDetail?.ttl
            )
            isEditingString = false
            await loadKeyDetail(key)
            app.showToast("Saved value for \(key)")
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func createNewKey() async {
        guard let inst = selectedInstance else { return }
        var currentInst = inst
        currentInst.password = password
        let key = newKeyName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        let ttl = Int64(newKeyTTL.trimmingCharacters(in: .whitespacesAndNewlines))

        do {
            switch newKeyType {
            case "string":
                try await app.session.valkeySetString(instance: currentInst, db: selectedDB, key: key, value: newKeyValue, ttl: ttl)
            case "hash":
                let parts = newKeyValue.split(separator: ":", maxSplits: 1)
                let f = parts.count > 0 ? String(parts[0]) : "field"
                let v = parts.count > 1 ? String(parts[1]) : "value"
                try await app.session.valkeyHashSetField(instance: currentInst, db: selectedDB, key: key, field: f, value: v)
                if let ttl, ttl > 0 { try await app.session.valkeySetTTL(instance: currentInst, db: selectedDB, key: key, ttl: ttl) }
            case "list":
                try await app.session.valkeyListPush(instance: currentInst, db: selectedDB, key: key, value: newKeyValue, toTail: true)
                if let ttl, ttl > 0 { try await app.session.valkeySetTTL(instance: currentInst, db: selectedDB, key: key, ttl: ttl) }
            case "set":
                try await app.session.valkeySetAddMember(instance: currentInst, db: selectedDB, key: key, member: newKeyValue)
                if let ttl, ttl > 0 { try await app.session.valkeySetTTL(instance: currentInst, db: selectedDB, key: key, ttl: ttl) }
            case "zset":
                try await app.session.valkeyZSetAddMember(instance: currentInst, db: selectedDB, key: key, member: newKeyValue, score: 1.0)
                if let ttl, ttl > 0 { try await app.session.valkeySetTTL(instance: currentInst, db: selectedDB, key: key, ttl: ttl) }
            default:
                break
            }
            showAddKeyModal = false
            app.showToast("Created key \(key)")
            await loadKeysForDB(resetCursor: true)
            selectedKeyName = key
            await loadKeyDetail(key)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func executeDeleteKey() async {
        guard let inst = selectedInstance, let key = selectedKeyName else { return }
        var currentInst = inst
        currentInst.password = password
        do {
            try await app.session.valkeyDeleteKey(instance: currentInst, db: selectedDB, key: key)
            showDeleteKeyAlert = false
            app.showToast("Deleted key \(key)")
            await loadKeysForDB(resetCursor: true)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func executeRenameKey() async {
        guard let inst = selectedInstance else { return }
        var currentInst = inst
        currentInst.password = password
        let newK = newKeyName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newK.isEmpty, !renameTargetKey.isEmpty else { return }

        do {
            try await app.session.valkeyRenameKey(instance: currentInst, db: selectedDB, oldKey: renameTargetKey, newKey: newK)
            showRenameModal = false
            app.showToast("Renamed key to \(newK)")
            await loadKeysForDB(resetCursor: true)
            selectedKeyName = newK
            await loadKeyDetail(newK)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func applyTTL() async {
        guard let inst = selectedInstance, let key = selectedKeyName else { return }
        var currentInst = inst
        currentInst.password = password
        guard let sec = Int64(newTTLSeconds.trimmingCharacters(in: .whitespacesAndNewlines)) else { return }

        do {
            try await app.session.valkeySetTTL(instance: currentInst, db: selectedDB, key: key, ttl: sec)
            showSetTTLModal = false
            app.showToast("TTL updated to \(sec)s for \(key)")
            await loadKeyDetail(key)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func persistCurrentKey() async {
        guard let inst = selectedInstance, let key = selectedKeyName else { return }
        var currentInst = inst
        currentInst.password = password
        do {
            try await app.session.valkeyPersistKey(instance: currentInst, db: selectedDB, key: key)
            app.showToast("Removed expiration for \(key)")
            await loadKeyDetail(key)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func executeFlushDB() async {
        guard let inst = selectedInstance else { return }
        var currentInst = inst
        currentInst.password = password
        do {
            try await app.session.valkeyFlushDB(instance: currentInst, db: selectedDB)
            showFlushAlert = false
            app.showToast("Flushed db\(selectedDB)")
            await loadKeysForDB(resetCursor: true)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func addHashField() async {
        guard let inst = selectedInstance, let key = selectedKeyName else { return }
        var currentInst = inst
        currentInst.password = password
        let f = newHashField.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !f.isEmpty else { return }

        do {
            try await app.session.valkeyHashSetField(instance: currentInst, db: selectedDB, key: key, field: f, value: newHashValue)
            showAddHashFieldModal = false
            await loadKeyDetail(key)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func deleteHashField(_ field: String) async {
        guard let inst = selectedInstance, let key = selectedKeyName else { return }
        var currentInst = inst
        currentInst.password = password
        do {
            try await app.session.valkeyHashDeleteField(instance: currentInst, db: selectedDB, key: key, field: field)
            await loadKeyDetail(key)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func addMember() async {
        guard let inst = selectedInstance, let key = selectedKeyName, let type = keyDetail?.type.lowercased() else { return }
        var currentInst = inst
        currentInst.password = password
        let val = newMemberValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !val.isEmpty else { return }

        do {
            if type == "list" {
                try await app.session.valkeyListPush(instance: currentInst, db: selectedDB, key: key, value: val, toTail: true)
            } else if type == "set" {
                try await app.session.valkeySetAddMember(instance: currentInst, db: selectedDB, key: key, member: val)
            } else if type == "zset" {
                let score = Double(newMemberScore.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0.0
                try await app.session.valkeyZSetAddMember(instance: currentInst, db: selectedDB, key: key, member: val, score: score)
            }
            showAddMemberModal = false
            await loadKeyDetail(key)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func removeSetMember(_ member: String) async {
        guard let inst = selectedInstance, let key = selectedKeyName else { return }
        var currentInst = inst
        currentInst.password = password
        do {
            try await app.session.valkeySetRemoveMember(instance: currentInst, db: selectedDB, key: key, member: member)
            await loadKeyDetail(key)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func removeZSetMember(_ member: String) async {
        guard let inst = selectedInstance, let key = selectedKeyName else { return }
        var currentInst = inst
        currentInst.password = password
        do {
            try await app.session.valkeyZSetRemoveMember(instance: currentInst, db: selectedDB, key: key, member: member)
            await loadKeyDetail(key)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func runCLICommand() async {
        let cmd = cliInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cmd.isEmpty, let inst = selectedInstance else { return }
        var currentInst = inst
        currentInst.password = password
        cliBusy = true
        defer { cliBusy = false }

        // Support direct AUTH <pass> command in CLI
        let parts = cmd.split(separator: " ", maxSplits: 1)
        if parts.first?.uppercased() == "AUTH", parts.count > 1 {
            let authPass = parseRedisPassword(from: String(parts[1]))
            self.password = authPass
            currentInst.password = authPass
            ValkeyPasswordStore.save(password: authPass, serverId: app.currentServerKey, instanceId: inst.id)
            Task { await connect() }
        }

        cliOutput += "\ndb\(selectedDB)> \(cmd)\n"
        cliInput = ""

        do {
            let res = try await app.session.valkeyRawCLI(instance: currentInst, db: selectedDB, command: cmd)
            cliOutput += res.isEmpty ? "(empty output)\n" : "\(res)\n"
            if isAuthError {
                error = nil
                isConnected = true
            }
        } catch {
            let msg = error.localizedDescription
            cliOutput += "(error) \(msg)\n"
            if msg.contains("Authentication") || msg.contains("password") || msg.contains("NOAUTH") {
                self.error = msg
                isConnected = false
            }
        }
    }

    // MARK: - Helpers

    private func secureField(
        _ label: String,
        text: Binding<String>,
        width: CGFloat,
        placeholder: String = "Password",
        isHighlighted: Bool = false
    ) -> some View {
        HStack(spacing: 6) {
            Text(label).font(STT.monoXs).foregroundStyle(isHighlighted ? STT.amber : STT.zinc500)
            SecureField(placeholder, text: text)
                .textFieldStyle(.plain)
                .font(STT.monoSm)
                .padding(.horizontal, 8)
                .frame(width: width, height: 28)
                .background(STT.zinc900)
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(isHighlighted ? STT.amber.opacity(0.85) : STT.zinc800, lineWidth: 1)
                )
                .onSubmit { Task { await connect() } }
        }
    }

    private func typeBadgeColor(_ type: String) -> Color {
        switch type.lowercased() {
        case "string": return STT.cyan
        case "hash": return STT.violet
        case "list": return STT.sky
        case "set": return STT.amber
        case "zset": return STT.emerald
        case "stream": return STT.rose
        default: return STT.zinc400
        }
    }

    private func formatBytes(_ bytes: Int64) -> String {
        if bytes < 1024 { return "\(bytes) B" }
        let kb = Double(bytes) / 1024.0
        if kb < 1024 { return String(format: "%.1f KB", kb) }
        let mb = kb / 1024.0
        return String(format: "%.1f MB", mb)
    }

    private func formatTTL(_ ttl: Int64) -> String {
        if ttl == -1 { return "No Expiry (∞)" }
        if ttl == -2 { return "Expired" }
        if ttl < 60 { return "\(ttl)s" }
        if ttl < 3600 { return "\(ttl / 60)m \(ttl % 60)s" }
        let hours = ttl / 3600
        let mins = (ttl % 3600) / 60
        if hours < 24 { return "\(hours)h \(mins)m" }
        let days = hours / 24
        let remHours = hours % 24
        return "\(days)d \(remHours)h"
    }

    private func formatTTLShort(_ ttl: Int64) -> String {
        if ttl == -1 { return "∞" }
        if ttl == -2 { return "exp" }
        if ttl < 60 { return "\(ttl)s" }
        if ttl < 3600 { return "\(ttl / 60)m" }
        let hours = ttl / 3600
        if hours < 24 { return "\(hours)h" }
        return "\(hours / 24)d"
    }

    private func lengthLabel(_ detail: ValkeyKeyDetail) -> String {
        switch detail.type.lowercased() {
        case "string": return "\(detail.length) chars"
        case "hash": return "\(detail.length) fields"
        case "list": return "\(detail.length) items"
        case "set": return "\(detail.length) members"
        case "zset": return "\(detail.length) members"
        case "stream": return "\(detail.length) entries"
        default: return "\(detail.length)"
        }
    }

    private func formatIfJSON(_ str: String) -> (isJSON: Bool, pretty: String) {
        guard let data = str.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data),
              let prettyData = try? JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys]),
              let prettyStr = String(data: prettyData, encoding: .utf8) else {
            return (false, str)
        }
        return (true, prettyStr)
    }
}
