import Foundation

enum HTTPBenchmarkExport {
    static func filename(host: String, target: String, api: String = "", date: Date = Date()) -> String {
        let stamp = Self.fileDate.string(from: date)
        let hostPart = sanitize(host.isEmpty ? "server" : host)
        let targetPart = sanitize(target.isEmpty ? "all" : target)
        let apiPart = api.isEmpty ? "" : "-\(sanitize(api))"
        return "ServerCTL-benchmark-\(hostPart)-\(targetPart)\(apiPart)-\(stamp).html"
    }

    static func html(
        report: HTTPBenchmarkReport,
        host: String,
        user: String,
        target: String,
        sample: Int,
        api: String = "",
        generatedAt: Date = Date()
    ) -> String {
        let src = target.isEmpty ? "all processes" : target
        let focus = api.isEmpty ? "" : " · API \(api)"
        let window: String
        if report.window >= 60 {
            window = Formatters.uptime(report.window * 1000)
        } else if report.window > 0 {
            window = String(format: "%.0fs", report.window)
        } else {
            window = "sample"
        }
        let when = displayDate.string(from: generatedAt)
        let range: String
        if let first = report.firstAt, let last = report.lastAt {
            range = "\(displayDate.string(from: first)) → \(displayDate.string(from: last))"
        } else {
            range = "timestamps missing in logs"
        }

        var html = """
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>ServerCTL Benchmark — \(esc(host.isEmpty ? src : host))</title>
        <style>
          :root { color-scheme: dark; }
          * { box-sizing: border-box; }
          body { margin: 0; background: #09090b; color: #e4e4e7; font: 13px/1.45 -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; }
          .wrap { max-width: 1080px; margin: 0 auto; padding: 36px 28px 64px; }
          .brand { font: 11px/1 ui-monospace, SFMono-Regular, Menlo, monospace; letter-spacing: 0.14em; color: #22d3ee; text-transform: uppercase; }
          h1 { font-size: 26px; font-weight: 650; margin: 8px 0 6px; color: #fafafa; }
          .meta { color: #a1a1aa; font-size: 12px; }
          .meta span { color: #d4d4d8; }
          .grade { display: inline-block; margin-top: 14px; padding: 4px 10px; border-radius: 999px; font-size: 12px; font-weight: 600; }
          .grid { display: grid; grid-template-columns: repeat(6, 1fr); gap: 10px; margin-top: 22px; }
          .card { background: #18181b; border: 1px solid #27272a; border-radius: 8px; padding: 14px; }
          .k { font: 10px/1 ui-monospace, SFMono-Regular, Menlo, monospace; color: #71717a; letter-spacing: 0.08em; text-transform: uppercase; }
          .v { font: 600 20px/1.2 ui-monospace, SFMono-Regular, Menlo, monospace; color: #fafafa; margin-top: 8px; }
          h2 { font-size: 13px; letter-spacing: 0.1em; text-transform: uppercase; color: #a1a1aa; margin: 32px 0 10px; }
          .findings { display: grid; gap: 8px; }
          .finding { background: #18181b; border: 1px solid #27272a; border-left: 3px solid #22d3ee; border-radius: 6px; padding: 10px 12px; color: #d4d4d8; }
          .cols { display: grid; grid-template-columns: 1fr 1fr 1fr; gap: 10px; }
          table { width: 100%; border-collapse: collapse; font-size: 12px; }
          th { text-align: left; font: 10px/1 ui-monospace, SFMono-Regular, Menlo, monospace; color: #71717a; letter-spacing: 0.06em; text-transform: uppercase; padding: 8px 10px; border-bottom: 1px solid #27272a; }
          td { padding: 8px 10px; border-bottom: 1px solid #27272a; vertical-align: top; font-family: ui-monospace, SFMono-Regular, Menlo, monospace; }
          tr:last-child td { border-bottom: none; }
          .muted { color: #71717a; }
          .get { color: #38bdf8; } .post { color: #34d399; } .put, .patch { color: #fbbf24; } .delete { color: #f87171; }
          .tag { display: inline-block; padding: 1px 7px; border-radius: 999px; font-size: 10px; font-weight: 600; }
          .cpu { background: #7c2d12; color: #fdba74; }
          .bandwidth { background: #164e63; color: #67e8f9; }
          .ram { background: #3b0764; color: #d8b4fe; }
          .latency { background: #78350f; color: #fcd34d; }
          .mixed { background: #27272a; color: #a1a1aa; }
          .bars { display: flex; align-items: flex-end; gap: 8px; height: 110px; margin-top: 10px; }
          .bar { flex: 1; display: flex; flex-direction: column; align-items: center; justify-content: flex-end; gap: 6px; }
          .bar .fill { width: 100%; border-radius: 4px 4px 0 0; min-height: 4px; background: #22d3ee; }
          .bar .n { font: 10px ui-monospace, SFMono-Regular, Menlo, monospace; color: #71717a; }
          .note { color: #71717a; font-size: 11px; margin-top: 18px; line-height: 1.55; }
          .hot { display: flex; justify-content: space-between; gap: 10px; padding: 6px 0; border-bottom: 1px solid #27272a; font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 11px; }
          .hot:last-child { border-bottom: none; }
          .warn { color: #f87171; }
          .ok { color: #34d399; }
          @media print {
            body { background: white; color: #18181b; }
            .card, .finding { background: white; border-color: #d4d4d8; }
            .v, h1 { color: #09090b; }
            .meta, .k, th, .muted, .note { color: #52525b; }
          }
          @media (max-width: 860px) {
            .grid, .cols { grid-template-columns: 1fr 1fr; }
          }
        </style>
        </head>
        <body>
        <div class="wrap">
          <div class="brand">ServerCTL</div>
          <h1>HTTP Benchmark Report</h1>
          <div class="meta">
            Host <span>\(esc(host.isEmpty ? "—" : host))</span>
            · User <span>\(esc(user.isEmpty ? "—" : user))</span>
            · Target <span>\(esc(src))</span>\(focus.isEmpty ? "" : " · Filter <span>\(esc(api))</span>")
            · \(report.requestCount) requests · \(report.scannedLines) log lines · \(esc(window)) window
            · Sample \(sample) lines
          </div>
          <div class="meta">Generated \(esc(when)) · Log range \(esc(range))</div>
          <div class="grade" style="background:\(gradeBg(report.grade));color:\(gradeFg(report.grade))">\(esc(report.grade.title)) · \(esc(report.grade.hint))</div>

          <div class="grid">
            \(kpi("Grade", report.grade.title))
            \(kpi("Requests", "\(report.requestCount)"))
            \(kpi("Throughput", report.rps > 0 ? Formatters.rps(report.rps) : "—"))
            \(kpi("p95", Formatters.ms(report.p95Ms)))
            \(kpi("Avg", Formatters.ms(report.avgMs)))
            \(kpi("5xx", Formatters.pct(report.errorRate)))
            \(kpi("CPU time", Formatters.ms(report.totalMs)))
            \(kpi("Bytes", report.bytesKnown ? Formatters.bytes(report.totalBytes) : "not in logs"))
            \(kpi("p99", Formatters.ms(report.p99Ms)))
            \(kpi("Max", Formatters.ms(report.maxMs)))
            \(kpi("4xx+5xx", Formatters.pct(report.failRate)))
            \(kpi("Sized hits", report.bytesKnown ? "\(report.sizedHits)" : "0"))
          </div>
        """

        if !report.findings.isEmpty {
            html += "<h2>Findings</h2><div class=\"findings\">"
            for line in report.findings {
                html += "<div class=\"finding\">\(esc(line))</div>"
            }
            html += "</div>"
        }

        html += """
          <h2>Resource hotspots</h2>
          <div class="cols">
            \(hotspotCard("CPU-heavy APIs", rows: Array(report.byCPU.prefix(6)), value: { "p95 \(Formatters.ms($0.p95Ms)) · \(Formatters.pct($0.cpuShare))" }))
            \(hotspotCard(
                report.bytesKnown ? "Bandwidth-heavy APIs" : "Bandwidth (bytes missing)",
                rows: report.bytesKnown ? Array(report.byBandwidth.prefix(6)) : Array(report.byVolume.prefix(6)),
                value: { report.bytesKnown ? Formatters.bytes($0.bytes) : "\($0.count) hits" }
            ))
            \(hotspotCard("RAM-heavy APIs", rows: Array(report.byRAM.prefix(6)), value: { $0.attributedRamMB > 0 ? String(format: "%.0f MB", $0.attributedRamMB) : "—" }))
          </div>
        """

        html += processTable(report)
        html += endpointTable(report)

        html += "<h2>Latency distribution</h2><div class=\"card\"><div class=\"bars\">"
        let maxBucket = max(report.buckets.map(\.count).max() ?? 1, 1)
        for bucket in report.buckets {
            let h = max(6, Int(90.0 * Double(bucket.count) / Double(maxBucket)))
            let color = bucket.maxMs >= 500 ? "#f87171" : (bucket.maxMs >= 100 ? "#fbbf24" : "#22d3ee")
            html += "<div class=\"bar\"><div class=\"n\">\(bucket.count)</div><div class=\"fill\" style=\"height:\(h)px;background:\(color)\"></div><div class=\"n\">\(esc(bucket.label))</div></div>"
        }
        html += "</div></div>"

        html += """
          <p class="note">
            CPU per API is estimated from total request time in the log sample (event-loop occupancy), then scaled to live PM2 CPU when the process name matches.
            RAM is attributed from the process’s current RSS in proportion to that same time share — Node does not expose heap per route, so this is a ranking, not a profiler.
            Bandwidth uses response bytes when Morgan / combined logs include content-length; otherwise it is omitted.
            Preflight OPTIONS can be excluded in the Benchmark view. This file is a snapshot, not a live dashboard.
          </p>
        </div>
        </body>
        </html>
        """
        return html
    }

