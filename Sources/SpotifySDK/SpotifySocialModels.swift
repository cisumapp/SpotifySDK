import Foundation

// MARK: - Blend Response

struct SpotifyBlendResponse: Decodable {
    let playlistUri: String?
    let introStory: SpotifyBlendStory?
    let stories: [SpotifyBlendStory]?
    
    private enum CodingKeys: String, CodingKey {
        case playlistUri = "playlist_uri"
        case introStory = "intro_story"
        case stories
    }
}

struct SpotifyBlendStory: Decodable {
    let storyType: String?
    let title: SpotifyBlendText?
    let subtitle: SpotifyBlendText?
    let body: SpotifyBlendText?
    let image: String?
    let backgroundColor: String?
    let audioUri: String?
    
    private enum CodingKeys: String, CodingKey {
        case storyType = "story_type"
        case title, subtitle, body, image
        case backgroundColor = "background_color"
        case audioUri = "audio_uri"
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

// MARK: - Domain Models

public struct SpotifyBlend: Sendable, Hashable {
    public let playlistURI: String
    public let matchPercentage: Int?
    public let stories: [SpotifyStory]
}

public struct SpotifyStory: Sendable, Hashable {
    public let title: String?
    public let subtitle: String?
    public let body: String?
    public let imageURL: URL?
    public let audioURL: URL?
    public let backgroundColor: String?
}
