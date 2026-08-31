import Foundation

struct HTTPRequestHit: Identifiable, Hashable {
    var id = UUID()
    var at: Date?
    var process: String
    var method: String
    var path: String
    var route: String
    var status: Int
    var ms: Double
    var bytes: Int64?

    var statusClass: String {
        switch status {
        case 200..<300: return "2xx"
        case 300..<400: return "3xx"
        case 400..<500: return "4xx"
        case 500..<600: return "5xx"
        default: return "other"
        }
    }

    var isError: Bool { status >= 500 }
    var isFailed: Bool { status >= 400 }
    var isPreflight: Bool { method == "OPTIONS" }
}

enum HTTPResourceKind: String, Hashable {
    case cpu, bandwidth, ram, latency, mixed

    var title: String {
        switch self {
        case .cpu: return "CPU"
        case .bandwidth: return "Bandwidth"
        case .ram: return "RAM"
        case .latency: return "Latency"
        case .mixed: return "Mixed"
        }
    }
}

struct HTTPEndpointStat: Identifiable, Hashable {
    var id: String { "\(method) \(route)" }
    var method: String
    var route: String
    var process: String = ""
    var count: Int
    var errors: Int
    var avgMs: Double
    var p95Ms: Double
    var maxMs: Double
    var totalMs: Double = 0
    var bytes: Int64 = 0
    var sizedCount: Int = 0
    var cpuShare: Double = 0
    var bandwidthShare: Double = 0
    var attributedCpu: Double = 0
    var attributedRamMB: Double = 0
    var ramShare: Double = 0
    var bottleneck: HTTPResourceKind = .mixed

    var errorRate: Double {
        count == 0 ? 0 : Double(errors) / Double(count) * 100
    }

    var avgBytes: Double {
        sizedCount == 0 ? 0 : Double(bytes) / Double(sizedCount)
    }
}

struct HTTPProcessResource: Identifiable, Hashable {
    var id: String { name }
    var name: String
    var hits: Int
    var totalMs: Double
    var bytes: Int64
    var cpu: Double
    var memoryMB: Int
    var topEndpoint: String
    var bottleneck: HTTPResourceKind
}

struct HTTPLatencyBucket: Identifiable, Hashable {
    var id: String { label }
    var label: String
    var maxMs: Double
    var count: Int
}

struct HTTPTimeBucket: Identifiable, Hashable {
    var id: TimeInterval { start }
    var start: TimeInterval
    var count: Int
    var errorCount: Int
}

struct HTTPBenchmarkReport: Equatable {
    var scannedLines = 0
    var hits: [HTTPRequestHit] = []
    var firstAt: Date?
    var lastAt: Date?
    var window: TimeInterval = 0
    var rps: Double = 0
    var minMs: Double = 0
    var avgMs: Double = 0
    var p50Ms: Double = 0
    var p95Ms: Double = 0
    var p99Ms: Double = 0
    var maxMs: Double = 0
    var errorRate: Double = 0
    var failRate: Double = 0
    var status: [String: Int] = [:]
    var methods: [String: Int] = [:]
    var processes: [String: Int] = [:]
    var byVolume: [HTTPEndpointStat] = []
    var byLatency: [HTTPEndpointStat] = []
    var byCPU: [HTTPEndpointStat] = []
    var byBandwidth: [HTTPEndpointStat] = []
    var byRAM: [HTTPEndpointStat] = []
    var byProcess: [HTTPProcessResource] = []
    var slowest: [HTTPRequestHit] = []
    var buckets: [HTTPLatencyBucket] = []
    var timeline: [HTTPTimeBucket] = []
    var findings: [String] = []
    var totalMs: Double = 0
    var totalBytes: Int64 = 0
    var bytesKnown = false
    var sizedHits = 0

    var requestCount: Int { hits.count }

