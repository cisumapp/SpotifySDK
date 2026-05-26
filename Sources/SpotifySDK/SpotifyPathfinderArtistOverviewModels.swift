import Foundation
import SpotifySDKCore

struct PathfinderArtistOverviewResponse: Decodable {
    let data: ArtistOverviewData?
}

struct ArtistOverviewData: Decodable {
    let artistUnion: ArtistUnion?
}

struct ArtistUnion: Decodable {
    let id: String?
    let name: String?
    let uri: String?
    let profile: ArtistProfile?
    let visuals: ArtistVisuals?
    let relatedContent: ArtistRelatedContent?
}

struct ArtistProfile: Decodable {
    let biography: Biography?
}

struct Biography: Decodable {
    let text: String?
}

struct ArtistVisuals: Decodable {
    let avatarImage: PathfinderTrackAvatarImage?
}

struct ArtistRelatedContent: Decodable {
    let relatedArtists: RelatedArtistsList?
    let topTracks: TopTracksList?
}

struct RelatedArtistsList: Decodable {
    let items: [RelatedArtistItem]?
}

struct RelatedArtistItem: Decodable {
    let id: String?
    let uri: String?
    let profile: ArtistProfile?
    let visuals: ArtistVisuals?
    
    func toDomain() -> SpotifyArtist {
        let name = profile?.biography?.text ?? "" // or name if we had it
        // Since we don't have name mapped from the bare profile, we fallback
        return SpotifyArtist(
            id: id ?? "",
            name: name,
            uri: uri ?? ""
        )
    }
}

struct TopTracksList: Decodable {
    let items: [TopTrackItem]?
}

struct TopTrackItem: Decodable {
    let uid: String?
    let track: PathfinderTrackData?
}

// Re-using PathfinderTrack from PathfinderModels.swift

/// A Domain model for the full Artist Overview
public struct SpotifyArtistOverview: Sendable {
    public var id: String
    public var name: String
    public var biography: String?
    public var topTracks: [SpotifyTrack]
    public var relatedArtists: [SpotifyArtist]
}
