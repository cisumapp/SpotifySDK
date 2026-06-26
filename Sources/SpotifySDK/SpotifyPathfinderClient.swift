import Foundation
import SpotifySDKCore

public actor SpotifyPathfinderClient {
    let auth: SpotifyAuthService
    private let executor: SpotifyRequestExecutor
    private let baseURL: URL

    private static let defaultUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36"

    public init(
        auth: SpotifyAuthService,
        transport: any SpotifyTransport = URLSessionSpotifyTransport()
    ) {
        self.auth = auth
        self.executor = SpotifyRequestExecutor(auth: auth, transport: transport)
        self.baseURL = URL(string: "https://api-partner.spotify.com/pathfinder/v2/query")!
    }

    // MARK: - Raw Query

    /// Run a persisted GraphQL query. `forceRefresh: true` guarantees a freshly-refreshed token
    /// before the call (used for account/library reads). 401/429 are handled by the executor.
    public func performQuery(
        operation: SpotifyPathfinderOperation,
        variables: [String: Any],
        forceRefresh: Bool = false
    ) async throws -> Data {
        let payload: [String: Any] = [
            "variables": variables,
            "operationName": operation.operationName,
            "extensions": [
                "persistedQuery": [
                    "version": 1,
                    "sha256Hash": operation.sha256Hash,
                ],
            ],
        ]
        let body = try JSONSerialization.data(withJSONObject: payload, options: [])
        let baseURL = baseURL
        let userAgent = Self.defaultUserAgent

        SpotifyLog.debug("Pathfinder: Sending query '\(operation.operationName)' (force=\(forceRefresh))")
        let data = try await executor.send(label: "Pathfinder \(operation.operationName)", forceRefresh: forceRefresh) { tokens in
            var headers: [String: String] = [
                "Authorization": "Bearer \(tokens.accessToken.value)",
                "App-Platform": "WebPlayer",
                "User-Agent": userAgent,
                "Accept": "application/json",
                "Content-Type": "application/json;charset=UTF-8",
            ]
            if let clientToken = tokens.clientToken?.value {
                headers["client-token"] = clientToken
            }
            return SpotifyHTTPRequest(url: baseURL, method: .post, headers: headers, body: body).urlRequest()
        }
        SpotifyLog.debug("Pathfinder: Query '\(operation.operationName)' succeeded (\(data.count) bytes)")
        return data
    }

    /// Legacy variant — explicit tokens are ignored in favor of the executor's managed/refreshing
    /// token (kept for source compatibility with existing callers).
    func performQuery(
        tokens _: SpotifySessionTokens,
        operation: SpotifyPathfinderOperation,
        variables: [String: Any]
    ) async throws -> Data {
        try await performQuery(operation: operation, variables: variables)
    }

    nonisolated func decodeResponse<T: Decodable>(
        _: T.Type,
        from data: Data,
        context: String
    ) throws -> T {
        do {
            let decoder = JSONDecoder()
            return try decoder.decode(T.self, from: data)
        } catch {
            if let rawData = String(data: data, encoding: .utf8) {
                SpotifyLog.debug(" [SpotifyPathfinder] Decoding failed for \(context). Raw JSON: \(rawData.prefix(500))...")
            }
            throw error
        }
    }

    // MARK: - Internal Helpers

    func spotifyPathfinderURI(kind: String, value: String) -> String {
        let prefix = "spotify:\(kind):"
        return value.hasPrefix(prefix) ? value : "\(prefix)\(value)"
    }
}
