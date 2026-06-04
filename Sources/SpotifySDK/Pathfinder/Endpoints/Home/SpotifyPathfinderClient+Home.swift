import Foundation
import SpotifySDKCore

public extension SpotifyPathfinderClient {
    func fetchHome(
        timeZoneIdentifier: String = TimeZone.current.identifier,
        homeEndUserIntegration: String = "INTEGRATION_WEB_PLAYER",
        facet: String = "",
        sectionItemsLimit: Int = 10,
        includeEpisodeContentRatingsV2: Bool = false
    ) async throws -> SpotifyPathfinderDocument {
        let tokens = try await auth.currentSessionTokens()
        guard let webPlayerCookie = tokens.spotifyWebPlayerCookie, !webPlayerCookie.isEmpty else {
            throw SpotifySDKError.missingConfiguration("Home queries require the Spotify web player cookie `sp_t`.")
        }

        let variables: [String: Any] = [
            "homeEndUserIntegration": homeEndUserIntegration,
            "timeZone": timeZoneIdentifier,
            "sp_t": webPlayerCookie,
            "facet": facet,
            "sectionItemsLimit": sectionItemsLimit,
            "includeEpisodeContentRatingsV2": includeEpisodeContentRatingsV2,
        ]

        let data = try await performQuery(tokens: tokens, operation: .home, variables: variables)
        let response = try decodeResponse(PathfinderHomeResponse.self, from: data, context: "home")

        guard let document = response.data else {
            throw SpotifySDKError.invalidResponse
        }

        return SpotifyPathfinderDocument(data: document)
    }
}
