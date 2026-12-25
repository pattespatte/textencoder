import XCTest
@testable import TextEncoderCore

final class TextEncodingTests: XCTestCase {
    private static let swedish = "Hej, jag heter Åke och kommer från Småland. Kan du träffa mig på tåget imorgon? Mvh, Björn"
    private static let typography = "“Quotes” and ‘apostrophes’ – dashes — ellipsis… • bullet € ™ † ‡ ‰ © ® § ¶ ° « »"
    private static let accents = "ÆØÅ æøå ß ç ñ é ü"

    private static let singleByte: [(encoding: TextEncoding, iconv: String)] = [
        (.windows1252, "WINDOWS-1252"),
        (.macRoman, "MACINTOSH"),
        (.isoLatin1, "ISO-8859-1"),
        (.dosLatin1, "CP850"),
    ]

    // MARK: Tables

    func testTablesMatchIconv() throws {
        for (encoding, iconvName) in Self.singleByte {
            let decodings = iconvDecodings(iconvName)
            for byte in UInt8.min...UInt8.max {
                let decoded = try XCTUnwrap(encoding.decode(Data([byte])), "\(encoding) should decode every byte")
                let hex = "0x" + String(byte, radix: 16)
                if let expected = decodings[byte] ?? nil {
                    XCTAssertEqual(decoded.text, expected, "\(encoding) byte \(hex)")
                } else {
                    // iconv rejects the byte; the table keeps its own value.
                    XCTAssertEqual(decoded.text, String(Unicode.Scalar(UInt32(byte))!), "\(encoding) byte \(hex)")
                }
            }
        }
    }

    /// What iconv makes of each byte, found with a handful of runs that stop around the bytes it rejects. A byte maps to nil when iconv rejects it.
    private func iconvDecodings(_ iconvName: String) -> [UInt8: String?] {
        var result = [UInt8: String?](minimumCapacity: 256)
        func fill(_ lower: Int, _ upper: Int) {
            let bytes = (lower...upper).map { UInt8(clamping: $0) }
            if let output = TestSupport.iconv(Data(bytes), from: iconvName, to: "UTF-8") {
                let scalars = Array(String(decoding: output, as: Swift.UTF8.self).unicodeScalars)
                XCTAssertEqual(scalars.count, bytes.count, "iconv should turn one byte into one character")
                for (byte, scalar) in zip(bytes, scalars) {
                    result[byte] = String(scalar)
                }
            } else if lower < upper {
                let middle = (lower + upper) / 2
                fill(lower, middle)
                fill(middle + 1, upper)
            } else {
                result[UInt8(clamping: lower)] = .some(nil)
            }
        }
        fill(Int(UInt8.min), Int(UInt8.max))
        XCTAssertEqual(result.count, 256)
        return result
    }

    func testEveryByteRoundTrips() {
        let bytes = Data(UInt8.min...UInt8.max)
        for (encoding, _) in Self.singleByte {
            let text = encoding.decode(bytes)!.text
            XCTAssertEqual(encoding.encode(text), bytes, "\(encoding) must map every byte to a distinct character")
        }
    }

    func testUndefinedWindows1252BytesKeepTheirValue() {
        for byte in [UInt8(0x81), 0x8D, 0x8F, 0x90, 0x9D] {
            let decoded = TextEncoding.windows1252.decode(Data([byte]))!
            XCTAssertEqual(decoded.text.unicodeScalars.first!.value, UInt32(byte))
            XCTAssertEqual(TextEncoding.windows1252.encode(decoded.text), Data([byte]))
        }
    }

    func testMacRomanBytesIconvRejectsKeepTheirValue() {
        XCTAssertEqual(TextEncoding.macRoman.decode(Data([0x7F]))!.text, "\u{7F}")
        XCTAssertEqual(TextEncoding.macRoman.encode("\u{7F}"), Data([0x7F]))
    }

    func testMacRomanDashByteIsEuroSign() {
        // iconv and the Unicode standard map 0xDB to €; Apple's own classic table had a null symbol here.
        XCTAssertEqual(TextEncoding.macRoman.decode(Data([0xDB]))!.text, "€")
    }

