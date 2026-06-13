import Foundation
import SpotifySDKCore

/// A client for fetching data from Spotify's official REST API endpoints (v1).
/// Primarily used as a reliable fallback for Top Tracks and Top Artists,
/// which are heavily rate-limited or inconsistent via Pathfinder (GraphQL).
public actor SpotifyRESTClient {
    private let auth: SpotifyAuthService
    private let transport: any SpotifyTransport
    private let baseURL = URL(string: "https://api.spotify.com/v1")!

    public init(
        auth: SpotifyAuthService,
        transport: any SpotifyTransport = URLSessionSpotifyTransport()
    ) {
        self.auth = auth
        self.transport = transport
    }

    // MARK: - Core Execution

    private func performRequest(path: String, queryItems: [URLQueryItem]) async throws -> Data {
        let tokens = try await auth.currentSessionTokens()

        var urlComponents = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        urlComponents.queryItems = queryItems

        guard let url = urlComponents.url else {
            throw SpotifySDKError.invalidResponse
        }

        let headers: [String: String] = [
            "Authorization": "Bearer \(tokens.accessToken.value)",
            "Accept": "application/json",
            "Content-Type": "application/json",
        ]

        let request = SpotifyHTTPRequest(
            url: url,
            method: .get,
            headers: headers,
            body: nil
        )

        let (data, response) = try await transport.send(request.urlRequest())

        guard response.isSuccess else {
            let status = response.statusCode
            if status == 429 {
                // Rate limited
                let retryAfter = Int(response.headers["Retry-After"] ?? "0") ?? 60
                SpotifyLog.debug("REST API Rate Limited on \(path). Retry after \(retryAfter)s.")
                // For a robust implementation, the caller can catch this and handle cooldowns.
                throw SpotifySDKError.transportFailed("Rate limited. Retry after \(retryAfter)s.")
            } else if status == 401 {
                throw SpotifySDKError.tokenExpired
            } else {
                throw SpotifySDKError.transportFailed("REST API returned status \(status) for \(path)")
            }
        }

        return data
    }

    private nonisolated func decodeResponse<T: Decodable>(
        _: T.Type,
        from data: Data,
        context: String
    ) throws -> T {
        do {
            let decoder = JSONDecoder()
            return try decoder.decode(T.self, from: data)
        } catch {
            SpotifyLog.debug(" [SpotifyREST] Decoding failed for \(context). Error: \(error)")
            throw error
        }
    }

    // MARK: - API Methods

    /// Fetches the current user's top tracks.
    /// - Parameters:
    ///   - timeRange: "short_term" (4 weeks), "medium_term" (6 months), or "long_term" (all time).
    ///   - limit: Number of items to return (max 50).
    public func fetchTopTracks(timeRange: String = "short_term", limit: Int = 50) async throws -> [SpotifyTrack] {
        let queryItems = [
            URLQueryItem(name: "time_range", value: timeRange),
            URLQueryItem(name: "limit", value: String(limit)),
        ]

        let data = try await performRequest(path: "me/top/tracks", queryItems: queryItems)
        let page = try decodeResponse(RESTPagingResponse<RESTTrack>.self, from: data, context: "top tracks")

        return page.items.map { $0.toDomain() }
    }

    /// Fetches the current user's top artists.
    /// - Parameters:
    ///   - timeRange: "short_term" (4 weeks), "medium_term" (6 months), or "long_term" (all time).
    ///   - limit: Number of items to return (max 50).
    public func fetchTopArtists(timeRange: String = "short_term", limit: Int = 50) async throws -> [SpotifyArtist] {
        let queryItems = [
            URLQueryItem(name: "time_range", value: timeRange),
            URLQueryItem(name: "limit", value: String(limit)),
        ]

        let data = try await performRequest(path: "me/top/artists", queryItems: queryItems)
        let page = try decodeResponse(RESTPagingResponse<RESTArtist>.self, from: data, context: "top artists")

        return page.items.map { $0.toDomain() }
    }

    /// Fetches new album releases.
    public func fetchNewReleases(limit: Int = 50) async throws -> [SpotifyAlbum] {
        let queryItems = [
            URLQueryItem(name: "limit", value: String(limit)),
        ]

        let data = try await performRequest(path: "browse/new-releases", queryItems: queryItems)
        let response = try decodeResponse(RESTNewReleasesResponse.self, from: data, context: "new releases")

        return response.albums.items.map { $0.toDomain() }
    }

    /// Fetches a single track by ID.
    public func fetchTrack(id: String) async throws -> SpotifyTrack {
        let data = try await performRequest(path: "tracks/\(id)", queryItems: [])
        let response = try decodeResponse(RESTTrack.self, from: data, context: "track \(id)")
        return response.toDomain()
    }
}

// MARK: - Internal REST DTOs

private struct RESTNewReleasesResponse: Decodable {
    let albums: RESTPagingResponse<RESTAlbum>
}

private struct RESTPagingResponse<T: Decodable>: Decodable {
    let items: [T]
}

private struct RESTImage: Decodable {
    let url: String
    let height: Int?
    let width: Int?

    func toDomain() -> SpotifyImage {
        SpotifyImage(url: URL(string: url) ?? URL(fileURLWithPath: ""), width: width, height: height)
    }
}

private struct RESTArtist: Decodable {
    let id: String
    let name: String
    let uri: String
    let href: String?
    let images: [RESTImage]?
    let genres: [String]?
    let popularity: Int?

    func toDomain() -> SpotifyArtist {
        SpotifyArtist(
            id: id,
            name: name,
            href: href.flatMap(URL.init),
            uri: uri,
            images: images?.map { $0.toDomain() } ?? [],
            genres: genres ?? [],
            popularity: popularity
        )
    }
}

private struct RESTAlbum: Decodable {
    let id: String
    let name: String
    let uri: String
    let href: String?
    let album_type: String
    let artists: [RESTArtist]
    let images: [RESTImage]?
    let total_tracks: Int?
    let release_date: String?

    func toDomain() -> SpotifyAlbum {
        SpotifyAlbum(
            id: id,
            name: name,
            href: href.flatMap(URL.init),
            uri: uri,
            albumType: album_type,
            artists: artists.map { $0.toDomain() },
            images: images?.map { $0.toDomain() } ?? [],
            totalTracks: total_tracks ?? 0,
            releaseDate: release_date
        )
    }
}

private struct RESTTrack: Decodable {
    let id: String
    let name: String
    let uri: String
    let href: String?
    let artists: [RESTArtist]
    let album: RESTAlbum?
    let duration_ms: Int
    let preview_url: String?
    let explicit: Bool
    let disc_number: Int?
    let track_number: Int?
    let is_local: Bool?
    let external_ids: [String: String]?

    func toDomain() -> SpotifyTrack {
        SpotifyTrack(
            id: id,
            name: name,
            href: href.flatMap(URL.init),
            uri: uri,
            artists: artists.map { $0.toDomain() },
            album: album?.toDomain(),
            durationMS: duration_ms,
            previewURL: preview_url.flatMap(URL.init),
            isExplicit: explicit,
            discNumber: disc_number,
            trackNumber: track_number,
            isLocal: is_local,
            externalIDs: external_ids
        )
    }
}
