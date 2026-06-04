import Foundation
import SpotifySDKCore

public extension SpotifyPathfinderClient {
    func fetchPlaylistContents(
        uri: String,
        offset: Int = 0,
        limit: Int = 50
    ) async throws -> SpotifyPlaylist {
        let variables: [String: Any] = [
            "uri": uri,
            "offset": offset,
            "limit": limit,
            "enableWatchFeedEntrypoint": true,
        ]

        let data = try await performQuery(operation: SpotifyPathfinderOperation.fetchPlaylistContents, variables: variables)
        let response = try decodeResponse(PathfinderPlaylistResponse.self, from: data, context: "playlist '\(uri)'")
        return response.toDomain()
    }
}
