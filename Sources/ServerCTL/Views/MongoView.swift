import SwiftUI

struct MongoView: View {
    @EnvironmentObject var app: AppState
    @State private var instances: [MongoInstance] = []
    @State private var selectedID = ""
    @State private var username = ""
    @State private var password = ""
    @State private var authDB = "admin"
    @State private var databases: [MongoDatabase] = []
    @State private var collections: [MongoCollection] = []
    @State private var documents: [MongoDocument] = []
    @State private var selectedDB: String?
    @State private var selectedCol: String?
    @State private var query = "{}"
    @State private var textFilter = ""
    @State private var skip = 0
    @State private var limit = 50
    @State private var total = 0
    @State private var showSystem = false
    @State private var expanded: String?
    @State private var loadingList = true
    @State private var loadingDBs = false
    @State private var loadingCols = false
    @State private var loadingDocs = false
    @State private var error: String?

    @State private var pane: Pane = .browse
    @State private var browseMode: MongoCommandKind = .find
    @State private var stages: [MongoAggStage] = [MongoAggStage(op: "$match", json: "{}")]

    @State private var showCreateDB = false
    @State private var showCreateCol = false
    @State private var newDBName = ""
    @State private var newDBCollection = ""
    @State private var newColName = ""
    @State private var creating = false

    @State private var shellInput = ""
    @State private var shellOutput = ""
    @State private var shellDB = "admin"
    @State private var shellBusy = false
    @State private var shellCursor: Int?
    @FocusState private var shellFocused: Bool

    @State private var history: [MongoHistoryItem] = []
    @State private var saved: [MongoSavedCommand] = []
    @State private var showHistory = false
    @State private var saveDraft: SaveDraft?
    @State private var saveTitle = ""

    // Backup & Restore State
    @State private var backups: [MongoBackupItem] = []
    @State private var loadingBackups = false
    @State private var creatingBackup = false
    @State private var restoringBackup = false
    @State private var selectedBackupTargetDB = ""
    @State private var backupStatusMessage: String?

    // Performance State
    @State private var perfStats: MongoPerformanceStats = MongoPerformanceStats()
    @State private var loadingPerf = false
    @State private var settingProfiling = false
    @State private var perfTargetDB = "admin"


    private enum Pane: String, CaseIterable, Identifiable {
        case browse, shell, saved, backup, performance
        var id: String { rawValue }
        var title: String {
            switch self {
            case .browse: return "Browse"
            case .shell: return "Shell"
            case .saved: return "Saved"
            case .backup: return "Backup & Restore"
            case .performance: return "Performance"
            }
        }
    }


    private struct SaveDraft: Identifiable {
        let id = UUID()
        var kind: MongoCommandKind
        var command: String
        var database: String
        var collection: String
    }

    private var selected: MongoInstance? {
        instances.first(where: { $0.id == selectedID })
    }

    private var visibleDatabases: [MongoDatabase] {
        showSystem ? databases : databases.filter { !$0.isSystem }
    }

    private var visibleDocuments: [MongoDocument] {
        let needle = textFilter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard browseMode == .find, !needle.isEmpty else { return documents }
        return documents.filter { $0.pretty.localizedCaseInsensitiveContains(needle) }
    }

    private var serverKey: String {
        "\(app.username)@\(app.host):\(app.port)"
    }

    private var canRunBrowse: Bool {
        selectedCol != nil && !selectedID.isEmpty && !loadingDocs
    }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                PageHeader(
                    title: "MongoDB",
                    subtitle: selected.map { "\($0.name) · \($0.image)" } ?? "Browse data in Docker MongoDB",
                    actions: AnyView(
                        HStack(spacing: 8) {
                            STTButton(title: "History", symbol: "clock.arrow.circlepath", kind: .outline) {
                                showHistory = true
                            }
                            STTButton(title: "Refresh", symbol: "arrow.clockwise", kind: .ghost, loading: loadingList || loadingDBs) {
                                Task { await reloadAll() }
                            }
                        }
                    )
                )
                VStack(alignment: .leading, spacing: 10) {
                    if let error { ErrorBanner(text: error) { Task { await reloadAll() } } }
                    toolbar
                    tabs
                }
                .padding(.horizontal, 24)
                .padding(.top, 14)