    // MARK: UTF-8

    func testUTF8BOMIsStrippedWhenReadAndWrittenWhenAsked() {
        let bom = Data([0xEF, 0xBB, 0xBF])
        XCTAssertEqual(TextEncoding.utf8.decode(bom + Data("å".utf8)), DecodedText(text: "å", hadBOM: true))
        XCTAssertEqual(TextEncoding.utf8.decode(Data("å".utf8)), DecodedText(text: "å", hadBOM: false))
        XCTAssertEqual(TextEncoding.utf8.encode("å"), Data("å".utf8))
        XCTAssertEqual(TextEncoding.utf8BOM.encode("å"), bom + Data("å".utf8))
    }

    func testInvalidUTF8IsRejected() {
        let invalid: [[UInt8]] = [
            [0xC3, 0x28],             // continuation byte missing
            [0xC0, 0x80],             // overlong
            [0xE0, 0x9F, 0x80],       // overlong three-byte form
            [0xED, 0xA0, 0x80],       // surrogate
            [0xF4, 0x90, 0x80, 0x80], // above U+10FFFF
            [0xE2, 0x82],             // truncated
            [0x61, 0x80, 0x62],       // stray continuation byte
            [0xFF],
            [],
        ].filter { !$0.isEmpty }
        for bytes in invalid {
            let hex = bytes.map { String($0, radix: 16) }.joined(separator: " ")
            XCTAssertNil(TextEncoding.utf8.decode(Data(bytes)), "\(hex) should be rejected")
        }
        XCTAssertEqual(UTF8Check.firstInvalidIndex(in: [0x61, 0x80, 0x62]), 1)
        XCTAssertEqual(UTF8Check.firstInvalidIndex(in: [0xE2, 0x82]), 0)
        XCTAssertEqual(UTF8Check.firstInvalidIndex(in: [0x61, 0xC3, 0x28]), 1)
        XCTAssertNil(UTF8Check.firstInvalidIndex(in: Array("aå😀".utf8)))
    }

