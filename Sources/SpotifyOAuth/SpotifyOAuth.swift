// Login UI (WebView/SwiftUI/Combine) is Apple-only; Android uses SpotifyAuthService.headless().
#if canImport(WebKit)
import Combine
import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif
import SpotifySDKCore

// MARK: - Auth Mode

/// Determines the authentication flow used by SpotifyOAuth.
public enum SpotifyAuthMode: String, Sendable, Hashable {
    /// Authenticated flow — user logs into Spotify, gets access to user data + public data.
    case authenticated
    /// Anonymous flow — no login required, only public data accessible.
    case anonymous
}

// MARK: - Session State

/// Observable state for the SpotifyOAuth session.
public enum SpotifySessionState: Sendable, Equatable {
    case idle
    case extractingTokens
    case authenticated(SpotifySessionTokens)
    case refreshing
    case failed(String)
}

// MARK: - SpotifyOAuth Session Manager

/// Main entry point for Spotify authentication via WebView token extraction.
/// Manages token lifecycle including extraction, caching, and silent refresh.
@MainActor
@Observable
public final class SpotifyOAuthSession {
    public nonisolated let mode: SpotifyAuthMode

    public private(set) var state: SpotifySessionState = .idle
    public private(set) var tokens: SpotifySessionTokens?

    /// Whether the session has valid, non-expired tokens.
    public var isAuthenticated: Bool {
        guard let tokens else { return false }
        return !tokens.isExpired
    }

    /// Whether the token extractor view needs to be shown.
    public var needsWebView: Bool {
        switch state {
        case .idle, .failed:
            true
        case .extractingTokens:
            true
        case .authenticated, .refreshing:
            false
        }
    }

    private let tokenStore: any SpotifyTokenStore
    private var refreshTask: Task<Void, Never>?
    private let refreshMargin: TimeInterval = 300 // 5 minutes — proactive scheduling
    private let staleMargin: TimeInterval = 60    // serve-cache-vs-refresh decision

    /// Headless (no WebView) refresher — the primary refresh path. Reads sp_dc from the token store.
    @ObservationIgnored
    private let headless: SpotifyHeadlessTokenProvider

    @ObservationIgnored
    private var cancellables = Set<AnyCancellable>()

    public init(
        mode: SpotifyAuthMode,
        tokenStore: any SpotifyTokenStore = InMemorySpotifyTokenStore()
    ) {
        self.mode = mode
        self.tokenStore = tokenStore
        self.headless = SpotifyHeadlessTokenProvider(
            mode: mode == .authenticated ? .privateWebPlayer : .publicWebPlayer,
            tokenStore: tokenStore,
            totp: SpotifyLiveTOTPSource(),
            serverTime: SpotifyServerTimeClient()
        )

        setupLifecycleObservation()
    }

    private func isStale(_ tokens: SpotifySessionTokens) -> Bool {
        Date() >= tokens.accessToken.expiresAt.addingTimeInterval(-staleMargin)
            || (tokens.clientToken?.isExpired ?? false)
    }

    deinit {
        // Task cancellation in deinit is limited by MainActor isolation in Swift 6.
        // We ensure tasks are properly cancelled during sign-out or session reset.
        // ARC automatically cancels AnyCancellables when they are deallocated.
    }

    private func setupLifecycleObservation() {
        let name: Notification.Name?
        #if canImport(UIKit)
        name = UIApplication.willEnterForegroundNotification
        #elseif canImport(AppKit)
        name = NSApplication.willBecomeActiveNotification
        #else
        name = nil
        #endif

        if let name {
            NotificationCenter.default.publisher(for: name)
                .sink { [weak self] _ in
                    Task { @MainActor [weak self] in
                        self?.checkTokenExpiryOnForeground()
                    }
                }
                .store(in: &cancellables)
        }
    }

    private func checkTokenExpiryOnForeground() {
        guard let tokens else { return }
        let expiresAt = tokens.accessToken.expiresAt
        let refreshAt = expiresAt.addingTimeInterval(-refreshMargin)

        // If we have passed the refresh threshold while in the background, refresh immediately.
        if Date() >= refreshAt {
            Task { @MainActor [weak self] in _ = try? await self?.validTokens() }
        } else {
            // Re-schedule the refresh task just in case it got suspended or cancelled.
            scheduleRefresh(for: tokens)
        }
    }

    // MARK: - Public API

    /// Call this when the extractor view should begin extracting.
    public func beginExtraction() {
        state = .extractingTokens
    }

