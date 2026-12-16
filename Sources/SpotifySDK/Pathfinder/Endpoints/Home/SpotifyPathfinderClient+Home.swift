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

/// One row of songs from Spotify's Home.
public struct SpotifyHomeSection: Sendable {
    public let title: String
    public let tracks: [SpotifyTrack]
}

public extension SpotifyPathfinderClient {
    /// Home's rows of songs: the user's own when signed in, the region's ("Trending songs")
    /// anonymously. Rows of artists, albums and playlists are left out (Spotify's playlists carry
    /// its logo in their covers).
    func fetchHomeTrackSections(sectionItemsLimit: Int = 20) async throws -> [SpotifyHomeSection] {
        let document = try await fetchHome(sectionItemsLimit: sectionItemsLimit)
        let sections = document.data?["home"]?["sectionContainer"]?["sections"]?["items"]?.arrayValue ?? []
        return sections.compactMap { section in
            let title = section["data"]?["title"]?["transformedLabel"]?.stringValue ?? ""
            let tracks = (section["sectionItems"]?["items"]?.arrayValue ?? []).compactMap { item in
                Self.homeTrack(item["content"]?["data"])
            }
            return tracks.isEmpty ? nil : SpotifyHomeSection(title: title, tracks: tracks)
        }
    }

    private static func homeTrack(_ data: SpotifyJSONValue?) -> SpotifyTrack? {
        guard let data, data["__typename"]?.stringValue == "Track",
              let uri = data["uri"]?.stringValue, let name = data["name"]?.stringValue,
              let id = uri.split(separator: ":").last.map(String.init)
        else { return nil }
        func lastPart(_ uri: String?) -> String { uri?.split(separator: ":").last.map(String.init) ?? "" }
        let artists = (data["artists"]?["items"]?.arrayValue ?? []).compactMap { artist -> SpotifyArtist? in
            guard let name = artist["profile"]?["name"]?.stringValue else { return nil }
            return SpotifyArtist(id: lastPart(artist["uri"]?.stringValue), name: name, uri: artist["uri"]?.stringValue ?? "")
        }
        let album = data["albumOfTrack"]
        let images = (album?["coverArt"]?["sources"]?.arrayValue ?? [])
            .compactMap { source -> SpotifyImage? in
                guard let url = source["url"]?.stringValue.flatMap(URL.init(string:)) else { return nil }
                return SpotifyImage(url: url, width: source["width"]?.intValue, height: source["height"]?.intValue)
            }
            .sorted { ($0.width ?? 0) > ($1.width ?? 0) }
        return SpotifyTrack(
            id: id,
            name: name,
            uri: uri,
            artists: artists,
            album: album.map {
                SpotifyAlbum(id: lastPart($0["uri"]?.stringValue), name: $0["name"]?.stringValue ?? "",
                             uri: $0["uri"]?.stringValue ?? "", images: images)
            },
            durationMS: data["duration"]?["totalMilliseconds"]?.intValue ?? 0,
            isExplicit: data["contentRating"]?["label"]?.stringValue == "EXPLICIT"
        )
    }
}

private extension SpotifyJSONValue {
    subscript(key: String) -> SpotifyJSONValue? { objectValue?[key] }
}