    func notableEndpoints(limit: Int = 12) -> [HTTPEndpointStat] {
        var seen = Set<String>()
        var rows: [HTTPEndpointStat] = []
        for source in [Array(byVolume.prefix(limit)), Array(byLatency.prefix(limit)), Array(byCPU.prefix(limit))] {
            for row in source where seen.insert(row.id).inserted {
                rows.append(row)
            }
        }
        let byId = Dictionary(byCPU.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        for hit in slowest.prefix(limit) {
            let id = "\(hit.method) \(hit.route)"
            if seen.insert(id).inserted, let row = byId[id] {
                rows.append(row)
            }
        }
        let slow = slowEndpointIds(limit: limit)
        return rows.sorted {
            if $0.count == $1.count {
                if $0.p95Ms == $1.p95Ms { return slow.contains($0.id) && !slow.contains($1.id) }
                return $0.p95Ms > $1.p95Ms
            }
            return $0.count > $1.count
        }
    }

    func busyEndpointIds(limit: Int = 12) -> Set<String> {
        Set(byVolume.prefix(limit).map(\.id))
    }

    func slowEndpointIds(limit: Int = 12) -> Set<String> {
        Set(byLatency.prefix(limit).map(\.id))
            .union(slowest.prefix(limit).map { "\($0.method) \($0.route)" })
    }

    func endpointNote(_ row: HTTPEndpointStat, limit: Int = 12) -> String {
        var parts: [String] = []
        if busyEndpointIds(limit: limit).contains(row.id) { parts.append("Busy") }
        if slowEndpointIds(limit: limit).contains(row.id) { parts.append("Slow") }
        return parts.isEmpty ? row.bottleneck.title : parts.joined(separator: " ")
    }

    var grade: Grade {
        if requestCount == 0 { return .empty }
        if errorRate >= 8 || p95Ms >= 1000 { return .poor }
        if errorRate >= 3 || p95Ms >= 300 { return .degraded }
        if errorRate >= 1 || p95Ms >= 100 { return .good }
        return .excellent
    }

    enum Grade: String {
        case empty, excellent, good, degraded, poor

        var title: String {
            switch self {
            case .empty: return "No data"
            case .excellent: return "Excellent"
            case .good: return "Good"
            case .degraded: return "Degraded"
            case .poor: return "Poor"
            }
        }

        var hint: String {
            switch self {
            case .empty: return "Waiting for HTTP access lines in PM2 logs"
            case .excellent: return "p95 under 100ms and errors under 1%"
            case .good: return "Healthy, with some slower or failing calls"
            case .degraded: return "Latency or 5xx rate is elevated"
            case .poor: return "Users are likely feeling this — slow or erroring"
            }
        }
    }
}

struct BenchmarkSnapshot: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String
    var date: Date = Date()
    var target: String
    var requestCount: Int
    var rps: Double
    var avgMs: Double
    var p95Ms: Double
    var maxMs: Double
    var errorRate: Double
    var totalMs: Double
    var totalBytes: Int64
    var gradeTitle: String
    var topEndpoint: String
}

struct BenchmarkDiff: Equatable {
    var baselineTitle: String
    var currentTitle: String
    var rpsDeltaPct: Double
    var avgMsDeltaPct: Double
    var p95MsDeltaPct: Double
    var errorRateDelta: Double
    var requestCountDelta: Int

    var rpsImproved: Bool { rpsDeltaPct > 0 }
    var latencyImproved: Bool { p95MsDeltaPct < 0 }
    var errorsImproved: Bool { errorRateDelta <= 0 }
}

struct SLOTargets: Codable, Equatable {
    var targetP95Ms: Double = 200.0
    var targetMaxErrorRatePct: Double = 0.5
    var targetMinRps: Double = 10.0
}

struct SLOResult: Equatable {
    var p95Passed: Bool
    var errorRatePassed: Bool
    var rpsPassed: Bool
    var overallPassed: Bool
    var scorePct: Double
}

struct SmartAdvisory: Identifiable, Equatable {
    var id = UUID()
    enum Severity: String { case info, warning, critical }
    var title: String
    var message: String
    var iconName: String
    var severity: Severity
    var actionHint: String?
}

struct SyntheticLoadConfig: Codable, Equatable {
    var targetUrl: String = "http://localhost:3000/api/health"
    var method: String = "GET"
    var concurrency: Int = 10
    var totalRequests: Int = 100
    var durationSeconds: Int = 10
    var useDurationMode: Bool = true
    var headersJSON: String = ""
    var bodyPayload: String = ""
}

struct SyntheticLoadResult: Identifiable, Codable, Equatable {
    var id = UUID()
    var date: Date = Date()
    var config: SyntheticLoadConfig
    var completedRequests: Int = 0
    var failedRequests: Int = 0
    var totalDurationMs: Double = 0
    var rps: Double = 0
    var avgMs: Double = 0
    var minMs: Double = 0
    var maxMs: Double = 0
    var p95Ms: Double = 0
    var p99Ms: Double = 0
    var statusCounts: [String: Int] = [:]
}

