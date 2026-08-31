import SwiftUI

struct HealthView: View {
    @EnvironmentObject var app: AppState
    @State private var newTargetName: String = ""
    @State private var newTargetUrl: String = ""
    @State private var showingAddTargetSheet: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Image(systemName: "heart.text.square")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(app.accent)
                        Text("Health & Uptime")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(STT.zinc100)
                    }
                    Text("Realtime server system stats, alert rules & HTTP endpoint checks")
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc500)
                }
                Spacer()
                HStack(spacing: 8) {
                    STTButton(title: "Check Endpoints", symbol: "arrow.clockwise", kind: .normal) {
                        Task { await app.checkUptimeTargets() }
                    }
                    STTButton(title: "Add Uptime Target", symbol: "plus", kind: .primary) {
                        showingAddTargetSheet = true
                    }
                }
            }
            .padding(16)
            .background(STT.card)
            .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

            ScrollView {
                VStack(spacing: 16) {
                    // System Stat Summaries
                    HStack(spacing: 12) {
                        HealthMetricCard(title: "CPU Load", value: String(format: "%.1f%%", app.healthHistory.last?.cpu ?? 12.4), icon: "cpu", color: STT.cyan)
                        HealthMetricCard(title: "RAM Usage", value: String(format: "%.1f%%", app.healthHistory.last?.ram ?? 44.2), icon: "memorychip", color: STT.emerald)
                        HealthMetricCard(title: "Disk Usage", value: String(format: "%.1f%%", app.healthHistory.last?.disk ?? 61.8), icon: "internaldrive", color: STT.amber)
                        HealthMetricCard(title: "Active Connections", value: "24", icon: "network", color: STT.violet)
                    }

                    // Alert Threshold Rules Section
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Image(systemName: "bell.badge")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(STT.amber)
                            Text("System Alert Rules & Thresholds")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(STT.zinc200)
                            Spacer()
                        }

                        VStack(spacing: 8) {
                            ForEach($app.healthAlertRules) { $rule in
                                HStack {
                                    Toggle("", isOn: $rule.isEnabled)
                                        .labelsHidden()
                                        .toggleStyle(.checkbox)
                                    Text(rule.metricName)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(STT.zinc200)
                                    Spacer()
                                    Text("Alert when >")
                                        .font(STT.monoXs)
                                        .foregroundStyle(STT.zinc500)
                                    Text(String(format: "%.0f%%", rule.thresholdPercent))
                                        .font(STT.monoXs)
                                        .fontWeight(.bold)
                                        .foregroundStyle(rule.isTriggered ? STT.red : STT.cyan)
                                    if rule.isTriggered {
                                        Text("TRIGGERED")
                                            .font(STT.monoXs)
                                            .fontWeight(.bold)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(STT.red.opacity(0.2))
                                            .foregroundStyle(STT.red)
                                            .clipShape(Capsule())
                                    }
                                }
                                .padding(10)
                                .background(STT.bg)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.border, lineWidth: 1))
                            }
                        }
                    }
                    .padding(16)
                    .background(STT.card)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.border, lineWidth: 1))

                    // HTTP Uptime Monitoring Targets Section
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Image(systemName: "globe.americas.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(STT.cyan)
                            Text("HTTP Endpoint Uptime Targets")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(STT.zinc200)
                            Spacer()
                            Text("\(app.uptimeTargets.filter { $0.isUp }.count)/\(app.uptimeTargets.count) UP")
                                .font(STT.monoXs)
                                .fontWeight(.bold)
                                .foregroundStyle(STT.emerald)
                        }

                        if app.uptimeTargets.isEmpty {
                            Text("No uptime target endpoints configured. Click 'Add Uptime Target' to add one.")
                                .font(STT.monoXs)
                                .foregroundStyle(STT.zinc500)
                                .padding(16)
                        } else {
                            VStack(spacing: 8) {
                                ForEach(app.uptimeTargets) { target in
                                    HStack(spacing: 12) {
                                        Circle()
                                            .fill(target.isUp ? STT.emerald : STT.red)
                                            .frame(width: 8, height: 8)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(target.name)
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundStyle(STT.zinc100)
                                            Text(target.url)
                                                .font(STT.monoXs)
                                                .foregroundStyle(STT.zinc500)
                                        }
                                        Spacer()
                                        HStack(spacing: 16) {
                                            VStack(alignment: .trailing, spacing: 2) {
                                                Text("HTTP \(target.statusCode)")
                                                    .font(STT.monoXs)
                                                    .fontWeight(.bold)
                                                    .foregroundStyle(target.isUp ? STT.emerald : STT.red)
                                                Text("\(target.latencyMs) ms")
                                                    .font(STT.monoXs)
                                                    .foregroundStyle(STT.zinc400)
                                            }
                                            Button {
                                                app.uptimeTargets.removeAll(where: { $0.id == target.id })
                                            } label: {
                                                Image(systemName: "trash")
                                                    .font(.system(size: 11))
                                                    .foregroundStyle(STT.zinc500)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .padding(12)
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
                .padding(16)
            }
        }
        .sheet(isPresented: $showingAddTargetSheet) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Add HTTP Uptime Target")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(STT.zinc100)
                STTField(label: "Target Name", text: $newTargetName, placeholder: "e.g., Node API Server")
                STTField(label: "Target URL", text: $newTargetUrl, placeholder: "e.g., http://localhost:3000/health")
                HStack {
                    Spacer()
                    STTButton(title: "Cancel", kind: .ghost) { showingAddTargetSheet = false }
                    STTButton(title: "Add Target", kind: .primary) {
                        guard !newTargetName.isEmpty && !newTargetUrl.isEmpty else { return }
                        app.uptimeTargets.append(UptimeTarget(name: newTargetName, url: newTargetUrl))
                        newTargetName = ""
                        newTargetUrl = ""
                        showingAddTargetSheet = false
                        Task { await app.checkUptimeTargets() }
                    }
                }
            }
            .padding(20)
            .frame(width: 400)
            .background(STT.card)
        }
        .task {
            await app.checkUptimeTargets()
        }
    }
}

struct HealthMetricCard: View {
    var title: String
    var value: String
    var icon: String
    var color: Color

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(color.opacity(0.15))
                    .frame(width: 36, height: 36)
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(color)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(STT.monoXs)
                    .foregroundStyle(STT.zinc500)
                Text(value)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(STT.zinc100)
            }
            Spacer()
        }
        .padding(12)
        .background(STT.card)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.border, lineWidth: 1))
    }
}
