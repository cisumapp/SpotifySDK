import Foundation
@_exported import SpotifyOAuth
@_exported import SpotifySDKCore

// The facade needs SpotifyOAuthSession (WebView login), so it is Apple-only.
#if canImport(WebKit)
@MainActor
public final class SpotifySDK {
    public let mode: SpotifyAuthMode
    public let session: SpotifyOAuthSession
    public let auth: SpotifyAuthService
    public let pathfinder: SpotifyPathfinderClient
    public let account: SpotifyAccountClient
    public let search: SpotifySearchClient
    public let playlists: SpotifyPlaylistClient
    public let restClient: SpotifyRESTClient
    public let recommendations: SpotifyRecommendationEngine
    /// Lyrics and other JSON spclient endpoints.
    public let spclient: SpotifySpClient

    /// Initialize the SpotifySDK with a SpotifyOAuth session.
    /// The session handles token extraction and lifecycle via WebView.
    public init(
        session: SpotifyOAuthSession,
        transport: any SpotifyTransport = URLSessionSpotifyTransport(),
        tokenStore: any SpotifyTokenStore = InMemorySpotifyTokenStore(),
        cacheDelegate: (any SpotifyCacheDelegate)? = nil
    ) {
        self.mode = session.mode
        self.session = session

        let clientMode: SpotifyClientMode = session.mode == .authenticated ? .privateWebPlayer : .publicWebPlayer

        self.auth = SpotifyAuthService(
            provider: SpotifyOAuthTokenProvider(mode: clientMode, session: session),
            tokenStore: tokenStore
        )

        self.pathfinder = SpotifyPathfinderClient(auth: auth, transport: transport)
        self.account = SpotifyAccountClient(pathfinder: pathfinder, auth: auth, transport: transport)
        self.search = SpotifySearchClient(pathfinder: pathfinder)
        self.playlists = SpotifyPlaylistClient(pathfinder: pathfinder)
        self.restClient = SpotifyRESTClient(auth: auth, transport: transport)
        self.spclient = SpotifySpClient(auth: auth, transport: transport)
        self.recommendations = SpotifyRecommendationEngine(
            pathfinder: pathfinder,
            restClient: restClient,
            cacheDelegate: cacheDelegate
        )
    }

    /// Convenience initializer that creates a session internally.
    public convenience init(
        mode: SpotifyAuthMode,
        transport: any SpotifyTransport = URLSessionSpotifyTransport(),
        tokenStore: any SpotifyTokenStore = InMemorySpotifyTokenStore(),
        cacheDelegate: (any SpotifyCacheDelegate)? = nil
    ) {
        let session = SpotifyOAuthSession(mode: mode, tokenStore: tokenStore)
        self.init(
            session: session,
            transport: transport,
            tokenStore: tokenStore,
            cacheDelegate: cacheDelegate
        )
    }
}
#endif