extension HTTPBenchmarkReport {
    func evaluateSLO(targets: SLOTargets) -> SLOResult {
        guard requestCount > 0 else {
            return SLOResult(p95Passed: true, errorRatePassed: true, rpsPassed: true, overallPassed: true, scorePct: 100.0)
        }
        let p95Passed = p95Ms <= targets.targetP95Ms
        let errorPassed = errorRate <= targets.targetMaxErrorRatePct
        let rpsPassed = rps >= targets.targetMinRps || rps == 0
        let passCount = (p95Passed ? 1.0 : 0.0) + (errorPassed ? 1.0 : 0.0) + (rpsPassed ? 1.0 : 0.0)
        let score = (passCount / 3.0) * 100.0
        return SLOResult(
            p95Passed: p95Passed,
            errorRatePassed: errorPassed,
            rpsPassed: rpsPassed,
            overallPassed: p95Passed && errorPassed && rpsPassed,
            scorePct: score
        )
    }

    func generateAdvisories() -> [SmartAdvisory] {
        var list: [SmartAdvisory] = []
        if p95Ms > 300 {
            list.append(SmartAdvisory(
                title: "High 95th Percentile Latency",
                message: "p95 latency is \(Formatters.ms(p95Ms)). Consider profiling database queries or adding response caching.",
                iconName: "clock.badge.exclamationmark",
                severity: p95Ms > 800 ? .critical : .warning,
                actionHint: "Check slow database queries or application CPU bottlenecks"
            ))
        }

        if errorRate > 1.0 {
            list.append(SmartAdvisory(
                title: "Elevated Server 5xx Error Rate",
                message: "\(String(format: "%.1f%%", errorRate)) of HTTP requests are failing with 5xx server errors.",
                iconName: "exclamationmark.triangle.fill",
                severity: errorRate > 5.0 ? .critical : .warning,
                actionHint: "Inspect live logs for unhandled exceptions or database disconnects"
            ))
        }

        let optionsCount = hits.filter { $0.isPreflight }.count
        if optionsCount > 0 && hits.count > 0 {
            let pct = Double(optionsCount) / Double(hits.count) * 100
            if pct > 25.0 {
                list.append(SmartAdvisory(
                    title: "High CORS Preflight Traffic",
                    message: "OPTIONS preflight calls make up \(String(format: "%.1f%%", pct)) of traffic.",
                    iconName: "arrow.triangle.2.circlepath",
                    severity: .info,
                    actionHint: "Set Access-Control-Max-Age header (e.g. 86400) to let browser cache preflights"
                ))
            }
        }

        if bytesKnown && totalBytes > 1_000_000 {
            if let topBandwidth = byBandwidth.first, topBandwidth.bytes > 200_000 {
                list.append(SmartAdvisory(
                    title: "Heavy Response Payloads",
                    message: "Endpoint '\(topBandwidth.route)' transfers large payloads (\(Formatters.bytes(topBandwidth.bytes)) total).",
                    iconName: "arrow.down.circle",
                    severity: .info,
                    actionHint: "Enable Gzip / Brotli compression in Nginx or app middleware"
                ))
            }
        }

        if grade == .excellent && list.isEmpty {
            list.append(SmartAdvisory(
                title: "Optimal Application Health",
                message: "p95 latency is under 100ms and error rates are under 1%. Application is operating smoothly.",
                iconName: "checkmark.seal.fill",
                severity: .info,
                actionHint: "Keep baseline snapshots saved to track regressions across future releases"
            ))
        }

        return list
    }

    func toSnapshot(title: String, target: String) -> BenchmarkSnapshot {
        BenchmarkSnapshot(
            title: title,
            date: Date(),
            target: target.isEmpty ? "All Processes" : target,
            requestCount: requestCount,
            rps: rps,
            avgMs: avgMs,
            p95Ms: p95Ms,
            maxMs: maxMs,
            errorRate: errorRate,
            totalMs: totalMs,
            totalBytes: totalBytes,
            gradeTitle: grade.title,
            topEndpoint: byVolume.first.map { "\($0.method) \($0.route)" } ?? "—"
        )
    }

