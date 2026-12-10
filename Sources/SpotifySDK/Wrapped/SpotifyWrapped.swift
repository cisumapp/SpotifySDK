import Foundation

/// A Wrapped recap decoded from the watch-feed response. Only what Spotify states is kept:
/// Wrapped gives ranks and a few totals, not per-item play counts.
public struct SpotifyWrapped: Sendable, Equatable, Codable {
    public struct Item: Sendable, Equatable, Codable {
        public var name: String
        /// Artist for a song or album; "Top 0.8% fan" for an artist card.
        public var subtitle: String?
        public var uri: String?
        public var imageURL: URL?

        public init(name: String, subtitle: String? = nil, uri: String? = nil, imageURL: URL? = nil) {
            self.name = name
            self.subtitle = subtitle
            self.uri = uri
            self.imageURL = imageURL
        }
    }

    public var totalMinutes: Int?
    public var distinctArtists: Int?
    /// All lists are best first.
    public var topSongs: [Item] = []
    public var topArtists: [Item] = []
    public var topAlbums: [Item] = []
    public var topGenres: [String] = []

    public init() {}

    public var isEmpty: Bool { totalMinutes == nil && topSongs.isEmpty && topArtists.isEmpty && topAlbums.isEmpty && topGenres.isEmpty }

    /// The body of `POST /watch-feed-view/v1/feed` for Wrapped (matches what the iOS app sends).
    public static func requestBody(firstPage: String = "minutes-listened-1") -> Data {
        let uri = "spotify:watch-feed:wrapped"
        func param(_ k: String, _ v: String) -> [UInt8] { ProtoWriter.field(99, ProtoWriter.string(1, k) + ProtoWriter.string(2, v)) }
        let bytes = ProtoWriter.string(1, "wrapped")
            + ProtoWriter.field(98, ProtoWriter.field(4, ProtoWriter.string(1, uri)))
            + param("itemId", firstPage) + param("startMuted", "false") + param("loadingPlaceholder", "pageApiDefault")
            + ProtoWriter.field(100, ProtoWriter.string(1, uri))
        return Data(bytes)
    }

    /// Decodes a feed response. Anchored on what each page's data looks like, not on exact field paths,
    /// because Spotify moves the payload under a new year-keyed field every Wrapped. Anything missing stays nil/empty.
    public static func decode(_ data: Data) -> SpotifyWrapped {
        var result = SpotifyWrapped()
        guard let feed = ProtoMessage([UInt8](data)) else { return result }
        let allPages = feed.messages(2).compactMap { page -> (id: String, body: ProtoMessage)? in
            page.message(2)?.string(1).map { (id: $0, body: page) }
        }
        func pages(_ prefix: String) -> [ProtoMessage] { allPages.filter { $0.id.hasPrefix(prefix) }.map(\.body) }

        for page in pages("minutes-listened") where result.totalMinutes == nil {
            result.totalMinutes = yearPayloadVarint(page)
        }
        for page in pages("artist-cards") {
            for m in page.walk() {
                if result.distinctArtists == nil, let template = m.message(1)?.string(1), template.contains("$1"),
                   let count = m.message(2)?.string(1).flatMap({ Int($0.replacingOccurrences(of: ",", with: "")) }) {
                    result.distinctArtists = count
                }
                if let uri = m.string(26), uri.hasPrefix("spotify:artist:"), let name = m.string(1) {
                    result.topArtists.append(Item(
                        name: name,
                        subtitle: m.message(4)?.string(2).map { "Top \($0) fan" },
                        uri: uri,
                        imageURL: m.message(3)?.string(1).flatMap(URL.init)
                    ))
                }
            }
        }
        for page in pages("top-songs") {
            for m in page.walk() {
                guard let uri = m.string(3), uri.hasPrefix("spotify:track:"), let title = m.string(1), let artist = m.string(2) else { continue }
                result.topSongs.append(Item(name: title, subtitle: artist, uri: uri, imageURL: m.string(4).flatMap(URL.init)))
            }
        }
        for page in pages("top-albums") {
            var ranked: [(rank: Int, item: Item)] = []
            for m in page.walk() {
                guard let line = m.string(9), line.hasPrefix("Ranked "),
                      let rank = Int(line.dropFirst(7).prefix { $0.isNumber }),
                      let name = m.message(2)?.message(6)?.message(1)?.string(1) else { continue }
                ranked.append((rank, Item(
                    name: name,
                    subtitle: m.message(3)?.message(6)?.message(1)?.string(1),
                    uri: nil,
                    imageURL: m.message(4)?.string(1).flatMap(URL.init)
                )))
            }
            result.topAlbums += ranked.sorted { $0.rank < $1.rank }.map(\.item)
        }
        for page in pages("top-genre") {
            for m in page.walk() {
                if let name = m.message(2)?.message(5)?.message(1)?.string(1), !m.messages(3).isEmpty { result.topGenres.append(name) }
            }
        }
        result.topSongs = unique(result.topSongs) { $0.uri }
        result.topArtists = unique(result.topArtists) { $0.uri }
        result.topAlbums = unique(result.topAlbums) { $0.name + "|" + ($0.subtitle ?? "") }
        result.topGenres = unique(result.topGenres) { $0 }
        return result
    }

    /// First varint `f1` of the page's year-keyed payload (`f6.<year>.<kind>.f1`).
    private static func yearPayloadVarint(_ page: ProtoMessage) -> Int? {
        guard let content = page.message(2)?.message(6) else { return nil }
        for field in content.fields where field.number >= 100 {
            guard let year = field.bytes.flatMap(ProtoMessage.init) else { continue }
            for kind in year.fields.compactMap({ $0.bytes.flatMap(ProtoMessage.init) }) {
                if let v = kind.varint(1) { return Int(v) }
            }
        }
        return nil
    }

    private static func unique<T, K: Hashable>(_ items: [T], key: (T) -> K) -> [T] {
        var seen = Set<K>()
        return items.filter { seen.insert(key($0)).inserted }
    }
}