    private static func kpi(_ label: String, _ value: String) -> String {
        "<div class=\"card\"><div class=\"k\">\(esc(label))</div><div class=\"v\">\(esc(value))</div></div>"
    }

    private static func hotspotCard(_ title: String, rows: [HTTPEndpointStat], value: (HTTPEndpointStat) -> String) -> String {
        var html = "<div class=\"card\"><div class=\"k\">\(esc(title))</div>"
        if rows.isEmpty {
            html += "<div class=\"muted\" style=\"margin-top:10px\">No matching APIs</div>"
        } else {
            for row in rows {
                html += "<div class=\"hot\"><div><span class=\"\(row.method.lowercased())\">\(esc(row.method))</span> \(esc(row.route))</div><div>\(esc(value(row)))</div></div>"
            }
        }
        html += "</div>"
        return html
    }

    private static func processTable(_ report: HTTPBenchmarkReport) -> String {
        guard !report.byProcess.isEmpty else { return "" }
        var html = "<h2>Processes</h2><div class=\"card\"><table><thead><tr><th>Process</th><th>Hits</th><th>CPU time</th><th>PM2 CPU</th><th>PM2 RAM</th><th>Bytes</th><th>Top API</th><th>Heavy</th></tr></thead><tbody>"
        for row in report.byProcess {
            html += "<tr><td>\(esc(row.name))</td><td>\(row.hits)</td><td>\(Formatters.ms(row.totalMs))</td><td>\(Formatters.cpu(row.cpu))</td><td>\(row.memoryMB) MB</td><td>\(report.bytesKnown ? Formatters.bytes(row.bytes) : "—")</td><td>\(esc(row.topEndpoint))</td><td>\(tag(row.bottleneck))</td></tr>"
        }
        html += "</tbody></table></div>"
        return html
    }