    func diff(from baseline: BenchmarkSnapshot) -> BenchmarkDiff {
        let rpsDelta = baseline.rps > 0 ? ((rps - baseline.rps) / baseline.rps) * 100.0 : 0.0
        let avgDelta = baseline.avgMs > 0 ? ((avgMs - baseline.avgMs) / baseline.avgMs) * 100.0 : 0.0
        let p95Delta = baseline.p95Ms > 0 ? ((p95Ms - baseline.p95Ms) / baseline.p95Ms) * 100.0 : 0.0
        let errDelta = errorRate - baseline.errorRate
        let reqDelta = requestCount - baseline.requestCount

        return BenchmarkDiff(
            baselineTitle: baseline.title,
            currentTitle: "Current Run",
            rpsDeltaPct: rpsDelta,
            avgMsDeltaPct: avgDelta,
            p95MsDeltaPct: p95Delta,
            errorRateDelta: errDelta,
            requestCountDelta: reqDelta
        )
    }
}


enum HTTPLogParser {
    private static let methods = ["GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS", "CONNECT"]

    private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static let tiny = try! NSRegularExpression(
        pattern: #"(?:^|\s)(GET|POST|PUT|PATCH|DELETE|HEAD|OPTIONS|CONNECT)\s+(\S+)\s+(\d{3})\s+(-|\d+)\s+-\s+([\d.]+)\s*(ms|milliseconds|s|sec)\b"#,
        options: [.caseInsensitive]
    )

    private static let bracketed = try! NSRegularExpression(
        pattern: #"\[([^\]]+)\]\s+(GET|POST|PUT|PATCH|DELETE|HEAD|OPTIONS|CONNECT)\s+(\S+)\s+(\d{3})\s+([\d.]+)\s*(ms|milliseconds|s|sec)\b(?:\s+(?:-\s*)?(\d+))?"#,
        options: [.caseInsensitive]
    )

    private static let compact = try! NSRegularExpression(
        pattern: #"(?:^|\s)(GET|POST|PUT|PATCH|DELETE|HEAD|OPTIONS|CONNECT)\s+(\S+)\s+(\d{3})\s+(?:-\s+)?([\d.]+)\s*(ms|milliseconds|s|sec)\b(?:\s+(?:-\s*)?(\d+))?"#,
        options: [.caseInsensitive]
    )

    private static let quoted = try! NSRegularExpression(
        pattern: #""(GET|POST|PUT|PATCH|DELETE|HEAD|OPTIONS|CONNECT)\s+(\S+)(?:\s+HTTP/[\d.]+)?"\s+(\d{3})(?:\s+(-|\d+))?(?:\s+([\d.]+)\s*(ms|milliseconds|s|sec))?"#,
        options: [.caseInsensitive]
    )

    private static let pm2Prefix = try! NSRegularExpression(
        pattern: #"^\s*(?:\d{4}-\d{2}-\d{2}T[^\s|]+[: ]+)?(\d+)\s*\|\s*([^|\n]+?)\s*\|\s*"#
    )

    private static let objectID = try! NSRegularExpression(pattern: #"[a-fA-F0-9]{24}"#)
    private static let uuid = try! NSRegularExpression(
        pattern: #"[a-fA-F0-9]{8}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{12}"#
    )

    static func parse(_ raw: String, process hint: String = "") -> HTTPRequestHit? {
        let stripped = PTYTerminalController.stripANSI(raw)
        let trimmed = stripped.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if shouldSkip(trimmed) { return nil }

        var line = trimmed
        var process = hint

        if let match = pm2Prefix.firstMatch(in: line, range: ns(line)) {
            if let nameRange = Range(match.range(at: 2), in: line) {
                let name = String(line[nameRange]).trimmingCharacters(in: .whitespaces)
                if !name.isEmpty { process = name }
            }
            if let all = Range(match.range, in: line) {
                line = String(line[all.upperBound...])
            }
        }

        let nsLine = ns(line)
        if let m = tiny.firstMatch(in: line, range: nsLine) {
            return hit(
                process: process,
                timestamp: nil,
                method: group(m, 1, in: line),
                path: group(m, 2, in: line),
                status: group(m, 3, in: line),
                ms: group(m, 5, in: line),
                unit: group(m, 6, in: line),
                bytes: group(m, 4, in: line)
            )
        }
        if let m = bracketed.firstMatch(in: line, range: nsLine) {
            return hit(
                process: process,
                timestamp: group(m, 1, in: line),
                method: group(m, 2, in: line),
                path: group(m, 3, in: line),
                status: group(m, 4, in: line),
                ms: group(m, 5, in: line),
                unit: group(m, 6, in: line),
                bytes: group(m, 7, in: line)
            )
        }
        if let m = compact.firstMatch(in: line, range: nsLine) {
            return hit(
                process: process,
                timestamp: nil,
                method: group(m, 1, in: line),
                path: group(m, 2, in: line),
                status: group(m, 3, in: line),
                ms: group(m, 4, in: line),
                unit: group(m, 5, in: line),
                bytes: group(m, 6, in: line)
            )
        }
        if let m = quoted.firstMatch(in: line, range: nsLine) {
            let msText = group(m, 5, in: line)
            return hit(
                process: process,
                timestamp: nil,
                method: group(m, 1, in: line),
                path: group(m, 2, in: line),
                status: group(m, 3, in: line),
                ms: msText.isEmpty ? "0" : msText,
                unit: group(m, 6, in: line),
                bytes: group(m, 4, in: line)
            )
        }
        return nil
    }

    static func looksLikeRequest(_ text: String) -> Bool {
        text.range(of: #"(GET|POST|PUT|PATCH|DELETE|HEAD|OPTIONS|CONNECT)\s+\S+"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func parseDump(_ text: String) -> (hits: [HTTPRequestHit], scanned: Int) {
        var process = ""
        var hits: [HTTPRequestHit] = []
        var scanned = 0
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw)
            if line.hasPrefix("SCTL_PROC=") {
                process = String(line.dropFirst(10)).trimmingCharacters(in: .whitespacesAndNewlines)
                continue
            }
            if line.hasPrefix("SCTL_") { continue }
            scanned += 1
            if let hit = parse(line, process: process) {
                hits.append(hit)
            }
        }
        return (hits, scanned)
    }

