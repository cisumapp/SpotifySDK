import Foundation
import SpotifySDKCore

public struct SpotifyPlaylistClient: Sendable {
	private let pathfinder: SpotifyPathfinderClient

	public init(pathfinder: SpotifyPathfinderClient) {
		self.pathfinder = pathfinder
	}

	public func details(id: String) async throws -> SpotifyPlaylist {
		try await details(uri: "spotify:playlist:\(id)")
	}

	public func details(uri: String, offset: Int = 0, limit: Int = 50) async throws -> SpotifyPlaylist {
		try await pathfinder.fetchPlaylistContents(uri: uri, offset: offset, limit: limit)
	}

	public func addTracksToPlaylist(playlistId: String, trackURIs: [String]) async throws {
		guard !trackURIs.isEmpty else { return }

		let newPosition: [String: Any] = [
			"moveType": "BOTTOM_OF_PLAYLIST",
			"fromUid": NSNull()
		]

		let variables: [String: Any] = [
			"playlistUri": playlistURI(from: playlistId),
			"playlistItemUris": trackURIs,
			"newPosition": newPosition
		]

		_ = try await pathfinder.performQuery(operation: .addToPlaylist, variables: variables)
	}

	public func removeFromPlaylist(playlistId: String, itemUIDs: [String]) async throws {
		guard !itemUIDs.isEmpty else { return }

		let variables: [String: Any] = [
			"playlistUri": playlistURI(from: playlistId),
			"uids": itemUIDs
		]

		_ = try await pathfinder.performQuery(operation: .removeFromPlaylist, variables: variables)
	}

	public func removeFromPlaylist(playlistId: String, items: [SpotifyPlaylistTrack]) async throws {
		try await removeFromPlaylist(playlistId: playlistId, itemUIDs: items.compactMap(\.uid))
	}

	public func moveItemsInPlaylist(playlistId: String, itemUIDs: [String], beforeUid: String? = nil) async throws {
		guard !itemUIDs.isEmpty else { return }

		let newPosition: [String: Any] = [
			"moveType": beforeUid == nil ? "BOTTOM_OF_PLAYLIST" : "BEFORE_UID",
			"fromUid": beforeUid ?? NSNull()
		]

		let variables: [String: Any] = [
			"playlistUri": playlistURI(from: playlistId),
			"uids": itemUIDs,
			"newPosition": newPosition
		]

		_ = try await pathfinder.performQuery(operation: .moveItemsInPlaylist, variables: variables)
	}

	public func moveItemsInPlaylist(playlistId: String, items: [SpotifyPlaylistTrack], beforeUid: String? = nil) async throws {
		try await moveItemsInPlaylist(playlistId: playlistId, itemUIDs: items.compactMap(\.uid), beforeUid: beforeUid)
	}

	public func editPlaylistAttributes(playlistId: String, newName: String? = nil, newDescription: String? = nil) async throws {
		guard newName != nil || newDescription != nil else { return }

		var variables: [String: Any] = [
			"playlistUri": playlistURI(from: playlistId)
		]

		if let newName {
			variables["newName"] = newName
		}

		if let newDescription {
			variables["newDescription"] = newDescription
		}

		_ = try await pathfinder.performQuery(operation: .editPlaylistAttributes, variables: variables)
	}

	private func playlistURI(from playlistId: String) -> String {
		playlistId.hasPrefix("spotify:playlist:") ? playlistId : "spotify:playlist:\(playlistId)"
	}
}