    private static func endpointTable(_ report: HTTPBenchmarkReport) -> String {
        let rows = report.notableEndpoints(limit: 15)
        var html = "<h2>Endpoints</h2><div class=\"card\"><table><thead><tr><th>Method</th><th>Route</th><th>Hits</th><th>p95</th><th>Avg</th><th>Max</th><th>5xx</th><th>CPU share</th><th>Bytes</th><th>RAM</th><th>Note</th></tr></thead><tbody>"
        if rows.isEmpty {
            html += "<tr><td colspan=\"11\" class=\"muted\">Need matching requests</td></tr>"
        }
        for row in rows {
            html += "<tr><td class=\"\(row.method.lowercased())\">\(esc(row.method))</td><td>\(esc(row.route))</td><td>\(row.count)</td><td>\(Formatters.ms(row.p95Ms))</td><td>\(Formatters.ms(row.avgMs))</td><td>\(Formatters.ms(row.maxMs))</td><td>\(row.errors == 0 ? "—" : "\(row.errors)")</td><td>\(Formatters.pct(row.cpuShare))</td><td>\(row.sizedCount > 0 ? Formatters.bytes(row.bytes) : "—")</td><td>\(row.attributedRamMB > 0 ? String(format: "%.0f MB", row.attributedRamMB) : "—")</td><td>\(esc(report.endpointNote(row, limit: 15)))</td></tr>"
        }
        html += "</tbody></table></div>"
        return html
    }

    private static func tag(_ kind: HTTPResourceKind) -> String {
        "<span class=\"tag \(kind.rawValue)\">\(esc(kind.title))</span>"
    }

    private static func gradeBg(_ grade: HTTPBenchmarkReport.Grade) -> String {
        switch grade {
        case .excellent: return "#064e3b"
        case .good: return "#164e63"
        case .degraded: return "#78350f"
        case .poor: return "#7f1d1d"
        case .empty: return "#27272a"
        }
    }

    private static func gradeFg(_ grade: HTTPBenchmarkReport.Grade) -> String {
        switch grade {
        case .excellent: return "#6ee7b7"
        case .good: return "#67e8f9"
        case .degraded: return "#fcd34d"
        case .poor: return "#fca5a5"
        case .empty: return "#a1a1aa"
        }
    }

    private static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func sanitize(_ s: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-"))
        let mapped = s.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" }
        let joined = String(mapped)
        let trimmed = joined.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return trimmed.isEmpty ? "server" : String(trimmed.prefix(40))
    }

    private static let displayDate: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    private static let fileDate: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd-HHmm"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()
}
