import AppKit
import WebKit
import UniformTypeIdentifiers

final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

final class LocalImageHandler: NSObject, WKURLSchemeHandler {
    weak var document: MarkdownDocument?
    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url, let directory = document?.fileURL?.deletingLastPathComponent().resolvingSymlinksInPath() else {
            task.didFailWithError(URLError(.fileDoesNotExist)); return
        }
        let path = url.path.removingPercentEncoding ?? url.path
        let file = directory.appendingPathComponent(path).standardizedFileURL.resolvingSymlinksInPath()
        let allowed = ["png", "jpg", "jpeg", "gif", "webp", "svg", "avif", "bmp", "tif", "tiff", "heic"]
        guard file.path.hasPrefix(directory.path + "/"), allowed.contains(file.pathExtension.lowercased()),
              let data = try? Data(contentsOf: file) else {
            task.didFailWithError(URLError(.noPermissionsToReadFile)); return
        }
        let mime = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        task.didReceive(URLResponse(url: url, mimeType: mime, expectedContentLength: data.count, textEncodingName: nil))
        task.didReceive(data)
        task.didFinish()
    }
    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}

final class PreviewController: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    let webView: WKWebView
    private let imageHandler = LocalImageHandler()
    private(set) var isReady = false
    private var latestText = ""
    private var latestOptions: [String: Any] = [:]
    var onOutline: (([[String: Any]]) -> Void)?
    var onRendered: ((Int, Int) -> Void)?
    var onScroll: ((Double) -> Void)?
    var onReady: (() -> Void)?
    var onLayoutReady: (() -> Void)?
    weak var document: MarkdownDocument? { didSet { imageHandler.document = document } }

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.setURLSchemeHandler(imageHandler, forURLScheme: "moye-asset")
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        for name in ["ready", "rendered", "outline", "scroll", "link", "layoutReady"] {
            configuration.userContentController.add(WeakScriptHandler(self), name: name)
        }
        webView.navigationDelegate = self
        webView.underPageBackgroundColor = Palette.paper
        webView.setAccessibilityLabel("Markdown 预览")
    }

    func load() {
        guard let url = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "Preview") else { return }
        webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
    }

    func render(_ text: String, theme: String, typography: PreviewTypography) {
        latestText = text
        latestOptions = ["theme": theme, "chineseFamily": typography.chineseFamily, "englishFamily": typography.englishFamily,
                         "chineseSize": typography.chineseSize, "englishSize": typography.englishSize]
        renderLatest()
    }

    private func renderLatest() {
        guard isReady else { return }
        webView.callAsyncJavaScript("return window.moye.render(source, options)", arguments: ["source": latestText, "options": latestOptions], in: nil, in: .page) { _ in }
    }

    func scroll(to fraction: Double) {
        guard isReady else { return }
        webView.callAsyncJavaScript("window.moye.scrollToFraction(fraction)", arguments: ["fraction": fraction], in: nil, in: .page) { _ in }
    }

    func jump(to heading: String) {
        webView.callAsyncJavaScript("window.moye.scrollToHeading(id)", arguments: ["id": heading], in: nil, in: .page) { _ in }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        switch message.name {
        case "ready":
            isReady = true
            renderLatest()
            onReady?()
        case "outline": onOutline?(message.body as? [[String: Any]] ?? [])
        case "rendered":
            let result = message.body as? [String: Int] ?? [:]
            onRendered?(result["formulas"] ?? 0, result["errors"] ?? 0)
        case "scroll": onScroll?(message.body as? Double ?? 0)
        case "link": if let link = message.body as? String { openLink(link) }
        case "layoutReady": onLayoutReady?()
        default: break
        }
    }

    private func openLink(_ value: String) {
        if let url = URL(string: value), ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") {
            NSWorkspace.shared.open(url)
        } else if let base = document?.fileURL?.deletingLastPathComponent(),
                  let url = URL(string: value, relativeTo: base)?.absoluteURL,
                  url.isFileURL, ["md", "markdown", "mdown", "txt"].contains(url.pathExtension.lowercased()) {
            NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
                if let error { NSApp.presentError(error) }
            }
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let isPreview = navigationAction.request.url?.lastPathComponent == "index.html" && navigationAction.request.url?.isFileURL == true
        decisionHandler(isPreview && navigationAction.navigationType == .other ? .allow : .cancel)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { isReady = false; load() }
}