    func testUTF8ValidatorAgreesWithFoundation() {
        // Deterministic pseudo-random text made of valid characters, half of it with one byte changed.
        var state: UInt64 = 1
        func next(_ bound: UInt64) -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return (state >> 33) % bound
        }
        let pieces: [[UInt8]] = [Array("a".utf8), Array("~".utf8), Array("å".utf8), Array("€".utf8), Array("中".utf8), Array("😀".utf8)]
        for _ in 0..<4000 {
            var bytes = [UInt8]()
            for _ in 0..<Int(next(12)) + 1 {
                bytes += pieces[Int(next(UInt64(pieces.count)))]
            }
            if next(2) == 0 {
                bytes[Int(next(UInt64(bytes.count)))] = UInt8(truncatingIfNeeded: next(256))
            }
            let ours = UTF8Check.firstInvalidIndex(in: bytes) == nil
            let foundation = String(bytes: bytes, encoding: .utf8) != nil
            XCTAssertEqual(ours, foundation, "disagreeing on \(bytes)")
        }
    }

    // MARK: UTF-16

    func testUTF16IsReadWithOrWithoutBOM() throws {
        let text = "aå😀"
        let littleEndian = try XCTUnwrap(TextEncoding.utf16LE.encode(text))
        XCTAssertEqual(littleEndian, Data([0xFF, 0xFE, 0x61, 0x00, 0xE5, 0x00, 0x3D, 0xD8, 0x00, 0xDE]))
        XCTAssertEqual(TextEncoding.utf16LE.decode(littleEndian), DecodedText(text: text, hadBOM: true))
        XCTAssertEqual(TextEncoding.utf16BE.decode(littleEndian), DecodedText(text: text, hadBOM: true), "the byte order mark wins over the chosen byte order")

        let bigEndian = try XCTUnwrap(TextEncoding.utf16BE.encode(text))
        XCTAssertEqual(bigEndian, Data([0xFE, 0xFF, 0x00, 0x61, 0x00, 0xE5, 0xD8, 0x3D, 0xDE, 0x00]))
        XCTAssertEqual(TextEncoding.utf16LE.decode(bigEndian), DecodedText(text: text, hadBOM: true))

        // Without a byte order mark the chosen byte order applies.
        XCTAssertEqual(TextEncoding.utf16LE.decode(Data(littleEndian.dropFirst(2))), DecodedText(text: text, hadBOM: false))
        XCTAssertEqual(TextEncoding.utf16BE.decode(Data(bigEndian.dropFirst(2))), DecodedText(text: text, hadBOM: false))
    }

    func testInvalidUTF16IsRejected() {
        XCTAssertNil(TextEncoding.utf16LE.decode(Data([0x61, 0x00, 0xE5])), "odd length")
        XCTAssertNil(TextEncoding.utf16LE.decode(Data([0x00, 0xD8])), "lone high surrogate")
        XCTAssertNil(TextEncoding.utf16LE.decode(Data([0x00, 0xDC])), "lone low surrogate")
        XCTAssertEqual(TextEncoding.utf16LE.decode(Data()), DecodedText(text: "", hadBOM: false))
    }

    // MARK: ASCII

    func testASCIIIsStrict() {
        XCTAssertEqual(TextEncoding.ascii.decode(Data([0x7F]))?.text, "\u{7F}")
        XCTAssertNil(TextEncoding.ascii.decode(Data([0x80])))
        XCTAssertNil(TextEncoding.ascii.decode(Data("é".utf8)))
        XCTAssertEqual(TextEncoding.ascii.encode("abc~"), Data("abc~".utf8))
        XCTAssertNil(TextEncoding.ascii.encode("é"))
    }

    // MARK: canEncode

    func testCanEncode() {
        XCTAssertTrue(TextEncoding.windows1252.canEncode("å"))
        XCTAssertFalse(TextEncoding.windows1252.canEncode("😀"))
        XCTAssertTrue(TextEncoding.macRoman.canEncode("€"))
        XCTAssertTrue(TextEncoding.macRoman.canEncode("“"))
        XCTAssertFalse(TextEncoding.isoLatin1.canEncode("“"))
        XCTAssertFalse(TextEncoding.ascii.canEncode("å"))
        XCTAssertTrue(TextEncoding.utf8.canEncode("😀"))
        XCTAssertTrue(TextEncoding.utf16BE.canEncode("😀"))
    }

    // MARK: Parity with iconv on whole strings

    func testEncodingMatchesIconv() throws {
        let samples = [Self.swedish, Self.typography, Self.accents, "plain ascii text"]
        let encodings: [TextEncoding] = [.windows1252, .macRoman, .isoLatin1, .dosLatin1, .ascii, .utf8, .utf16LE, .utf16BE]
        for encoding in encodings {
            let name = try XCTUnwrap(encoding.iconvName)
            for sample in samples {
                guard let expected = TestSupport.iconv(Data(sample.utf8), from: "UTF-8", to: name) else {
                    continue // the sample has a character this encoding lacks
                }
                let ours = try XCTUnwrap(encoding.encode(sample))
                // iconv writes UTF-16 without a byte order mark; TextEncoder always adds one.
                let comparable = encoding == .utf16LE || encoding == .utf16BE ? Data(ours.dropFirst(2)) : ours
                XCTAssertEqual(comparable, expected, "\(encoding) differs from iconv")
                XCTAssertEqual(encoding.decode(expected)?.text, sample, "\(encoding) does not read back what iconv wrote")
            }
        }
    }

    func testDisplayNamesAndGroupsCoverEveryEncoding() {
        let grouped = TextEncoding.groups.flatMap(\.encodings)
        XCTAssertEqual(Set(grouped), Set(TextEncoding.allCases))
        for encoding in TextEncoding.allCases {
            XCTAssertFalse(encoding.displayName.isEmpty)
            XCTAssertFalse(encoding.origin.isEmpty)
        }
    }
}
