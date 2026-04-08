import Foundation

// MARK: - Track Manifest (Playback State)

struct SpotifyTrackManifestResponse: Decodable {
    let stateMachine: SpotifyPlaybackStateMachine?
    
    private enum CodingKeys: String, CodingKey {
        case stateMachine = "state_machine"
    }
}

struct SpotifyPlaybackStateMachine: Decodable {
    let tracks: [SpotifyPlaybackTrack]?
}

struct SpotifyPlaybackTrack: Decodable {
    let metadata: SpotifyPlaybackTrackMetadata?
    let manifest: SpotifyPlaybackManifest?
}

struct SpotifyPlaybackTrackMetadata: Decodable {
    let uri: String?
    let name: String?
    let duration: Int?
}

public struct SpotifyPlaybackManifest: Decodable, Sendable, Hashable {
    public let fileIdsMp4: [SpotifyPlaybackFileId]?
    public let fileIdsMp4Dual: [SpotifyPlaybackFileId]?
    
    private enum CodingKeys: String, CodingKey {
        case fileIdsMp4 = "file_ids_mp4"
        case fileIdsMp4Dual = "file_ids_mp4_dual"
    }
}

public struct SpotifyPlaybackFileId: Decodable, Sendable, Hashable {
    public let fileId: String?
    public let bitrate: Int?
    public let format: String?
    public let audioQuality: String?
    
    private enum CodingKeys: String, CodingKey {
        case fileId = "file_id"
        case bitrate, format
        case audioQuality = "audio_quality"
    }
}

// MARK: - Storage Resolve

struct SpotifyStorageResolveResponse: Decodable {
    let result: String?
    let cdnurl: [String]?
    let fileid: String?
    let ttl: Int?
}

// MARK: - Domain Models

public struct SpotifyTrackStreamingManifest: Sendable, Hashable {
    public let fileId: String
    public let bitrate: Int
    public let format: String
    public let audioQuality: String
}

public struct SpotifyResolvedStreamingURL: Sendable, Hashable {
    public let url: URL
    public let ttl: Int
}
