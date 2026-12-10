import Foundation
import Testing
@testable import SpotifySDK

/// Offline: the documented /me/player/recently-played shape (hand-built, not a live capture).
struct RecentlyPlayedDecodingTests {
    @Test func decodesTracksWithPlayedAt() throws {
        let json = """
        {"items":[
          {"track":{"id":"t1","name":"Song","uri":"spotify:track:t1","artists":[{"id":"a1","name":"Artist","uri":"spotify:artist:a1"}],
                    "duration_ms":200000,"explicit":false},
           "played_at":"2026-12-10T12:34:56.789Z","context":null},
          {"track":{"id":"t2","name":"Other","uri":"spotify:track:t2","artists":[],"duration_ms":1000,"explicit":false},
           "played_at":"2026-12-10T12:00:00Z"}
        ]}
        """
        let played = try SpotifyRESTClient.decodeRecentlyPlayed(Data(json.utf8))
        #expect(played.map(\.track.id) == ["t1", "t2"])
        #expect(played[0].playedAt.timeIntervalSince1970 == 1_796_906_096.789)
        #expect(played[1].playedAt.timeIntervalSince1970 == 1_796_904_000)
    }
}
