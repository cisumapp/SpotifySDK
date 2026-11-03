//
//  SpotifyRESTClient+Canvas.swift
//  SpotifySDK
//
//  Canvas: the short looping video Spotify shows behind a track.
//

import Foundation
import SpotifySDKCore

public extension SpotifyRESTClient {
    /// The track's Canvas video (an MP4), or `nil` when the track has none.
    ///
    /// The canvaz-cache endpoint speaks protobuf. Only two fields matter, so they are written and
    /// read by hand rather than adding a protobuf dependency: the request is a list of entities,
    /// each holding a track URI (field 1 → field 1); the response is a list of canvases, each
    /// with its URL in field 2.
    func canvasURL(trackID: String) async throws -> URL? {
        let uri = Data("spotify:track:\(trackID)".utf8)
        let entity = Protobuf.lengthDelimited(field: 1, uri)
        let body = Protobuf.lengthDelimited(field: 1, entity)
        let endpoint = URL(string: "https://spclient.wg.spotify.com/canvaz-cache/v0/canvases")!

        let data = try await performRaw(label: "Canvas") { tokens in
            SpotifyHTTPRequest(
                url: endpoint,
                method: .post,
                headers: [
                    "Authorization": "Bearer \(tokens.accessToken.value)",
                    "Accept": "application/protobuf",
                    "Content-Type": "application/x-protobuf",
                ],
                body: body
            ).urlRequest()
        }

        for canvas in Protobuf.fields(1, in: data) {
            if let url = Protobuf.fields(2, in: canvas).first.flatMap({ String(data: $0, encoding: .utf8) }).flatMap(URL.init(string:)),
               url.pathExtension.lowercased() == "mp4"
            {
                return url
            }
        }
        return nil
    }
}

/// The two protobuf operations Canvas needs: writing a length-delimited field and reading every
/// length-delimited field with a given number.
enum Protobuf {
    static func lengthDelimited(field: Int, _ value: Data) -> Data {
        varint(UInt64(field << 3 | 2)) + varint(UInt64(value.count)) + value
    }

    static func varint(_ value: UInt64) -> Data {
        var value = value
        var bytes = Data()
        repeat {
            var byte = UInt8(value & 0x7F)
            value >>= 7
            if value != 0 { byte |= 0x80 }
            bytes.append(byte)
        } while value != 0
        return bytes
    }

    /// The payloads of the length-delimited fields numbered `field`, at the top level of `data`.
    /// Other wire types are skipped; a malformed message ends the scan.
    static func fields(_ field: Int, in data: Data) -> [Data] {
        let bytes = [UInt8](data)
        var index = 0
        var found: [Data] = []

        func readVarint() -> UInt64? {
            var result: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                let byte = bytes[index]
                index += 1
                result |= UInt64(byte & 0x7F) << shift
                if byte & 0x80 == 0 { return result }
                shift += 7
            }
            return nil
        }

        while index < bytes.count, let key = readVarint() {
            let number = Int(key >> 3)
            switch key & 0x7 {
            case 0:
                guard readVarint() != nil else { return found }
            case 1:
                index += 8
            case 2:
                guard let length = readVarint(), index + Int(length) <= bytes.count else { return found }
                if number == field {
                    found.append(Data(bytes[index ..< index + Int(length)]))
                }
                index += Int(length)
            case 5:
                index += 4
            default:
                return found
            }
        }
        return found
    }
}
