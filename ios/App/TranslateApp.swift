// Translate: the web app inside a small shell that records and plays instead of Safari.
// Safari always moves microphone and sound together. Here the iPhone's own microphone listens while the English voice plays in the AirPods.
import AVFoundation
import SwiftUI
import WebKit

@main
struct TranslateApp: App {
    var body: some Scene {
        WindowGroup { Page().ignoresSafeArea().background(Color.black).preferredColorScheme(.dark) }
    }
}

struct Page: UIViewRepresentable {
    func makeCoordinator() -> Bridge { Bridge() }
    func makeUIView(context: Context) -> WKWebView { context.coordinator.view }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

/// Shows the page and passes messages between it and the sound.
final class Bridge: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
    static let home = URL(string: "https://kevdogg0513.github.io/translate-test/")!
    let view: WKWebView
    private let sound = Sound()

    override init() {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        #if targetEnvironment(simulator)
        // Only for the automatic test in the simulator, which has no microphone.
        if let path = ProcessInfo.processInfo.environment["TEST_JS"], let js = try? String(contentsOfFile: path, encoding: .utf8) {
            config.userContentController.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        #endif
        view = WKWebView(frame: .zero, configuration: config)
        super.init()
        view.configuration.userContentController.add(self, name: "sound")
        view.navigationDelegate = self
        view.uiDelegate = self
        view.isOpaque = false
        view.backgroundColor = .black
        view.scrollView.backgroundColor = .black
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.scrollView.bounces = false
        view.isInspectable = true
        sound.tell = { [weak self] kind, value in self?.tell(kind, value) }
        load()
    }

    func load() { view.load(URLRequest(url: Self.home, cachePolicy: .reloadRevalidatingCacheData, timeoutInterval: 20)) }

    /// App → page.
    private func tell(_ kind: String, _ value: Any) {
        guard let data = try? JSONSerialization.data(withJSONObject: [kind, value]), let json = String(data: data, encoding: .utf8) else { return }
        DispatchQueue.main.async { self.view.evaluateJavaScript("window.shellEvent && shellEvent(...\(json))") }
    }

    /// Page → app. Only the app's own page may use the microphone.
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, message.frameInfo.securityOrigin.host == Self.home.host,
              let m = message.body as? [String: Any], let what = m["do"] as? String else { return }
        switch what {
        case "open": sound.open(way: m["way"] as? String ?? "pods")
        case "play": if let s = m["pcm"] as? String, let d = Data(base64Encoded: s) { sound.play(d) }
        case "clear": sound.clear()
        case "close": sound.close()
        #if targetEnvironment(simulator)
        case "print": print("PAGE", m["text"] ?? "")
        #endif
        default: break
        }
    }

    func webView(_ view: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, action.targetFrame?.isMainFrame ?? true, let scheme = url.scheme, scheme.hasPrefix("http"), url.host != Self.home.host else { return decisionHandler(.allow) }
        UIApplication.shared.open(url)
        decisionHandler(.cancel)
    }
    func webView(_ view: WKWebView, createWebViewWith config: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url { UIApplication.shared.open(url) }
        return nil
    }
    func webView(_ view: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code == NSURLErrorCancelled { return }
        let page = """
        <meta name=viewport content="width=device-width"><body style="background:#000;color:#cbd3dc;font:19px -apple-system;padding:40vh 24px 0">
        No internet connection.<br><br><a style="color:#4cc2ff" href="\(Self.home.absoluteString)">Try again</a>
        """
        view.loadHTMLString(page, baseURL: nil)
    }
    func webViewWebContentProcessDidTerminate(_ view: WKWebView) { sound.close(); load() }
}
