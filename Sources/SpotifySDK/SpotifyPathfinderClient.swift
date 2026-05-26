import Foundation
import SpotifySDKCore

public actor SpotifyPathfinderClient {
    private let auth: SpotifyAuthService
    private let transport: any SpotifyTransport
    private let baseURL: URL

    private static let defaultUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36"

    public init(
        auth: SpotifyAuthService,
        transport: any SpotifyTransport = URLSessionSpotifyTransport()
    ) {
        self.auth = auth
        self.transport = transport
        self.baseURL = URL(string: "https://api-partner.spotify.com/pathfinder/v2/query")!
    }

    // MARK: - Raw Query

    public func performQuery(
        operation: SpotifyPathfinderOperation,
        variables: [String: Any]
    ) async throws -> Data {
        let tokens = try await auth.currentSessionTokens()
        return try await performQuery(tokens: tokens, operation: operation, variables: variables)
    }

    private func performQuery(
        tokens: SpotifySessionTokens,
        operation: SpotifyPathfinderOperation,
        variables: [String: Any]
    ) async throws -> Data {
        let payload: [String: Any] = [
            "variables": variables,
            "operationName": operation.operationName,
            "extensions": [
                "persistedQuery": [
                    "version": 1,
                    "sha256Hash": operation.sha256Hash
                ]
            ]
        ]

        let body = try JSONSerialization.data(withJSONObject: payload, options: [])

        var headers: [String: String] = [
            "Authorization": "Bearer \(tokens.accessToken.value)",
            "App-Platform": "WebPlayer",
            "User-Agent": Self.defaultUserAgent,
            "Accept": "application/json",
            "Content-Type": "application/json;charset=UTF-8"
        ]

        // Ensure client-token is lowercase as per working Daagify implementation
        if let clientToken = tokens.clientToken?.value {
            headers["client-token"] = clientToken
        }

        let request = SpotifyHTTPRequest(
            url: baseURL,
            method: .post,
            headers: headers,
            body: body
        )

        Logger.log("Pathfinder: Sending query '\(operation.operationName)'")
        let (data, response) = try await transport.send(request.urlRequest())

        guard response.isSuccess else {
            let status = response.statusCode
            Logger.log("Pathfinder: Query '\(operation.operationName)' failed with status \(status)")
            if status == 401 {
                throw SpotifySDKError.transportFailed(
                    "Pathfinder query '\(operation.operationName)' returned HTTP 401. This indicates the Authorization token (Bearer...) was rejected."
                )
            } else {
                throw SpotifySDKError.transportFailed(
                    "Pathfinder query '\(operation.operationName)' returned HTTP \(status)."
                )
            }
        }

        Logger.log("Pathfinder: Query '\(operation.operationName)' succeeded (\(data.count) bytes)")
        return data
    }

    nonisolated func decodeResponse<T: Decodable>(
        _ type: T.Type,
        from data: Data,
        context: String
    ) throws -> T {
        do {
            let decoder = JSONDecoder()
            return try decoder.decode(T.self, from: data)
        } catch {
            if let rawData = String(data: data, encoding: .utf8) {
                Logger.log("🔴 [SpotifyPathfinder] Decoding failed for \(context). Raw JSON: \(rawData.prefix(500))...")
            }
            throw error
        }
    }

    // MARK: - Internal Helpers
    
    func spotifyPathfinderURI(kind: String, value: String) -> String {
        let prefix = "spotify:\(kind):"
        return value.hasPrefix(prefix) ? value : "\(prefix)\(value)"
    }
        let prefix = "spotify:\(kind):"
        return value.hasPrefix(prefix) ? value : "\(prefix)\(value)"
    }

    public func search(
        _ searchText: String,
        limit: Int = 10,
        offset: Int = 0,
        numberOfTopResults: Int = 5,
        includeAudiobooks: Bool = true,
        includeArtistHasConcertsField: Bool = false,
        includePreReleases: Bool = true,
        includeAuthors: Bool = false,
        includeEpisodeContentRatingsV2: Bool = false
    ) async throws -> SpotifySearchResults {
        let variables: [String: Any] = [
            "searchTerm": searchText,
            "offset": offset,
            "limit": limit,
            "numberOfTopResults": numberOfTopResults,
            "includeAudiobooks": includeAudiobooks,
            "includeArtistHasConcertsField": includeArtistHasConcertsField,
            "includePreReleases": includePreReleases,
            "includeAuthors": includeAuthors,
            "includeEpisodeContentRatingsV2": includeEpisodeContentRatingsV2
        ]

        let data = try await self.performQuery(operation: SpotifyPathfinderOperation.search, variables: variables)
        let response = try decodeResponse(PathfinderSearchResponse.self, from: data, context: "search '\(searchText)'")
        return response.toDomain()
    }

    public func fetchTrack(uri: String) async throws -> SpotifyTrack {
        let data = try await performQuery(operation: SpotifyPathfinderOperation.getTrack, variables: ["uri": uri])
        let response = try decodeResponse(PathfinderTrackResponse.self, from: data, context: "track '\(uri)'")
        guard let track = response.toDomain() else {
            throw SpotifySDKError.invalidResponse
        }
        return track
    }
}
