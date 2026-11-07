import Foundation
import SpotifySDKCore

public extension SpotifyPathfinderClient {
    func fetchLibraryV3(
        filters: [String] = ["Playlists"],
        order: String? = nil,
        textFilter: String = "",
        features: [String] = ["LIKED_SONGS", "YOUR_EPISODES_V2", "PRERELEASES", "PRERELEASES_V2", "EVENTS"],
        limit: Int = 50,
        offset: Int = 0,
        flatten: Bool = false,
        expandedFolders: [String] = [],
        folderUri: String? = nil,
        includeFoldersWhenFlattening: Bool = true
    ) async throws -> SpotifyPathfinderDocument {
        let variables: [String: Any] = [
            "filters": filters,
            "order": order ?? NSNull(),
            "textFilter": textFilter,
            "features": features,
            "limit": limit,
            "offset": offset,
            "flatten": flatten,
            "expandedFolders": expandedFolders,
            "folderUri": folderUri ?? NSNull(),
            "includeFoldersWhenFlattening": includeFoldersWhenFlattening,
        ]

        let data = try await performQuery(operation: .libraryV3, variables: variables, forceRefresh: true)
        let response = try decodeResponse(PathfinderLibraryResponse.self, from: data, context: "libraryV3")

        guard let document = response.data else {
            throw SpotifySDKError.invalidResponse
        }

        return SpotifyPathfinderDocument(data: document)
    }

    func fetchLibraryPage(
        filters: [String] = [],
        order: String? = nil,
        textFilter: String = "",
        features: [String] = ["LIKED_SONGS", "YOUR_EPISODES_V2", "PRERELEASES", "PRERELEASES_V2", "EVENTS"],
        limit: Int = 50,
        offset: Int = 0,
        flatten: Bool = false,
        expandedFolders: [String] = [],
        folderUri: String? = nil,
        includeFoldersWhenFlattening: Bool = true
    ) async throws -> SpotifyLibraryPage {
        let variables: [String: Any] = [
            "filters": filters,
            "order": order ?? NSNull(),
            "textFilter": textFilter,
            "features": features,
            "limit": limit,
            "offset": offset,
            "flatten": flatten,
            "expandedFolders": expandedFolders,
            "folderUri": folderUri ?? NSNull(),
            "includeFoldersWhenFlattening": includeFoldersWhenFlattening,
        ]

        let data = try await performQuery(operation: .libraryV3, variables: variables, forceRefresh: true)
        let response = try decodeResponse(SpotifyLibraryV3Response.self, from: data, context: "libraryV3")
        return response.toDomain()
    }

    func fetchLibraryTracks(offset: Int = 0, limit: Int = 50) async throws -> SpotifyLikedSongsPage {
        let variables: [String: Any] = [
            "offset": offset,
            "limit": limit,
        ]

        let data = try await performQuery(operation: .fetchLibraryTracks, variables: variables, forceRefresh: true)
        let response = try decodeResponse(SpotifyUserLibraryTracksResponse.self, from: data, context: "fetchLibraryTracks")
        // GraphQL errors arrive as 200 with `data: null`; surface them instead of an empty page
        // (an empty page read as "Liked Songs 0" in the import sheet).
        guard response.data?.me?.library?.tracks != nil else { throw SpotifySDKError.invalidResponse }
        return response.toDomain()
    }
}
