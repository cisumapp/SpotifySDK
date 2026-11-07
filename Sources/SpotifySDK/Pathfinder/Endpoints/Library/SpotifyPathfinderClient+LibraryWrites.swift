import Foundation
import SpotifySDKCore

/// Library writes, as the web player sends them (captured from open.spotify.com).
/// URIs can mix kinds: tracks, albums, artists, playlists, shows.
public extension SpotifyPathfinderClient {
    /// Like a track, save an album/playlist/show, or follow an artist.
    func addToLibrary(uris: [String]) async throws {
        try await mutate(.addToLibrary, ["libraryItemUris": uris, "interactionId": NSNull()])
    }

    /// Unlike / unsave / unfollow.
    func removeFromLibrary(uris: [String]) async throws {
        try await mutate(.removeFromLibrary, ["libraryItemUris": uris])
    }

    /// Add (`curate: true`) or remove items in a playlist, or in Liked Songs
    /// when `contextURI` is `spotify:collection:tracks`.
    func applyCuration(itemURIs: [String], contextURI: String, curate: Bool) async throws {
        try await mutate(.applyCurations, [
            "input": [
                "curations": [["contextUri": contextURI, "curationType": curate ? "CURATE" : "UNCURATE"]],
                "itemUris": itemURIs,
            ],
        ])
    }

    /// Whether each URI is in the library (liked / saved / followed), in input order.
    func areInLibrary(uris: [String]) async throws -> [Bool] {
        let data = try await performQuery(operation: .areEntitiesInLibrary, variables: ["uris": uris], forceRefresh: true)
        let response = try decodeResponse(LookupResponse.self, from: data, context: "areEntitiesInLibrary")
        guard let lookup = response.data?.lookup else { throw SpotifySDKError.invalidResponse }
        return lookup.map { $0.data?.saved ?? false }
    }

    /// UserDefaults key that must be `true` before any write is sent. Off unless the app opts in,
    /// so a stray call can't change someone's Spotify account.
    nonisolated static let writesEnabledKey = "SpotifySDK.writesEnabled"

    private func mutate(_ operation: SpotifyPathfinderOperation, _ variables: [String: Any]) async throws {
        guard UserDefaults.standard.bool(forKey: Self.writesEnabledKey) else {
            throw SpotifySDKError.unsupportedMode("Spotify library writes are turned off")
        }
        let data = try await performQuery(operation: operation, variables: variables, forceRefresh: true)
        // Pathfinder reports failures as 200 + `errors`; don't let a failed write look like success.
        if let errors = try? JSONDecoder().decode(ErrorsResponse.self, from: data).errors, let first = errors.first {
            throw SpotifySDKError.transportFailed("\(operation.operationName): \(first.message)")
        }
    }
}

private struct LookupResponse: Decodable {
    struct Payload: Decodable { let lookup: [Wrapper]? }
    struct Wrapper: Decodable { let data: Entity? }
    struct Entity: Decodable { let saved: Bool? }
    let data: Payload?
}

private struct ErrorsResponse: Decodable {
    struct GraphQLError: Decodable { let message: String }
    let errors: [GraphQLError]?
}
