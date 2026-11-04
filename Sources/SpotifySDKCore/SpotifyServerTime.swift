import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
/// Abstracts "current time" so the token provider can be tested without network.
public protocol SpotifyTimeProvider: Sendable {
    func now() async -> Date
}

/// Server-time source for TOTP generation. Spotify validates the TOTP against *its* clock, so a
/// drifting device clock would break token refresh. This fetches `open.spotify.com/api/server-time`
/// once, caches the offset vs the local clock, and applies it — falling back to the local clock.
public actor SpotifyServerTimeClient: SpotifyTimeProvider {
    private let session: URLSession
    private var offset: TimeInterval = 0          // serverNow - localNow
    private var lastSyncedAt: Date?
    private let resyncInterval: TimeInterval = 30 * 60

    public init(session: URLSession = .shared) {
        self.session = session
    }

    /// Server-corrected current time. Re-syncs at most every 30 minutes.
    public func now() async -> Date {
        if let lastSyncedAt, Date().timeIntervalSince(lastSyncedAt) < resyncInterval {
            return Date().addingTimeInterval(offset)
        }
        await sync()
        return Date().addingTimeInterval(offset)
    }

    private func sync() async {
        guard let url = URL(string: "https://open.spotify.com/api/server-time") else { return }
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200 ... 299).contains(http.statusCode) else { return }
            // Response shape: { "serverTime": <seconds> }
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let serverSeconds = (json["serverTime"] as? Double) ?? (json["serverTime"] as? Int).map(Double.init)
            else { return }
            offset = serverSeconds - Date().timeIntervalSince1970
            lastSyncedAt = Date()
            SpotifyLog.debug("ServerTime synced offset=\(String(format: "%.1f", offset))s")
        } catch {
            // Keep prior offset / local clock on failure.
            SpotifyLog.debug("ServerTime sync failed: \(error.localizedDescription)")
        }
    }
}
