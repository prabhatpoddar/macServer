import SwiftUI
import WebKit
import Combine

struct RealTerminalView: NSViewRepresentable {
    @ObservedObject var terminalController: PTYTerminalController
    var fontSize: Double = 13.0
    var onInput: ((String) -> Void)?

    class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var parent: RealTerminalView
        weak var webView: WKWebView?

        init(_ parent: RealTerminalView) {
            self.parent = parent
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == "terminalInput", let dataString = message.body as? String {
                parent.terminalController.sendText(dataString)
                parent.onInput?(dataString)
            } else if message.name == "terminalResize", let dict = message.body as? [String: Any],
                      let cols = dict["cols"] as? Int, let rows = dict["rows"] as? Int {
                parent.terminalController.resize(cols: cols, rows: rows)
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            let js = "if (window.updateFontSize) window.updateFontSize(\(parent.fontSize));"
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
        config.userContentController = userContentController

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground") // Transparent background for glassmorphism
        context.coordinator.webView = webView

        // Wire raw PTY data callback from Swift controller directly to JS termWriteBase64
        terminalController.onRawData = { [weak webView] data in
            let base64 = data.base64EncodedString()
            DispatchQueue.main.async {
                let js = "if (window.termWriteBase64) window.termWriteBase64('\(base64)');"
                webView?.evaluateJavaScript(js, completionHandler: nil)
            }
        }

        let html = TerminalHTMLProvider.html(fontSize: fontSize)
        webView.loadHTMLString(html, baseURL: nil)

        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        context.coordinator.parent = self
        let js = "if (window.updateFontSize) window.updateFontSize(\(fontSize));"
        nsView.evaluateJavaScript(js, completionHandler: nil)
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
                    padding: 4px;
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
                    function initTerminal() {
                        if (typeof Terminal === 'undefined' || typeof FitAddon === 'undefined') {
                            setTimeout(initTerminal, 30);
                            return;
                        }

                        const term = new Terminal({
                            cursorBlink: true,
                            cursorStyle: 'block',
                            fontFamily: 'Menlo, Monaco, "SF Mono", "Courier New", monospace',
                            fontSize: \(fontSize),
                            lineHeight: 1.2,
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
                            convertEol: true
                        });

                        const fitAddon = new FitAddon.FitAddon();
                        term.loadAddon(fitAddon);
                        term.open(document.getElementById('terminal-container'));

                        function fitWindow() {
                            try {
                                fitAddon.fit();
                                if (window.webkit && window.webkit.messageHandlers.terminalResize) {
                                    window.webkit.messageHandlers.terminalResize.postMessage({ cols: term.cols, rows: term.rows });
                                }
                            } catch(e) {}
                        }

                        setTimeout(fitWindow, 50);

                        window.addEventListener('resize', fitWindow);

                        term.onData(data => {
                            if (window.webkit && window.webkit.messageHandlers.terminalInput) {
                                window.webkit.messageHandlers.terminalInput.postMessage(data);
                            }
                        });

                        window.termWriteBase64 = function(b64Data) {
                            try {
                                const raw = atob(b64Data);
                                const bytes = new Uint8Array(raw.length);
                                for (let i = 0; i < raw.length; i++) {
                                    bytes[i] = raw.charCodeAt(i);
                                }
                                term.write(bytes);
                            } catch(e) {
                                console.error('Write error', e);
                            }
                        };

                        window.updateFontSize = function(size) {
                            term.options.fontSize = size;
                            fitWindow();
                        };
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
        // Check relative project Resources path
        let fm = FileManager.default
        let currentDir = fm.currentDirectoryPath
        let possiblePaths = [
            "\(currentDir)/Resources/terminal/\(name).\(ext)",
            "\(currentDir)/Resources/\(name).\(ext)",
            Bundle.main.path(forResource: name, ofType: ext, inDirectory: "terminal") ?? "",
            Bundle.main.path(forResource: name, ofType: ext) ?? ""
        ]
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
