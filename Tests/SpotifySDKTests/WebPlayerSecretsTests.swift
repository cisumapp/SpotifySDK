#if DEBUG
import Foundation
@testable import SpotifySDKCore
import Testing

/// The local-only web-player secret source (DEBUG builds only).
struct WebPlayerSecretsTests {
    @Test func findsThePlayerScriptURL() {
        let html = #"<link rel="preload" href="x"><script src="https://open.spotifycdn.com/cdn/build/web-player/web-player.4b2eaece.js"></script>"#
        let url = SpotifyWebPlayerSecrets.playerScriptURL(inHTML: html)
        #expect(url?.absoluteString == "https://open.spotifycdn.com/cdn/build/web-player/web-player.4b2eaece.js")
    }

    @Test func noPlayerScriptMeansNil() {
        #expect(SpotifyWebPlayerSecrets.playerScriptURL(inHTML: "<html></html>") == nil)
    }

    @Test func parsesEverySecretLiteralAsCharCodes() {
        let script = #"a={secret:"AB",version:59},b=[{ secret : 'c~' , version : 61 }],c={other:1}"#
        let found = SpotifyWebPlayerSecrets.secrets(inScript: script)
        #expect(found == [
            .init(version: 59, bytes: [65, 66]),
            .init(version: 61, bytes: [99, 126]),
        ])
    }

    @Test func scriptWithoutSecretsParsesEmpty() {
        #expect(SpotifyWebPlayerSecrets.secrets(inScript: "var x = {secret: 1}").isEmpty)
    }

    /// Network. `SPOTIFY_LIVE_MINT=1 swift test --filter mintsAnAnonymousTokenLive`.
    /// Runs the SDK's real headless path (server time, bundle secret, TOTP, /api/token).
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SPOTIFY_LIVE_MINT"] == "1"))
    func mintsAnAnonymousTokenLive() async throws {
        let provider = SpotifyHeadlessTokenProvider(
            mode: .publicWebPlayer,
            tokenStore: InMemorySpotifyTokenStore(),
            totp: SpotifyLiveTOTPSource(),
            serverTime: SpotifyServerTimeClient()
        )
        let tokens = try await provider.fetchTokens()
        #expect(tokens.isAnonymous)
        #expect(!tokens.accessToken.value.isEmpty)
        #expect(tokens.accessToken.expiresAt > Date())
    }
}
#endif
