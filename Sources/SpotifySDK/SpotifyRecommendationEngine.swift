import Foundation
import SpotifySDKCore

public actor SpotifyRecommendationEngine {
    private let pathfinder: SpotifyPathfinderClient
    private let restClient: SpotifyRESTClient
    private let cacheDelegate: SpotifyCacheDelegate?

    public init(
        pathfinder: SpotifyPathfinderClient,
        restClient: SpotifyRESTClient,
        cacheDelegate: SpotifyCacheDelegate? = nil
    ) {
        self.pathfinder = pathfinder
        self.restClient = restClient
        self.cacheDelegate = cacheDelegate
    }

    // MARK: - Core Execution

    /// Generates a radio-like queue of recommended tracks based on a seed track.
    public func generateRecommendations(for seedTrack: SpotifyTrack, limit: Int = 30) async throws -> [SpotifyTrack] {
        // 1. Gather User Taste Profile (from cache if possible). Anonymous sessions have none
        // (/me/top needs a sign-in), so they score on the seed alone.
        // (Asking anyway costs ~5 s to fail.)
        let signedIn = (try? await pathfinder.auth.currentSessionTokens())?.isAnonymous == false
        let topArtists = signedIn ? (try? await getTopArtists()) ?? [] : []
        let topTracks = signedIn ? (try? await getTopTracks()) ?? [] : []

        // 2. Fetch Candidates
        // We use the primary artist of the seed track to get an overview (which contains related artists and their top tracks).
        guard let primaryArtistID = seedTrack.artists.first?.id else {
            return []
        }

        let overview = try await pathfinder.fetchArtistOverview(uri: "spotify:artist:\(primaryArtistID)")

        var candidateTracks: [SpotifyTrack] = []

        // Add the seed artist's top tracks
        candidateTracks.append(contentsOf: overview.topTracks.filter { $0.id != seedTrack.id })

        // Fetch top tracks for related artists to build a wide candidate pool
        // To avoid long load times, we might only fetch the first 3-5 related artists' top tracks
        // Concurrently: one at a time took ~7 s.
        let pathfinder = pathfinder
        await withTaskGroup(of: [SpotifyTrack].self) { group in
            for relatedArtist in overview.relatedArtists.prefix(5) {
                group.addTask {
                    do {
                        return try await pathfinder.fetchArtistOverview(uri: relatedArtist.uri).topTracks
                    } catch {
                        SpotifyLog.debug("Failed to fetch overview for related artist \(relatedArtist.name)")
                        return []
                    }
                }
            }
            for await tracks in group { candidateTracks.append(contentsOf: tracks) }
        }

        // 3. Score Candidates
        var scoredCandidates: [(track: SpotifyTrack, score: Double)] = []

        let userTopArtistIDs = Set(topArtists.map(\.id))
        let userTopTrackIDs = Set(topTracks.map(\.id))

        for track in candidateTracks {
            var score = 0.0

            // Affinity (30%): Is the artist in user's top artists?
            let trackArtistIDs = track.artists.map(\.id)
            let affinityMatch = trackArtistIDs.contains { userTopArtistIDs.contains($0) }
            if affinityMatch { score += 0.30 }

            // Source Relevance (25%): Does it share artists with the seed track?
            let seedArtistIDs = seedTrack.artists.map(\.id)
            let relevanceMatch = trackArtistIDs.contains { seedArtistIDs.contains($0) }
            if relevanceMatch { score += 0.25 }

            // Recency / Familiarity (15%): Is it already a top track for the user?
            if userTopTrackIDs.contains(track.id) {
                score += 0.15
            }

            // (Note: Genre overlap and popularity similarity require full artist/track lookups.
            // For performance, we simplify or use basic heuristics here.)

            // Add a small random jitter to break ties and keep it fresh
            score += Double.random(in: 0 ... 0.05)

            scoredCandidates.append((track, score))
        }

        // 4. Sort by score
        scoredCandidates.sort { $0.score > $1.score }

        // 5. Diversification Filter (Max 3 tracks per artist)
        var finalQueue: [SpotifyTrack] = []
        var artistCounts: [String: Int] = [:]

        for candidate in scoredCandidates {
            guard let primaryID = candidate.track.artists.first?.id else { continue }
            let currentCount = artistCounts[primaryID] ?? 0

            if currentCount < 3 {
                finalQueue.append(candidate.track)
                artistCounts[primaryID] = currentCount + 1
            }

            if finalQueue.count >= limit {
                break
            }
        }

        return finalQueue
    }

    // MARK: - Taste Profile Helpers

    private func getTopArtists() async throws -> [SpotifyArtist] {
        if let cache = try? await cacheDelegate?.getCachedTopArtists(timeRange: "medium_term"), !cache.isEmpty {
            return cache
        }

        let fetched = try await restClient.fetchTopArtists(timeRange: "medium_term", limit: 50)
        try? await cacheDelegate?.saveTopArtists(fetched, timeRange: "medium_term")
        return fetched
    }

    private func getTopTracks() async throws -> [SpotifyTrack] {
        if let cache = try? await cacheDelegate?.getCachedTopTracks(timeRange: "medium_term"), !cache.isEmpty {
            return cache
        }

        let fetched = try await restClient.fetchTopTracks(timeRange: "medium_term", limit: 50)
        try? await cacheDelegate?.saveTopTracks(fetched, timeRange: "medium_term")
        return fetched
    }
}
