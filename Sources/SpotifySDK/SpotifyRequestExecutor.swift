import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import SpotifySDKCore

/// Centralized authed request execution: injects the current token, and transparently survives
/// auth + rate-limit failures. On 401 → force a token refresh and retry once. On 429 → honor
/// Retry-After (capped) and retry once. Used by both the Pathfinder and REST clients so neither
/// has to treat a 401 as fatal.
struct SpotifyRequestExecutor: Sendable {
    let auth: SpotifyAuthService
    let transport: any SpotifyTransport

    /// `build` receives the current session tokens and returns the fully-formed request
    /// (it injects Authorization / client-token as appropriate for its endpoint).
    func send(
        label: String,
        forceRefresh: Bool = false,
        build: @Sendable (SpotifySessionTokens) -> URLRequest
    ) async throws -> Data {
        var tokens = try await auth.currentSessionTokens(forceRefresh: forceRefresh)
        var (data, response) = try await transport.send(build(tokens))

        if response.statusCode == 401 {
            SpotifyLog.debug("Executor: 401 on \(label) → refresh + retry")
            tokens = try await auth.refreshNow()
            (data, response) = try await transport.send(build(tokens))
        } else if response.statusCode == 429 {
            let retryAfter = min(max(Double(headerValue(response, "Retry-After") ?? "") ?? 1, 0.5), 5)
            SpotifyLog.debug("Executor: 429 on \(label) → backoff \(retryAfter)s + retry")
            try? await Task.sleep(for: .seconds(retryAfter))
            (data, response) = try await transport.send(build(tokens))
        }

        guard response.isSuccess else {
            if response.statusCode == 401 {
                throw SpotifySDKError.tokenExpired
            }
            throw SpotifySDKError.transportFailed("\(label) HTTP \(response.statusCode)")
        }
        return data
    }

    private func headerValue(_ response: SpotifyHTTPResponse, _ name: String) -> String? {
        response.headers.first { $0.key.lowercased() == name.lowercased() }?.value
    }
}
