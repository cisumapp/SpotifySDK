import Foundation
@testable import SpotifySDKCore
import Testing

// MARK: - Test doubles

private struct StubTOTP: SpotifyTOTPSource {
    func currentCode(at _: Date) async throws -> SpotifyTOTPCode {
        SpotifyTOTPCode(value: "123456", version: 19)
    }
}

private struct StubTime: SpotifyTimeProvider {
    let date: Date
    func now() async -> Date { date }
}

private struct StubTransport: SpotifyTransport {
    let handler: @Sendable (URLRequest) -> (Data, SpotifyHTTPResponse)
    func send(_ request: URLRequest) async throws -> (Data, SpotifyHTTPResponse) {
        handler(request)
    }
}

private func ok(_ json: String, url: String) -> (Data, SpotifyHTTPResponse) {
    (Data(json.utf8), SpotifyHTTPResponse(statusCode: 200, headers: [:], url: URL(string: url)))
}

// MARK: - TOTP determinism

@Test func totpIsDeterministicAndSixDigits() {
    let secret = Data("a-fixed-secret".utf8)
    let t = Date(timeIntervalSince1970: 1_700_000_000)
    let a = SpotifyTOTP.generate(secret: secret, at: t)
    let b = SpotifyTOTP.generate(secret: secret, at: t)
    let allDigits = a.allSatisfy { $0.isNumber }
    #expect(a == b)
    #expect(a.count == 6)
    #expect(allDigits)
    // Different 30s window → (almost certainly) different code.
    let c = SpotifyTOTP.generate(secret: secret, at: t.addingTimeInterval(60))
    #expect(a != c)
}

// MARK: - Headless refresh decoding

@Test func headlessRefreshParsesAuthenticatedToken() async throws {
    let store = InMemorySpotifyTokenStore(tokens: SpotifySessionTokens(
        accessToken: SpotifyAccessToken(value: "old", expiresAt: .distantPast),
        spDcCookie: "DURABLE_SP_DC",
        isAnonymous: false
    ))
    let expiryMs = (Date().timeIntervalSince1970 + 3600) * 1000

    let transport = StubTransport { request in
        let url = request.url?.absoluteString ?? ""
        if url.contains("open.spotify.com/api/token") {
            // sp_dc must be forwarded as a Cookie header.
            #expect(request.value(forHTTPHeaderField: "Cookie")?.contains("sp_dc=DURABLE_SP_DC") == true)
            return ok(#"{"accessToken":"NEW_TOKEN","accessTokenExpirationTimestampMs":\#(expiryMs),"clientId":"cid-1","isAnonymous":false}"#, url: url)
        }
        if url.contains("clienttoken.spotify.com") {
            return ok(#"{"response_type":"RESPONSE_GRANTED_TOKEN_RESPONSE","granted_token":{"token":"CLIENT_TOK"}}"#, url: url)
        }
        return (Data(), SpotifyHTTPResponse(statusCode: 404))
    }

    let provider = SpotifyHeadlessTokenProvider(
        mode: .privateWebPlayer,
        tokenStore: store,
        totp: StubTOTP(),
        serverTime: StubTime(date: Date()),
        transport: transport
    )

    let tokens = try await provider.fetchTokens()
    #expect(tokens.accessToken.value == "NEW_TOKEN")
    #expect(tokens.accessToken.expiresAt.timeIntervalSinceNow > 3000)
    #expect(tokens.clientToken?.value == "CLIENT_TOK")
    #expect(tokens.clientID == "cid-1")
    #expect(tokens.isAnonymous == false)
    #expect(tokens.spDcCookie == "DURABLE_SP_DC")   // carried forward for the next refresh
}

@Test func privateModeWithoutSpDcThrows() async {
    let store = InMemorySpotifyTokenStore(tokens: nil)
    let provider = SpotifyHeadlessTokenProvider(
        mode: .privateWebPlayer,
        tokenStore: store,
        totp: StubTOTP(),
        serverTime: StubTime(date: Date()),
        transport: StubTransport { _ in (Data(), SpotifyHTTPResponse(statusCode: 200)) }
    )
    await #expect(throws: SpotifySDKError.self) {
        _ = try await provider.fetchTokens()
    }
}

@Test func privateModeReturningAnonymousThrows() async {
    let store = InMemorySpotifyTokenStore(tokens: SpotifySessionTokens(
        accessToken: SpotifyAccessToken(value: "old", expiresAt: .distantPast),
        spDcCookie: "DEAD_SP_DC",
        isAnonymous: false
    ))
    let expiryMs = (Date().timeIntervalSince1970 + 3600) * 1000
    let transport = StubTransport { request in
        let url = request.url?.absoluteString ?? ""
        if url.contains("open.spotify.com/api/token") {
            return ok(#"{"accessToken":"ANON","accessTokenExpirationTimestampMs":\#(expiryMs),"isAnonymous":true}"#, url: url)
        }
        return (Data(), SpotifyHTTPResponse(statusCode: 404))
    }
    let provider = SpotifyHeadlessTokenProvider(
        mode: .privateWebPlayer,
        tokenStore: store,
        totp: StubTOTP(),
        serverTime: StubTime(date: Date()),
        transport: transport
    )
    await #expect(throws: SpotifySDKError.self) {
        _ = try await provider.fetchTokens()   // sp_dc dead → anonymous → escalate
    }
}
