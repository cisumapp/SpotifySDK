#if DEBUG
import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Local-only TOTP secret source: reads the secrets Spotify's own web player ships in its JS
/// bundle. Swift port of `getSecret.js` from CycloneAddons/spotify-token-generator (MIT).
///
/// DEBUG builds only. Spotify's `/api/token` says this use is not permitted under its Developer
/// Terms, so none of this compiles into Release, TestFlight or App Store builds.
enum SpotifyWebPlayerSecrets {
    struct Secret: Equatable {
        let version: Int
        let bytes: [UInt8]
    }

    enum ExtractionError: Error, Equatable {
        case playerScriptNotFound
        case noSecretsInScript
        case httpStatus(Int)
    }

    private static let homepage = URL(string: "https://open.spotify.com/")!
    private static let userAgent =
        "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/136.0.0.0 Safari/537.36"

    /// The newest secret in the player bundle (highest version), like the reference server.
    static func fetchLatest(session: URLSession) async throws -> Secret {
        let html = try await text(of: homepage, session: session)
        guard let scriptURL = playerScriptURL(inHTML: html) else {
            throw ExtractionError.playerScriptNotFound
        }
        // ponytail: ~5 MB download; the caller caches the result for hours. No persistent cache.
        let script = try await text(of: scriptURL, session: session)
        guard let latest = secrets(inScript: script).max(by: { $0.version < $1.version }) else {
            throw ExtractionError.noSecretsInScript
        }
        return latest
    }

    static func playerScriptURL(inHTML html: String) -> URL? {
        let pattern = #""(https://[^" ]+/web-player\.[0-9a-f]+\.js)""#
        guard let match = firstMatch(of: pattern, in: html) else { return nil }
        return URL(string: match[1])
    }

    /// Every `{secret:"…",version:N}` literal in the script.
    static func secrets(inScript script: String) -> [Secret] {
        let pattern = #"\{\s*secret\s*:\s*(["'])(.*?)\1\s*,\s*version\s*:\s*(\d+)\s*\}"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let whole = NSRange(script.startIndex..., in: script)
        return regex.matches(in: script, range: whole).compactMap { match in
            guard let secretRange = Range(match.range(at: 2), in: script),
                  let versionRange = Range(match.range(at: 3), in: script),
                  let version = Int(script[versionRange])
            else { return nil }
            // JS `charCodeAt`, truncated to a byte exactly as the live-feed path does.
            return Secret(version: version, bytes: script[secretRange].utf16.map { UInt8($0 & 0xFF) })
        }
    }

    // MARK: - Helpers

    private static func text(of url: URL, session: URLSession) async throws -> String {
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200 ... 299).contains(http.statusCode) {
            throw ExtractionError.httpStatus(http.statusCode)
        }
        return String(decoding: data, as: UTF8.self)
    }

    /// Capture groups of the first match, index 0 being the whole match.
    private static func firstMatch(of pattern: String, in text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
        else { return nil }
        return (0 ..< match.numberOfRanges).map { index in
            Range(match.range(at: index), in: text).map { String(text[$0]) } ?? ""
        }
    }
}
#endif
