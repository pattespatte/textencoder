import XCTest
@testable import TextEncoderCore

final class EncodingDetectorTests: XCTestCase {
    private let swedish = "Hej, jag heter Åke och kommer från Småland. Kan du träffa mig på tåget imorgon? Mvh, Björn"
    private let english = "“Hello,” he said – it’s really… not that hard. And that was that."
    private let french = "L’état, c’est moi, dit-il. « Tout va bien », et les autres sont partis pour Paris dans une petite voiture."
    private let german = "„Hallo“, sagte er – das ist schön… und nicht so schwer mit der kleinen Kirche und den Gärten."
    private let spanish = "«Mañana», dijo él – el niño está muy contento con su pequeña máquina y los demás."

    private func detect(_ bytes: [UInt8]) -> Detection? {
        EncodingDetector.detect(Data(bytes))
    }

    private func detect(_ text: String, savedAs encoding: TextEncoding) throws -> Detection {
        let detection = try XCTUnwrap(EncodingDetector.detect(encoding.encode(text)!), "\(encoding) was not detected at all")
        return detection
    }

    // MARK: Byte order marks and structure

    func testByteOrderMarksSettleIt() {
        XCTAssertEqual(detect([0xEF, 0xBB, 0xBF, 0x61]), Detection(encoding: .utf8, hadBOM: true, confidence: 1, note: "Byte order mark"))
        XCTAssertEqual(detect([0xFF, 0xFE, 0x61, 0x00]), Detection(encoding: .utf16LE, hadBOM: true, confidence: 1, note: "Byte order mark"))
        XCTAssertEqual(detect([0xFE, 0xFF, 0x00, 0x61]), Detection(encoding: .utf16BE, hadBOM: true, confidence: 1, note: "Byte order mark"))
        XCTAssertEqual(Detection(encoding: .utf8, hadBOM: true, confidence: 1, note: nil).label, "UTF-8 with BOM")
    }

    func testUTF32IsLeftToTheCaller() {
        XCTAssertTrue(EncodingDetector.hasUTF32ByteOrderMark(in: Data([0xFF, 0xFE, 0x00, 0x00, 0x61, 0x00, 0x00, 0x00])))
        XCTAssertTrue(EncodingDetector.hasUTF32ByteOrderMark(in: Data([0x00, 0x00, 0xFE, 0xFF, 0x00, 0x00, 0x00, 0x61])))
        XCTAssertFalse(EncodingDetector.hasUTF32ByteOrderMark(in: Data([0xFF, 0xFE, 0x61, 0x00])))
        XCTAssertNil(detect([0xFF, 0xFE, 0x00, 0x00, 0x61, 0x00, 0x00, 0x00]))
    }

    func testUTF16WithoutMarkIsGuessedFromTheZeros() {
        let littleEndian = detect([0x48, 0x00, 0x65, 0x00, 0x6A, 0x00, 0x20, 0x00, 0x61, 0x00])
        XCTAssertEqual(littleEndian?.encoding, .utf16LE)
        XCTAssertEqual(littleEndian?.hadBOM, false)

        let bigEndian = detect([0x00, 0x48, 0x00, 0x65, 0x00, 0x6A, 0x00, 0x20, 0x00, 0x61])
        XCTAssertEqual(bigEndian?.encoding, .utf16BE)
    }

    func testUTF8AndASCII() {
        XCTAssertEqual(detect([0x48, 0x65, 0x6A, 0x20, 0xC3, 0x85, 0x6B, 0x65]), Detection(encoding: .utf8, hadBOM: false, confidence: 0.95, note: "Valid UTF-8"))
        XCTAssertEqual(detect(Array("Hello, world!".utf8)), Detection(encoding: .ascii, hadBOM: false, confidence: 1, note: "ASCII only"))
    }

    func testEmptyIsNotDetected() {
        XCTAssertNil(detect([]))
    }

    // MARK: Hard-coded bytes

    func testTheSameTextInTheSameThreeEncodings() {
        // "Hej Åke – “du”" written by hand in each encoding.
        let windows = detect([0x48, 0x65, 0x6A, 0x20, 0xC5, 0x6B, 0x65, 0x20, 0x96, 0x20, 0x93, 0x64, 0x75, 0x94])
        XCTAssertEqual(windows?.encoding, .windows1252)
        let mac = detect([0x48, 0x65, 0x6A, 0x20, 0x81, 0x6B, 0x65, 0x20, 0xD0, 0x20, 0xD2, 0x64, 0x75, 0xD3])
        XCTAssertEqual(mac?.encoding, .macRoman)
    }

    // MARK: Prose in several languages

    func testSwedishIsToldApart() throws {
        XCTAssertEqual(try detect(swedish, savedAs: .windows1252).encoding, .windows1252)
        XCTAssertEqual(try detect(swedish, savedAs: .macRoman).encoding, .macRoman)
        XCTAssertEqual(try detect(swedish, savedAs: .dosLatin1).encoding, .dosLatin1)
        XCTAssertEqual(try detect(swedish, savedAs: .utf8).encoding, .utf8)
    }

