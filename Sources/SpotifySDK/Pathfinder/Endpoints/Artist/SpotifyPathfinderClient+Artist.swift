import Foundation
import SpotifySDKCore

extension SpotifyPathfinderClient {
    public func fetchArtist(
        id: String,
        locale: String = "",
        preReleaseV2: Bool = false
    ) async throws -> SpotifyArtist {
        try await fetchArtist(uri: spotifyPathfinderURI(kind: "artist", value: id), locale: locale, preReleaseV2: preReleaseV2)
    }

    public func fetchArtist(
        uri: String,
        locale: String = "",
        preReleaseV2: Bool = false
    ) async throws -> SpotifyArtist {
        let variables: [String: Any] = [
            "uri": uri,
            "locale": locale,
            "preReleaseV2": preReleaseV2
        ]

        let data = try await performQuery(operation: .getArtist, variables: variables)
        let response = try decodeResponse(PathfinderArtistResponse.self, from: data, context: "artist '\(uri)'")

        guard let artist = response.toDomain() else {
            throw SpotifySDKError.invalidResponse
        }

        return artist
    }

    public func fetchArtistOverview(
        uri: String,
        locale: String = ""
    ) async throws -> SpotifyArtistOverview {
        let variables: [String: Any] = [
            "uri": uri,
            "locale": locale,
            "includePreReleases": false
        ]

        let data = try await performQuery(operation: .queryArtistOverview, variables: variables)
        let response = try decodeResponse(PathfinderArtistOverviewResponse.self, from: data, context: "artistOverview '\(uri)'")

        guard let union = response.data?.artistUnion else {
            throw SpotifySDKError.invalidResponse
        }
        
        // Use an empty tracks list if track mapping fails, we can flesh out the PathfinderTrack -> SpotifyTrack mapper properly if needed
        let topTracks = union.relatedContent?.topTracks?.items?.compactMap { item -> SpotifyTrack? in
            item.track?.toDomain()
        } ?? []
        
        let relatedArtists = union.relatedContent?.relatedArtists?.items?.compactMap { $0.toDomain() } ?? []

        return SpotifyArtistOverview(
            id: union.id ?? "",
            name: union.name ?? "",
            biography: union.profile?.biography?.text,
            topTracks: topTracks,
            relatedArtists: relatedArtists
        )
    }
}
