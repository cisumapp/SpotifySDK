import Foundation
import SpotifySDKCore

/// Manages token lifecycle — fetches, caches, and refreshes session tokens.
public actor SpotifyAuthService {
    public nonisolated let mode: SpotifyClientMode

    private let provider: any SpotifyAccessTokenProvider
    private let tokenStore: any SpotifyTokenStore
    private var cachedTokens: SpotifySessionTokens?

    /// Refresh this many seconds *before* hard expiry, to absorb clock skew + request latency.
    private let refreshSkew: TimeInterval = 30

    package init(
        provider: any SpotifyAccessTokenProvider,
        tokenStore: any SpotifyTokenStore
    ) {
        self.mode = provider.mode
        self.provider = provider
        self.tokenStore = tokenStore
    }

    /// Fresh = access token not within the skew window of expiry, and client token (if any) valid.
    private func isFresh(_ tokens: SpotifySessionTokens) -> Bool {
        Date() < tokens.accessToken.expiresAt.addingTimeInterval(-refreshSkew)
            && !(tokens.clientToken?.isExpired ?? false)
    }

    public func currentSessionTokens(forceRefresh: Bool = false) async throws -> SpotifySessionTokens {
        // Actor isolation serializes callers: the first refreshes + caches, the rest return cache.
        if !forceRefresh, let cachedTokens, isFresh(cachedTokens) {
            return cachedTokens
        }

        if !forceRefresh, let storedTokens = try await tokenStore.loadTokens(), isFresh(storedTokens) {
            cachedTokens = storedTokens
            return storedTokens
        }

        SpotifyLog.debug("AuthService refreshing tokens (force=\(forceRefresh)) mode=\(mode.rawValue)")
        let freshTokens = try await provider.fetchTokens()

        guard !freshTokens.isExpired else {
            throw SpotifySDKError.tokenExpired
        }

        cachedTokens = freshTokens
        try await tokenStore.saveTokens(freshTokens)
        return freshTokens
    }

    /// Force a headless refresh now (used by scheduled / background / library-entry refresh).
    @discardableResult
    public func refreshNow() async throws -> SpotifySessionTokens {
        try await currentSessionTokens(forceRefresh: true)
    }

    public func currentAccessToken(forceRefresh: Bool = false) async throws -> String {
        try await currentSessionTokens(forceRefresh: forceRefresh).accessToken.value
    }

    public func currentClientToken(forceRefresh: Bool = false) async throws -> String? {
        try await currentSessionTokens(forceRefresh: forceRefresh).clientToken?.value
    }

    public func clearCachedTokens() async throws {
        cachedTokens = nil
        try await tokenStore.clearTokens()
    }
}

public extension SpotifyAuthService {
    /// Web-player tokens over plain HTTP (`/api/token` + TOTP), no WebView: what platforms without
    /// WebKit use. Anonymous by default, enough for search, catalog and Canvas. `.privateWebPlayer`
    /// signs in with the `sp_dc` cookie in `store` (library, Liked Songs) and throws `tokenExpired`
    /// once Spotify stops accepting it.
    static func headless(
        mode: SpotifyClientMode = .publicWebPlayer,
        store: any SpotifyTokenStore = InMemorySpotifyTokenStore(),
        transport: any SpotifyTransport = URLSessionSpotifyTransport()
    ) -> SpotifyAuthService {
        SpotifyAuthService(
            provider: SpotifyHeadlessTokenProvider(
                mode: mode,
                tokenStore: store,
                totp: SpotifyLiveTOTPSource(),
                serverTime: SpotifyServerTimeClient(),
                transport: transport
            ),
            tokenStore: store
        )
    }
}

public extension SpotifyAuthService {
    /// One anonymous web-player session for the whole app: what Home and radio use when nobody is
    /// signed in to Spotify. Home needs the web player's device cookie `sp_t`, so one is made up.
    static let anonymous: SpotifyAuthService = {
        let deviceID = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let seed = SpotifySessionTokens(
            accessToken: SpotifyAccessToken(value: "", expiresAt: .distantPast),
            spotifyWebPlayerCookie: deviceID
        )
        return headless(store: InMemorySpotifyTokenStore(tokens: seed))
    }()
}
