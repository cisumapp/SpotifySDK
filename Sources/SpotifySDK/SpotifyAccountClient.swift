import Foundation
import SpotifySDKCore

public struct SpotifyAccountProfile: Sendable, Hashable, Codable {
    public var name: String
    public var username: String
    public var uri: String
    public var avatarImages: [SpotifyImage]
    public var avatarBackgroundColor: Int?

    public init(
        name: String,
        username: String,
        uri: String,
        avatarImages: [SpotifyImage] = [],
        avatarBackgroundColor: Int? = nil
    ) {
        self.name = name
        self.username = username
        self.uri = uri
        self.avatarImages = avatarImages
        self.avatarBackgroundColor = avatarBackgroundColor
    }

    public var displayName: String {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)

        if !trimmedName.isEmpty, !trimmedUsername.isEmpty {
            return "\(trimmedName) (@\(trimmedUsername))"
        }

        if !trimmedName.isEmpty {
            return trimmedName
        }

        if !trimmedUsername.isEmpty {
            return "@\(trimmedUsername)"
        }

        return "Spotify account"
    }
}

public struct SpotifyLibraryPlaylistSummary: Identifiable, Sendable, Hashable, Codable {
    public var id: String {
        uri
    }

    public var uri: String
    public var name: String
    public var description: String?
    public var ownerUsername: String?
    public var ownerDisplayName: String?
    public var artworkURL: URL?
    public var isPublic: Bool?
    public var timestamp: Date?
    public var format: String?
    public var revision: String?
    public var trackCount: Int?

    public init(
        uri: String,
        name: String,
        description: String? = nil,
        ownerUsername: String? = nil,
        ownerDisplayName: String? = nil,
        artworkURL: URL? = nil,
        isPublic: Bool? = nil,
        timestamp: Date? = nil,
        format: String? = nil,
        revision: String? = nil,
        trackCount: Int? = nil
    ) {
        self.uri = uri
        self.name = name
        self.description = description
        self.ownerUsername = ownerUsername
        self.ownerDisplayName = ownerDisplayName
        self.artworkURL = artworkURL
        self.isPublic = isPublic
        self.timestamp = timestamp
        self.format = format
        self.revision = revision
        self.trackCount = trackCount
    }
}

public struct SpotifyAccountClient: Sendable {
    private let pathfinder: SpotifyPathfinderClient
    private let auth: SpotifyAuthService
    private let transport: any SpotifyTransport
    private let spclient: SpotifySpClient

    public init(
        pathfinder: SpotifyPathfinderClient,
        auth: SpotifyAuthService,
        transport: any SpotifyTransport
    ) {
        self.pathfinder = pathfinder
        self.auth = auth
        self.transport = transport
        self.spclient = SpotifySpClient(auth: auth, transport: transport)
    }

    public func profile() async throws -> SpotifyAccountProfile {
        try await profileAttributes()
    }

    public func profileAttributes() async throws -> SpotifyAccountProfile {
        let data = try await pathfinder.performQuery(operation: .profileAttributes, variables: [:], forceRefresh: true)
        let response = try JSONDecoder().decode(SpotifyAccountProfileAttributesResponse.self, from: data)

        guard let profile = response.data?.me?.profile else {
            throw SpotifySDKError.invalidResponse
        }

        return profile.toDomain()
    }

    public func playlists(limit: Int = 50) async throws -> [SpotifyLibraryPlaylistSummary] {
        let clampedLimit = max(1, limit)
        var summaries: [SpotifyLibraryPlaylistSummary] = []
        var offset = 0
        let batchSize = 50

        while summaries.count < clampedLimit {
            // flatten: playlists inside Spotify folders come back as rows instead of hidden behind a Folder item.
            let page = try await fetchLibrary(filters: ["Playlists"], limit: batchSize, offset: offset, flatten: true)
            summaries.append(contentsOf: page.playlists)

            // Page by raw rows, not playlists: Folder/Liked/NotFound rows are dropped from `playlists`.
            offset += batchSize
            if offset >= (page.totalCount ?? 0) {
                break
            }
        }

        return Array(summaries.prefix(clampedLimit))
    }

    public func fetchLibrary(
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
        try await pathfinder.fetchLibraryPage(
            filters: filters,
            order: order,
            textFilter: textFilter,
            features: features,
            limit: limit,
            offset: offset,
            flatten: flatten,
            expandedFolders: expandedFolders,
            folderUri: folderUri,
            includeFoldersWhenFlattening: includeFoldersWhenFlattening
        )
    }

    /// Artists the user follows, in library order (Recents by default).
    public func followedArtists(limit: Int = 200) async throws -> [SpotifyArtist] {
        var artists: [SpotifyArtist] = []
        var offset = 0
        while artists.count < limit {
            let page = try await fetchLibrary(filters: ["Artists"], limit: 50, offset: offset)
            artists.append(contentsOf: page.artists)
            offset += 50
            if offset >= (page.totalCount ?? 0) {
                break
            }
        }
        return Array(artists.prefix(limit))
    }

    /// Recently played contexts (playlists, albums, artists), newest first.
    public func recentlyPlayed(limit: Int = 50) async throws -> [SpotifyRecentlyPlayedContext] {
        try await spclient.recentlyPlayed(username: profile().username, limit: limit)
    }

    public func likedSongs(offset: Int = 0, limit: Int = 50) async throws -> SpotifyLikedSongsPage {
        try await pathfinder.fetchLibraryTracks(offset: offset, limit: limit)
    }

    private static let defaultUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36"
}

private struct SpotifyAccountProfileAttributesResponse: Decodable {
    let data: SpotifyAccountProfileAttributesData?
}

private struct SpotifyAccountProfileAttributesData: Decodable {
    let me: SpotifyAccountProfileAttributesMe?
}

private struct SpotifyAccountProfileAttributesMe: Decodable {
    let profile: SpotifyAccountProfilePayload?
}

private struct SpotifyAccountProfilePayload: Decodable {
    let avatar: SpotifyAccountAvatar?
    let avatarBackgroundColor: Int?
    let name: String?
    let uri: String?
    let username: String?

    func toDomain() -> SpotifyAccountProfile {
        SpotifyAccountProfile(
            name: name ?? "",
            username: username ?? "",
            uri: uri ?? "",
            avatarImages: avatar?.sources.compactMap { $0.toDomain() } ?? [],
            avatarBackgroundColor: avatarBackgroundColor
        )
    }
}

private struct SpotifyAccountAvatar: Decodable {
    let sources: [SpotifyAccountAvatarSource]
}

private struct SpotifyAccountAvatarSource: Decodable {
    let height: Int?
    let url: String?
    let width: Int?

    func toDomain() -> SpotifyImage? {
        guard let url, let imageURL = URL(string: url) else { return nil }
        return SpotifyImage(url: imageURL, width: width, height: height)
    }
}