    static func report(
        hits input: [HTTPRequestHit],
        scanned: Int,
        hideOptions: Bool,
        processes runtime: [PM2Process] = []
    ) -> HTTPBenchmarkReport {
        let hits = hideOptions ? input.filter { !$0.isPreflight } : input
        var report = HTTPBenchmarkReport(scannedLines: scanned, hits: hits)
        guard !hits.isEmpty else { return report }

        let times = hits.compactMap(\.at).sorted()
        report.firstAt = times.first
        report.lastAt = times.last
        if let first = times.first, let last = times.last {
            report.window = max(0, last.timeIntervalSince(first))
        }
        if report.window >= 1 {
            report.rps = Double(hits.count) / report.window
        } else if report.window > 0 {
            report.rps = Double(hits.count) / max(report.window, 0.001)
        }

        let latencies = hits.map(\.ms).sorted()
        report.minMs = latencies.first ?? 0
        report.maxMs = latencies.last ?? 0
        report.avgMs = latencies.reduce(0, +) / Double(latencies.count)
        report.p50Ms = percentile(latencies, 50)
        report.p95Ms = percentile(latencies, 95)
        report.p99Ms = percentile(latencies, 99)

        let errors = hits.filter(\.isError).count
        let failed = hits.filter(\.isFailed).count
        report.errorRate = Double(errors) / Double(hits.count) * 100
        report.failRate = Double(failed) / Double(hits.count) * 100

        var status: [String: Int] = ["2xx": 0, "3xx": 0, "4xx": 0, "5xx": 0]
        var methods: [String: Int] = [:]
        var processHits: [String: Int] = [:]
        var groups: [String: [HTTPRequestHit]] = [:]
        var processTime: [String: Double] = [:]
        var processBytes: [String: Int64] = [:]
        var totalMs = 0.0
        var totalBytes: Int64 = 0
        var sizedHits = 0

        for hit in hits {
            status[hit.statusClass, default: 0] += 1
            methods[hit.method, default: 0] += 1
            let proc = hit.process.isEmpty ? "(unknown)" : hit.process
            processHits[proc, default: 0] += 1
            processTime[proc, default: 0] += hit.ms
            totalMs += hit.ms
            groups[hit.method + " " + hit.route, default: []].append(hit)
            if let bytes = hit.bytes {
                processBytes[proc, default: 0] += bytes
                totalBytes += bytes
                sizedHits += 1
            }
        }
        report.status = status
        report.methods = methods
        report.processes = processHits
        report.totalMs = totalMs
        report.totalBytes = totalBytes
        report.sizedHits = sizedHits
        report.bytesKnown = sizedHits > 0

        var runtimeByName: [String: PM2Process] = [:]
        for proc in runtime {
            if var existing = runtimeByName[proc.name] {
                existing.cpu += proc.cpu
                existing.memory += proc.memory
                runtimeByName[proc.name] = existing
            } else {
                runtimeByName[proc.name] = proc
            }
        }
        let totalRam = runtime.reduce(0) { $0 + $1.memory }

        var stats: [HTTPEndpointStat] = groups.values.compactMap { rows in
            guard let first = rows.first else { return nil }
            let ms = rows.map(\.ms).sorted()
            let rowMs = rows.reduce(0.0) { $0 + $1.ms }
            let sized = rows.compactMap(\.bytes)
            let rowBytes = sized.reduce(Int64(0), +)
            let procCounts = Dictionary(rows.map { (($0.process.isEmpty ? "(unknown)" : $0.process), 1) }, uniquingKeysWith: +)
            let proc = procCounts.max(by: { $0.value < $1.value })?.key ?? first.process
            let pTime = processTime[proc] ?? 0
            let timeShareInProc = pTime > 0 ? rowMs / pTime : 0
            let live = runtimeByName[proc]
            var row = HTTPEndpointStat(
                method: first.method,
                route: first.route,
                process: proc == "(unknown)" ? "" : proc,
                count: rows.count,
                errors: rows.filter(\.isError).count,
                avgMs: ms.reduce(0, +) / Double(ms.count),
                p95Ms: percentile(ms, 95),
                maxMs: ms.last ?? 0,
                totalMs: rowMs,
                bytes: rowBytes,
                sizedCount: sized.count,
                cpuShare: totalMs > 0 ? rowMs / totalMs * 100 : 0,
                bandwidthShare: totalBytes > 0 ? Double(rowBytes) / Double(totalBytes) * 100 : 0,
                attributedCpu: (live?.cpu ?? 0) * timeShareInProc,
                attributedRamMB: Double(live?.memory ?? 0) * timeShareInProc
            )
            if live == nil, totalRam > 0, totalMs > 0 {
                row.attributedRamMB = Double(totalRam) * (rowMs / totalMs)
            }
            return row
        }

        let maxCpuShare = stats.map(\.cpuShare).max() ?? 0
        let maxBwShare = stats.map(\.bandwidthShare).max() ?? 0
        let maxRam = stats.map(\.attributedRamMB).max() ?? 0
        let maxP95 = stats.map(\.p95Ms).max() ?? 0
        stats = stats.map { row in
            var next = row
            let ramShare = maxRam > 0 ? row.attributedRamMB / maxRam * 100 : 0
            next.ramShare = totalRam > 0 && next.attributedRamMB > 0
                ? next.attributedRamMB / Double(max(totalRam, 1)) * 100
                : ramShare
            next.bottleneck = classifyBottleneck(
                cpu: maxCpuShare > 0 ? row.cpuShare / maxCpuShare : 0,
                bandwidth: report.bytesKnown && maxBwShare > 0 ? row.bandwidthShare / maxBwShare : 0,
                ram: maxRam > 0 ? row.attributedRamMB / maxRam : 0,
                latency: maxP95 > 0 ? row.p95Ms / maxP95 : 0,
                bytesKnown: report.bytesKnown
            )
            return next
        }

        report.byVolume = stats.sorted { $0.count == $1.count ? $0.p95Ms > $1.p95Ms : $0.count > $1.count }
        report.byLatency = stats
            .filter { $0.count >= 3 }
            .sorted { $0.p95Ms == $1.p95Ms ? $0.count > $1.count : $0.p95Ms > $1.p95Ms }
        report.byCPU = stats.sorted { $0.totalMs == $1.totalMs ? $0.count > $1.count : $0.totalMs > $1.totalMs }
        report.byBandwidth = report.bytesKnown
            ? stats.sorted { $0.bytes == $1.bytes ? $0.count > $1.count : $0.bytes > $1.bytes }
            : []
        report.byRAM = stats.sorted {
            $0.attributedRamMB == $1.attributedRamMB ? $0.totalMs > $1.totalMs : $0.attributedRamMB > $1.attributedRamMB
        }
        report.slowest = Array(hits.sorted { $0.ms > $1.ms }.prefix(20))
        report.buckets = latencyBuckets(latencies)
        report.timeline = timeline(hits)

        report.byProcess = processHits.keys.map { name in
            let procHits = processHits[name] ?? 0
            let procMs = processTime[name] ?? 0
            let procBytes = processBytes[name] ?? 0
            let live = runtimeByName[name]
            let top = stats
                .filter { ($0.process.isEmpty && name == "(unknown)") || $0.process == name }
                .max(by: { $0.totalMs < $1.totalMs })
            let cpu = live?.cpu ?? 0
            let ram = live?.memory ?? 0
            let kind: HTTPResourceKind
            if cpu >= 40 {
                kind = .cpu
            } else if ram >= 250 && ram >= Int(max(cpu, 1) * 4) {
                kind = .ram
            } else if report.bytesKnown, procBytes > 0, Double(procBytes) >= Double(max(totalBytes, 1)) * 0.4 {
                kind = .bandwidth
            } else if cpu >= 10 {
                kind = .cpu
            } else if ram >= 80 {
                kind = .ram
            } else {
                kind = .mixed
            }
            return HTTPProcessResource(
                name: name,
                hits: procHits,
                totalMs: procMs,
                bytes: procBytes,
                cpu: cpu,
                memoryMB: ram,
                topEndpoint: top.map { "\($0.method) \($0.route)" } ?? "—",
                bottleneck: kind
            )
        }
        .sorted {
            if $0.cpu == $1.cpu { return $0.memoryMB > $1.memoryMB }
            return $0.cpu > $1.cpu
        }

        report.findings = insights(report)
        return report
    }

