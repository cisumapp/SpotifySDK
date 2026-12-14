import Foundation
import SpotifySDKCore

/// JSON endpoints on spclient.wg.spotify.com that the web player calls with its web token
/// (lyrics, recently played). Most spclient endpoints speak protobuf; these answer JSON when
/// asked with `Accept: application/json` / `format=json`.
public actor SpotifySpClient {
    private let executor: SpotifyRequestExecutor
    private let baseURL = URL(string: "https://spclient.wg.spotify.com")!

    public init(
        auth: SpotifyAuthService,
        transport: any SpotifyTransport = URLSessionSpotifyTransport()
    ) {
        self.executor = SpotifyRequestExecutor(auth: auth, transport: transport)
    }

    /// Time-synced lyrics for a track (Musixmatch via Spotify). `nil` when the track has none.
    public func lyrics(trackID: String) async throws -> SpotifyLyrics? {
        let id = trackID.replacingOccurrences(of: "spotify:track:", with: "")
        guard let data = try await get(
            "color-lyrics/v2/track/\(id)",
            query: ["format": "json", "vocalRemoval": "false", "market": "from_token"]
        ) else { return nil }
        return try JSONDecoder().decode(LyricsResponse.self, from: data).lyrics.toDomain()
    }

    /// The data stories Spotify makes for a Blend playlist (intro first). Empty when the playlist is
    /// not a Blend: spclient answers 404 and `get` turns that into `nil`.
    public func blendStories(playlistID: String) async throws -> [SpotifyBlendStoryCard] {
        let id = playlistID.replacingOccurrences(of: "spotify:playlist:", with: "")
        guard let data = try await get("blend-invitation/v3/data-stories/\(id)", query: [:]) else { return [] }
        let response = try JSONDecoder().decode(SpotifyBlendResponse.self, from: data)
        let intro = response.introStory.map {
            SpotifyBlendStoryCard(
                title: $0.title1?.text, subtitle: $0.subtitle1?.text,
                body: $0.title2?.text ?? $0.subtitle2?.text,
                imageURL: nil, backgroundColor: $0.backgroundColor, textColor: $0.title1?.textColor
            )
        }
        let rest = (response.stories ?? []).map {
            SpotifyBlendStoryCard(
                title: $0.title?.text, subtitle: $0.subtitle?.text,
                body: $0.body?.text ?? $0.button?.storyText?.text,
                imageURL: $0.image.flatMap(URL.init(string:)),
                backgroundColor: $0.backgroundColor, textColor: $0.title?.textColor
            )
        }
        return (intro.map { [$0] } ?? []) + rest
    }

    /// Contexts (playlists, albums, artists…) the user played recently, newest first.
    /// The path needs the real username; `me` / `@me` answer 403.
    public func recentlyPlayed(username: String, limit: Int = 50) async throws -> [SpotifyRecentlyPlayedContext] {
        guard let data = try await get(
            "recently-played/v3/user/\(username)/recently-played",
            query: ["format": "json", "offset": "0", "limit": String(limit), "filter": "default", "market": "from_token"]
        ) else { return [] }
        return try JSONDecoder().decode(RecentlyPlayedResponse.self, from: data).playContexts.map {
            SpotifyRecentlyPlayedContext(
                uri: $0.uri,
                lastPlayedAt: Date(timeIntervalSince1970: Double($0.lastPlayedTime) / 1000),
                lastPlayedTrackURI: $0.lastPlayedTrackUri
            )
        }
    }

    /// The Wrapped story feed, decoded. Same endpoint the iOS app uses; whether Spotify serves it to a
    /// web-player token is unverified. Empty result when no Wrapped is live.
    public func wrapped() async throws -> SpotifyWrapped {
        let url = baseURL.appendingPathComponent("watch-feed-view/v1/feed")
        let body = SpotifyWrapped.requestBody()
        let data = try await executor.send(label: "spclient wrapped feed") { tokens in
            var headers = [
                "Authorization": "Bearer \(tokens.accessToken.value)",
                "Accept": "application/protobuf",
                "Content-Type": "application/protobuf",
                "App-Platform": "WebPlayer",
            ]
            if let clientToken = tokens.clientToken?.value { headers["client-token"] = clientToken }
            return SpotifyHTTPRequest(url: url, method: .post, headers: headers, body: body).urlRequest()
        }
        return SpotifyWrapped.decode(data)
    }

    /// GET returning the body, or `nil` on 404 (spclient's "nothing here").
    private func get(_ path: String, query: [String: String]) async throws -> Data? {
        var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        let url = components.url!
        do {
            return try await executor.send(label: "spclient \(path)") { tokens in
                var headers = [
                    "Authorization": "Bearer \(tokens.accessToken.value)",
                    "Accept": "application/json",
                    "App-Platform": "WebPlayer",
                ]
                if let clientToken = tokens.clientToken?.value {
                    headers["client-token"] = clientToken
                }
                return SpotifyHTTPRequest(url: url, method: .get, headers: headers).urlRequest()
            }
        } catch let SpotifySDKError.transportFailed(message) where message.hasSuffix("HTTP 404") {
            // ponytail: executor reports status only in the message; give it a status case if more callers need this.
            return nil
        }
    }
}

// MARK: - Models

public struct SpotifyLyrics: Sendable, Hashable {
    public struct Line: Sendable, Hashable {
        public var startMS: Int
        public var words: String
    }

    /// "LINE_SYNCED", "SYLLABLE_SYNCED" or "UNSYNCED" (then every `startMS` is 0).
    public var syncType: String
    public var language: String?
    public var providerName: String?
    public var lines: [Line]

    public var isSynced: Bool { syncType != "UNSYNCED" }
}

public struct SpotifyRecentlyPlayedContext: Sendable, Hashable {
    public var uri: String
    public var lastPlayedAt: Date
    public var lastPlayedTrackURI: String?
}

private struct LyricsResponse: Decodable {
    struct Lyrics: Decodable {
        struct Line: Decodable {
            let startTimeMs: String
            let words: String
        }

        let syncType: String
        let language: String?
        let providerDisplayName: String?
        let lines: [Line]

        func toDomain() -> SpotifyLyrics {
            SpotifyLyrics(
                syncType: syncType,
                language: language,
                providerName: providerDisplayName,
                lines: lines.map { .init(startMS: Int($0.startTimeMs) ?? 0, words: $0.words) }
            )
        }
    }

    let lyrics: Lyrics
}

private struct RecentlyPlayedResponse: Decodable {
    struct Context: Decodable {
        let uri: String
        let lastPlayedTime: Int64
        let lastPlayedTrackUri: String?
    }

    let playContexts: [Context]
}
