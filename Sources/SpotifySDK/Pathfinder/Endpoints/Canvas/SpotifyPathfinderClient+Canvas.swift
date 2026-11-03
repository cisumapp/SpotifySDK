import Foundation
import SpotifySDKCore

public extension SpotifyPathfinderClient {
    /// The track's Canvas video (an MP4), the way the web player asks for it; `nil` when the
    /// track has none.
    func canvasURL(trackID: String) async throws -> URL? {
        let data = try await performQuery(operation: .canvas, variables: ["uri": "spotify:track:\(trackID)"])
        let response = try JSONDecoder().decode(CanvasResponse.self, from: data)
        return response.data?.trackUnion?.canvas?.url.flatMap(URL.init(string:))
    }
}

private struct CanvasResponse: Decodable {
    struct Payload: Decodable { let trackUnion: Track? }
    struct Track: Decodable { let canvas: Canvas? }
    struct Canvas: Decodable { let url: String? }
    let data: Payload?
}