    private static func classifyBottleneck(
        cpu: Double,
        bandwidth: Double,
        ram: Double,
        latency: Double,
        bytesKnown: Bool
    ) -> HTTPResourceKind {
        var scores: [(HTTPResourceKind, Double)] = [
            (.cpu, cpu),
            (.ram, ram),
            (.latency, latency * 0.85)
        ]
        if bytesKnown { scores.append((.bandwidth, bandwidth)) }
        let best = scores.max(by: { $0.1 < $1.1 })
        guard let best, best.1 >= 0.45 else { return .mixed }
        let close = scores.filter { abs($0.1 - best.1) < 0.08 }
        return close.count > 1 ? .mixed : best.0
    }

    private static func insights(_ report: HTTPBenchmarkReport) -> [String] {
        var rows: [String] = []
        if let cpu = report.byCPU.first, cpu.cpuShare >= 12 {
            rows.append("\(cpu.method) \(cpu.route) uses \(Formatters.pct(cpu.cpuShare)) of request-processing time — the main CPU-heavy API.")
        }
        if report.bytesKnown, let bw = report.byBandwidth.first, bw.bandwidthShare >= 12 {
            rows.append("\(bw.method) \(bw.route) accounts for \(Formatters.pct(bw.bandwidthShare)) of logged response bytes.")
        } else if !report.bytesKnown {
            rows.append("Response size is not in these logs, so bandwidth is inferred from process traffic. Add `:res[content-length]` to Morgan to measure bytes per API.")
        }
        if let ram = report.byRAM.first, ram.attributedRamMB >= 8 {
            let proc = ram.process.isEmpty ? "the process" : ram.process
            rows.append("\(ram.method) \(ram.route) holds the largest attributed RAM share (\(String(format: "%.0f", ram.attributedRamMB)) MB of \(proc)).")
        }
        if let proc = report.byProcess.first, proc.cpu >= 40 || proc.memoryMB >= 250 {
            rows.append("Process \(proc.name) is the heaviest runtime: \(String(format: "%.0f", proc.cpu))% CPU, \(proc.memoryMB) MB RAM. Top API: \(proc.topEndpoint).")
        }
        if report.p95Ms >= 300 {
            rows.append("Overall p95 is \(Formatters.ms(report.p95Ms)) — latency is elevated even before resource attribution.")
        }
        return rows
    }

