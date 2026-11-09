import SwiftUI
import WebKit
import Combine

struct RealTerminalView: NSViewRepresentable {
    var terminalController: PTYTerminalController
    var fontSize: Double = 13.0
    var onCommandSubmitted: ((String) -> Void)?

    class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var parent: RealTerminalView
        weak var webView: WKWebView?
        var isReady = false
        var lastFontSize: Double = 13.0
        var pendingData: [Data] = []
        private var isFlushQueued = false
        private var commandAccumulator = ""

        init(_ parent: RealTerminalView) {
            self.parent = parent
            self.lastFontSize = parent.fontSize
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            switch message.name {
            case "terminalInput":
                if let dataString = message.body as? String {
                    parent.terminalController.sendText(dataString)
                    trackCommands(from: dataString)
                }
            case "terminalResize":
                if let dict = message.body as? [String: Any],
                   let cols = dict["cols"] as? Int, let rows = dict["rows"] as? Int {
                    parent.terminalController.resize(cols: cols, rows: rows)
                }
            case "terminalReady":
                isReady = true
                if let dict = message.body as? [String: Any],
                   let cols = dict["cols"] as? Int, let rows = dict["rows"] as? Int {
                    parent.terminalController.resize(cols: cols, rows: rows)
                }
                flushPendingData()
            case "terminalCopy":
                if let text = message.body as? String, !text.isEmpty {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }
            default:
                break
            }
        }

        private func trackCommands(from input: String) {
            for char in input {
                if char == "\r" || char == "\n" {
                    let cmd = commandAccumulator.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !cmd.isEmpty {
                        parent.onCommandSubmitted?(cmd)
                    }
                    commandAccumulator = ""
                } else if char == "\u{7f}" || char == "\u{08}" { // Backspace
                    if !commandAccumulator.isEmpty {
                        commandAccumulator.removeLast()
                    }
                } else if char == "\u{03}" || char == "\u{15}" { // Ctrl+C, Ctrl+U
                    commandAccumulator = ""
                } else if !char.isNewline && (char.isASCII || !char.isWhitespace) {
                    commandAccumulator.append(char)
                }
            }
        }

        func writeData(_ data: Data) {
            guard isReady, let _ = webView else {
                pendingData.append(data)
                return
            }
            pendingData.append(data)
            if !isFlushQueued {
                isFlushQueued = true
                DispatchQueue.main.async { [weak self] in
                    self?.flushPendingData()
                }
            }
        }

        func flushPendingData() {
            isFlushQueued = false
            guard isReady, let webView = webView, !pendingData.isEmpty else { return }
            var combined = Data()
            for chunk in pendingData {
                combined.append(chunk)
            }
            pendingData.removeAll(keepingCapacity: true)

            guard !combined.isEmpty else { return }
            let base64 = combined.base64EncodedString()
            let js = "if (window.termWriteBase64) window.termWriteBase64('\(base64)');"
            webView.evaluateJavaScript(js, completionHandler: nil)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            lastFontSize = parent.fontSize
            let js = """
            if (window.updateFontSize) window.updateFontSize(\(parent.fontSize));
            if (window.fitTerminal) window.fitTerminal();
            """
            webView.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let userContentController = WKUserContentController()

        userContentController.add(context.coordinator, name: "terminalInput")
        userContentController.add(context.coordinator, name: "terminalResize")
        userContentController.add(context.coordinator, name: "terminalReady")
        userContentController.add(context.coordinator, name: "terminalCopy")
        config.userContentController = userContentController

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground") // Transparent background
        context.coordinator.webView = webView

        // Wire raw PTY data callback from Swift controller to coordinator
        terminalController.onRawData = { [weak coordinator = context.coordinator] data in
            coordinator?.writeData(data)
        }

        let html = TerminalHTMLProvider.html(fontSize: fontSize)
        webView.loadHTMLString(html, baseURL: nil)

        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.webView = nsView

        terminalController.onRawData = { [weak coordinator = context.coordinator] data in
            coordinator?.writeData(data)
        }

        if context.coordinator.lastFontSize != fontSize {
            context.coordinator.lastFontSize = fontSize
            let js = "if (window.updateFontSize) window.updateFontSize(\(fontSize));"
            nsView.evaluateJavaScript(js, completionHandler: nil)
        }
    }
}

// MARK: - Local & Fallback xterm.js HTML Provider

