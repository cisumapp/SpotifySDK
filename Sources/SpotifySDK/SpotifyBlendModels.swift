import Foundation

/// What spclient's `blend-invitation/v3/data-stories` returns for a Blend playlist.
struct SpotifyBlendResponse: Decodable {
    let stories: [SpotifyBlendStory]?
    let introStory: SpotifyBlendStory?

    private enum CodingKeys: String, CodingKey {
        case stories
        case introStory = "intro_story"
    }
}

struct SpotifyBlendStory: Decodable {
    struct Text: Decodable { let text: String? }

    let title: Text?
    let subtitle: Text?
    let body: Text?
    let image: String?
    let backgroundColor: String?
    let audioUri: String?

    private enum CodingKeys: String, CodingKey {
        case title, subtitle, body, image
        case backgroundColor = "background_color"
        case audioUri = "audio_uri"
    }
}

public struct SpotifyBlendStoryCard: Sendable, Hashable {
    public let title: String?
    public let subtitle: String?
    public let body: String?
    public let imageURL: URL?
    public let backgroundColor: String?
}
