// Login UI (WebView/SwiftUI/Combine) is Apple-only; Android uses SpotifyAuthService.headless().
#if canImport(WebKit)
import SpotifySDKCore
import SwiftUI
import WebKit

#if os(macOS)
public typealias PlatformViewRepresentable = NSViewRepresentable
#else
public typealias PlatformViewRepresentable = UIViewRepresentable
#endif

/// A WebView-based view that intercepts Spotify authentication tokens.
/// Ported from Daagify's working SpotifyWebView.swift logic.
public struct SpotifyTokenExtractorView: PlatformViewRepresentable {
    let mode: SpotifyAuthMode
    let onTokensExtracted: @MainActor (SpotifySessionTokens) -> Void

    public init(
        mode: SpotifyAuthMode,
        onTokensExtracted: @escaping @MainActor (SpotifySessionTokens) -> Void
    ) {
        self.mode = mode
        self.onTokensExtracted = onTokensExtracted
    }

    private var startURL: URL {
        switch mode {
        case .authenticated:
            URL(string: "https://accounts.spotify.com/en/login?continue=https://open.spotify.com/")!
        case .anonymous:
            URL(string: "https://open.spotify.com/")!
        }
    }

    // MARK: - Platform Bridge

    #if os(macOS)
    public func makeNSView(context: Context) -> WKWebView {
        context.coordinator.makeWebView(with: startURL)
    }

    public func updateNSView(_: WKWebView, context _: Context) {}
    #else
    public func makeUIView(context: Context) -> WKWebView {
        context.coordinator.makeWebView(with: startURL)
    }

    public func updateUIView(_: WKWebView, context _: Context) {}
    #endif

    public func makeCoordinator() -> Coordinator {
        Coordinator(mode: mode, onTokensExtracted: onTokensExtracted)
    }

    // MARK: - Coordinator

    @MainActor
    public final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        let mode: SpotifyAuthMode
        let onTokensExtracted: (SpotifySessionTokens) -> Void

        private var extractedAccessToken: String?
        private var extractedAccessTokenExpiry: Date?
        private var extractedClientToken: String?
        private var extractedClientID: String?
        private var extractedWebPlayerCookie: String?
        private var extractedSpDc: String?
        private var extractedSpKey: String?

        private var hasUpgradedToken = false
        private var lastDeliveredSignature: String?

        init(mode: SpotifyAuthMode, onTokensExtracted: @escaping (SpotifySessionTokens) -> Void) {
            self.mode = mode
            self.onTokensExtracted = onTokensExtracted
        }

        func makeWebView(with url: URL) -> WKWebView {
            let config = WKWebViewConfiguration()
            let contentController = WKUserContentController()

            // Inject the interceptor script
            let script = WKUserScript(
                source: spotifyTokenInterceptorJS,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: false
            )
            contentController.addUserScript(script)
            contentController.add(self, name: "spotifyTokenHandler")

            // Add resource blocking to speed up extraction
            // WKContentRuleListStore.default().compileContentRuleList(
            //     forIdentifier: "SpotifyFaster",
            //     encodedContentRuleList: spotifyContentBlockRules
            // ) { list, error in
            //     if let list = list {
            //         config.userContentController.add(list)
            //     }
            // }

            config.userContentController = contentController
            // "Continue with Google" opens a popup that talks back to the page through window.opener.
            config.preferences.javaScriptCanOpenWindowsAutomatically = true

            let webView = WKWebView(frame: .zero, configuration: config)
            webView.navigationDelegate = self
            webView.uiDelegate = self
            // Google refuses sign-in from a browser that does not identify as Safari; a bare WKWebView does not.
            webView.customUserAgent = Self.safariUserAgent
            webView.load(URLRequest(url: url))
            return webView
        }

        #if os(macOS)
        private static let safariUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
        #else
        private static let safariUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
        #endif

        // MARK: - WKUIDelegate

