import Foundation

// MARK: - Lyrics Response

struct SpotifyLyricsResponse: Decodable {
    let lyrics: SpotifyLyricsData?
}

struct SpotifyLyricsData: Decodable {
    let syncType: String?
    let lines: [SpotifyLyricsLine]?
}

struct SpotifyLyricsLine: Decodable {
    let startTimeMs: String?
    let words: String?
    let syllables: [String]?
    let endTimeMs: String?
}

// MARK: - Domain Models

public enum SpotifyLyricsSyncType: String, Sendable, Hashable {
    case unsynced = "UNSYNCED"
    case lineSynced = "LINE_SYNCED"
    case syllableSynced = "SYLLABLE_SYNCED"
}

public struct SpotifyLyricLine: Sendable, Hashable {
    public let startTimeMS: Int
    public let words: String
    public let endTimeMS: Int?
    
    public init(startTimeMS: Int, words: String, endTimeMS: Int? = nil) {
        self.startTimeMS = startTimeMS
        self.words = words
        self.endTimeMS = endTimeMS
    }
}

public struct SpotifyTrackLyrics: Sendable, Hashable {
    public let syncType: SpotifyLyricsSyncType
    public let lines: [SpotifyLyricLine]
    
    public init(syncType: SpotifyLyricsSyncType, lines: [SpotifyLyricLine]) {
        self.syncType = syncType
        self.lines = lines
    }
}