                Group {
                    switch pane {
                    case .browse:
                        HSplitView {
                            sidebar
                                .frame(minWidth: 220, idealWidth: 260, maxWidth: 340)
                            documentsPane
                                .frame(minWidth: 420)
                        }
                    case .shell:
                        shellPane
                    case .saved:
                        savedPane
                    case .backup:
                        backupPane
                    case .performance:
                        performancePane
                    }
                }
                .padding(16)
            }


            if showCreateDB { createDBModal }
            if showCreateCol { createColModal }
            if showHistory { historyModal }
            if saveDraft != nil { saveModal }
        }
        .task { await bootstrap() }
        .onAppear { loadStores() }
        .onChange(of: serverKey) { _, _ in loadStores() }
        .onChange(of: app.mongoContainerID) { _, id in
            if let id { Task { await selectContainer(id) } }
        }
        .onChange(of: pane) { _, new in
            if new == .shell {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { shellFocused = true }
            }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            Picker("Container", selection: $selectedID) {
                if instances.isEmpty {
                    Text("No running MongoDB").tag("")
                }
                ForEach(instances) { inst in
                    Text(inst.name).tag(inst.id)
                }
            }
            .pickerStyle(.menu)
            .frame(maxWidth: 240)
            .onChange(of: selectedID) { _, _ in
                applyInstanceDefaults()
                Task { await connect() }
            }

            field("User", text: $username, width: 120)
            secureField("Password", text: $password, width: 140)
            field("Auth DB", text: $authDB, width: 90)

            STTButton(title: "Connect", symbol: "bolt.fill", kind: .primary, enabled: !selectedID.isEmpty, loading: loadingDBs) {
                Task { await connect() }
            }
            Spacer()
            Toggle("System DBs", isOn: $showSystem)
                .toggleStyle(.checkbox)
                .font(.system(size: 11))
                .foregroundStyle(STT.zinc400)
        }
    }

    private var tabs: some View {
        HStack(spacing: 0) {
            ForEach(Pane.allCases) { item in
                Button {
                    pane = item
                } label: {
                    VStack(spacing: 6) {
                        Text(item.title)
                            .font(.system(size: 12, weight: pane == item ? .semibold : .medium))
                            .foregroundStyle(pane == item ? app.accent : STT.zinc500)
                        (pane == item ? app.accent : Color.clear).frame(height: 2)
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 4)
                }
                .buttonStyle(.plain)
            }
            Spacer()
            if pane == .browse, let db = selectedDB {
                Text(selectedCol.map { "\(db).\($0)" } ?? db)
                    .font(STT.monoXs)
                    .foregroundStyle(STT.zinc600)
            } else if pane == .shell {
                Text("\(shellDB)>")
                    .font(STT.monoXs)
                    .foregroundStyle(STT.zinc600)
            }
        }
        .overlay(alignment: .bottom) { STT.border.frame(height: 1) }
    }

    private var sidebar: some View {
        STTCard(padding: 0) {
            HStack {
                Text("DATABASES").font(STT.monoXs).tracking(1).foregroundStyle(STT.zinc400)
                Spacer()
                if loadingDBs { ProgressView().controlSize(.mini) }
                plusButton(help: "Create database", enabled: !selectedID.isEmpty) {
                    newDBName = ""
                    newDBCollection = ""
                    showCreateDB = true
                }
            }
            .padding(12)
            if visibleDatabases.isEmpty && !loadingDBs {
                Text(selectedID.isEmpty ? "Select a running MongoDB container" : "No databases")
                    .font(STT.monoSm)
                    .foregroundStyle(STT.zinc600)
                    .padding(12)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(visibleDatabases) { db in
                        Button {
                            Task { await openDB(db.name) }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: selectedDB == db.name ? "cylinder.split.1x2.fill" : "cylinder.split.1x2")
                                    .font(.system(size: 11))
                                    .foregroundStyle(selectedDB == db.name ? app.accent : STT.zinc500)
                                Text(db.name)
                                    .font(STT.monoSm)
                                    .foregroundStyle(selectedDB == db.name ? STT.zinc100 : STT.zinc300)
                                    .lineLimit(1)
                                Spacer()
                                Text(Formatters.bytes(db.size))
                                    .font(STT.monoXs)
                                    .foregroundStyle(STT.zinc600)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(selectedDB == db.name ? STT.zinc800 : Color.clear)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if selectedDB == db.name {
                            collectionList
                        }
                    }
                }
            }
        }
    }

    private var collectionList: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("COLLECTIONS").font(STT.monoXs).tracking(0.6).foregroundStyle(STT.zinc600)
                Spacer()
                plusButton(help: "Create collection", enabled: selectedDB != nil) {
                    newColName = ""
                    showCreateCol = true
                }
            }
            .padding(.leading, 28)
            .padding(.trailing, 12)
            .padding(.top, 4)

            if loadingCols {
                HStack {
                    ProgressView().controlSize(.mini)
                    Text("Collections…").font(STT.monoXs).foregroundStyle(STT.zinc500)
                }
                .padding(.leading, 32)
                .padding(.vertical, 6)
            } else if collections.isEmpty {
                Text("No collections")
                    .font(STT.monoXs)
                    .foregroundStyle(STT.zinc600)
                    .padding(.leading, 32)
                    .padding(.vertical, 6)
            } else {
                ForEach(collections) { col in
                    Button {
                        Task { await openCol(col.name) }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "tablecells")
                                .font(.system(size: 10))
                                .foregroundStyle(selectedCol == col.name ? app.accent : STT.zinc600)
                            Text(col.name)
                                .font(STT.monoSm)
                                .foregroundStyle(selectedCol == col.name ? STT.zinc100 : STT.zinc400)
                                .lineLimit(1)
                            Spacer()
                            Text("\(col.count)")
                                .font(STT.monoXs)
                                .foregroundStyle(STT.zinc600)
                        }
                        .padding(.leading, 28)
                        .padding(.trailing, 12)
                        .padding(.vertical, 5)
                        .background(selectedCol == col.name ? STT.zinc800.opacity(0.8) : Color.clear)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var documentsPane: some View {
        STTCard(padding: 0) {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Text(selectedCol.map { "\(selectedDB ?? "") · \($0)" } ?? "DOCUMENTS")
                        .font(STT.monoXs)
                        .tracking(0.6)
                        .foregroundStyle(STT.zinc400)
                    if selectedCol != nil {
                        Text(docCountLabel)
                            .font(STT.monoXs)
                            .foregroundStyle(STT.zinc600)
                    }
                    Spacer()
                    Picker("Mode", selection: $browseMode) {
                        Text("Find").tag(MongoCommandKind.find)
                        Text("Aggregate").tag(MongoCommandKind.aggregate)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 180)
                    if loadingDocs { ProgressView().controlSize(.mini) }
                }
                .padding(.horizontal, 12)
                .padding(.top, 12)

                if browseMode == .find {
                    findBar
                } else {
                    aggregateBar
                }

                if selectedCol == nil {
                    Text("Select a collection to view documents")
                        .font(STT.mono)
                        .foregroundStyle(STT.zinc600)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if visibleDocuments.isEmpty && !loadingDocs {
                    Text(browseMode == .find && !textFilter.isEmpty ? "No documents match the filter" : "No documents")
                        .font(STT.mono)
                        .foregroundStyle(STT.zinc600)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 8) {
                            ForEach(visibleDocuments) { doc in
                                docCard(doc)
                            }
                        }
                        .padding(12)
                    }
                }
            }
        }
    }

    private var findBar: some View {
        HStack(spacing: 8) {
            labeled("Query") {
                TextField("{ \"field\": \"value\" }", text: $query)
                    .textFieldStyle(.plain)
                    .font(STT.monoSm)
            }
            labeled("Filter") {
                TextField("Contains…", text: $textFilter)
                    .textFieldStyle(.plain)
                    .font(STT.monoSm)
            }
            limitPager
                    STTButton(title: "Run", symbol: "play.fill", kind: .primary, enabled: canRunBrowse, loading: loadingDocs) {
                        skip = 0
                        Task { await loadDocs(record: true) }
                    }
            STTButton(title: "Save", symbol: "bookmark", kind: .outline, enabled: selectedCol != nil) {
                beginSave(kind: .find, command: query.isEmpty ? "{}" : query)
            }
        }
        .padding(12)
        .overlay(alignment: .bottom) { STT.border.frame(height: 1) }
    }

    private var aggregateBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("PIPELINE").font(STT.monoXs).tracking(0.6).foregroundStyle(STT.zinc500)
                Text("Stages run on the server, then skip/limit")
                    .font(STT.monoXs)
                    .foregroundStyle(STT.zinc600)
                Spacer()
                Menu {
                    ForEach(MongoAggStage.operators, id: \.self) { op in
                        Button(op) {
                            stages.append(MongoAggStage(op: op, json: MongoAggStage.template(for: op)))
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus").font(.system(size: 11, weight: .semibold))
                        Text("Add stage").font(.system(size: 12, weight: .medium))
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .foregroundStyle(STT.zinc100)
                    .background(STT.zinc800)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.zinc700, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                limitPager
                    STTButton(title: "Run", symbol: "play.fill", kind: .primary, enabled: canRunBrowse, loading: loadingDocs) {
                        skip = 0
                        Task { await loadDocs(record: true) }
                    }
                STTButton(title: "Save", symbol: "bookmark", kind: .outline, enabled: selectedCol != nil) {
                    if let json = try? pipelineJSON() {
                        beginSave(kind: .aggregate, command: json)
                    }
                }
            }
            ForEach($stages) { $stage in
                HStack(spacing: 8) {
                    Picker("", selection: $stage.op) {
                        ForEach(MongoAggStage.operators, id: \.self) { op in
                            Text(op).tag(op)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(width: 130)
                    TextField("{ }", text: $stage.json)
                        .textFieldStyle(.plain)
                        .font(STT.monoSm)
                        .padding(.horizontal, 8)
                        .frame(height: 28)
                        .background(STT.zinc900)
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.zinc800, lineWidth: 1))
                    Button {
                        if stages.count > 1 {
                            stages.removeAll { $0.id == stage.id }
                        } else {
                            stage.json = MongoAggStage.template(for: stage.op)
                        }
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                            .foregroundStyle(STT.red.opacity(0.85))
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(.plain)
                    .help("Remove stage")
                }
            }
        }
        .padding(12)
        .overlay(alignment: .bottom) { STT.border.frame(height: 1) }
    }

    private var limitPager: some View {
        HStack(spacing: 8) {
            Picker("Limit", selection: $limit) {
                Text("20").tag(20)
                Text("50").tag(50)
                Text("100").tag(100)
            }
            .pickerStyle(.menu)
            .frame(width: 70)
            STTButton(title: "", symbol: "chevron.left", kind: .ghost, enabled: skip > 0 && !loadingDocs) {
                skip = max(0, skip - limit)
                Task { await loadDocs() }
            }
            STTButton(title: "", symbol: "chevron.right", kind: .ghost, enabled: skip + limit < total && !loadingDocs) {
                skip += limit
                Task { await loadDocs() }
            }
        }
    }

    private var shellPane: some View {
        STTCard(padding: 0) {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Text("MONGOSH")
                        .font(STT.monoXs)
                        .tracking(0.6)
                        .foregroundStyle(STT.zinc400)
                    Text("\(shellDB) · show dbs · use <db> · db.col.find({})")
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc600)
                    Spacer()
                    if shellBusy { ProgressView().controlSize(.mini) }
                    STTButton(title: "Save", symbol: "bookmark", kind: .outline, enabled: !shellInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                        beginSave(kind: .shell, command: shellInput, database: shellDB, collection: "")
                    }
                    Button("Clear") { shellOutput = "" }
                        .font(.system(size: 11))
                        .buttonStyle(.plain)
                        .foregroundStyle(STT.zinc500)
                }
                .padding(.horizontal, 12)
                .padding(.top, 12)
                .padding(.bottom, 8)

                ScrollViewReader { proxy in
                    ScrollView {
                        Text(shellOutput.isEmpty ? "Connected. Type a mongosh command below." : shellOutput)
                            .font(STT.mono)
                            .foregroundStyle(STT.zinc200)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .id("mongo-shell-end")
                    }
                    .background(STT.zinc900)
                    .onChange(of: shellOutput) { _, _ in
                        proxy.scrollTo("mongo-shell-end", anchor: .bottom)
                    }
                }

                HStack(spacing: 8) {
                    Text("\(shellDB)>")
                        .font(STT.mono)
                        .foregroundStyle(app.accent)
                        .lineLimit(1)
                        .frame(minWidth: 40, alignment: .leading)

                    TextField("db.users.find({})  ·  Tab complete, ↑ history", text: $shellInput)
                        .textFieldStyle(.plain)
                        .font(STT.mono)
                        .focused($shellFocused)
                        .onSubmit { Task { await runShell() } }
                        .onKeyPress(.upArrow) {
                            recallShell(older: true)
                            return .handled
                        }
                        .onKeyPress(.downArrow) {
                            recallShell(older: false)
                            return .handled
                        }

                    STTButton(
                        title: "Run",
                        symbol: "return",
                        kind: .primary,
                        enabled: !selectedID.isEmpty && !shellInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                        loading: shellBusy
                    ) {
                        Task { await runShell() }
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 44)
                .overlay(alignment: .top) { STT.border.frame(height: 1) }
            }
        }
    }

    private var savedPane: some View {
        STTCard(padding: 0) {
            VStack(spacing: 0) {
                HStack {
                    Text("SAVED COMMANDS")
                        .font(STT.monoXs)
                        .tracking(0.6)
                        .foregroundStyle(STT.zinc400)
                    Spacer()
                    Text("\(saved.count)")
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc600)
                }
                .padding(12)
                .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

                if saved.isEmpty {
                    Text("Save a find, aggregation, or shell command with a title to rerun it later")
                        .font(STT.mono)
                        .foregroundStyle(STT.zinc600)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(24)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(saved) { item in
                                savedRow(item)
                            }
                        }
                    }
                }
            }
        }
    }

    private var backupPane: some View {
        STTCard(padding: 0) {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Text("DATABASE BACKUP & RESTORE")
                        .font(STT.monoXs)
                        .tracking(0.6)
                        .foregroundStyle(STT.zinc400)
                    Spacer()
                    if let backupStatusMessage {
                        Text(backupStatusMessage)
                            .font(STT.monoXs)
                            .foregroundStyle(app.accent)
                    }
                    STTButton(title: "Create Backup", symbol: "arrow.down.doc.fill", kind: .primary, enabled: !selectedID.isEmpty, loading: creatingBackup) {
                        Task { await runCreateBackup() }
                    }
                    STTButton(title: "Refresh", symbol: "arrow.clockwise", kind: .outline, loading: loadingBackups) {
                        Task { await loadBackups() }
                    }
                }
                .padding(12)
                .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

                if backups.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "archivebox")
                            .font(.system(size: 32))
                            .foregroundStyle(STT.zinc600)
                        Text("No backup archives created yet")
                            .font(STT.mono)
                            .foregroundStyle(STT.zinc400)
                        Text("Click 'Create Backup' to generate a full dump of your MongoDB instance")
                            .font(STT.monoXs)
                            .foregroundStyle(STT.zinc600)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(32)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(backups) { item in
                                backupRow(item)
                            }
                        }
                    }
                }
            }
        }
        .task { await loadBackups() }
    }

    private func backupRow(_ item: MongoBackupItem) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "doc.zipper")
                .font(.system(size: 16))
                .foregroundStyle(STT.cyan)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(STT.monoSm)
                    .foregroundStyle(STT.zinc100)
                HStack(spacing: 8) {
                    Text(item.databaseName)
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc400)
                    Text("·")
                        .foregroundStyle(STT.zinc600)
                    Text(formatBytes(item.sizeBytes))
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc400)
                    Text("·")
                        .foregroundStyle(STT.zinc600)
                    Text(item.createdAt)
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc500)
                }
            }
            Spacer()
            STTButton(title: "Restore", symbol: "arrow.clockwise.circle", kind: .outline, enabled: !selectedID.isEmpty, loading: restoringBackup) {
                Task { await runRestoreBackup(item) }
            }
            STTButton(title: "Delete", symbol: "trash", kind: .ghost) {
                Task { await runDeleteBackup(item) }
            }
        }
        .padding(12)
        .overlay(alignment: .bottom) { STT.border.frame(height: 1) }
    }

    private var performancePane: some View {
        STTCard(padding: 0) {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Text("PERFORMANCE & DIAGNOSTICS")
                        .font(STT.monoXs)
                        .tracking(0.6)
                        .foregroundStyle(STT.zinc400)
                    Spacer()
                    STTButton(title: "Refresh Stats", symbol: "arrow.clockwise", kind: .ghost, loading: loadingPerf) {
                        Task { await loadPerformanceStats() }
                    }
                }
                .padding(12)
                .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        // Stat Cards Grid
                        HStack(spacing: 12) {
                            perfStatCard(title: "Active Connections", value: "\(perfStats.currentConnections) / \(perfStats.availableConnections)", icon: "network")
                            perfStatCard(title: "Total Operations", value: "\(perfStats.totalOps)", icon: "bolt.fill")
                            perfStatCard(title: "Resident Memory", value: "\(perfStats.memoryResidentMB) MB", icon: "memorychip")
                            perfStatCard(title: "Virtual Memory", value: "\(perfStats.memoryVirtualMB) MB", icon: "square.stack.3d.up")
                        }

                        // Profiler Controls
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Profiling Level Configuration")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(STT.zinc200)
                            HStack(spacing: 12) {
                                Text("Mode:")
                                    .font(STT.monoXs)
                                    .foregroundStyle(STT.zinc400)
                                Button(perfStats.profilingLevel == 0 ? "[0] Off" : "0 - Off") {
                                    Task { await applyProfiling(level: 0, slowms: perfStats.slowms) }
                                }
                                .buttonStyle(.plain)
                                .font(STT.monoSm)
                                .foregroundStyle(perfStats.profilingLevel == 0 ? app.accent : STT.zinc400)

                                Button(perfStats.profilingLevel == 1 ? "[1] Slow Ops" : "1 - Slow Ops") {
                                    Task { await applyProfiling(level: 1, slowms: perfStats.slowms) }
                                }
                                .buttonStyle(.plain)
                                .font(STT.monoSm)
                                .foregroundStyle(perfStats.profilingLevel == 1 ? app.accent : STT.zinc400)

                                Button(perfStats.profilingLevel == 2 ? "[2] All Ops" : "2 - All Ops") {
                                    Task { await applyProfiling(level: 2, slowms: perfStats.slowms) }
                                }
                                .buttonStyle(.plain)
                                .font(STT.monoSm)
                                .foregroundStyle(perfStats.profilingLevel == 2 ? app.accent : STT.zinc400)

                                Spacer()
                                Text("Slow Threshold: \(perfStats.slowms) ms")
                                    .font(STT.monoXs)
                                    .foregroundStyle(STT.zinc400)
                            }
                            .padding(12)
                            .background(STT.zinc900)
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.zinc800, lineWidth: 1))
                        }

                        // Slow Query Log
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("Slow Queries & Query Analysis")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(STT.zinc200)
                                Spacer()
                                Text("\(perfStats.slowQueries.count) queries recorded")
                                    .font(STT.monoXs)
                                    .foregroundStyle(STT.zinc500)
                            }

                            if perfStats.slowQueries.isEmpty {
                                Text(perfStats.profilingLevel == 0 ? "Profiling is currently off. Enable Level 1 or 2 to log slow queries into system.profile." : "No slow queries recorded.")
                                    .font(STT.monoXs)
                                    .foregroundStyle(STT.zinc500)
                                    .padding(14)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(STT.zinc900)
                                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.zinc800, lineWidth: 1))
                            } else {
                                VStack(spacing: 8) {
                                    ForEach(perfStats.slowQueries) { q in
                                        slowQueryRow(q)
                                    }
                                }
                            }
                        }

                        // Index Usage Stats
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Index Usage & Access Statistics")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(STT.zinc200)

                            if perfStats.indexes.isEmpty {
                                Text("No index usage statistics available")
                                    .font(STT.monoXs)
                                    .foregroundStyle(STT.zinc500)
                                    .padding(14)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(STT.zinc900)
                                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.zinc800, lineWidth: 1))
                            } else {
                                VStack(spacing: 8) {
                                    ForEach(perfStats.indexes) { idx in
                                        HStack {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(idx.name)
                                                    .font(STT.monoSm)
                                                    .foregroundStyle(STT.zinc100)
                                                Text(idx.keyPattern)
                                                    .font(STT.monoXs)
                                                    .foregroundStyle(STT.zinc400)
                                            }
                                            Spacer()
                                            Text("\(idx.accesses) ops")
                                                .font(STT.monoSm)
                                                .foregroundStyle(idx.accesses > 0 ? STT.emerald : STT.amber)
                                        }
                                        .padding(10)
                                        .background(STT.zinc900)
                                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.zinc800, lineWidth: 1))
                                    }
                                }
                            }
                        }
                    }
                    .padding(16)
                }
            }
        }
        .task { await loadPerformanceStats() }
    }

    private func perfStatCard(title: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(STT.monoXs)
                    .foregroundStyle(STT.zinc400)
                Spacer()
                Image(systemName: icon)
                    .font(.system(size: 12))
                    .foregroundStyle(app.accent)
            }
            Text(value)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(STT.zinc100)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(STT.zinc900)
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.zinc800, lineWidth: 1))
    }

    private func slowQueryRow(_ q: MongoSlowQueryItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Badge(text: q.op.uppercased(), kind: q.millis > 500 ? .warning : .outline)
                Text(q.ns)
                    .font(STT.monoSm)
                    .foregroundStyle(STT.zinc100)
                Spacer()
                Text("\(q.millis) ms")
                    .font(STT.monoSm)
                    .fontWeight(.bold)
                    .foregroundStyle(q.millis > 500 ? STT.red : STT.amber)
            }
            Text(q.command)
                .font(STT.monoXs)
                .foregroundStyle(STT.zinc400)
                .lineLimit(2)
            HStack(spacing: 12) {
                Text("Docs Examined: \(q.docsExamined)")
                    .font(STT.monoXs)
                    .foregroundStyle(STT.zinc500)
                Text("Keys Examined: \(q.keysExamined)")
                    .font(STT.monoXs)
                    .foregroundStyle(STT.zinc500)
                if !q.planSummary.isEmpty {
                    Text("Plan: \(q.planSummary)")
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc500)
                }
            }
        }
        .padding(10)
        .background(STT.zinc900)
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.zinc800, lineWidth: 1))
    }

    private func formatBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useAll]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }

    private func loadBackups() async {
        loadingBackups = true
        do {
            backups = try await app.session.listMongoBackups()
        } catch {
            backupStatusMessage = "Failed to list backups: \(error.localizedDescription)"
        }
        loadingBackups = false
    }

    private func runCreateBackup() async {
        guard !selectedID.isEmpty else { return }
        creatingBackup = true
        backupStatusMessage = "Creating backup..."
        do {
            let path = try await app.session.backupMongoDatabase(containerID: selectedID, dbName: selectedDB ?? "", username: username, password: password, authDB: authDB)
            backupStatusMessage = "Backup saved to \(path)"
            await loadBackups()
        } catch {
            backupStatusMessage = "Backup error: \(error.localizedDescription)"
        }
        creatingBackup = false
    }

    private func runRestoreBackup(_ item: MongoBackupItem) async {
        guard !selectedID.isEmpty else { return }
        restoringBackup = true
        backupStatusMessage = "Restoring backup \(item.name)..."
        do {
            let res = try await app.session.restoreMongoDatabase(containerID: selectedID, backupPath: item.fullPath, targetDB: item.databaseName == "All Databases" ? "" : item.databaseName, username: username, password: password, authDB: authDB)
            backupStatusMessage = res
            await reloadAll()
        } catch {
            backupStatusMessage = "Restore error: \(error.localizedDescription)"
        }
        restoringBackup = false
    }

    private func runDeleteBackup(_ item: MongoBackupItem) async {
        do {
            try await app.session.deleteMongoBackup(filePath: item.fullPath)
            await loadBackups()
        } catch {
            backupStatusMessage = "Delete error: \(error.localizedDescription)"
        }
    }

    private func loadPerformanceStats() async {
        guard !selectedID.isEmpty else { return }
        loadingPerf = true
        do {
            perfStats = try await app.session.fetchMongoPerformanceStats(containerID: selectedID, dbName: perfTargetDB, username: username, password: password, authDB: authDB)
        } catch {
            self.error = "Performance stats error: \(error.localizedDescription)"
        }
        loadingPerf = false
    }

    private func applyProfiling(level: Int, slowms: Int) async {
        guard !selectedID.isEmpty else { return }
        settingProfiling = true
        do {
            _ = try await app.session.setMongoProfiling(containerID: selectedID, dbName: perfTargetDB, level: level, slowms: slowms, username: username, password: password, authDB: authDB)
            await loadPerformanceStats()
        } catch {
            self.error = "Profiling error: \(error.localizedDescription)"
        }
        settingProfiling = false
    }

    private func savedRow(_ item: MongoSavedCommand) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(item.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(STT.zinc100)
                    Badge(text: item.kind.title, kind: item.kind == .aggregate ? .info : .outline)
                    if !item.database.isEmpty {
                        Text(item.collection.isEmpty ? item.database : "\(item.database).\(item.collection)")
                            .font(STT.monoXs)
                            .foregroundStyle(STT.zinc500)
                    }
                }
                Text(item.mongosh)
                    .font(STT.monoSm)
                    .foregroundStyle(STT.zinc400)
                    .lineLimit(3)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 8)
            STTButton(title: "Run", symbol: "play.fill", kind: .primary, enabled: !selectedID.isEmpty, loading: loadingDocs || shellBusy) {
                Task { await executeSaved(item) }
            }
            Button {
                saved.removeAll { $0.id == item.id }
                MongoCommandStore.saveSaved(saved, key: MongoCommandStore.savedKey(serverKey))
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 11))
                    .foregroundStyle(STT.red.opacity(0.85))
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help("Delete saved command")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) { STT.border.frame(height: 1) }
    }

    private var createDBModal: some View {
        STTModal(
            title: "Create database",
            subtitle: "MongoDB creates a database when you add the first collection",
            width: 480,
            height: 280,
            onClose: { showCreateDB = false }
        ) {
            VStack(alignment: .leading, spacing: 14) {
                STTField(label: "Database name", text: $newDBName, placeholder: "myapp")
                STTField(label: "First collection (table)", text: $newDBCollection, placeholder: "users")
                Spacer()
                HStack {
                    Spacer()
                    STTButton(title: "Cancel", kind: .ghost) { showCreateDB = false }
                    STTButton(
                        title: "Create",
                        symbol: "plus",
                        kind: .primary,
                        enabled: !newDBName.trimmingCharacters(in: .whitespaces).isEmpty
                            && !newDBCollection.trimmingCharacters(in: .whitespaces).isEmpty,
                        loading: creating
                    ) {
                        Task { await createDatabase() }
                    }
                }
            }
            .padding(16)
        }
        .zIndex(20)
    }

    private var createColModal: some View {
        STTModal(
            title: "Create collection",
            subtitle: selectedDB.map { "In database \($0)" } ?? "Select a database first",
            width: 440,
            height: 220,
            onClose: { showCreateCol = false }
        ) {
            VStack(alignment: .leading, spacing: 14) {
                STTField(label: "Collection name (table)", text: $newColName, placeholder: "orders")
                Spacer()
                HStack {
                    Spacer()
                    STTButton(title: "Cancel", kind: .ghost) { showCreateCol = false }
                    STTButton(
                        title: "Create",
                        symbol: "plus",
                        kind: .primary,
                        enabled: selectedDB != nil && !newColName.trimmingCharacters(in: .whitespaces).isEmpty,
                        loading: creating
                    ) {
                        Task { await createCollection() }
                    }
                }
            }
            .padding(16)
        }
        .zIndex(20)
    }

    private var historyModal: some View {
        STTModal(
            title: "MongoDB history",
            subtitle: "Find, aggregation, and shell commands from this server",
            width: 720,
            height: 540,
            onClose: { showHistory = false }
        ) {
            MongoHistoryPanel(
                items: history,
                onRun: { item in
                    showHistory = false
                    Task { await executeHistory(item) }
                },
                onSave: { item in
                    showHistory = false
                    beginSave(kind: item.kind, command: item.command, database: item.database, collection: item.collection)
                },
                onClear: {
                    history = []
                    MongoCommandStore.saveHistory(history, key: MongoCommandStore.historyKey(serverKey))
                }
            )
        }
        .zIndex(20)
    }

    private var saveModal: some View {
        STTModal(
            title: "Save command",
            subtitle: "Give it a title so you can run it anytime",
            width: 520,
            height: 300,
            onClose: { saveDraft = nil; saveTitle = "" }
        ) {
            VStack(alignment: .leading, spacing: 14) {
                STTField(label: "Title", text: $saveTitle, placeholder: "Active users in India")
                if let draft = saveDraft {
                    Text(MongoCommandStore.mongosh(kind: draft.kind, collection: draft.collection, payload: draft.command))
                        .font(STT.monoSm)
                        .foregroundStyle(STT.zinc400)
                        .textSelection(.enabled)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(STT.zinc900)
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.zinc800, lineWidth: 1))
                }
                Spacer()
                HStack {
                    Spacer()
                    STTButton(title: "Cancel", kind: .ghost) { saveDraft = nil; saveTitle = "" }
                    STTButton(
                        title: "Save",
                        symbol: "bookmark.fill",
                        kind: .primary,
                        enabled: !saveTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ) {
                        commitSave()
                    }
                }
            }
            .padding(16)
        }
        .zIndex(30)
    }

    private func docCard(_ doc: MongoDocument) -> some View {
        let open = expanded == doc.id
        return VStack(alignment: .leading, spacing: 6) {
            Button {
                expanded = open ? nil : doc.id
            } label: {
                HStack {
                    Text(doc.objectID)
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc500)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: open ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(STT.zinc600)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Text(open ? doc.pretty : preview(doc.pretty))
                .font(STT.monoSm)
                .foregroundStyle(STT.zinc200)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(10)
        .background(STT.zinc900)
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.zinc800, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    private var docCountLabel: String {
        if total <= 0 { return "\(visibleDocuments.count) shown" }
        let start = skip + 1
        let end = min(skip + documents.count, total)
        if browseMode == .find && !textFilter.isEmpty {
            return "\(visibleDocuments.count) / \(documents.count) on this page · \(total) total"
        }
        return "\(start)–\(end) of \(total)"
    }

    private func plusButton(help: String, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(enabled ? app.accent : STT.zinc600)
                .frame(width: 22, height: 22)
                .background(STT.zinc800)
                .clipShape(RoundedRectangle(cornerRadius: 4))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .help(help)
    }

    private func field(_ label: String, text: Binding<String>, width: CGFloat) -> some View {
        HStack(spacing: 6) {
            Text(label).font(STT.monoXs).foregroundStyle(STT.zinc500)
            TextField("", text: text)
                .textFieldStyle(.plain)
                .font(STT.monoSm)
                .padding(.horizontal, 8)
                .frame(width: width, height: 28)
                .background(STT.zinc900)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.zinc800, lineWidth: 1))
        }
    }

    private func secureField(_ label: String, text: Binding<String>, width: CGFloat) -> some View {
        HStack(spacing: 6) {
            Text(label).font(STT.monoXs).foregroundStyle(STT.zinc500)
            SecureField("", text: text)
                .textFieldStyle(.plain)
                .font(STT.monoSm)
                .padding(.horizontal, 8)
                .frame(width: width, height: 28)
                .background(STT.zinc900)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.zinc800, lineWidth: 1))
        }
    }

    private func labeled<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 6) {
            Text(title).font(STT.monoXs).foregroundStyle(STT.zinc500)
            content()
                .padding(.horizontal, 8)
                .frame(height: 28)
                .background(STT.zinc900)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.zinc800, lineWidth: 1))
        }
    }

    private func preview(_ text: String) -> String {
        let line = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
        if line.count <= 180 { return line }
        return String(line.prefix(180)) + "…"
    }

    private func loadStores() {
        history = MongoCommandStore.loadHistory(MongoCommandStore.historyKey(serverKey))
        saved = MongoCommandStore.loadSaved(MongoCommandStore.savedKey(serverKey))
    }

    private func recordHistory(kind: MongoCommandKind, command: String, database: String? = nil, collection: String? = nil) {
        MongoCommandStore.pushHistory(
            kind: kind,
            command: command,
            database: database ?? selectedDB ?? shellDB,
            collection: collection ?? selectedCol ?? "",
            onto: &history,
            key: MongoCommandStore.historyKey(serverKey)
        )
    }

    private func beginSave(kind: MongoCommandKind, command: String, database: String? = nil, collection: String? = nil) {
        let cmd = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cmd.isEmpty else { return }
        saveTitle = ""
        saveDraft = SaveDraft(
            kind: kind,
            command: cmd,
            database: database ?? selectedDB ?? shellDB,
            collection: collection ?? (kind == .shell ? "" : selectedCol ?? "")
        )
    }

    private func commitSave() {
        guard let draft = saveDraft else { return }
        let title = saveTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        let item = MongoSavedCommand(
            id: UUID().uuidString,
            title: title,
            kind: draft.kind,
            command: draft.command,
            database: draft.database,
            collection: draft.collection,
            createdAt: Date()
        )
        MongoCommandStore.upsertSaved(item, onto: &saved, key: MongoCommandStore.savedKey(serverKey))
        saveDraft = nil
        saveTitle = ""
        app.showToast("Saved “\(title)”")
    }

    private func pipelineJSON() throws -> String {
        var arr: [[String: Any]] = []
        for stage in stages {
            let json = stage.json.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !json.isEmpty else { continue }
            arr.append([stage.op: try parseJSONValue(json)])
        }
        let data = try JSONSerialization.data(withJSONObject: arr, options: [.sortedKeys])
        return String(data: data, encoding: .utf8) ?? "[]"
    }

    private func parseJSONValue(_ text: String) throws -> Any {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let n = Int(t) { return n }
        if t == "true" { return true }
        if t == "false" { return false }
        if t == "null" { return NSNull() }
        guard let data = t.data(using: .utf8) else {
            throw RemoteError.failed("Invalid JSON in pipeline stage")
        }
        do {
            return try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        } catch {
            throw RemoteError.failed("Invalid JSON in pipeline stage: \(t)")
        }
    }

    private func applyStages(from pipeline: String) {
        guard let data = pipeline.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              !arr.isEmpty else {
            stages = [MongoAggStage(op: "$match", json: "{}")]
            return
        }
        stages = arr.compactMap { row in
            guard let op = row.keys.first, let value = row[op] else { return nil }
            let json: String
            if let encoded = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .sortedKeys]),
               let text = String(data: encoded, encoding: .utf8) {
                json = text
            } else {
                json = "{}"
            }
            return MongoAggStage(op: op, json: json)
        }
        if stages.isEmpty {
            stages = [MongoAggStage(op: "$match", json: "{}")]
        }
    }

    private func bootstrap() async {
        await reloadAll()
        if let id = app.mongoContainerID {
            await selectContainer(id)
        }
    }

    private func reloadAll() async {
        loadingList = true
        defer { loadingList = false }
        do {
            instances = try await app.session.fetchMongoInstances()
            error = nil
            app.setMongoRunning(!instances.isEmpty)
            if selectedID.isEmpty {
                if let preferred = instances.first(where: { $0.id == app.mongoContainerID })
                    ?? instances.first {
                    selectedID = preferred.id
                    applyInstanceDefaults()
                    await connect()
                }
            } else if instances.contains(where: { $0.id == selectedID }) {
                applyInstanceDefaults(keepCreds: true)
                await connect()
            } else {
                selectedID = instances.first?.id ?? ""
                if !selectedID.isEmpty {
                    applyInstanceDefaults()
                    await connect()
                }
            }
        } catch {
            self.error = error.localizedDescription
            instances = []
        }
    }

    private func selectContainer(_ id: String) async {
        if instances.isEmpty {
            await reloadAll()
        }
        guard instances.contains(where: { $0.id == id }) else { return }
        selectedID = id
        applyInstanceDefaults()
        await connect()
    }

    private func applyInstanceDefaults(keepCreds: Bool = false) {
        guard let inst = selected else { return }
        if !keepCreds || username.isEmpty {
            username = inst.username
            password = inst.password
            authDB = inst.authDB.isEmpty ? "admin" : inst.authDB
        }
    }

    private func connect() async {
        guard !selectedID.isEmpty else { return }
        loadingDBs = true
        collections = []
        documents = []
        selectedDB = nil
        selectedCol = nil
        skip = 0
        defer { loadingDBs = false }
        do {
            databases = try await app.session.mongoListDatabases(
                container: selectedID,
                username: username,
                password: password,
                authDB: authDB
            )
            error = nil
            app.log("Mongo connected \(selected?.name ?? selectedID)")
            if let first = visibleDatabases.first {
                await openDB(first.name)
            } else {
                shellDB = authDB.isEmpty ? "admin" : authDB
            }
        } catch {
            databases = []
            self.error = error.localizedDescription
        }
    }

    private func openDB(_ name: String, autoOpen: Bool = true) async {
        selectedDB = name
        shellDB = name
        selectedCol = nil
        documents = []
        collections = []
        loadingCols = true
        defer { loadingCols = false }
        do {
            collections = try await app.session.mongoListCollections(
                container: selectedID,
                database: name,
                username: username,
                password: password,
                authDB: authDB
            )
            error = nil
            if autoOpen, let first = collections.first {
                await openCol(first.name)
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func openCol(_ name: String, record: Bool = false) async {
        selectedCol = name
        skip = 0
        await loadDocs(record: record)
    }

    private func loadDocs(record: Bool = false) async {
        guard let db = selectedDB, let col = selectedCol else { return }
        loadingDocs = true
        defer { loadingDocs = false }
        do {
            let result: (total: Int, docs: [MongoDocument])
            if browseMode == .aggregate {
                let pipeline = try pipelineJSON()
                result = try await app.session.mongoAggregate(
                    container: selectedID,
                    database: db,
                    collection: col,
                    pipeline: pipeline,
                    skip: skip,
                    limit: limit,
                    username: username,
                    password: password,
                    authDB: authDB
                )
                if record {
                    recordHistory(kind: .aggregate, command: pipeline, database: db, collection: col)
                }
            } else {
                result = try await app.session.mongoFind(
                    container: selectedID,
                    database: db,
                    collection: col,
                    query: query,
                    skip: skip,
                    limit: limit,
                    username: username,
                    password: password,
                    authDB: authDB
                )
                if record {
                    recordHistory(kind: .find, command: query.isEmpty ? "{}" : query, database: db, collection: col)
                }
            }
            total = result.total
            documents = result.docs
            expanded = result.docs.first?.id
            error = nil
        } catch {
            documents = []
            total = 0
            self.error = error.localizedDescription
        }
    }

    private func createDatabase() async {
        let db = newDBName.trimmingCharacters(in: .whitespacesAndNewlines)
        let col = newDBCollection.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !selectedID.isEmpty, !db.isEmpty, !col.isEmpty else { return }
        creating = true
        defer { creating = false }
        do {
            try await app.session.mongoCreateDatabase(
                container: selectedID,
                name: db,
                collection: col,
                username: username,
                password: password,
                authDB: authDB
            )
            showCreateDB = false
            app.showToast("Created \(db).\(col)")
            app.log("Mongo create db \(db)")
            databases = try await app.session.mongoListDatabases(
                container: selectedID,
                username: username,
                password: password,
                authDB: authDB
            )
            error = nil
            await openDB(db)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func createCollection() async {
        let col = newColName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !selectedID.isEmpty, let db = selectedDB, !col.isEmpty else { return }
        creating = true
        defer { creating = false }
        do {
            try await app.session.mongoCreateCollection(
                container: selectedID,
                database: db,
                name: col,
                username: username,
                password: password,
                authDB: authDB
            )
            showCreateCol = false
            app.showToast("Created collection \(col)")
            app.log("Mongo create collection \(db).\(col)")
            collections = try await app.session.mongoListCollections(
                container: selectedID,
                database: db,
                username: username,
                password: password,
                authDB: authDB
            )
            error = nil
            await openCol(col)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func runShell(command: String? = nil) async {
        let cmd = (command ?? shellInput).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cmd.isEmpty, !selectedID.isEmpty, !shellBusy else { return }
        if command == nil { shellInput = "" }
        shellCursor = nil
        recordHistory(kind: .shell, command: cmd, database: shellDB, collection: "")
        appendShell("\(shellDB)> \(cmd)\n")

        let lower = cmd.lowercased()
        if lower == "clear" || lower == "cls" {
            shellOutput = ""
            return
        }
        if lower == "help" {
            appendShell(Self.shellHelp)
            return
        }
        if lower == "show dbs" || lower == "show databases" {
            await shellShowDBs()
            return
        }
        if lower == "show collections" || lower == "show tables" {
            await shellShowCollections()
            return
        }
        if let db = Self.parseUse(cmd) {
            shellDB = db
            appendShell("switched to db \(db)\n")
            return
        }

        shellBusy = true
        defer { shellBusy = false }
        do {
            let out = try await app.session.mongoShellEval(
                container: selectedID,
                database: shellDB,
                code: cmd,
                username: username,
                password: password,
                authDB: authDB
            )
            appendShell((out.isEmpty ? "ok" : out) + "\n")
            error = nil
        } catch {
            appendShell(error.localizedDescription + "\n")
        }
        shellFocused = true
    }

    private func shellShowDBs() async {
        shellBusy = true
        defer { shellBusy = false }
        do {
            let list = try await app.session.mongoListDatabases(
                container: selectedID,
                username: username,
                password: password,
                authDB: authDB
            )
            let lines = list.map { "\($0.name)\t\(Formatters.bytes($0.size))" }.joined(separator: "\n")
            appendShell((lines.isEmpty ? "(none)" : lines) + "\n")
            databases = list
            error = nil
        } catch {
            appendShell(error.localizedDescription + "\n")
        }
    }

    private func shellShowCollections() async {
        shellBusy = true
        defer { shellBusy = false }
        do {
            let list = try await app.session.mongoListCollections(
                container: selectedID,
                database: shellDB,
                username: username,
                password: password,
                authDB: authDB
            )
            let lines = list.map { "\($0.name)\t\($0.count)" }.joined(separator: "\n")
            appendShell((lines.isEmpty ? "(none)" : lines) + "\n")
            if selectedDB == shellDB { collections = list }
            error = nil
        } catch {
            appendShell(error.localizedDescription + "\n")
        }
    }

    private func appendShell(_ text: String) {
        shellOutput += text
        if shellOutput.count > 180_000 {
            shellOutput = String(shellOutput.suffix(140_000))
        }
    }

    private func recallShell(older: Bool) {
        let cmds = history.filter { $0.kind == .shell }.map(\.command)
        guard !cmds.isEmpty else { return }
        if older {
            let next = min((shellCursor ?? -1) + 1, cmds.count - 1)
            shellCursor = next
            shellInput = cmds[next]
        } else if let cursor = shellCursor {
            if cursor == 0 {
                shellCursor = nil
                shellInput = ""
            } else {
                shellCursor = cursor - 1
                shellInput = cmds[cursor - 1]
            }
        }
    }

    private func executeHistory(_ item: MongoHistoryItem) async {
        await execute(kind: item.kind, command: item.command, database: item.database, collection: item.collection)
    }

    private func executeSaved(_ item: MongoSavedCommand) async {
        await execute(kind: item.kind, command: item.command, database: item.database, collection: item.collection)
    }

    private func execute(kind: MongoCommandKind, command: String, database: String, collection: String) async {
        switch kind {
        case .shell:
            pane = .shell
            if !database.isEmpty { shellDB = database }
            await runShell(command: command)
        case .find:
            pane = .browse
            browseMode = .find
            query = command
            await focusBrowse(database: database, collection: collection)
        case .aggregate:
            pane = .browse
            browseMode = .aggregate
            applyStages(from: command)
            await focusBrowse(database: database, collection: collection)
        }
    }

    private func focusBrowse(database: String, collection: String) async {
        if !database.isEmpty, selectedDB != database {
            await openDB(database, autoOpen: collection.isEmpty)
        }
        if !collection.isEmpty, selectedCol != collection {
            await openCol(collection, record: true)
        } else {
            skip = 0
            await loadDocs(record: true)
        }
    }

    private static func parseUse(_ cmd: String) -> String? {
        let trimmed = cmd.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: " ", maxSplits: 1).map(String.init)
        guard parts.count == 2, parts[0].lowercased() == "use" else { return nil }
        var name = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
        if name.hasPrefix("(") && name.hasSuffix(")") {
            name = String(name.dropFirst().dropLast())
        }
        name = name.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        return name.isEmpty ? nil : name
    }

    private static let shellHelp = """
    show dbs                  list databases
    show collections          list collections in the current db
    use <db>                  switch database
    db.users.find({})         query a collection
    db.users.aggregate([...]) run a pipeline
    db.createCollection("x")  create a collection
    clear                     clear this output
    Save a command with a title from Save — rerun it anytime from Saved.

    """
}

private struct MongoHistoryPanel: View {
    var items: [MongoHistoryItem]
    var onRun: (MongoHistoryItem) -> Void
    var onSave: (MongoHistoryItem) -> Void
    var onClear: () -> Void
    @State private var query = ""

    private var filtered: [MongoHistoryItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return items }
        return items.filter {
            $0.command.localizedCaseInsensitiveContains(q)
                || $0.kind.title.localizedCaseInsensitiveContains(q)
                || $0.database.localizedCaseInsensitiveContains(q)
                || $0.collection.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(STT.zinc500)
                TextField("Search history…", text: $query)
                    .textFieldStyle(.plain)
                    .font(STT.mono)
                Text("\(filtered.count)")
                    .font(STT.monoXs)
                    .foregroundStyle(STT.zinc600)
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(STT.zinc900)
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.zinc800, lineWidth: 1))
            .padding(12)

            if filtered.isEmpty {
                Text(items.isEmpty ? "No commands yet — run a find, pipeline, or shell command" : "No matches")
                    .font(STT.mono)
                    .foregroundStyle(STT.zinc600)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(filtered) { item in
                            HStack(spacing: 8) {
                                Badge(text: item.kind.title, kind: item.kind == .aggregate ? .info : .outline)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.mongosh)
                                        .font(STT.monoSm)
                                        .foregroundStyle(STT.zinc200)
                                        .lineLimit(2)
                                    if !item.database.isEmpty {
                                        Text(item.collection.isEmpty ? item.database : "\(item.database).\(item.collection)")
                                            .font(STT.monoXs)
                                            .foregroundStyle(STT.zinc600)
                                    }
                                }
                                Spacer()
                                Button("Save") { onSave(item) }
                                    .font(.system(size: 11, weight: .medium))
                                    .buttonStyle(.plain)
                                    .foregroundStyle(STT.zinc400)
                                Button("Run") { onRun(item) }
                                    .font(.system(size: 11, weight: .semibold))
                                    .buttonStyle(.plain)
                                    .foregroundStyle(STT.cyan)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .overlay(alignment: .bottom) { STT.border.frame(height: 1) }
                        }
                    }
                }
            }

            HStack {
                Spacer()
                STTButton(title: "Clear history", symbol: "trash", kind: .ghost, enabled: !items.isEmpty, action: onClear)
            }
            .padding(12)
            .overlay(alignment: .top) { STT.border.frame(height: 1) }
        }
    }
}
