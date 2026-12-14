import Foundation

/// What spclient's `blend-invitation/v3/data-stories` returns for a Blend playlist. The intro story
/// has two title/subtitle pairs; the others have one, and the last carries a "Go to your Blend" button.
struct SpotifyBlendResponse: Decodable {
    let stories: [SpotifyBlendStory]?
    let introStory: SpotifyBlendIntro?

    private enum CodingKeys: String, CodingKey {
        case stories
        case introStory = "intro_story"
    }
}

struct SpotifyBlendText: Decodable {
    let text: String?
    let textColor: String?

    private enum CodingKeys: String, CodingKey {
        case text
        case textColor = "text_color"
    }
}

struct SpotifyBlendIntro: Decodable {
    let title1: SpotifyBlendText?
    let subtitle1: SpotifyBlendText?
    let title2: SpotifyBlendText?
    let subtitle2: SpotifyBlendText?
    let backgroundColor: String?

    private enum CodingKeys: String, CodingKey {
        case title1, subtitle1, title2, subtitle2
        case backgroundColor = "background_color"
    }
}

struct SpotifyBlendStory: Decodable {
    struct Button: Decodable {
        let storyText: SpotifyBlendText?
        private enum CodingKeys: String, CodingKey { case storyText = "story_text" }
    }

    let title: SpotifyBlendText?
    let subtitle: SpotifyBlendText?
    let body: SpotifyBlendText?
    let button: Button?
    let image: String?
    let backgroundColor: String?

    private enum CodingKeys: String, CodingKey {
        case title, subtitle, body, button, image
        case backgroundColor = "background_color"
    }
}

public struct SpotifyBlendStoryCard: Sendable, Hashable {
    public let title: String?
    public let subtitle: String?
    public let body: String?
    public let imageURL: URL?
    public let backgroundColor: String?
    public let textColor: String?
}
