#if os(iOS)
import SwiftUI
import UIKit
import WebKit

/// Owns the hidden web view that runs the x86 emulator with the Alpine guest.
///
/// The web view never shows anything and loads only files from the app
/// bundle through its own URL scheme: there is no network access involved.
final class EmulatorHost: NSObject, WKScriptMessageHandler, WKURLSchemeHandler {
    static let shared = EmulatorHost()
    static let diskSize = 32 * 1024 * 1024
    private static let scheme = "nachtdiff-guest"
    private static let memoryMB = 192

    let webView: WKWebView
    var onOutput: ((Data) -> Void)?
    var onFailure: ((String) -> Void)?
    private var disk: URL?
    private var loaded: CheckedContinuation<Void, any Error>?
    private var saving = false

    private override init() {
        let configuration = WKWebViewConfiguration()
        let proxy = MessageProxy()
        configuration.userContentController.add(proxy, name: "guest")
        let schemes = SchemeProxy()
        configuration.setURLSchemeHandler(schemes, forURLScheme: Self.scheme)
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: configuration)
        webView.isUserInteractionEnabled = false
        webView.accessibilityElementsHidden = true
        super.init()
        proxy.host = self
        schemes.host = self
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleSave() }
        }
    }

    static var bundledGuest: URL? {
        Bundle.main.url(forResource: "LinuxGuest", withExtension: nil)
    }

    /// Loads the emulator page and boots the guest from `disk`.
    func start(disk: URL) async throws {
        guard Self.bundledGuest != nil else {
            throw EmulatorError("Das emulierte Linux fehlt in diesem App-Bundle.")
        }
        self.disk = disk
        try await withCheckedThrowingContinuation { continuation in
            loaded?.resume(throwing: CancellationError())
            loaded = continuation
            webView.load(URLRequest(url: URL(string: "\(Self.scheme)://app/host.html")!))
        }
        _ = try await webView.callAsyncJavaScript("window.guest.boot(memory)", arguments: ["memory": Self.memoryMB],
                                                  in: nil, contentWorld: .page)
    }

    func send(_ data: Data) {
        guard let line = String(data: data, encoding: .utf8) else { return }
        webView.callAsyncJavaScript("window.guest.send(line)", arguments: ["line": line],
                                    in: nil, in: .page, completionHandler: nil)
    }

    /// Writes the disk blocks the guest changed into the save file.
    func saveDisk() async {
        guard let disk, !saving else { return }
        saving = true
        defer { saving = false }
        guard let runs = try? await webView.callAsyncJavaScript("return window.guest ? window.guest.changes() : []",
                                                                arguments: [:], in: nil, contentWorld: .page)
                as? [[String: Any]], !runs.isEmpty,
              let handle = try? FileHandle(forWritingTo: disk) else { return }
        defer { try? handle.close() }
        for run in runs {
            guard let offset = run["offset"] as? Int, let text = run["data"] as? String,
                  let bytes = Data(base64Encoded: text), offset >= 0,
                  offset + bytes.count <= Self.diskSize else { continue }
            try? handle.seek(toOffset: UInt64(offset))
            try? handle.write(contentsOf: bytes)
        }
        try? handle.synchronize()
    }

    func scheduleSave() {
        Task { await saveDisk() }
    }

    func shutdown() async {
        await saveDisk()
        disk = nil
        onOutput = nil
        onFailure = nil
        loaded?.resume(throwing: CancellationError())
        loaded = nil
        webView.loadHTMLString("", baseURL: nil)
    }

    // MARK: Messages from the page

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        switch type {
        case "loaded":
            loaded?.resume()
            loaded = nil
        case "output":
            if let text = body["data"] as? String, let bytes = Data(base64Encoded: text) { onOutput?(bytes) }
        case "error":
            onFailure?(body["message"] as? String ?? "Unbekannter Emulatorfehler")
        default:
            break
        }
    }

    // MARK: Bundle files for the page

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        guard let url = task.request.url, let folder = Self.bundledGuest else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        let name = url.lastPathComponent
        let types = ["html": "text/html", "js": "text/javascript", "mjs": "text/javascript",
                     "wasm": "application/wasm"]
        let allowed = ["host.html", "host.js", "libv86.mjs", "v86.wasm", "seabios.bin", "bzImage", "initramfs.cpio.gz"]
        let file: URL
        if name == "disk.raw", let disk {
            file = disk
        } else if allowed.contains(name) {
            file = folder.appendingPathComponent(name)
        } else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe),
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [
                "Content-Type": types[url.pathExtension] ?? "application/octet-stream",
                "Content-Length": String(data.count),
                "Cache-Control": "no-store",
              ]) else {
            task.didFailWithError(URLError(.cannotOpenFile))
            return
        }
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}
}

/// WebKit keeps its handlers alive; these proxies avoid a retain cycle with the host.
private final class MessageProxy: NSObject, WKScriptMessageHandler {
    weak var host: EmulatorHost?

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        host?.userContentController(controller, didReceive: message)
    }
}

private final class SchemeProxy: NSObject, WKURLSchemeHandler {
    weak var host: EmulatorHost?

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        if let host {
            host.webView(webView, start: task)
        } else {
            task.didFailWithError(URLError(.cancelled))
        }
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}
}

struct EmulatorError: LocalizedError {
    let errorDescription: String?

    init(_ message: String) { errorDescription = message }
}

/// Keeps the emulator's web view in the window, where WebKit lets its scripts run.
struct EmulatorAnchor: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView { EmulatorHost.shared.webView }

    func updateUIView(_ view: WKWebView, context: Context) {}
}
#endif
