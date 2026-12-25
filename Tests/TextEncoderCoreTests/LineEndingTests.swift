import XCTest
@testable import TextEncoderCore

final class LineEndingTests: XCTestCase {
    private let lines = ["first", "second", "third"]

    private func joined(_ lineBreak: String) -> [UInt8] {
        Array(lines.joined(separator: lineBreak).utf8)
    }

    func testStatsCountEachStyle() {
        // Three lines are joined by two line breaks.
        XCTAssertEqual(LineEnding.stats(of: joined("\r\n")), LineEndingStats(crlf: 2, lf: 0, cr: 0))
        XCTAssertEqual(LineEnding.stats(of: joined("\n")), LineEndingStats(crlf: 0, lf: 2, cr: 0))
        XCTAssertEqual(LineEnding.stats(of: joined("\r")), LineEndingStats(crlf: 0, lf: 0, cr: 2))
    }

    func testMixedLineBreaksAreCountedSeparately() {
        var mixed = joined("\n")
        mixed += [0x0D, 0x0A] + Array("fourth".utf8) + [0x0D] + Array("fifth".utf8)
        let stats = LineEnding.stats(of: mixed)
        XCTAssertEqual(stats.lf, 2)
        XCTAssertEqual(stats.crlf, 1)
        XCTAssertEqual(stats.cr, 1)
        XCTAssertTrue(stats.isMixed)
        XCTAssertEqual(stats.summary, "CRLF + LF + CR")
    }

    func testNoLineBreaks() {
        let stats = LineEnding.stats(of: Array("one line".utf8))
        XCTAssertEqual(stats.total, 0)
        XCTAssertNil(stats.dominant)
        XCTAssertFalse(stats.isMixed)
        XCTAssertEqual(stats.summary, "No line breaks")
    }

    func testSummaryNamesTheDominantStyle() {
        var bytes = joined("\n")
        bytes += [0x0D] + Array("stray".utf8)
        let stats = LineEnding.stats(of: bytes)
        XCTAssertEqual(stats.dominant, .lf)
        XCTAssertEqual(stats.summary, "LF + CR")
    }

    func testEveryStyleIsRewrittenToEveryOtherStyle() {
        let styles: [(LineEnding, String)] = [(.cr, "\r"), (.lf, "\n"), (.crlf, "\r\n")]
        for (from, separator) in styles {
            for (to, expected) in styles where to != from {
                let result = to.normalize(joined(separator))
                XCTAssertEqual(result, joined(expected), "\(from) should become \(to)")
            }
        }
    }

    func testMixedLineBreaksAreAllRewritten() {
        var mixed = Array("a".utf8) + [0x0D, 0x0A] + Array("b".utf8) + [0x0D] + Array("c".utf8) + [0x0A] + Array("d".utf8)
        mixed += [0x0D]
        XCTAssertEqual(LineEnding.crlf.normalize(mixed), Array("a\r\nb\r\nc\r\nd\r\n".utf8))
        XCTAssertEqual(LineEnding.lf.normalize(mixed), Array("a\nb\nc\nd\n".utf8))
        XCTAssertEqual(LineEnding.cr.normalize(mixed), Array("a\rb\rc\rd\r".utf8))
    }

    func testKeepReturnsTheSameBytes() {
        let bytes = joined("\r\n")
        XCTAssertTrue(LineEnding.keep.normalize(bytes) == bytes)
        XCTAssertEqual(LineEnding.keep.lineBreakBytes, nil)
    }

    func testTextWithoutLineBreaksIsLeftAlone() {
        let bytes = Array("no breaks here åäö".utf8)
        XCTAssertEqual(LineEnding.crlf.normalize(bytes), bytes)
    }

    func testLineBreakBytesAndNames() {
        XCTAssertEqual(LineEnding.lf.lineBreakBytes, [0x0A])
        XCTAssertEqual(LineEnding.cr.lineBreakBytes, [0x0D])
        XCTAssertEqual(LineEnding.crlf.lineBreakBytes, [0x0D, 0x0A])
        XCTAssertEqual(LineEnding.keep.displayName, "Keep original")
        XCTAssertEqual(LineEnding.crlf.displayName, "Windows (CRLF)")
    }
}