    /// Called by the token extractor view when tokens are captured.
    public func handleExtractedTokens(_ tokens: SpotifySessionTokens) {
        self.tokens = tokens
        state = .authenticated(tokens)
        Task {
            try? await tokenStore.saveTokens(tokens)
        }
        scheduleRefresh(for: tokens)
    }

    /// Attempt to restore tokens from cache on app launch.
    /// Does NOT bail on an expired token — as long as we have *something* cached we go
    /// authenticated and let the headless refresher revalidate (the prior behavior of silently
    /// returning to `.idle` on expiry is what caused "logged out on every launch").
    public func restoreFromCache() async {
        guard let cached = try? await tokenStore.loadTokens() else {
            return  // genuinely nothing stored → stay idle
        }
        tokens = cached
        state = .authenticated(cached)
        scheduleRefresh(for: cached)
        if isStale(cached) {
            // Refresh now (headless) so the very first request runs on a fresh token.
            Task { @MainActor [weak self] in _ = try? await self?.validTokens() }
        }
    }

    /// Force a token refresh (shows the webview briefly for silent refresh).
    public func refresh() {
        if case .refreshing = state { return }
        state = .refreshing
    }

    /// Clear all tokens and reset session.
    public func signOut() async {
        refreshTask?.cancel()
        tokens = nil
        state = .idle
        try? await tokenStore.clearTokens()
    }

    /// Get valid tokens, refreshing headlessly if needed. Used by SpotifySDK internally.
    /// Primary path: headless `sp_dc`+TOTP refresh. Fallback: silent WebView recovery.
    public func validTokens() async throws -> SpotifySessionTokens {
        if let tokens, !isStale(tokens) {
            return tokens
        }
        if let cached = try? await tokenStore.loadTokens(), !isStale(cached) {
            tokens = cached
            state = .authenticated(cached)
            return cached
        }

        do {
            let fresh = try await headless.fetchTokens()
            tokens = fresh
            state = .authenticated(fresh)
            try? await tokenStore.saveTokens(fresh)
            scheduleRefresh(for: fresh)
            SpotifyLog.debug(" [SpotifyOAuth] headless refresh succeeded (mode=\(mode.rawValue))")
            return fresh
        } catch {
            SpotifyLog.debug(" [SpotifyOAuth] headless refresh failed: \(error.localizedDescription)")
            // sp_dc dead/missing → recover via the invisible WebView (uses cached login).
            if mode == .authenticated {
                triggerSilentRefresh()
            }
            throw error
        }
    }

    // MARK: - Silent Refresh

    private func scheduleRefresh(for tokens: SpotifySessionTokens) {
        refreshTask?.cancel()

        let expiresAt = tokens.accessToken.expiresAt
        let refreshAt = expiresAt.addingTimeInterval(-refreshMargin)
        let delay = max(refreshAt.timeIntervalSinceNow, 10) // At least 10 seconds

        refreshTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            // Headless refresh (falls back to the silent WebView only if headless fails).
            _ = try? await self?.validTokens()
        }
    }

    private func triggerSilentRefresh() {
        if case .extractingTokens = state { return }
        if case .refreshing = state { return }
        state = .refreshing
    }
}

// MARK: - Access Token Provider Conformance

/// Bridges SpotifyOAuthSession to the SpotifyAccessTokenProvider protocol
/// used internally by SpotifySDK's SpotifyAuthService.
package final class SpotifyOAuthTokenProvider: SpotifyAccessTokenProvider, @unchecked Sendable {
    package let mode: SpotifyClientMode
    private let session: SpotifyOAuthSession

    package init(mode: SpotifyClientMode, session: SpotifyOAuthSession) {
        self.mode = mode
        self.session = session
    }

    package func fetchTokens() async throws -> SpotifySessionTokens {
        try await session.validTokens()
    }
}

// MARK: - Silent Refresh View

/// A zero-size view that silently refreshes tokens using existing WKWebView cookies.
/// Embed this in your view hierarchy — it only activates when tokens need refreshing.
public struct SpotifySilentRefreshView: View {
    let session: SpotifyOAuthSession

    public init(session: SpotifyOAuthSession) {
        self.session = session
    }

    public var body: some View {
        Group {
            if case .refreshing = session.state {
                SpotifyTokenExtractorView(
                    mode: session.mode,
                    onTokensExtracted: { tokens in
                        session.handleExtractedTokens(tokens)
                    }
                )
                .frame(width: 0, height: 0)
                .opacity(0)
            }
        }
    }
}
#endif