struct TerminalHTMLProvider {
    static func html(fontSize: Double) -> String {
        let cssContent = loadResourceFile(name: "xterm", ext: "css") ?? defaultCSS
        let xtermJS = loadResourceFile(name: "xterm", ext: "js") ?? ""
        let fitAddonJS = loadResourceFile(name: "xterm-addon-fit", ext: "js") ?? ""

        let scriptIncludes: String
        if !xtermJS.isEmpty && !fitAddonJS.isEmpty {
            scriptIncludes = """
            <script>\(xtermJS)</script>
            <script>\(fitAddonJS)</script>
            """
        } else {
            scriptIncludes = """
            <link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/xterm@5.3.0/css/xterm.css" />
            <script src="https://cdn.jsdelivr.net/npm/xterm@5.3.0/lib/xterm.js"></script>
            <script src="https://cdn.jsdelivr.net/npm/xterm-addon-fit@0.8.0/lib/xterm-addon-fit.js"></script>
            """
        }

        return """
        <!DOCTYPE html>
        <html>
        <head>
            <meta charset="utf-8">
            <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
            <style>
                html, body {
                    margin: 0;
                    padding: 0;
                    width: 100%;
                    height: 100%;
                    background-color: #0a0a0c;
                    overflow: hidden;
                    font-family: Menlo, Monaco, "SF Mono", monospace;
                }
                #terminal-container {
                    width: 100%;
                    height: 100%;
                    margin: 0;
                    padding: 0;
                    box-sizing: border-box;
                    overflow: hidden;
                }
                .xterm {
                    padding: 4px 8px;
                    box-sizing: border-box;
                }
                \(cssContent)
            </style>
            \(scriptIncludes)
        </head>
        <body>
            <div id="terminal-container"></div>
            <script>
                (function() {
                    let term = null;
                    let fitAddon = null;
                    let lastCols = 0;
                    let lastRows = 0;
                    const queue = [];

                    window.termWriteBase64 = function(b64Data) {
                        if (!term) {
                            queue.push(b64Data);
                            return;
                        }
                        try {
                            const raw = atob(b64Data);
                            const bytes = new Uint8Array(raw.length);
                            for (let i = 0; i < raw.length; i++) {
                                bytes[i] = raw.charCodeAt(i);
                            }
                            term.write(bytes);
                        } catch(e) {
                            console.error('termWrite error:', e);
                        }
                    };

                    function fitTerminal() {
                        if (!term || !fitAddon) return;
                        try {
                            fitAddon.fit();
                            const cols = term.cols;
                            const rows = term.rows;
                            if (cols && rows && (cols !== lastCols || rows !== lastRows)) {
                                lastCols = cols;
                                lastRows = rows;
                                if (window.webkit && window.webkit.messageHandlers.terminalResize) {
                                    window.webkit.messageHandlers.terminalResize.postMessage({ cols: cols, rows: rows });
                                }
                            }
                        } catch(e) {
                            console.warn('fitTerminal failed:', e);
                        }
                    }
                    window.fitTerminal = fitTerminal;

                    window.updateFontSize = function(size) {
                        if (!term) return;
                        term.options.fontSize = size;
                        fitTerminal();
                    };

                    function initTerminal() {
                        if (typeof Terminal === 'undefined' || typeof FitAddon === 'undefined') {
                            setTimeout(initTerminal, 30);
                            return;
                        }

                        term = new Terminal({
                            cursorBlink: true,
                            cursorStyle: 'block',
                            fontFamily: 'Menlo, Monaco, "SF Mono", "Courier New", monospace',
                            fontSize: \(fontSize),
                            lineHeight: 1.22,
                            letterSpacing: 0,
                            theme: {
                                background: '#0a0a0c',
                                foreground: '#e4e4e7',
                                cursor: '#00e5ff',
                                selectionBackground: 'rgba(0, 229, 255, 0.3)',
                                black: '#18181b',
                                red: '#ef4444',
                                green: '#10b981',
                                yellow: '#f59e0b',
                                blue: '#3b82f6',
                                magenta: '#a855f7',
                                cyan: '#06b6d4',
                                white: '#f4f4f5',
                                brightBlack: '#71717a',
                                brightRed: '#f87171',
                                brightGreen: '#34d399',
                                brightYellow: '#fbbf24',
                                brightBlue: '#60a5fa',
                                brightMagenta: '#c084fc',
                                brightCyan: '#22d3ee',
                                brightWhite: '#ffffff'
                            },
                            allowProposedApi: true,
                            scrollback: 10000,
                            convertEol: false
                        });

                        fitAddon = new FitAddon.FitAddon();
                        term.loadAddon(fitAddon);
                        const container = document.getElementById('terminal-container');
                        term.open(container);

                        // Attach ResizeObserver to container to react immediately to layout changes
                        if (window.ResizeObserver) {
                            const ro = new ResizeObserver(() => {
                                requestAnimationFrame(fitTerminal);
                            });
                            ro.observe(container);
                        }

                        window.addEventListener('resize', () => {
                            requestAnimationFrame(fitTerminal);
                        });

                        // Copy selected text automatically or on selection
                        term.onSelectionChange(() => {
                            if (term.hasSelection()) {
                                const selected = term.getSelection();
                                if (selected && window.webkit && window.webkit.messageHandlers.terminalCopy) {
                                    window.webkit.messageHandlers.terminalCopy.postMessage(selected);
                                }
                            }
                        });

                        // Paste listener
                        window.addEventListener('paste', e => {
                            e.preventDefault();
                            const text = (e.clipboardData || window.clipboardData).getData('text');
                            if (text && window.webkit && window.webkit.messageHandlers.terminalInput) {
                                window.webkit.messageHandlers.terminalInput.postMessage(text);
                            }
                        });

                        // Keystroke forwarding
                        term.onData(data => {
                            if (window.webkit && window.webkit.messageHandlers.terminalInput) {
                                window.webkit.messageHandlers.terminalInput.postMessage(data);
                            }
                        });

                        // Accurate font metric handling
                        if (document.fonts) {
                            document.fonts.ready.then(() => {
                                fitTerminal();
                            });
                        }

                        // Staggered initialization fits
                        fitTerminal();
                        setTimeout(fitTerminal, 40);
                        setTimeout(fitTerminal, 120);
                        setTimeout(fitTerminal, 250);
                        setTimeout(fitTerminal, 500);

                        // Signal to Swift that terminal is ready
                        if (window.webkit && window.webkit.messageHandlers.terminalReady) {
                            window.webkit.messageHandlers.terminalReady.postMessage({ cols: term.cols, rows: term.rows });
                        }

                        // Flush buffered data
                        while (queue.length > 0) {
                            const b64 = queue.shift();
                            window.termWriteBase64(b64);
                        }
                    }

                    if (document.readyState === 'complete' || document.readyState === 'interactive') {
                        initTerminal();
                    } else {
                        document.addEventListener('DOMContentLoaded', initTerminal);
                    }
                })();
            </script>
        </body>
        </html>
        """
    }

