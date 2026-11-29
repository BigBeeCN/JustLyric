import Testing
import Foundation
@testable import LyricsSources
import LyricsKit

private func track(_ title: String, _ artist: String,
                   player: String = "com.spotify.client") -> TrackRef {
    TrackRef(playerBundleID: player, title: title, artist: artist)
}

struct QueryBuilderTests {

    @Test func videoTitleCleanup() {
        let b = SearchQueryBuilder.build(track: track(
            "Ed Sheeran - Shape of You (Official Music Video)",
            "Ed Sheeran", player: "com.google.Chrome"))
        #expect(b.variants[0].title == "Shape of You")
        #expect(b.variants[0].artists.contains("Ed Sheeran"))
        #expect(b.possiblyVideo)
    }

    @Test func browserPlayerFlagsVideo() {
        let b = SearchQueryBuilder.build(track: track(
            "Some Song", "Someone", player: "com.google.Chrome"))
        #expect(b.possiblyVideo)
    }

    @Test func spotifyTitleUnchanged() {
        let b = SearchQueryBuilder.build(track: track(
            "愛錯", "王力宏"))
        #expect(b.variants[0].title == "愛錯")
        #expect(!b.possiblyVideo)
    }

    @Test func channelArtistSplit() {
        let b = SearchQueryBuilder.build(track: track(
            "Artist Name - The Song (Official Audio)",
            "Artist Name Official", player: "com.google.Chrome"))
        #expect(b.variants[0].title == "The Song")
        #expect(b.possiblyVideo)
    }

    @Test func hantHansVariant() {
        let b = SearchQueryBuilder.build(track: track("愛錯", "王力宏"))
        #expect(b.variants.count >= 2)
        #expect(b.variants[1].title == "爱错")
        #expect(b.variants[1].artists == ["王力宏"])
    }

    @Test func englishArtistAliasVariant() {
        let b = SearchQueryBuilder.build(track: track("愛錯", "Wang Leehom"))
        #expect(b.variants.count == 3)
        #expect(b.variants[2].artists == ["王力宏"])
    }

    @Test func aliasReversedName() {
        // Table has "Leehom Wang" — token-sorted key must still hit.
        #expect(ArtistAliases.zh(for: "Wang Leehom") == "王力宏")
        #expect(ArtistAliases.zh(for: "Jay Chou") == "周杰伦")
        #expect(ArtistAliases.zh(for: "Nobody Xkcd") == nil)
    }

    @Test func hashtagAndBarStrip() {
        let b = SearchQueryBuilder.build(track: track(
            "Cool Song | Official Channel #music #fyp",
            "Someone", player: "com.google.Chrome"))
        #expect(b.variants[0].title == "Cool Song")
    }
}