        /// Provider popups (Google, Facebook, Apple) are real child web views: they must share the
        /// opener's configuration, and the page closes them itself once it has the answer.
        public func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for _: WKNavigationAction,
            windowFeatures _: WKWindowFeatures
        ) -> WKWebView? {
            let popup = WKWebView(frame: webView.bounds, configuration: configuration)
            popup.navigationDelegate = self
            popup.uiDelegate = self
            popup.customUserAgent = Self.safariUserAgent
            #if os(macOS)
            popup.autoresizingMask = [.width, .height]
            #else
            popup.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            #endif
            webView.addSubview(popup)
            return popup
        }

        public func webViewDidClose(_ webView: WKWebView) {
            webView.removeFromSuperview()
        }

        // MARK: - WKNavigationDelegate

        public func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
            if let scheme = navigationAction.request.url?.scheme?.lowercased(),
               scheme != "http", scheme != "https", scheme != "about"
            {
                SpotifyLog.debug(" [SpotifyOAuth] Blocked non-HTTP scheme navigation: \(scheme)")
                decisionHandler(.cancel)
                return
            }

            // Trap Universal Links inside the WKWebView by cancelling user-initiated
            // navigations and reloading them programmatically.
            if navigationAction.navigationType == .linkActivated {
                decisionHandler(.cancel)
                webView.load(navigationAction.request)
                return
            }

            decisionHandler(.allow)
        }

        public func webView(_ webView: WKWebView, didFinish _: WKNavigation!) {
            captureCookies(from: webView)
        }

        // MARK: - WKScriptMessageHandler

        public func userContentController(_: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "spotifyTokenHandler",
                  let body = message.body as? [String: Any],
                  let type = body["type"] as? String,
                  let payload = body["payload"] as? [String: Any]
            else {
                return
            }

            switch type {
            case "ACCESS_TOKEN":
                if let token = payload["accessToken"] as? String ?? payload["access_token"] as? String {
                    // Update current state
                    extractedAccessToken = token

                    if let expirySeconds = payload["expiresIn"] as? Double {
                        extractedAccessTokenExpiry = Date().addingTimeInterval(expirySeconds)
                    } else if let expiryMs = payload["accessTokenExpirationTimestampMs"] as? Double {
                        extractedAccessTokenExpiry = Date(timeIntervalSince1970: expiryMs / 1000)
                    }

                    if let clientID = payload["clientId"] as? String ?? payload["client_id"] as? String {
                        extractedClientID = clientID
                    }

                    // If we got this via the upgraded fetch, mark it
                    if payload["isUpgraded"] as? Bool == true {
                        hasUpgradedToken = true
                    }

                    deliverCurrentTokens()
                }

            case "CLIENT_TOKEN":
                if let grantedToken = payload["granted_token"] as? [String: Any],
                   let token = grantedToken["token"] as? String
                {
                    extractedClientToken = token

                    // Immediately trigger access token upgrade via TOTP (Crucial for Pathfinder)
                    Task {
                        let totpSource = SpotifyLiveTOTPSource()
                        if let totp = try? await totpSource.currentCode(at: Date()) {
                            await MainActor.run {
                                let js = """
                                fetch("https://open.spotify.com/api/token?reason=transport&productType=web-player&totp=\(totp.value)&totpVer=\(totp.version)")
                                    .then(r => r.json())
                                    .then(data => {
                                        if (data.accessToken) {
                                            data.isUpgraded = true;
                                            window.webkit.messageHandlers.spotifyTokenHandler.postMessage({ type: 'ACCESS_TOKEN', payload: data });
                                        }
                                    }).catch(console.error);
                                """
                                message.webView?.evaluateJavaScript(js)
                            }
                        }
                    }
                    deliverCurrentTokens()
                }

            case "DEBUG":
                if let msg = payload["msg"] as? String {
                    SpotifyLog.debug(" [SpotifyOAuth JS]: \(msg)")
                }

            default:
                break
            }
        }

        private func captureCookies(from webView: WKWebView) {
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
                guard let self else { return }
                Task { @MainActor in
                    func value(_ name: String) -> String? {
                        cookies.first(where: { $0.name == name })?.value
                    }
                    if let v = value("sp_t") { self.extractedWebPlayerCookie = v }
                    if let v = value("sp_dc") { self.extractedSpDc = v }     // durable credential
                    if let v = value("sp_key") { self.extractedSpKey = v }
                    self.deliverCurrentTokens()
                }
            }
        }

        private func deliverCurrentTokens() {
            guard let accessToken = extractedAccessToken else { return }

            // For authenticated mode, hold delivery until the durable sp_dc cookie is captured —
            // that is what makes the session refreshable across relaunches, and gating on it
            // collapses the previous flurry of partial completions into a single one.
            if mode == .authenticated, (extractedSpDc ?? "").isEmpty { return }

            // Debounce: only deliver when something meaningful changed.
            let signature = "\(accessToken)|\(extractedSpDc ?? "")|\(extractedClientToken ?? "")"
            guard signature != lastDeliveredSignature else { return }
            lastDeliveredSignature = signature

            let tokens = SpotifySessionTokens(
                accessToken: SpotifyAccessToken(
                    value: accessToken,
                    expiresAt: extractedAccessTokenExpiry ?? Date().addingTimeInterval(3600)
                ),
                clientToken: extractedClientToken.map { SpotifyClientToken(value: $0) },
                clientID: extractedClientID,
                spotifyWebPlayerCookie: extractedWebPlayerCookie,
                spDcCookie: extractedSpDc,
                spKeyCookie: extractedSpKey,
                isAnonymous: mode == .anonymous
            )

            SpotifyLog.debug(" [SpotifyOAuth] Delivering tokens. access=\(accessToken.prefix(8))… sp_dc=\(extractedSpDc != nil) client=\(extractedClientToken != nil) upgraded=\(hasUpgradedToken)")
            onTokensExtracted(tokens)
        }
    }
}
#endif
