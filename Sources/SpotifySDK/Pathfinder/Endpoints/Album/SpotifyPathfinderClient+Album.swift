import Foundation
import SpotifySDKCore

extension SpotifyPathfinderClient {
    public func fetchAlbum(
        id: String,
        offset: Int = 0,
        limit: Int = 50
    ) async throws -> SpotifyAlbum {
        try await fetchAlbum(uri: spotifyPathfinderURI(kind: "album", value: id), offset: offset, limit: limit)
    }

    public func fetchAlbum(
        uri: String,
        offset: Int = 0,
        limit: Int = 50
    ) async throws -> SpotifyAlbum {
        let variables: [String: Any] = [
            "uri": uri,
            "locale": "",
            "offset": offset,
            "limit": limit
        ]

        let data = try await performQuery(operation: .getAlbum, variables: variables)
        let response = try decodeResponse(PathfinderAlbumResponse.self, from: data, context: "album '\(uri)'")

        guard let album = response.toDomain() else {
            throw SpotifySDKError.invalidResponse
        }

        return album
    }
}
