import Foundation
import SpotifySDKCore

public actor SpotifyStreamingClient {
    private let auth: SpotifyAuthService
    private let transport: any SpotifyTransport
    
    private static let defaultUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/147.0.0.0 Safari/537.36"
    
    private var isRegistered = false

    public init(
        auth: SpotifyAuthService,
        transport: any SpotifyTransport = URLSessionSpotifyTransport()
    ) {
        self.auth = auth
        self.transport = transport
    }

    /// Fetches the playback manifest for a track, which includes the file IDs.
    public func fetchPlaybackManifest(trackURI: String, deviceId: String) async throws -> SpotifyPlaybackManifest {
        // 1. Ensure device is registered
        if !isRegistered {
            try await registerDevice(deviceId: deviceId)
            isRegistered = true
        }
        
        let accessToken = try await auth.currentAccessToken()
        
        let url = URL(string: "https://gae2-spclient.spotify.com/track-playback/v1/devices/\(deviceId)/state")!
        
        // Use the plural seq_nums and include track load command
        let payload: [String: Any] = [
            "seq_nums": [0],
            "state_ref": [
                "paused": true
            ],
            "sub_state": [
                "playback_speed": 1,
                "position": 0,
                "duration": 0,
                "media_type": "AUDIO",
                "bitrate": 128000,
                "audio_quality": "HIGH",
                "format": 10,
                "is_video_on": false
            ],
            "tracks": [
                [
                    "metadata": [
                        "uri": trackURI
                    ]
                ]
            ],
            "debug_source": "init"
        ]
        
        let body = try JSONSerialization.data(withJSONObject: payload)
        
        var headers: [String: String] = [
            "Authorization": "Bearer \(accessToken)",
            "Content-Type": "application/json",
            "User-Agent": Self.defaultUserAgent,
            "Origin": "https://open.spotify.com",
            "Referer": "https://open.spotify.com/"
        ]
        
        if let clientToken = try? await auth.currentClientToken() {
            headers["client-token"] = clientToken
        }

        let request = SpotifyHTTPRequest(
            url: url,
            method: .put,
            headers: headers,
            body: body
        )

        if let bodyString = String(data: body, encoding: .utf8) {
            print("🚀 [SpotifyStreaming] PUT Manifest Request:")
            print("URL: \(url.absoluteString)")
            print("Headers: \(headers)")
            print("Body: \(bodyString)")
        }

        let (data, response) = try await transport.send(request.urlRequest())
        
        if let responseString = String(data: data, encoding: .utf8) {
            print("📥 [SpotifyStreaming] PUT Manifest Response (\(response.statusCode)):")
            print(responseString)
        }
        
        guard response.isSuccess else {
            let errorMsg = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw SpotifySDKError.transportFailed("Manifest request failed (\(response.statusCode)): \(errorMsg)")
        }

        let responseModel = try JSONDecoder().decode(SpotifyTrackManifestResponse.self, from: data)
        
        guard let tracks = responseModel.stateMachine?.tracks,
              let track = tracks.first(where: { $0.metadata?.uri == trackURI }) ?? tracks.first,
              let manifest = track.manifest else {
            throw SpotifySDKError.invalidResponse
        }
        
        return manifest
    }

    /// Resolves a file ID to a signed CDN URL.
    public func resolveCDNURL(fileId: String) async throws -> SpotifyResolvedStreamingURL {
        let accessToken = try await auth.currentAccessToken()
        
        // Storage resolve endpoint
        let url = URL(string: "https://gae2-spclient.spotify.com/storage-resolve/v2/files/audio/interactive/10/\(fileId)?version=10000000&product=9&platform=39&alt=json")!
        
        var headers: [String: String] = [
            "Authorization": "Bearer \(accessToken)",
            "User-Agent": Self.defaultUserAgent,
            "Origin": "https://open.spotify.com",
            "Referer": "https://open.spotify.com/"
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
            throw SpotifySDKError.transportFailed("Storage resolve failed with status \(response.statusCode)")
        }

        let resolveResponse = try JSONDecoder().decode(SpotifyStorageResolveResponse.self, from: data)
        
        guard let cdnUrls = resolveResponse.cdnurl,
              let firstUrlStr = cdnUrls.first,
              let url = URL(string: firstUrlStr) else {
            throw SpotifySDKError.invalidResponse
        }
        
        return SpotifyResolvedStreamingURL(url: url, ttl: resolveResponse.ttl ?? 86400)
    }
    
    /// Registers the device with Spotify's connect-state system.
    private func registerDevice(deviceId: String) async throws {
        let accessToken = try await auth.currentAccessToken()
        let url = URL(string: "https://gae2-spclient.spotify.com/connect-state/v1/devices/hobs_\(deviceId)")!
        
        let payload: [String: Any] = [
            "member_type": "CONNECT_STATE",
            "device": [
                "device_info": [
                    "capabilities": [
                        "can_be_player": false,
                        "hidden": true,
                        "needs_full_player_state": true
                    ]
                ]
            ]
        ]
        
        let body = try JSONSerialization.data(withJSONObject: payload)
        
        var headers: [String: String] = [
            "Authorization": "Bearer \(accessToken)",
            "Content-Type": "application/json",
            "User-Agent": Self.defaultUserAgent,
            "Origin": "https://open.spotify.com",
            "Referer": "https://open.spotify.com/"
        ]
        
        if let clientToken = try? await auth.currentClientToken() {
            headers["client-token"] = clientToken
        }
        
        let request = SpotifyHTTPRequest(
            url: url,
            method: .put,
            headers: headers,
            body: body
        )
        
        print("🚀 [SpotifyStreaming] Registering Device...")
        let (data, response) = try await transport.send(request.urlRequest())
        print("📥 [SpotifyStreaming] Registration Response (\(response.statusCode))")
        if !response.isSuccess {
            let errorBody = String(data: data, encoding: .utf8) ?? "No error body"
            print("❌ [SpotifyStreaming] Registration Error Body: \(errorBody)")
        }
    }
}
