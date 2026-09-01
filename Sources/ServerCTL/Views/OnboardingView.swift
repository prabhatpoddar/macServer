import SwiftUI
import UserNotifications
import Security

struct OnboardingView: View {
    @Binding var isPresented: Bool
    @State private var currentStep = 0
    @State private var notificationStatus: String = "Not Requested"
    @State private var keychainStatus: String = "Pending Authorization"
    @State private var isGrantingKeychain = false

    var body: some View {
        ZStack {
            STT.bg.ignoresSafeArea()

            VStack(spacing: 0) {
                // Header Bar
                HStack {
                    HStack(spacing: 8) {
                        Image(systemName: "server.rack")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(STT.cyan)
                        Text("ServerCTL Setup Wizard")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                    }

                    Spacer()

                    Text("Step \(currentStep + 1) of 4")
                        .font(STT.monoSm)
                        .foregroundStyle(STT.zinc400)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(STT.zinc800, in: Capsule())
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .background(STT.sidebar)

                Divider().background(STT.border)

                // Step Content Body
                VStack {
                    Spacer()
                    switch currentStep {
                    case 0:
                        welcomeStep
                    case 1:
                        permissionsStep
                    case 2:
                        keychainStep
                    case 3:
                        completionStep
                    default:
                        EmptyView()
                    }
                    Spacer()
                }
                .padding(32)

                Divider().background(STT.border)

                // Bottom Controls
                HStack {
                    if currentStep > 0 && currentStep < 3 {
                        Button(action: { withAnimation { currentStep -= 1 } }) {
                            HStack(spacing: 6) {
                                Image(systemName: "chevron.left")
                                Text("Back")
                            }
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(STT.zinc300)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(STT.zinc800, in: RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer()

                    if currentStep < 3 {
                        Button(action: { withAnimation { currentStep += 1 } }) {
                            HStack(spacing: 6) {
                                Text("Continue")
                                Image(systemName: "chevron.right")
                            }
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 8)
                            .background(STT.cyan, in: RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button(action: finishSetup) {
                            HStack(spacing: 6) {
                                Image(systemName: "checkmark.circle.fill")
                                Text("Get Started with ServerCTL")
                            }
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 24)
                            .padding(.vertical, 10)
                            .background(STT.emerald, in: RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .background(STT.sidebar)
            }
        }
        .frame(width: 680, height: 520)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .shadow(color: Color.black.opacity(0.6), radius: 20, x: 0, y: 10)
    }

    // MARK: - Steps

    private var welcomeStep: some View {
        VStack(spacing: 20) {
            Image(systemName: "terminal.fill")
                .font(.system(size: 54, weight: .light))
                .foregroundStyle(STT.cyan)
                .padding(20)
                .background(STT.cyan.opacity(0.1), in: Circle())

            VStack(spacing: 8) {
                Text("Welcome to ServerCTL")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(.white)

                Text("Your high-performance macOS control center for local and remote SSH servers, Docker containers, and Nginx reverse proxies.")
                    .font(.system(size: 13))
                    .foregroundStyle(STT.zinc400)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 480)
            }

            VStack(alignment: .leading, spacing: 12) {
                featureRow(icon: "shield.authconnector", title: "Secure Keychain Storage", desc: "Store SSH keys and passwords securely in your Mac's login keychain.")
                featureRow(icon: "network", title: "Local Network Management", desc: "Monitor server metrics, Docker containers, and Nginx configurations.")
                featureRow(icon: "bell.badge", title: "Smart Health Alerts", desc: "Get real-time notification alerts if server resources or services fail.")
            }
            .padding(16)
            .background(STT.card, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(STT.border, lineWidth: 1))
        }
    }

    private var permissionsStep: some View {
        VStack(spacing: 20) {
            VStack(spacing: 6) {
                Text("System Permissions Setup")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)

                Text("Configure system permissions for network discovery and status notifications.")
                    .font(.system(size: 13))
                    .foregroundStyle(STT.zinc400)
            }

            VStack(spacing: 14) {
                // Local Network Permission Card
                HStack(spacing: 14) {
                    Image(systemName: "network")
                        .font(.system(size: 24))
                        .foregroundStyle(STT.cyan)
                        .frame(width: 36)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Local Network Access")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                        Text("Required for SSH connections and monitoring servers on your LAN.")
                            .font(.system(size: 12))
                            .foregroundStyle(STT.zinc400)
                    }

                    Spacer()

                    Text("Enabled")
                        .font(STT.monoSmBold)
                        .foregroundStyle(STT.emerald)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(STT.emerald.opacity(0.15), in: Capsule())
                }
                .padding(14)
                .background(STT.card, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(STT.border, lineWidth: 1))

                // Notifications Permission Card
                HStack(spacing: 14) {
                    Image(systemName: "bell.badge")
                        .font(.system(size: 24))
                        .foregroundStyle(STT.amber)
                        .frame(width: 36)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("System Notifications")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                        Text("Alerts when servers go offline or CPU/Memory usage is high.")
                            .font(.system(size: 12))
                            .foregroundStyle(STT.zinc400)
                    }

                    Spacer()

                    Button(action: requestNotificationPermission) {
                        Text(notificationStatus == "Granted" ? "Granted" : (notificationStatus == "Denied" ? "Open Settings" : "Grant Access"))
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(notificationStatus == "Granted" ? STT.emerald : (notificationStatus == "Denied" ? STT.red : .black))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(notificationStatus == "Granted" ? STT.emerald.opacity(0.15) : (notificationStatus == "Denied" ? STT.red.opacity(0.15) : STT.cyan), in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .disabled(notificationStatus == "Granted")
                }
                .padding(14)
                .background(STT.card, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(STT.border, lineWidth: 1))
            }
        }
        .onAppear {
            checkNotificationStatus()
        }
    }

    private var keychainStep: some View {
        VStack(spacing: 20) {
            VStack(spacing: 6) {
                Text("Keychain Security Authorization")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)

                Text("ServerCTL stores your server passwords safely inside your macOS Keychain.")
                    .font(.system(size: 13))
                    .foregroundStyle(STT.zinc400)
            }

            VStack(spacing: 16) {
                Image(systemName: "key.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(STT.emerald)
                    .padding(16)
                    .background(STT.emerald.opacity(0.1), in: Circle())

                VStack(spacing: 6) {
                    Text("One-Time Authorization")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)

                    Text("Clicking below will authorize ServerCTL in your keychain. When macOS asks for your password, select \"Always Allow\" so you won't be prompted repeatedly.")
                        .font(.system(size: 12))
                        .foregroundStyle(STT.zinc400)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }

                Button(action: authorizeKeychain) {
                    HStack(spacing: 8) {
                        if isGrantingKeychain {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: keychainStatus == "Authorized" ? "checkmark.shield.fill" : "lock.open.fill")
                        }
                        Text(keychainStatus == "Authorized" ? "Keychain Authorized" : "Authorize Keychain Access")
                    }
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(keychainStatus == "Authorized" ? STT.emerald : .black)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background(keychainStatus == "Authorized" ? STT.emerald.opacity(0.15) : STT.emerald, in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .disabled(keychainStatus == "Authorized")
            }
            .padding(24)
            .background(STT.card, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(STT.border, lineWidth: 1))
        }
    }

    private var completionStep: some View {
        VStack(spacing: 20) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 64))
                .foregroundStyle(STT.emerald)

            VStack(spacing: 8) {
                Text("Setup Complete!")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(.white)

                Text("ServerCTL is configured and ready to connect to your servers.")
                    .font(.system(size: 14))
                    .foregroundStyle(STT.zinc300)
            }
        }
    }

    private func featureRow(icon: String, title: String, desc: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundStyle(STT.cyan)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                Text(desc)
                    .font(.system(size: 11))
                    .foregroundStyle(STT.zinc400)
            }
        }
    }

    // MARK: - Actions

    private func checkNotificationStatus() {
        NotificationManager.shared.updateAuthorizationStatus()
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            DispatchQueue.main.async {
                switch settings.authorizationStatus {
                case .authorized, .provisional:
                    self.notificationStatus = "Granted"
                case .denied:
                    self.notificationStatus = "Denied"
                default:
                    self.notificationStatus = "Not Requested"
                }
            }
        }
    }

    private func requestNotificationPermission() {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            if settings.authorizationStatus == .denied {
                DispatchQueue.main.async {
                    NotificationManager.shared.openSystemNotificationSettings()
                }
            } else {
                NotificationManager.shared.requestAuthorization { _ in
                    self.checkNotificationStatus()
                }
            }
        }
    }

    private func authorizeKeychain() {
        isGrantingKeychain = true
        DispatchQueue.global(qos: .userInitiated).async {
            // Save & read test item to establish Keychain ACL
            Keychain.save(password: "test_init", account: "__serverctl_init__")
            _ = Keychain.password(account: "__serverctl_init__")
            Keychain.delete(account: "__serverctl_init__")

            DispatchQueue.main.async {
                self.isGrantingKeychain = false
                self.keychainStatus = "Authorized"
            }
        }
    }

    private func finishSetup() {
        UserDefaults.standard.set(true, forKey: "hasCompletedOnboarding")
        withAnimation {
            isPresented = false
        }
    }
}
