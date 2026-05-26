import Foundation

public struct SpicyLyricSyllable: Codable, Sendable, Equatable, Hashable {
    public let text: String
    public let timestamp: TimeInterval
    public let endTime: TimeInterval
    public let isPartOfWord: Bool

    public init(text: String, timestamp: TimeInterval, endTime: TimeInterval, isPartOfWord: Bool) {
        self.text = text
        self.timestamp = timestamp
        self.endTime = endTime
        self.isPartOfWord = isPartOfWord
    }
}

public struct SpicyLyricLine: Codable, Sendable, Equatable, Hashable {
    public let timestamp: TimeInterval
    public let text: String
    public let syllables: [SpicyLyricSyllable]

    public init(timestamp: TimeInterval, text: String, syllables: [SpicyLyricSyllable]) {
        self.timestamp = timestamp
        self.text = text
        self.syllables = syllables
    }
}

public struct SpicyLyricsClient: Sendable {
    private let authService: SpotifyAuthService
    private let session: URLSession
    
    public init(authService: SpotifyAuthService, session: URLSession = .shared) {
        self.authService = authService
        self.session = session
    }
    
    public func fetchLyrics(trackId: String) async throws -> [SpicyLyricLine]? {
        let token = try await authService.currentAccessToken()
        
        guard let url = URL(string: "https://api.spicylyrics.org/query") else {
            throw SpotifySDKError.missingConfiguration("Invalid SpicyLyrics API URL")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "SpicyLyrics-WebAuth")
        
        let payload: [String: Any] = [
            "queries": [
                [
                    "operation": "lyrics",
                    "variables": [
                        "id": trackId,
                        "auth": "SpicyLyrics-WebAuth"
                    ]
                ]
            ],
            "client": [
                "version": "unknown"
            ]
        ]
        
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        
        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            return nil
        }
        
        let json = try JSONDecoder().decode(SpicyLyricsResponse.self, from: data)
        guard let result = json.queries.first?.result.data, result.type == "Syllable" else {
            return nil
        }
        
        var lines: [SpicyLyricLine] = []
        for lineData in result.Content {
            let leadSyllables = lineData.Lead.Syllables ?? []
            let syllables = leadSyllables.map { syl in
                SpicyLyricSyllable(
                    text: syl.Text,
                    timestamp: syl.StartTime / 1000.0,
                    endTime: syl.EndTime / 1000.0,
                    isPartOfWord: syl.IsPartOfWord ?? false
                )
            }
            
            // Reconstruct the text line by appending spaces where needed
            var text = ""
            for (idx, syl) in syllables.enumerated() {
                text += syl.text
                if !syl.isPartOfWord && idx < syllables.count - 1 {
                    text += " "
                }
            }
            let startTime = lineData.Lead.StartTime / 1000.0
            
            lines.append(SpicyLyricLine(timestamp: startTime, text: text.trimmingCharacters(in: .whitespacesAndNewlines), syllables: syllables))
        }
        
        return lines
    }
}

private struct SpicyLyricsResponse: Codable {
    let queries: [SpicyQueryObj]
}

private struct SpicyQueryObj: Codable {
    let result: SpicyResultObj
}

private struct SpicyResultObj: Codable {
    let data: SpicyLyricsDataObj?
}

private struct SpicyLyricsDataObj: Codable {
    let type: String
    let Content: [SpicyLineDataObj]

    enum CodingKeys: String, CodingKey {
        case type = "Type"
        case Content
    }
}

private struct SpicyLineDataObj: Codable {
    let Lead: SpicyLeadDataObj
}

private struct SpicyLeadDataObj: Codable {
    let StartTime: Double
    let EndTime: Double
    let Syllables: [SpicySyllableObj]?
}

private struct SpicySyllableObj: Codable {
    let Text: String
    let StartTime: Double
    let EndTime: Double
    let IsPartOfWord: Bool?
}
