import XCTest
@testable import qBitControl

final class TorrentNameParserTests: XCTestCase {
    func testHarryPotterEpisodeParsing() {
        let query = TorrentNameParser.parse("Harry.Potter.S01E02.2160p.HMAX.WEB-DL.DDP5.1.Atmos.DV.HDR.H.265-FLUX.mkv")
        XCTAssertNotNil(query)
        XCTAssertEqual(query?.title, "Harry Potter")
        XCTAssertEqual(query?.season, 1)
        XCTAssertEqual(query?.episode, 2)
        XCTAssertEqual(query?.mediaTypeHint, .tv)
    }

    func testReZeroSeasonWithYearParsing() {
        let query = TorrentNameParser.parse("Re.Life.in.a.Different.World.From.Zero.S01.2016.1080p.BluRay.Remux.AVC.FLAC.2.0-ADE")
        XCTAssertNotNil(query)
        XCTAssertEqual(query?.title, "Re Life in a Different World From Zero")
        XCTAssertEqual(query?.year, 2016)
        XCTAssertEqual(query?.season, 1)
        XCTAssertEqual(query?.mediaTypeHint, .tv)
    }

    func testMovieParsing() {
        let query = TorrentNameParser.parse("Oppenheimer.2023.2160p.UHD.BluRay.REMUX.HEVC.DTS-HD.MA.5.1-FGT")
        XCTAssertNotNil(query)
        XCTAssertEqual(query?.title, "Oppenheimer")
        XCTAssertEqual(query?.year, 2023)
        XCTAssertNil(query?.season)
        XCTAssertNil(query?.mediaTypeHint)
    }

    func testMovieWithYearInTitle() {
        let query = TorrentNameParser.parse("Blade.Runner.2049.2017.2160p.UHD.BluRay.x265-TERMINAL")
        XCTAssertNotNil(query)
        XCTAssertEqual(query?.title, "Blade Runner 2049")
        XCTAssertEqual(query?.year, 2017)
        XCTAssertNil(query?.season)
    }

    func testBilingualMovieTitle() {
        let query = TorrentNameParser.parse("流浪地球2.The.Wandering.Earth.II.2023.2160p.WEB-DL.H265.AAC-PTer")
        XCTAssertNotNil(query)
        XCTAssertEqual(query?.title, "流浪地球2")
        XCTAssertEqual(query?.secondaryTitle, "The Wandering Earth II")
        XCTAssertEqual(query?.year, 2023)
    }

    func testBilingualChineseSeasonSeries() {
        let query = TorrentNameParser.parse("庆余年.第二季.Joy.of.Life.S02.2024.2160p.WEB-DL.H265-PTer")
        XCTAssertNotNil(query)
        XCTAssertEqual(query?.title, "庆余年")
        XCTAssertEqual(query?.secondaryTitle, "Joy of Life")
        XCTAssertEqual(query?.season, 2)
        XCTAssertEqual(query?.year, 2024)
        XCTAssertEqual(query?.mediaTypeHint, .tv)
    }

    func testFansubAnimeBracketFormat() {
        let query = TorrentNameParser.parse("[Nekomoe kissaten][Sousou no Frieren][01][1080p][JPSC].mp4")
        XCTAssertNotNil(query)
        XCTAssertEqual(query?.title, "Sousou no Frieren")
        XCTAssertEqual(query?.episode, 1)
        XCTAssertEqual(query?.mediaTypeHint, .tv)
    }

    func testCacheKeyEquivalenceAcrossEpisodes() {
        let ep1 = TorrentNameParser.parse("Harry.Potter.S01E01.2160p.HMAX.WEB-DL.DDP5.1.Atmos.DV.HDR.H.265-FLUX.mkv")
        let ep2 = TorrentNameParser.parse("Harry.Potter.S01E02.2160p.HMAX.WEB-DL.DDP5.1.Atmos.DV.HDR.H.265-FLUX.mkv")
        XCTAssertNotNil(ep1)
        XCTAssertNotNil(ep2)
        XCTAssertEqual(ep1?.cacheKey, ep2?.cacheKey)
    }

    func testNonMediaRejection() {
        XCTAssertNil(TorrentNameParser.parse("ubuntu-24.04.1-desktop-amd64.iso"))
        XCTAssertNil(TorrentNameParser.parse("setup.exe"))
        XCTAssertNil(TorrentNameParser.parse("archive.zip"))
    }
}
