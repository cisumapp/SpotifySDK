import Foundation
import SpotifySDKCore

extension SpotifyPathfinderClient {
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
}
