import SwiftUI

struct SecurityView: View {
    @EnvironmentObject var app: AppState
    @State private var newPortToOpen: String = ""
    @State private var newAction: String = "ALLOW"
    @State private var selectedSecTab: SecuritySubTab = .ports

    enum SecuritySubTab: String, CaseIterable, Identifiable {
        case ports = "Listening Ports"
        case ufw = "UFW Firewall"
        case ssl = "SSL Certificates"
        var id: String { rawValue }

        var symbol: String {
            switch self {
            case .ports: return "network"
            case .ufw: return "shield.fill"
            case .ssl: return "lock.shield.fill"
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Image(systemName: "shield.checkerboard")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(app.accent)
                        Text("Security & Network")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(STT.zinc100)
                    }
                    Text("Audit active listening ports, UFW firewall rules & SSL/TLS certificate health")
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc500)
                }
                Spacer()
                STTButton(title: "Audit & Refresh", symbol: "arrow.clockwise", kind: .normal, loading: app.loadingSecurity) {
                    Task { await app.fetchSecurityData() }
                }
            }
            .padding(16)
            .background(STT.card)
            .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

            // Sub tab selector
            HStack(spacing: 12) {
                ForEach(SecuritySubTab.allCases) { subTab in
                    Button {
                        selectedSecTab = subTab
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: subTab.symbol)
                                .font(.system(size: 12))
                            Text(subTab.rawValue)
                                .font(.system(size: 12, weight: selectedSecTab == subTab ? .semibold : .medium))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .foregroundStyle(selectedSecTab == subTab ? STT.zinc100 : STT.zinc500)
                        .background(selectedSecTab == subTab ? STT.zinc800 : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(STT.sidebar)
            .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

            ScrollView {
                VStack(spacing: 16) {
                    switch selectedSecTab {
                    case .ports:
                        ListeningPortsSection()
                    case .ufw:
                        UFWFirewallSection(newPortToOpen: $newPortToOpen, newAction: $newAction)
                    case .ssl:
                        SSLCertificatesSection()
                    }
                }
                .padding(16)
            }
        }
        .task {
            await app.fetchSecurityData()
        }
    }
}

struct ListeningPortsSection: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Active Server Listening Ports (\(app.listeningPorts.count))")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(STT.zinc200)
                Spacer()
            }

            if app.listeningPorts.isEmpty {
                Text("No listening ports detected or fetch in progress...")
                    .font(STT.monoXs)
                    .foregroundStyle(STT.zinc500)
                    .padding(16)
            } else {
                VStack(spacing: 6) {
                    ForEach(app.listeningPorts) { portInfo in
                        HStack(spacing: 12) {
                            Text(":\(portInfo.port)")
                                .font(STT.monoXs)
                                .fontWeight(.bold)
                                .foregroundStyle(STT.cyan)
                                .frame(width: 60, alignment: .leading)
                            Text(portInfo.protocolType)
                                .font(STT.monoXs)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(STT.zinc800)
                                .foregroundStyle(STT.zinc300)
                                .clipShape(Capsule())
                            Text(portInfo.bindAddress)
                                .font(STT.monoXs)
                                .foregroundStyle(STT.zinc400)
                                .frame(width: 100, alignment: .leading)
                            Text(portInfo.processName)
                                .font(STT.monoXs)
                                .foregroundStyle(STT.zinc200)
                            Spacer()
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

struct UFWFirewallSection: View {
    @EnvironmentObject var app: AppState
    @Binding var newPortToOpen: String
    @Binding var newAction: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("UFW Firewall Rules")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(STT.zinc200)
                Spacer()
                Text(app.ufwStatusText)
                    .font(STT.monoXs)
                    .foregroundStyle(STT.amber)
            }

            // Quick Add Rule Controls
            HStack(spacing: 8) {
                STTField(label: "", text: $newPortToOpen, placeholder: "Port (e.g. 80, 443, 3000)")
                    .frame(width: 220)
                Picker("", selection: $newAction) {
                    Text("ALLOW").tag("ALLOW")
                    Text("DENY").tag("DENY")
                }
                .pickerStyle(.segmented)
                .frame(width: 150)

                STTButton(title: "Apply Rule", symbol: "plus.shield", kind: .primary) {
                    guard !newPortToOpen.isEmpty else { return }
                    Task {
                        await app.toggleUFWRule(addPort: newPortToOpen, action: newAction)
                        newPortToOpen = ""
                    }
                }
            }
            .padding(12)
            .background(STT.bg)
            .clipShape(RoundedRectangle(cornerRadius: 6))

            if app.ufwRules.isEmpty {
                Text("No custom UFW firewall rules returned.")
                    .font(STT.monoXs)
                    .foregroundStyle(STT.zinc500)
                    .padding(16)
            } else {
                VStack(spacing: 6) {
                    ForEach(app.ufwRules) { rule in
                        HStack(spacing: 12) {
                            Text("#\(rule.ruleNumber)")
                                .font(STT.monoXs)
                                .foregroundStyle(STT.zinc500)
                            Text(rule.toPort)
                                .font(STT.monoXs)
                                .fontWeight(.bold)
                                .foregroundStyle(STT.zinc100)
                            Text(rule.action)
                                .font(STT.monoXs)
                                .fontWeight(.bold)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(rule.action == "ALLOW" ? STT.emerald.opacity(0.2) : STT.red.opacity(0.2))
                                .foregroundStyle(rule.action == "ALLOW" ? STT.emerald : STT.red)
                                .clipShape(Capsule())
                            Text("from \(rule.fromIP)")
                                .font(STT.monoXs)
                                .foregroundStyle(STT.zinc400)
                            Spacer()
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

struct SSLCertificatesSection: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("SSL / TLS Certificates Tracker")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(STT.zinc200)
                Spacer()
            }

            if app.sslCerts.isEmpty {
                Text("No active Certbot SSL certificates found.")
                    .font(STT.monoXs)
                    .foregroundStyle(STT.zinc500)
                    .padding(16)
            } else {
                VStack(spacing: 8) {
                    ForEach(app.sslCerts) { cert in
                        HStack(spacing: 12) {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 14))
                                .foregroundStyle(cert.isExpired ? STT.red : (cert.isWarning ? STT.amber : STT.emerald))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(cert.domain)
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(STT.zinc100)
                                Text("Issuer: \(cert.issuer)")
                                    .font(STT.monoXs)
                                    .foregroundStyle(STT.zinc500)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(cert.isExpired ? "EXPIRED" : "Valid (\(cert.daysRemaining) days left)")
                                    .font(STT.monoXs)
                                    .fontWeight(.bold)
                                    .foregroundStyle(cert.isExpired ? STT.red : (cert.isWarning ? STT.amber : STT.emerald))
                                Text(cert.certPath)
                                    .font(STT.monoXs)
                                    .foregroundStyle(STT.zinc500)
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
}