    func testSwedishProseIsDetectedWithHighConfidence() throws {
        for encoding in [TextEncoding.windows1252, .macRoman, .dosLatin1] {
            let detection = try detect(swedish, savedAs: encoding)
            XCTAssertEqual(detection.level, .high, "\(encoding): \(detection.note ?? "")")
        }
    }

    func testSwedishWithCurlyQuotesIsToldApart() throws {
        let text = swedish + " Han sa “det är fint” – verkligen fint…"
        XCTAssertEqual(try detect(text, savedAs: .windows1252).encoding, .windows1252)
        XCTAssertEqual(try detect(text, savedAs: .macRoman).encoding, .macRoman)
    }

    func testSpanishIsToldApart() throws {
        XCTAssertEqual(try detect(spanish, savedAs: .windows1252).encoding, .windows1252)
        XCTAssertEqual(try detect(spanish, savedAs: .macRoman).encoding, .macRoman)
    }

    func testFrenchIsToldApart() throws {
        XCTAssertEqual(try detect(french, savedAs: .windows1252).encoding, .windows1252)
        XCTAssertEqual(try detect(french, savedAs: .macRoman).encoding, .macRoman)
    }

    func testGermanIsToldApart() throws {
        XCTAssertEqual(try detect(german, savedAs: .windows1252).encoding, .windows1252)
        XCTAssertEqual(try detect(german, savedAs: .macRoman).encoding, .macRoman)
    }

    func testAllCapsNordicText() throws {
        let text = "SMÅLAND OCH ÖREBRO LIGGER I SVERIGE. DET ÄR MÅNGA SMÅ STÄDER SOM HAR DET BRA."
        XCTAssertEqual(try detect(text, savedAs: .macRoman).encoding, .macRoman)
        XCTAssertEqual(try detect(text, savedAs: .windows1252).encoding, .windows1252)
    }

    func testDOSText() throws {
        let text = "Hej, jag heter Åke och kommer från Småland. Det är många små fina städer där."
        XCTAssertEqual(try detect(text, savedAs: .dosLatin1).encoding, .dosLatin1)
    }

    func testAShortTextIsFlaggedAsUncertain() throws {
        // 0x81 is Å in Mac Roman and ü in DOS Latin-1.
        let detection = try XCTUnwrap(detect([0x81, 0x6B, 0x65]))
        XCTAssertEqual(detection.level, .low)
        XCTAssertNotNil(detection.note)
    }

    func testRoundTripRestoresTheOriginalText() throws {
        let texts = [swedish, english, french, german, spanish]
        let encodings: [TextEncoding] = [.windows1252, .macRoman, .dosLatin1, .utf8, .utf16LE, .utf16BE, .ascii]
        for encoding in encodings {
            for text in texts where encoding.canEncode(text) {
                let bytes = encoding.encode(text)!
                let detection = try XCTUnwrap(EncodingDetector.detect(bytes), "\(encoding)")
                XCTAssertEqual(detection.encoding.decode(bytes)?.text, text, "\(encoding) detected as \(detection.encoding)")
            }
        }
        // Plain ASCII is its own answer.
        XCTAssertEqual(EncodingDetector.detect(Data("He said it was fine".utf8))?.encoding, .ascii)
    }

    // MARK: Pieces

    func testLanguageHint() {
        XCTAssertEqual(EncodingDetector.languageHint(in: swedish), .nordic)
        XCTAssertEqual(EncodingDetector.languageHint(in: english), .english)
        XCTAssertEqual(EncodingDetector.languageHint(in: french), .french)
        XCTAssertEqual(EncodingDetector.languageHint(in: german), .german)
        XCTAssertEqual(EncodingDetector.languageHint(in: spanish), .spanish)
        XCTAssertNil(EncodingDetector.languageHint(in: "abc 123 x y z"))
        XCTAssertNil(EncodingDetector.languageHint(in: "He said it was fine"))
    }

    func testScorePrefersRealLettersOverGarbage() {
        XCTAssertGreaterThan(EncodingDetector.score("tråkigt med sådana små saker"), EncodingDetector.score("trŒkigt med s†dana smŒ saker"))
        XCTAssertGreaterThan(EncodingDetector.score("“quoted” text"), EncodingDetector.score("ìquotedî text"))
        XCTAssertLessThan(EncodingDetector.score("a\u{0081}b\u{0090}c"), 0)
        XCTAssertLessThan(EncodingDetector.score("Ω ∑ ∏ ≤ ≥"), 0)
        XCTAssertEqual(EncodingDetector.score("plain ascii text!"), 0)
    }

    func testConfidenceLevels() {
        XCTAssertEqual(ConfidenceLevel(confidence: 0.95), .high)
        XCTAssertEqual(ConfidenceLevel(confidence: 0.7), .medium)
        XCTAssertEqual(ConfidenceLevel(confidence: 0.4), .low)
        XCTAssertTrue(ConfidenceLevel.low < .high)
    }

    func testOnlyTheStartOfAHugeFileIsScored() throws {
        let filler = String(repeating: "lite text med å och ä ", count: 30_000) // well over the scoring limit
        let asMac = TextEncoding.macRoman.encode(filler)!
        XCTAssertGreaterThan(asMac.count, EncodingDetector.scoringLimit)
        XCTAssertEqual(EncodingDetector.detect(asMac)?.encoding, .macRoman)
    }
}
