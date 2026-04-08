import Foundation
import SpotifySDKCore

public actor SpotifyInternalAuthClient {
    private let transport: any SpotifyTransport
    private let totpSource: SpotifyTOTPSource
    
    private static let defaultUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/127.0.0.0 Safari/537.36"

    public init(
        transport: any SpotifyTransport = URLSessionSpotifyTransport(),
        totpSource: SpotifyTOTPSource = SpotifyLiveTOTPSource()
    ) {
        self.transport = transport
        self.totpSource = totpSource
    }

    public func fetchToken(spDC: String, reason: String = "init", productType: String = "mobile-web-player") async throws -> String {
        let localTime = Int64(Date().timeIntervalSince1970)
        let serverTime = try await fetchServerTime(spDC: spDC)
        
        let localTOTP = try await totpSource.currentCode(at: Date())
        let serverTOTP = try await totpSource.currentCode(at: Date(timeIntervalSince1970: TimeInterval(serverTime / 30)))

        var urlComponents = URLComponents(string: "https://open.spotify.com/api/token")!
        urlComponents.queryItems = [
            URLQueryItem(name: "reason", value: reason),
            URLQueryItem(name: "productType", value: productType),
            URLQueryItem(name: "totp", value: localTOTP.value),
            URLQueryItem(name: "totpVer", value: String(localTOTP.version)),
            URLQueryItem(name: "totpServer", value: serverTOTP.value)
        ]

        let headers: [String: String] = [
            "User-Agent": Self.defaultUserAgent,
            "Origin": "https://open.spotify.com/",
            "Referer": "https://open.spotify.com/",
            "Cookie": "sp_dc=\(spDC)"
        ]

        let request = SpotifyHTTPRequest(
            url: urlComponents.url!,
            method: .get,
            headers: headers
        )

        let (data, response) = try await transport.send(request.urlRequest())
        guard response.isSuccess else {
            throw SpotifySDKError.transportFailed("Internal token request failed with status \(response.statusCode)")
        }

        let decoded = try JSONSerialization.jsonObject(with: data, options: [])
        guard let json = decoded as? [String: Any],
              let accessToken = json["accessToken"] as? String else {
            throw SpotifySDKError.invalidResponse
        }

        return accessToken
    }

    private func fetchServerTime(spDC: String) async throws -> Int64 {
        let headers: [String: String] = [
            "User-Agent": Self.defaultUserAgent,
            "Origin": "https://open.spotify.com/",
            "Referer": "https://open.spotify.com/",
            "Cookie": "sp_dc=\(spDC)"
        ]

        let request = SpotifyHTTPRequest(
            url: URL(string: "https://open.spotify.com/api/server-time")!,
            method: .get,
            headers: headers
        )

        let (data, response) = try await transport.send(request.urlRequest())
        guard response.isSuccess else {
            return Int64(Date().timeIntervalSince1970)
        }

        let decoded = try JSONSerialization.jsonObject(with: data, options: [])
        guard let json = decoded as? [String: Any],
              let serverTimeStr = json["serverTime"] as? String,
              let serverTime = Int64(serverTimeStr) else {
            return Int64(Date().timeIntervalSince1970)
        }

        return serverTime
    }
}