    private static func loadResourceFile(name: String, ext: String) -> String? {
        let fm = FileManager.default
        let currentDir = fm.currentDirectoryPath
        var possiblePaths: [String] = [
            "\(currentDir)/Resources/terminal/\(name).\(ext)",
            "\(currentDir)/Resources/\(name).\(ext)"
        ]

        if let resURL = Bundle.main.resourceURL {
            possiblePaths.append(resURL.appendingPathComponent("terminal/\(name).\(ext)").path)
            possiblePaths.append(resURL.appendingPathComponent("\(name).\(ext)").path)
        }
        if let path = Bundle.main.path(forResource: name, ofType: ext, inDirectory: "terminal") {
            possiblePaths.append(path)
        }
        if let path = Bundle.main.path(forResource: name, ofType: ext) {
            possiblePaths.append(path)
        }

        for path in possiblePaths where !path.isEmpty {
            if let content = try? String(contentsOfFile: path, encoding: .utf8), !content.isEmpty {
                return content
            }
        }
        return nil
    }

    private static let defaultCSS = """
    .xterm { font-feature-settings: "liga" 0; position: relative; user-select: text; -webkit-user-select: text; }
    .xterm .xterm-viewport { background-color: #0a0a0c !important; overflow-y: auto; cursor: default; position: absolute; right: 0; left: 0; top: 0; bottom: 0; }
    .xterm .xterm-screen { position: relative; }
    .xterm .xterm-screen canvas { position: absolute; left: 0; top: 0; }
    .xterm .xterm-scroll-area { visibility: hidden; }
    """
}
