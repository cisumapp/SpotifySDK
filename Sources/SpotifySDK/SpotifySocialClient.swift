import Foundation
import SpotifySDKCore

public actor SpotifySocialClient {
    private let auth: SpotifyAuthService
    private let transport: any SpotifyTransport
    
    private static let defaultUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36"

    public init(
        auth: SpotifyAuthService,
        transport: any SpotifyTransport = URLSessionSpotifyTransport()
    ) {
        self.auth = auth
        self.transport = transport
    }

    /// Fetches the data stories for a Blend playlist.
    public func fetchBlend(playlistID: String) async throws -> SpotifyBlend {
        let cleanID = playlistID.replacingOccurrences(of: "spotify:playlist:", with: "")
        let accessToken = try await auth.currentAccessToken()
        
        let url = URL(string: "https://gae2-spclient.spotify.com/blend-invitation/v3/data-stories/\(cleanID)")!
        
        var headers: [String: String] = [
            "Authorization": "Bearer \(accessToken)",
            "User-Agent": Self.defaultUserAgent,
            "Accept": "application/json"
        ]
        
        if let clientToken = try? await auth.currentClientToken() {
            headers["client-token"] = clientToken
        }

        let request = SpotifyHTTPRequest(
            url: url,
            method: .get,
            headers: headers
        )

        let (data, response) = try await transport.send(request.urlRequest())
        
        guard response.isSuccess else {
            throw SpotifySDKError.transportFailed("Blend request failed with status \(response.statusCode)")
        }

        let responseModel = try JSONDecoder().decode(SpotifyBlendResponse.self, from: data)
        
        let stories = (responseModel.stories ?? []).map { story -> SpotifyStory in
            SpotifyStory(
                title: story.title?.text,
                subtitle: story.subtitle?.text,
                body: story.body?.text,
                imageURL: story.image.flatMap(URL.init(string:)),
                audioURL: story.audioUri.flatMap(URL.init(string:)),
                backgroundColor: story.backgroundColor
            )
        }
        
        return SpotifyBlend(
            playlistURI: responseModel.playlistUri ?? playlistID,
            matchPercentage: nil, // Can be parsed from title/subtitle if needed
            stories: stories
        )
    }
}
