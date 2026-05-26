import Foundation
import SpotifySDKCore

/// A protocol for the main app to implement local caching (e.g., using SwiftData).
/// This prevents rate-limiting and preserves Spotify data across offline sessions.
public protocol SpotifyCacheDelegate: Sendable {
    
    // MARK: - Profile
    
    /// Retrieve the cached account profile.
    func getCachedProfile() async throws -> SpotifyAccountProfile?
    
    /// Save the account profile.
    func saveProfile(_ profile: SpotifyAccountProfile) async throws
    
    // MARK: - Top Tracks
    
    /// Retrieve cached top tracks for a specific time range.
    func getCachedTopTracks(timeRange: String) async throws -> [SpotifyTrack]?
    
    /// Save top tracks for a specific time range.
    func saveTopTracks(_ tracks: [SpotifyTrack], timeRange: String) async throws
    
    // MARK: - Top Artists
    
    /// Retrieve cached top artists for a specific time range.
    func getCachedTopArtists(timeRange: String) async throws -> [SpotifyArtist]?
    
    /// Save top artists for a specific time range.
    func saveTopArtists(_ artists: [SpotifyArtist], timeRange: String) async throws
    
    // MARK: - Generic Library
    
    /// Retrieve cached playlists.
    func getCachedLibraryPlaylists() async throws -> [SpotifyLibraryPlaylistSummary]?
    
    /// Save playlists.
    func saveLibraryPlaylists(_ playlists: [SpotifyLibraryPlaylistSummary]) async throws
    
    /// Clear all cached Spotify data (e.g., upon logout).
    func clearAll() async throws
}
