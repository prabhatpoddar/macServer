import SwiftUI

struct CleanSystemSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) var dismiss

    var initialTarget: String? = nil
    var onComplete: () -> Void

    @State private var cleanTempSelected = true
    @State private var cleanRAMSelected = true
    @State private var cleanSwapSelected = true
    @State private var cleanCPUSelected = true

    @State private var isRunning = false
    @State private var currentStep = ""
    @State private var logs: [String] = []
    @State private var resultSummary: String? = nil
    @State private var totalFreedBytes: Int64 = 0
    @State private var zombiesCleanedCount: Int = 0

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            Divider().background(STT.border)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    summaryStatusBanner

                    resourceCardsGrid

                    selectionOptionsSection

                    if !logs.isEmpty {
                        logsConsoleSection
                    }
                }
                .padding(20)
            }

            Divider().background(STT.border)

            bottomActionBar
        }
        .frame(width: 580, height: 600)
        .background(STT.zinc900)
        .onAppear {
            if let initialTarget {
                switch initialTarget {
                case "temp":
                    cleanTempSelected = true
                    cleanRAMSelected = false
                    cleanSwapSelected = false
                    cleanCPUSelected = false
                case "ram":
                    cleanTempSelected = false
                    cleanRAMSelected = true
                    cleanSwapSelected = false
                    cleanCPUSelected = false
                case "swap":
                    cleanTempSelected = false
                    cleanRAMSelected = false
                    cleanSwapSelected = true
                    cleanCPUSelected = false
                case "cpu":
                    cleanTempSelected = false
                    cleanRAMSelected = false
                    cleanSwapSelected = false
                    cleanCPUSelected = true
                default:
                    break
                }
            }
        }
    }

    // MARK: - Header
    private var headerBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(STT.cyan)

            VStack(alignment: .leading, spacing: 2) {
                Text("System Resource Cleaner")
                    .font(STT.monoSmBold)
                    .foregroundStyle(STT.zinc100)
                Text("Purge temporary files, drop memory caches, flush swap & clear defunct tasks")
                    .font(.system(size: 11))
                    .foregroundStyle(STT.zinc500)
            }

            Spacer()

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(STT.zinc400)
                    .padding(6)
                    .background(STT.zinc800)
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    // MARK: - Summary Status Banner
    @ViewBuilder
    private var summaryStatusBanner: some View {
        if let resultSummary {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(STT.emerald)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Cleanup Finished")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(STT.emerald)
                    Text(resultSummary)
                        .font(.system(size: 11))
                        .foregroundStyle(STT.zinc300)
                }
                Spacer()
            }
            .padding(12)
            .background(STT.emerald.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.emerald.opacity(0.3), lineWidth: 1))
        }
    }

    // MARK: - Current Resource Cards
    private var resourceCardsGrid: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("SERVER RESOURCE OVERVIEW")
                .font(STT.monoXs)
                .tracking(1)
                .foregroundStyle(STT.zinc500)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                overviewTile(
                    title: "Temp / Logs",
                    value: "System /tmp",
                    subtitle: "Safe prune",
                    icon: "trash.fill",
                    tint: STT.amber
                )

                let cached = app.lastCleanResult?.ramFreedBytes ?? 0
                overviewTile(
                    title: "RAM Cache",
                    value: cached > 0 ? "\(Formatters.bytes(cached)) freed" : "Buffer Cache",
                    subtitle: "drop_caches 3",
                    icon: "memorychip",
                    tint: STT.violet
                )

                let swapFreed = app.lastCleanResult?.swapFreedBytes ?? 0
                overviewTile(
                    title: "Swap Memory",
                    value: swapFreed > 0 ? "\(Formatters.bytes(swapFreed)) freed" : "Swapoff/on",
                    subtitle: "Safe RAM check",
                    icon: "arrow.triangle.2.circlepath",
                    tint: STT.amber
                )

                let zombies = app.lastCleanResult?.zombiesReaped ?? 0
                overviewTile(
                    title: "CPU / Defunct",
                    value: zombies > 0 ? "\(zombies) reaped" : "Process Table",
                    subtitle: "Zombie killer",
                    icon: "cpu",
                    tint: STT.cyan
                )
            }
        }
    }

    private func overviewTile(
        title: String,
        value: String,
        subtitle: String,
        icon: String,
        tint: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(systemName: icon)
                    .font(.system(size: 10))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(STT.zinc400)
            }
            Text(value)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(STT.zinc100)
                .lineLimit(1)
            Text(subtitle)
                .font(.system(size: 9))
                .foregroundStyle(STT.zinc500)
                .lineLimit(1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(STT.zinc800.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.border, lineWidth: 1))
    }

    // MARK: - Options Selection Section
    private var selectionOptionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("SELECT CLEANING TARGETS")
                .font(STT.monoXs)
                .tracking(1)
                .foregroundStyle(STT.zinc500)

            VStack(spacing: 8) {
                optionRow(
                    isOn: $cleanTempSelected,
                    title: "Clean Temporary Files & Package Caches",
                    description: "Prunes stale files in /tmp, /var/tmp older than 24h, vacuums systemd journals, and clears apt/package caches.",
                    icon: "trash.fill",
                    tint: STT.amber
                )

                optionRow(
                    isOn: $cleanRAMSelected,
                    title: "Clean RAM (Drop Page & Buffer Caches)",
                    description: "Flushes dirty pages to storage with sync, then safely drops pagecache, dentries, and inodes via /proc/sys/vm/drop_caches.",
                    icon: "memorychip",
                    tint: STT.violet
                )

                optionRow(
                    isOn: $cleanSwapSelected,
                    title: "Clean Swap Memory (Safely Reset Swap)",
                    description: "Cycles swapoff/swapon to return swapped memory to RAM. Verified safe: automatically prevents OOM by checking available RAM first.",
                    icon: "arrow.triangle.2.circlepath",
                    tint: STT.amber
                )

                optionRow(
                    isOn: $cleanCPUSelected,
                    title: "Clean CPU & Reap Zombie Processes",
                    description: "Signals parent processes to reap defunct child processes (Z state), terminates orphan table slots, and normalizes CPU load.",
                    icon: "cpu",
                    tint: STT.cyan
                )
            }
        }
    }

    private func optionRow(
        isOn: Binding<Bool>,
        title: String,
        description: String,
        icon: String,
        tint: Color
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.checkbox)
                .disabled(isRunning)

            Image(systemName: icon)
                .font(.system(size: 13))
                .foregroundStyle(tint)
                .frame(width: 18)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(STT.zinc200)
                Text(description)
                    .font(.system(size: 10))
                    .foregroundStyle(STT.zinc400)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .padding(10)
        .background(STT.card)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(isOn.wrappedValue ? tint.opacity(0.4) : STT.border, lineWidth: 1))
    }

    // MARK: - Logs Section
    private var logsConsoleSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("CLEANUP LOGS")
                    .font(STT.monoXs)
                    .tracking(1)
                    .foregroundStyle(STT.zinc500)
                Spacer()
                if isRunning {
                    HStack(spacing: 5) {
                        ProgressView().controlSize(.small)
                        Text(currentStep)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(STT.cyan)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                ForEach(logs, id: \.self) { logLine in
                    HStack(alignment: .top, spacing: 6) {
                        Text("•")
                            .font(STT.monoXs)
                            .foregroundStyle(STT.zinc600)
                        Text(logLine)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(STT.zinc300)
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.black.opacity(0.4))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.border, lineWidth: 1))
        }
    }

    // MARK: - Bottom Actions Bar
    private var bottomActionBar: some View {
        HStack(spacing: 12) {
            if isRunning {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Cleaning system resources…")
                        .font(.system(size: 11))
                        .foregroundStyle(STT.zinc400)
                }
            }

            Spacer()

            STTButton(title: "Cancel", kind: .normal, enabled: !isRunning) {
                dismiss()
            }

            STTButton(
                title: isRunning ? "Cleaning…" : "Clean Selected Resources",
                symbol: "wand.and.stars",
                kind: .primary,
                enabled: (cleanTempSelected || cleanRAMSelected || cleanSwapSelected || cleanCPUSelected) && !isRunning,
                loading: isRunning
            ) {
                executeSelectedCleaning()
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    // MARK: - Execution
    private func executeSelectedCleaning() {
        isRunning = true
        logs = []
        resultSummary = nil
        totalFreedBytes = 0
        zombiesCleanedCount = 0

        Task {
            defer {
                isRunning = false
                currentStep = ""
                onComplete()
            }

            // 1. Temp
            if cleanTempSelected {
                currentStep = "Purging temporary files & package caches…"
                let (freed, summary) = await app.cleanTemp()
                totalFreedBytes += freed
                logs.append("Temp Files: \(summary)")
            }

            // 2. RAM
            if cleanRAMSelected {
                currentStep = "Dropping page & buffer caches…"
                let (freed, summary) = await app.cleanRAM()
                totalFreedBytes += freed
                logs.append("RAM: \(summary)")
            }

            // 3. Swap
            if cleanSwapSelected {
                currentStep = "Flushing swap memory safely…"
                let (freed, summary) = await app.cleanSwap()
                totalFreedBytes += freed
                logs.append("Swap: \(summary)")
            }

            // 4. CPU
            if cleanCPUSelected {
                currentStep = "Reaping defunct & zombie processes…"
                let (zombies, summary) = await app.cleanCPU()
                zombiesCleanedCount += zombies
                logs.append("CPU: \(summary)")
            }

            let msg = "Cleaning complete. \(Formatters.bytes(totalFreedBytes)) reclaimed. \(zombiesCleanedCount) defunct processes reaped."
            resultSummary = msg
            logs.append("Done: \(msg)")
        }
    }
}
