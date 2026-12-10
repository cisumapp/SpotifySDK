import Foundation
import Testing
@testable import SpotifySDK

/// Feed built to the field layout observed in a real 2026 Wrapped response, with invented content.
struct SpotifyWrappedTests {
    private typealias W = ProtoWriter
    private func s(_ n: Int, _ v: String) -> [UInt8] { W.string(n, v) }
    private func m(_ n: Int, _ parts: [UInt8]...) -> [UInt8] { W.field(n, parts.flatMap { $0 }) }
    private func v(_ n: Int, _ value: Int) -> [UInt8] { W.varint(n << 3) + W.varint(value) }
    private func page(_ id: String, _ content: [UInt8]) -> [UInt8] { m(2, s(1, "type"), m(2, s(1, id), m(6, s(1, id), content))) }

    private var feed: Data {
        let minutes = page("minutes-listened-2", m(2026, m(21, v(1, 22291), m(2, v(8, 1)))))
        func artist(_ name: String, _ uri: String, _ fan: String) -> [UInt8] {
            m(3, s(1, name), m(3, s(1, "https://i.scdn.co/image/\(name)")), m(4, s(1, "TOP FAN %"), s(2, fan)), s(26, uri))
        }
        let artists = page("artist-cards-2", m(2026, m(16, artist("Alpha", "spotify:artist:a", "0.8%"), artist("Beta", "spotify:artist:b", "2%"))))
        let count = page("artist-cards-1", m(2026, m(15, m(1, m(7, m(1, s(1, "You listened to $1 artists")), m(2, s(1, "1,233")))))))
        func song(_ t: String, _ a: String, _ id: String) -> [UInt8] { m(2, m(5, m(7, s(1, t), s(2, a), s(3, "spotify:track:\(id)"), s(4, "https://i.scdn.co/image/\(id)")))) }
        let songs = page("top-songs-1", m(2026, m(22, song("One", "A", "1"), song("Two", "B", "2"), song("One", "A", "1"))))
        func album(_ rank: Int, _ name: String, _ artist: String) -> [UInt8] {
            m(1, m(2, m(6, m(1, s(1, name)))), m(3, m(6, m(1, s(1, artist)))), m(4, s(1, "https://i.scdn.co/image/\(name)")), s(9, "Ranked \(rank), \(name) by \(artist). Fun fact."))
        }
        let albums = page("top-albums-2", m(2026, m(2, album(2, "Second", "Y"), album(1, "First", "X"))))
        func genre(_ name: String) -> [UInt8] { m(3, m(2, m(5, m(1, s(1, name)))), m(3, s(1, "x"), s(2, "y"))) }
        let genres = page("top-genre-2", m(2026, m(6, genre("Desi Pop"), genre("Bedroom Pop"))))
        return Data(minutes + count + artists + songs + albums + genres)
    }

    @Test func decodesEveryList() {
        let w = SpotifyWrapped.decode(feed)
        #expect(w.totalMinutes == 22291)
        #expect(w.distinctArtists == 1233)
        #expect(w.topArtists.map(\.name) == ["Alpha", "Beta"])
        #expect(w.topArtists.first?.subtitle == "Top 0.8% fan")
        #expect(w.topArtists.first?.uri == "spotify:artist:a")
        #expect(w.topSongs.map(\.name) == ["One", "Two"]) // repeat dropped
        #expect(w.topSongs.first?.subtitle == "A")
        #expect(w.topAlbums.map(\.name) == ["First", "Second"]) // ranked, not shown, order
        #expect(w.topAlbums.first?.subtitle == "X")
        #expect(w.topGenres == ["Desi Pop", "Bedroom Pop"])
    }

    @Test func garbageIsEmptyNotACrash() {
        #expect(SpotifyWrapped.decode(Data([0xff, 0xff, 0x01])).isEmpty)
        #expect(SpotifyWrapped.decode(Data()).isEmpty)
    }

    /// Byte-for-byte what the iOS app sent (captured request, no credentials in the body).
    @Test func requestMatchesCapturedBody() {
        let hex = "0a07777261707065649206 1e221c0a1a73706f746966793a77617463682d666565643a77726170706564 9a061c0a066974656d4964 12126d696e757465732d6c697374656e65642d31 9a06130a0a73746172744d75746564 1205 66616c7365 9a06240a126c6f6164696e67506c616365686f6c646572120e7061676541706944656661756c74 a2061c0a1a73706f746966793a77617463682d666565643a77726170706564".replacingOccurrences(of: " ", with: "")
        let expected = stride(from: 0, to: hex.count, by: 2).map { i -> UInt8 in
            let a = hex.index(hex.startIndex, offsetBy: i)
            return UInt8(hex[a ..< hex.index(a, offsetBy: 2)], radix: 16)!
        }
        #expect([UInt8](SpotifyWrapped.requestBody()) == expected)
    }

    /// Optional local check against a real response: WRAPPED_FIXTURE=/path/to/watch-feed-view.pb swift test
    @Test func realCaptureIfProvided() throws {
        guard let path = ProcessInfo.processInfo.environment["WRAPPED_FIXTURE"] else { return }
        let w = SpotifyWrapped.decode(try Data(contentsOf: URL(fileURLWithPath: path)))
        print("WRAPPED minutes=\(String(describing: w.totalMinutes)) artistsCount=\(String(describing: w.distinctArtists)) songs=\(w.topSongs.count) artists=\(w.topArtists.count) albums=\(w.topAlbums.count) genres=\(w.topGenres.count)")
        print("WRAPPED songs:", w.topSongs.map(\.name), "artists:", w.topArtists.map(\.name), "albums:", w.topAlbums.map(\.name), "genres:", w.topGenres)
        if let out = ProcessInfo.processInfo.environment["WRAPPED_JSON_OUT"] { try JSONEncoder().encode(w).write(to: URL(fileURLWithPath: out)) }
        #expect(!w.isEmpty)
    }
}