    static func normalizeRoute(_ path: String) -> String {
        var route = path
        if let q = route.firstIndex(of: "?") {
            route = String(route[..<q])
        }
        if route.isEmpty { return "/" }
        var nsRoute = ns(route)
        route = objectID.stringByReplacingMatches(in: route, range: nsRoute, withTemplate: ":id")
        nsRoute = ns(route)
        route = uuid.stringByReplacingMatches(in: route, range: nsRoute, withTemplate: ":id")
        let parts = route.split(separator: "/", omittingEmptySubsequences: false).map { part -> String in
            let s = String(part)
            if s == ":id" { return s }
            if s.allSatisfy(\.isNumber), s.count >= 2 { return ":id" }
            return s
        }
        let joined = parts.joined(separator: "/")
        return joined.isEmpty ? "/" : joined
    }

    private static func hit(
        process: String,
        timestamp: String?,
        method: String,
        path: String,
        status: String,
        ms: String,
        unit: String = "",
        bytes: String = ""
    ) -> HTTPRequestHit? {
        let verb = method.uppercased()
        guard methods.contains(verb), let code = Int(status), let raw = Double(ms) else { return nil }
        let duration: Double
        switch unit.lowercased() {
        case "s", "sec", "secs", "second", "seconds":
            duration = raw * 1000
        default:
            duration = raw
        }
        let at = timestamp.flatMap(parseDate)
        let route = normalizeRoute(path)
        return HTTPRequestHit(
            at: at,
            process: process,
            method: verb,
            path: path,
            route: route,
            status: code,
            ms: duration,
            bytes: parseBytes(bytes)
        )
    }

