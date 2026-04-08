# SpotifySDK

The missing Spotify SDK for modern Swift development.

[![](https://img.shields.io/badge/Platform-iOS%20%7C%20macOS-blue.svg)]()
[![](https://img.shields.io/badge/Swift-6.2-orange.svg)]()
[![](https://img.shields.io/badge/SPM-Compatible-green.svg)]()

SpotifySDK is a Swift Package built around Spotify's Pathfinder-backed web endpoints. It gives you a Swift-native surface for search, URI discovery, playlist details, track and album and artist lookups, and session-backed home and library snapshots.

## At a Glance

- Platform support: iOS 17+, macOS 14+
- Swift tools: 6.2+
- Package manager: Swift Package Manager
- Modules: `SpotifySDK`, `SpotifyOAuth`, `SpotifySDKCore`
- Auth modes: anonymous and authenticated
- Main entry point: `SpotifySDK(mode:)` or `SpotifySDK(session:)`
- Data model style: actors, async/await, typed domain models
- Demo app: Daagify

## Installation

Add SpotifySDK to your project through Swift Package Manager:

```swift
// Package.swift
let package = Package(
    name: "YourApp",
    dependencies: [
        .package(url: "https://github.com/<your-org>/SpotifySDK.git", from: "1.0.0")
    ],
    targets: [
        .target(
            name: "YourApp",
            dependencies: ["SpotifySDK"]
        )
    ]
)
```

Then import the package in your app target:

```swift
import SpotifySDK
```

## Quick Start

### 1. Create an SDK instance

```swift
import SpotifySDK

@MainActor
func makeSDK() -> SpotifySDK {
    SpotifySDK(mode: .anonymous)
}
```

If you already manage a session, pass it in directly:

```swift
import SpotifySDK

@MainActor
func makeAuthenticatedSDK(session: SpotifyOAuthSession) -> SpotifySDK {
    SpotifySDK(session: session)
}
```

### 2. Search for Spotify URIs

SpotifySDK is optimized around URI discovery. Search returns typed results and convenience URI arrays for tracks, albums, playlists, and artists.

```swift
import SpotifySDK

@MainActor
func searchExample() async {
    let sdk = SpotifySDK(mode: .anonymous)

    do {
        let results = try await sdk.search.search("Tyler, the Creator")
        print(results.trackURIs.first ?? "No track URI")
        print(results.albumURIs.first ?? "No album URI")
        print(results.playlistURIs.first ?? "No playlist URI")
        print(results.artistURIs.first ?? "No artist URI")
    } catch {
        print("Search failed: \(error)")
    }
}
```

If you only want URI hints, use suggestions:

```swift
let suggestions = try await sdk.search.searchSuggestions("Tyler")
print(suggestions.first?.uri ?? "No suggestion")
```

### 3. Fetch typed metadata

Use the Pathfinder client directly for album, artist, playlist, track, home, and library payloads.

```swift
import SpotifySDK

@MainActor
func metadataExample() async {
    let sdk = SpotifySDK(mode: .anonymous)

    do {
        let album = try await sdk.pathfinder.fetchAlbum(id: "album-id")
        let artist = try await sdk.pathfinder.fetchArtist(id: "artist-id")
        let playlist = try await sdk.playlists.details(uri: "spotify:playlist:playlist-id")

        print(album.name)
        print(artist.name)
        print(playlist.name)
    } catch {
        print("Metadata lookup failed: \(error)")
    }
}
```

Home and library snapshots are available too:

```swift
let home = try await sdk.pathfinder.fetchHome()
let library = try await sdk.pathfinder.fetchLibraryV3()
print(home.data)
print(library.data)
```

Note: `fetchHome()` requires the Spotify web player cookie `sp_t`, which is captured by the OAuth session flow.

## API Cookbook

### Search Client

```swift
let results = try await sdk.search.search("Weezer")
print(results.trackURIs)
print(results.albumURIs)
print(results.playlistURIs)
print(results.artistURIs)
```

### Search Suggestions

```swift
let suggestions = try await sdk.search.searchSuggestions("Weezer")
for suggestion in suggestions {
    print("\(suggestion.title) -> \(suggestion.uri)")
}
```

### Playlist Details

```swift
let playlist = try await sdk.playlists.details(uri: "spotify:playlist:37i9dQZF1DXcBWIGoYBM5M")
print(playlist.name)
print(playlist.tracks?.items.count ?? 0)
```

### Album Details

```swift
let album = try await sdk.pathfinder.fetchAlbum(uri: "spotify:album:album-id")
print(album.name)
print(album.artists.map(\.name).joined(separator: ", "))
```

### Artist Details

```swift
let artist = try await sdk.pathfinder.fetchArtist(uri: "spotify:artist:artist-id")
print(artist.name)
print(artist.genres)
```

### Track Details

```swift
let track = try await sdk.search.track(uri: "spotify:track:track-id")
print(track.name)
print(track.album?.name ?? "No album")
```

### Home and Library Snapshots

```swift
let home = try await sdk.pathfinder.fetchHome(timeZoneIdentifier: "Asia/Calcutta")
let library = try await sdk.pathfinder.fetchLibraryV3()

print(home.data?.objectValue?.keys.sorted() ?? [])
print(library.data?.objectValue?.keys.sorted() ?? [])
```

## SwiftUI Example

Daagify uses a shared session coordinator to keep one session alive and feed it into the SDK when tokens are captured.

```swift
import SwiftUI
import SpotifySDK

struct DaagifyRootView: View {
    @State private var sessionController = SpotifySessionCoordinator()

    var body: some View {
        TabView {
            ContentView(sessionController: sessionController)
                .tabItem {
                    Label("Session", systemImage: "person.crop.circle.badge.questionmark")
                }

            SpotifySDKDemo(sessionController: sessionController)
                .tabItem {
                    Label("Spotify SDK", systemImage: "music.note.list")
                }
        }
    }
}
```

When the extractor finishes, Daagify builds the SDK from the active session:

```swift
func completeSession(_ tokens: SpotifySessionTokens) {
    session.handleExtractedTokens(tokens)
    sdk = SpotifySDK(session: session)
}
```

The demo tab currently shows how to:

- search for Spotify content
- resolve the first track and album and playlist and artist URIs
- fetch playlist contents
- inspect typed album and artist details
- inspect dynamic home and library documents

## Authentication

SpotifyOAuth is the token/session layer used by SpotifySDK.

- `SpotifyOAuthSession` owns token state and refresh behavior
- `SpotifyTokenExtractorView` captures tokens from Spotify's web player
- `SpotifySilentRefreshView` can refresh tokens without a visible login UI

Example:

```swift
let session = SpotifyOAuthSession(mode: .anonymous)
let sdk = SpotifySDK(session: session)
```

For SwiftUI applications, the extractor can be presented as a sheet or embedded in a dedicated auth flow.

## Legal Notice

> **Disclaimer**: This repository and any associated code are provided "as is" without warranty of any kind, either expressed or implied. This project is an unofficial proof of concept for educational and research purposes around Spotify's Pathfinder-backed web endpoints. The author does not accept responsibility for the use or misuse of this repository or its contents. The repository is not affiliated with, endorsed by, or sponsored by Spotify. Spotify, the Spotify logo, and related marks are trademarks of Spotify AB and/or its affiliates.

> By using this repository, you acknowledge that the code may change or break at any time because the underlying service is private and subject to change without notice. You are responsible for ensuring that your usage complies with Spotify's terms and policies.

## Credits

- Cookbook-style API documentation structure inspired by TidalKit
- Disclaimer framing inspired by YouTubeSDK
- Example app wiring and session flow demonstrated in Daagify

## License

See the repository's license, if present, for usage terms.
