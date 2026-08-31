import SwiftUI

struct RedisView: View {
    @EnvironmentObject var app: AppState
    @State private var selectedTab: RedisSubTab = .keys
    @State private var cmdInput: String = ""
    @State private var keySearchPattern: String = ""

    enum RedisSubTab: String, CaseIterable, Identifiable {
        case keys = "Key Explorer"
        case cli = "Redis CLI"
        case info = "Server Info"
        var id: String { rawValue }

        var symbol: String {
            switch self {
            case .keys: return "key.fill"
            case .cli: return "terminal.fill"
            case .info: return "info.circle.fill"
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Image(systemName: "bolt.horizontal.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(STT.red)
                        Text("Redis Manager")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(STT.zinc100)
                    }
                    Text("In-memory key-value database, metrics, slowlog & CLI console")
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc500)
                }
                Spacer()
                STTButton(title: "Refresh Redis", symbol: "arrow.clockwise", kind: .normal, loading: app.loadingRedis) {
                    Task { await app.fetchRedisData() }
                }
            }
            .padding(16)
            .background(STT.card)
            .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

            // Performance Header Bar
            HStack(spacing: 16) {
                RedisMetricPill(label: "STATUS", value: app.redisInfo.isRunning ? "RUNNING" : "STOPPED", color: app.redisInfo.isRunning ? STT.emerald : STT.red)
                RedisMetricPill(label: "VERSION", value: app.redisInfo.version, color: STT.cyan)
                RedisMetricPill(label: "MEMORY", value: app.redisInfo.usedMemoryHuman, color: STT.amber)
                RedisMetricPill(label: "CLIENTS", value: "\(app.redisInfo.connectedClients)", color: STT.violet)
                RedisMetricPill(label: "OPS/SEC", value: "\(app.redisInfo.opsPerSec)", color: STT.emerald)
                Spacer()
            }
            .padding(12)
            .background(STT.sidebar)
            .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

            // Sub tabs
            HStack(spacing: 12) {
                ForEach(RedisSubTab.allCases) { subTab in
                    Button {
                        selectedTab = subTab
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: subTab.symbol)
                                .font(.system(size: 12))
                            Text(subTab.rawValue)
                                .font(.system(size: 12, weight: selectedTab == subTab ? .semibold : .medium))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .foregroundStyle(selectedTab == subTab ? STT.zinc100 : STT.zinc500)
                        .background(selectedTab == subTab ? STT.zinc800 : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(STT.card)
            .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

            // Tab Content
            ScrollView {
                VStack(spacing: 16) {
                    switch selectedTab {
                    case .keys:
                        RedisKeysExplorer(searchPattern: $keySearchPattern)
                    case .cli:
                        RedisCLIConsole(cmdInput: $cmdInput)
                    case .info:
                        RedisInfoView()
                    }
                }
                .padding(16)
            }
        }
        .task {
            await app.fetchRedisData()
        }
    }
}

struct RedisMetricPill: View {
    var label: String
    var value: String
    var color: Color

    var body: some View {
        HStack(spacing: 6) {
            Text(label)
                .font(STT.monoXs)
                .foregroundStyle(STT.zinc500)
            Text(value)
                .font(STT.monoXs)
                .fontWeight(.bold)
                .foregroundStyle(color)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(STT.bg)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.border, lineWidth: 1))
    }
}

struct RedisKeysExplorer: View {
    @EnvironmentObject var app: AppState
    @Binding var searchPattern: String

    var filteredKeys: [RedisKeyItem] {
        if searchPattern.isEmpty { return app.redisKeys }
        return app.redisKeys.filter { $0.key.localizedCaseInsensitiveContains(searchPattern) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                STTField(label: "", text: $searchPattern, placeholder: "Search keys by prefix e.g. session:*")
                Spacer()
                Text("\(filteredKeys.count) keys loaded")
                    .font(STT.monoXs)
                    .foregroundStyle(STT.zinc500)
            }

            if filteredKeys.isEmpty {
                Text("No Redis keys found.")
                    .font(STT.monoXs)
                    .foregroundStyle(STT.zinc500)
                    .padding(20)
            } else {
                VStack(spacing: 8) {
                    ForEach(filteredKeys) { item in
                        HStack(spacing: 12) {
                            Text(item.type.uppercased())
                                .font(STT.monoXs)
                                .fontWeight(.bold)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(STT.red.opacity(0.2))
                                .foregroundStyle(STT.red)
                                .clipShape(Capsule())
                            Text(item.key)
                                .font(STT.monoXs)
                                .fontWeight(.semibold)
                                .foregroundStyle(STT.zinc100)
                            Spacer()
                            Text(item.valueSummary)
                                .font(STT.monoXs)
                                .foregroundStyle(STT.zinc400)
                                .lineLimit(1)
                                .frame(maxWidth: 250, alignment: .trailing)
                            Button {
                                Task {
                                    await app.runRedisCommand("DEL \"\(item.key)\"")
                                    await app.fetchRedisData()
                                }
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 11))
                                    .foregroundStyle(STT.zinc500)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(10)
                        .background(STT.bg)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.border, lineWidth: 1))
                    }
                }
            }
        }
        .padding(16)
        .background(STT.card)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.border, lineWidth: 1))
    }
}

struct RedisCLIConsole: View {
    @EnvironmentObject var app: AppState
    @Binding var cmdInput: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Interactive Redis CLI Console")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(STT.zinc200)
                Spacer()
                STTButton(title: "Clear Console", kind: .ghost) {
                    app.redisCLILogs = "Redis Console cleared.\n"
                }
            }

            ScrollViewReader { proxy in
                ScrollView {
                    Text(app.redisCLILogs)
                        .font(STT.monoXs)
                        .foregroundStyle(STT.emerald)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .id("bottom")
                }
                .frame(height: 280)
                .background(Color(red: 10 / 255, green: 10 / 255, blue: 12 / 255))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.border, lineWidth: 1))
            }

            HStack(spacing: 8) {
                STTField(label: "", text: $cmdInput, placeholder: "Type command (e.g. KEYS *, GET mykey, INFO)...")
                STTButton(title: "Run", symbol: "terminal", kind: .primary) {
                    guard !cmdInput.isEmpty else { return }
                    let c = cmdInput
                    cmdInput = ""
                    Task { await app.runRedisCommand(c) }
                }
            }
        }
        .padding(16)
        .background(STT.card)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.border, lineWidth: 1))
    }
}

struct RedisInfoView: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Raw Redis INFO Output")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(STT.zinc200)

            ScrollView {
                Text(app.redisInfo.rawInfo.isEmpty ? "No Redis INFO data available. Make sure redis-cli is installed on the host." : app.redisInfo.rawInfo)
                    .font(STT.monoXs)
                    .foregroundStyle(STT.zinc300)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 320)
            .background(STT.bg)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.border, lineWidth: 1))
        }
        .padding(16)
        .background(STT.card)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.border, lineWidth: 1))
    }
}
