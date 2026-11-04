import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
/// Headless (no WebView) token provider. Refreshes the Spotify Web Player access token over plain
/// URLSession using the durable `sp_dc` cookie + a TOTP, exactly like the web client's
/// `reason=transport` refresh. Works in foreground AND background. The session's WebView is only
/// needed for the *initial* login (to mint `sp_dc`) and for silent recovery when `sp_dc` dies.
package struct SpotifyHeadlessTokenProvider: SpotifyAccessTokenProvider {
    package let mode: SpotifyClientMode
    private let tokenStore: any SpotifyTokenStore
    private let totp: any SpotifyTOTPSource
    private let serverTime: any SpotifyTimeProvider
    private let transport: any SpotifyTransport

    // A recent desktop web-player UA + client version. These rotate; if Spotify rejects the
    // client-token request, refresh still proceeds bearer-only (most catalog calls work).
    // ponytail: clientVersion is a calibration knob — bump it if client-token grants start failing.
    private static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
    private static let clientVersion = "1.2.50.349.g8b6e2c0f"

    package init(
        mode: SpotifyClientMode,
        tokenStore: any SpotifyTokenStore,
        totp: any SpotifyTOTPSource,
        serverTime: any SpotifyTimeProvider,
        transport: any SpotifyTransport = URLSessionSpotifyTransport()
    ) {
        self.mode = mode
        self.tokenStore = tokenStore
        self.totp = totp
        self.serverTime = serverTime
        self.transport = transport
    }

    package func fetchTokens() async throws -> SpotifySessionTokens {
        let stored = try? await tokenStore.loadTokens()
        let spDc = stored?.spDcCookie
        let spKey = stored?.spKeyCookie

        if mode == .privateWebPlayer, (spDc ?? "").isEmpty {
            SpotifyLog.debug("Headless refresh: no sp_dc for private mode → tokenExpired")
            throw SpotifySDKError.tokenExpired
        }

        let date = await serverTime.now()
        let code = try await totp.currentCode(at: date)

        let accessToken = try await fetchAccessToken(code: code, spDc: spDc, spKey: spKey)
        SpotifyLog.debug("Headless refresh ok mode=\(mode.rawValue) isAnon=\(accessToken.isAnonymous) expiresIn=\(Int(accessToken.expiresAt.timeIntervalSinceNow))s")

        if mode == .privateWebPlayer, accessToken.isAnonymous {
            // sp_dc is dead/invalid — escalate so the coordinator can silently recover or prompt.
            SpotifyLog.debug("Headless refresh: private mode returned anonymous → sp_dc dead")
            throw SpotifySDKError.tokenExpired
        }

        let clientToken = await fetchClientToken(clientID: accessToken.clientID, deviceID: stored?.spotifyWebPlayerCookie)

        return SpotifySessionTokens(
            accessToken: SpotifyAccessToken(value: accessToken.value, expiresAt: accessToken.expiresAt),
            clientToken: clientToken.map { SpotifyClientToken(value: $0) },
            clientID: accessToken.clientID,
            spotifyWebPlayerCookie: stored?.spotifyWebPlayerCookie,
            spDcCookie: spDc,
            spKeyCookie: spKey,
            isAnonymous: accessToken.isAnonymous
        )
    }

    // MARK: - /api/token

    private struct ParsedAccess {
        let value: String
        let expiresAt: Date
        let clientID: String?
        let isAnonymous: Bool
    }

    private func fetchAccessToken(code: SpotifyTOTPCode, spDc: String?, spKey: String?) async throws -> ParsedAccess {
        var components = URLComponents(string: "https://open.spotify.com/api/token")!
        components.queryItems = [
            .init(name: "reason", value: "transport"),
            .init(name: "productType", value: "web-player"),
            .init(name: "totp", value: code.value),
            .init(name: "totpServer", value: code.value),
            .init(name: "totpVer", value: String(code.version)),
        ]
        var request = URLRequest(url: components.url!)
        request.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        if let spDc, !spDc.isEmpty {
            var cookie = "sp_dc=\(spDc)"
            if let spKey, !spKey.isEmpty { cookie += "; sp_key=\(spKey)" }
            request.setValue(cookie, forHTTPHeaderField: "Cookie")
        }

        let (data, response) = try await transport.send(request)
        guard response.isSuccess else {
            throw SpotifySDKError.transportFailed("/api/token HTTP \(response.statusCode)")
        }

        struct Body: Decodable {
            let accessToken: String
            let accessTokenExpirationTimestampMs: Double?
            let clientId: String?
            let isAnonymous: Bool?
        }
        guard let body = try? JSONDecoder().decode(Body.self, from: data), !body.accessToken.isEmpty else {
            throw SpotifySDKError.decodingFailed("/api/token response missing accessToken")
        }
        let expiresAt = body.accessTokenExpirationTimestampMs
            .map { Date(timeIntervalSince1970: $0 / 1000) }
            ?? Date().addingTimeInterval(3600)
        return ParsedAccess(value: body.accessToken, expiresAt: expiresAt, clientID: body.clientId, isAnonymous: body.isAnonymous ?? false)
    }

    // MARK: - /v1/clienttoken (best-effort)

    private func fetchClientToken(clientID: String?, deviceID: String?) async -> String? {
        guard let clientID, !clientID.isEmpty else { return nil }
        guard let url = URL(string: "https://clienttoken.spotify.com/v1/clienttoken") else { return nil }

        let payload: [String: Any] = [
            "client_data": [
                "client_version": Self.clientVersion,
                "client_id": clientID,
                "js_sdk_data": [
                    "device_brand": "unknown",
                    "device_model": "unknown",
                    "os": "macos",
                    "os_version": "10.15.7",
                    "device_id": deviceID ?? UUID().uuidString,
                    "device_type": "computer",
                ],
            ],
        ]
        guard let bodyData = try? JSONSerialization.data(withJSONObject: payload) else { return nil }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = bodyData
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await transport.send(request)
            guard response.isSuccess else {
                SpotifyLog.debug("client-token HTTP \(response.statusCode)")
                return nil
            }
            struct Body: Decodable {
                struct Granted: Decodable { let token: String }
                let response_type: String?
                let granted_token: Granted?
            }
            let body = try? JSONDecoder().decode(Body.self, from: data)
            return body?.granted_token?.token
        } catch {
            SpotifyLog.debug("client-token fetch failed: \(error.localizedDescription)")
            return nil
        }
    }
}