    private static func parseBytes(_ raw: String) -> Int64? {
        let t = raw.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, t != "-", let n = Int64(t), n >= 0 else { return nil }
        return n
    }

    private static func parseDate(_ raw: String) -> Date? {
        let t = raw.trimmingCharacters(in: .whitespaces)
        if let d = isoFrac.date(from: t) { return d }
        if let d = iso.date(from: t) { return d }
        return nil
    }

    private static func percentile(_ sorted: [Double], _ p: Double) -> Double {
        guard !sorted.isEmpty else { return 0 }
        if sorted.count == 1 { return sorted[0] }
        let rank = Int((p / 100.0 * Double(sorted.count - 1)).rounded(.toNearestOrEven))
        return sorted[min(max(rank, 0), sorted.count - 1)]
    }

    private static func latencyBuckets(_ latencies: [Double]) -> [HTTPLatencyBucket] {
        let edges: [(String, Double)] = [
            ("<10ms", 10),
            ("10–50", 50),
            ("50–100", 100),
            ("100–250", 250),
            ("250–500", 500),
            ("500–1s", 1000),
            ("1s+", Double.greatestFiniteMagnitude)
        ]
        var counts = Array(repeating: 0, count: edges.count)
        for ms in latencies {
            if let i = edges.firstIndex(where: { ms < $0.1 }) {
                counts[i] += 1
            }
        }
        return zip(edges, counts).map { HTTPLatencyBucket(label: $0.0.0, maxMs: $0.0.1, count: $0.1) }
    }

    private static func timeline(_ hits: [HTTPRequestHit]) -> [HTTPTimeBucket] {
        let dated = hits.compactMap { hit -> (TimeInterval, Bool)? in
            guard let at = hit.at else { return nil }
            return (at.timeIntervalSince1970, hit.isError)
        }
        guard let minT = dated.map(\.0).min(), let maxT = dated.map(\.0).max() else { return [] }
        let span = max(1, maxT - minT)
        let step: TimeInterval = span > 1800 ? 60 : (span > 300 ? 15 : 5)
        var map: [Int: (Int, Int)] = [:]
        for (t, err) in dated {
            let bucket = Int(((t - minT) / step).rounded(.down))
            var row = map[bucket] ?? (0, 0)
            row.0 += 1
            if err { row.1 += 1 }
            map[bucket] = row
        }
        return map.keys.sorted().map { key in
            let row = map[key] ?? (0, 0)
            return HTTPTimeBucket(start: minT + Double(key) * step, count: row.0, errorCount: row.1)
        }
    }

    private static func shouldSkip(_ line: String) -> Bool {
        let l = line.lowercased()
        if l.hasPrefix("sctl_") { return true }
        if l.contains("tailing last") || l.contains("[tailing]") { return true }
        if l.contains("waiting for file") { return true }
        if l.hasPrefix("pm2 not found") { return true }
        return false
    }

    private static func ns(_ s: String) -> NSRange {
        NSRange(s.startIndex..., in: s)
    }

    private static func group(_ match: NSTextCheckingResult, _ idx: Int, in s: String) -> String {
        guard idx < match.numberOfRanges else { return "" }
        let range = match.range(at: idx)
        guard range.location != NSNotFound, let swift = Range(range, in: s) else { return "" }
        return String(s[swift])
    }
}

extension Formatters {
    static func ms(_ n: Double) -> String {
        if n < 1 { return String(format: "%.1fms", n) }
        if n < 10 { return String(format: "%.1fms", n) }
        if n < 1000 { return String(format: "%.0fms", n) }
        return String(format: "%.2fs", n / 1000)
    }

    static func rps(_ n: Double) -> String {
        if n < 10 { return String(format: "%.2f/s", n) }
        return String(format: "%.1f/s", n)
    }

    static func pct(_ n: Double) -> String {
        if n < 0.1 { return String(format: "%.2f%%", n) }
        return String(format: "%.1f%%", n)
    }

    static func cpu(_ n: Double) -> String {
        String(format: "%.1f%%", n)
    }
}
