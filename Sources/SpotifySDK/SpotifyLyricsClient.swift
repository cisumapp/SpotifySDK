import Foundation
import SpotifySDKCore

public actor SpotifyLyricsClient {
    private let auth: SpotifyAuthService
    private let transport: any SpotifyTransport
    
    private static let defaultUserAgent = "Spotify/9.0.34.593 iOS/18.4 (iPhone15,3)"

    public init(
        auth: SpotifyAuthService,
        transport: any SpotifyTransport = URLSessionSpotifyTransport()
    ) {
        self.auth = auth
        self.transport = transport
    }

    public func fetchLyrics(trackID: String) async throws -> SpotifyTrackLyrics {
        let cleanID = trackID.replacingOccurrences(of: "spotify:track:", with: "")
        let accessToken = try await auth.currentAccessToken()
        
        let url = URL(string: "https://spclient.wg.spotify.com/color-lyrics/v2/track/\(cleanID)?format=json&market=from_token")!
        
        var headers: [String: String] = [
            "Authorization": "Bearer \(accessToken)",
            "User-Agent": Self.defaultUserAgent,
            "Accept": "application/json",
            "Accept-Language": "en"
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
            throw SpotifySDKError.transportFailed("Lyrics request failed with status \(response.statusCode)")
        }

        let responseModel = try JSONDecoder().decode(SpotifyLyricsResponse.self, from: data)
        
        guard let lyricsData = responseModel.lyrics else {
            throw SpotifySDKError.invalidResponse
        }
        
        let syncType = SpotifyLyricsSyncType(rawValue: lyricsData.syncType ?? "") ?? .unsynced
        let lines = lyricsData.lines?.compactMap { line -> SpotifyLyricLine? in
            guard let startTimeStr = line.startTimeMs,
                  let startTime = Int(startTimeStr),
                  let words = line.words else {
                return nil
            }
            
            let endTime = line.endTimeMs.flatMap(Int.init)
            return SpotifyLyricLine(startTimeMS: startTime, words: words, endTimeMS: endTime)
        } ?? []
        
        return SpotifyTrackLyrics(syncType: syncType, lines: lines)
    }
}
