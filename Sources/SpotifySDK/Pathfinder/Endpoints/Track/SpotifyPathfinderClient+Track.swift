import Foundation
import SpotifySDKCore

public extension SpotifyPathfinderClient {
    func fetchTrack(uri: String) async throws -> SpotifyTrack {
        let data = try await performQuery(operation: SpotifyPathfinderOperation.getTrack, variables: ["uri": uri])
        let response = try decodeResponse(PathfinderTrackResponse.self, from: data, context: "track '\(uri)'")
        guard let track = response.toDomain() else {
            throw SpotifySDKError.invalidResponse
        }
        return track
    }
}
