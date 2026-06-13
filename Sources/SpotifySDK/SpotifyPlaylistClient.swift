import Foundation
import SpotifySDKCore

public struct SpotifyPlaylistClient: Sendable {
    private let pathfinder: SpotifyPathfinderClient

    public init(pathfinder: SpotifyPathfinderClient) {
        self.pathfinder = pathfinder
    }

    public func details(id: String) async throws -> SpotifyPlaylist {
        try await details(uri: "spotify:playlist:\(id)")
    }

    public func details(uri: String, offset: Int = 0, limit: Int = 50) async throws -> SpotifyPlaylist {
        try await pathfinder.fetchPlaylistContents(uri: uri, offset: offset, limit: limit)
    }

    public func detailsWithAllTracks(id: String) async throws -> SpotifyPlaylist {
        let playlist = try await details(id: id)
        guard let paging = playlist.tracks,
              let total = paging.total,
              total > paging.items.count else {
            return playlist
        }
        
        var allTracks = paging.items
        var offset = allTracks.count
        let limit = 50
        
        while offset < total {
            let nextPage = try await details(
                uri: "spotify:playlist:\(id)",
                offset: offset,
                limit: limit
            )
            guard let nextPaging = nextPage.tracks, !nextPaging.items.isEmpty else { break }
            allTracks.append(contentsOf: nextPaging.items)
            offset += nextPaging.items.count
        }
        
        var result = playlist
        result.tracks = SpotifyPaging(
            items: allTracks,
            limit: limit,
            offset: 0,
            total: total
        )
        return result
    }
}
