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
    private let loading = UILabel()
    private var unheard = 0                                                         // pieces of sound the page hasn't taken yet
    private var asleep: Date?

    override init() {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.preferences.inactiveSchedulingPolicy = .none                          // keeps translating while the phone is locked or another app is open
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
        loading.text = "Loading…"
        loading.alpha = 0
        UIView.animate(withDuration: 0.4, delay: 1.2) { self.loading.alpha = 1 }     // only if it takes a while
        loading.font = .systemFont(ofSize: 19)
        loading.textColor = .gray
        loading.textAlignment = .center
        loading.frame = view.bounds
        loading.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(loading)
        sound.tell = { [weak self] kind, value in self?.tell(kind, value) }
        load()
    }

    func load() {
        var url = Self.home
        #if targetEnvironment(simulator)
        if let other = ProcessInfo.processInfo.environment["TEST_HOME"], let there = URL(string: other) { url = there }
        #endif
        view.load(URLRequest(url: url, cachePolicy: .reloadRevalidatingCacheData, timeoutInterval: 8))
    }

    /// With a free Apple ID, iOS opens an app for seven days only. The permission file inside says when that ends.
    private static var end: Date? {
        guard let file = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"), let all = try? Data(contentsOf: file),
              let a = all.range(of: Data("<plist".utf8)), let b = all.range(of: Data("</plist>".utf8)), a.lowerBound < b.upperBound,
              let facts = try? PropertyListSerialization.propertyList(from: all.subdata(in: a.lowerBound..<b.upperBound), format: nil) as? [String: Any] else { return nil }
        return facts["ExpirationDate"] as? Date
    }

    /// The website can't be reached, or a hotel's sign-in page is in the way: the copy inside the app does the same.
    private func loadCopy() {
        guard let file = Bundle.main.url(forResource: "page", withExtension: "html"), let html = try? String(contentsOf: file, encoding: .utf8) else { return }
        view.loadHTMLString(html, baseURL: Self.home)
    }

    /// App → page.
    nonisolated private func tell(_ kind: String, _ value: Any) {
        guard let data = try? JSONSerialization.data(withJSONObject: [kind, value]), let json = String(data: data, encoding: .utf8) else { return }
        DispatchQueue.main.async {
            guard kind == "pcm" else { return self.view.evaluateJavaScript("window.shellEvent && shellEvent(...\(json))") }
            // iOS may put the page to sleep in the background. Three seconds of sound wait for it, older sound is of no use. After two minutes the microphone goes off.
            if self.unheard > 30 {
                if let since = self.asleep { if Date().timeIntervalSince(since) > 120 { self.asleep = nil; self.sound.close() } } else { self.asleep = Date() }
                return
            }
            self.asleep = nil
            self.unheard += 1
            self.view.evaluateJavaScript("window.shellEvent && shellEvent(...\(json))") { _, _ in self.unheard -= 1 }
        }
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
        case "interrupt":                                                           // like a phone call of two seconds
            for (after, type) in [(0.0, AVAudioSession.InterruptionType.began), (2.0, .ended)] {
                DispatchQueue.main.asyncAfter(deadline: .now() + after) { NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: nil, userInfo: [AVAudioSessionInterruptionTypeKey: type.rawValue]) }
            }
        #endif
        default: break
        }
    }

    /// Links to other sites open in Safari.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url, action.targetFrame?.isMainFrame ?? true, url.scheme?.hasPrefix("http") == true, url.host != Self.home.host else { return .allow }
        await UIApplication.shared.open(url)
        return .cancel
    }
    func webView(_ view: WKWebView, createWebViewWith config: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url { UIApplication.shared.open(url) }
        return nil
    }
    func webView(_ view: WKWebView, didFinish navigation: WKNavigation!) {
        loading.isHidden = true
        if let end = Self.end { tell("until", end.timeIntervalSince1970 * 1000) }
    }
    func webView(_ view: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let code = (error as NSError).code
        if code != NSURLErrorCancelled && code != 102 { loadCopy() }                 // 102: stopped below, or opened in Safari
    }
    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        guard response.isForMainFrame, let answer = response.response as? HTTPURLResponse, answer.statusCode >= 400 else { return .allow }
        loadCopy()
        return .cancel
    }
    func webViewWebContentProcessDidTerminate(_ view: WKWebView) { unheard = 0; sound.close(); load() }
}
