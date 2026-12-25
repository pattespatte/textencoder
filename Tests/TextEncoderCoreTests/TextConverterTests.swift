import XCTest
@testable import TextEncoderCore

final class TextConverterTests: XCTestCase {
    private let swedish = "Hej, jag heter Åke och kommer från Småland. Kan du träffa mig på tåget imorgon? Mvh, Björn"
    private let typography = "“Quotes” and ‘apostrophes’ – dashes — ellipsis… • bullet € ™ † ‡ ‰ © ® § ¶ ° « »"

    private func bytes(_ text: String, _ encoding: TextEncoding) -> Data {
        encoding.encode(text)!
    }

    // MARK: Parity with iconv, the engine of the earlier scripts

    func testMatchesIconvForTheEarlierConversionDirections() throws {
        let samples = [swedish, typography, swedish + "\r\n" + typography]
        for sample in samples {
            let utf8 = Data(sample.utf8)
            let windows = try XCTUnwrap(TextEncoding.windows1252.encode(sample))
            let mac = try XCTUnwrap(TextEncoding.macRoman.encode(sample))

            // text-convert-iconv-utf8-2-mac
            XCTAssertEqual(TextConverter.convert(utf8, source: .utf8, target: .macRoman)?.data, TestSupport.iconv(utf8, from: "UTF-8", to: "MACINTOSH"))
            // text-convert-iconv-win-2-mac (Windows-1252 to UTF-8)
            XCTAssertEqual(TextConverter.convert(windows, source: .windows1252, target: .utf8)?.data, TestSupport.iconv(windows, from: "WINDOWS-1252", to: "UTF-8"))
            // text-convert-iconv-mac-2-utf8
            XCTAssertEqual(TextConverter.convert(mac, source: .macRoman, target: .utf8)?.data, TestSupport.iconv(mac, from: "MACINTOSH", to: "UTF-8"))
            // the direction the earlier tools did not cover
            XCTAssertEqual(TextConverter.convert(utf8, source: .utf8, target: .windows1252)?.data, TestSupport.iconv(utf8, from: "UTF-8", to: "WINDOWS-1252"))
        }
    }

    func testLineBreaksSurviveEveryConversion() {
        let text = "Rad ett\r\nRad två\nRad tre\r"
        let utf8 = Data(text.utf8)
        for target in [TextEncoding.windows1252, .macRoman, .utf16LE] {
            let result = TextConverter.convert(utf8, source: .utf8, target: target)!
            XCTAssertEqual(result.originalText, text)
            XCTAssertEqual(result.convertedText, text, "\(target) should keep the line breaks")
        }
    }

    // MARK: Line endings

    func testLineEndingsAreConvertedWhenAsked() {
        let input = Data("a\r\nb\nc\rd\n".utf8)
        XCTAssertEqual(TextConverter.convert(input, source: .utf8, target: .utf8, lineEndings: .lf)?.convertedText, "a\nb\nc\nd\n")
        XCTAssertEqual(TextConverter.convert(input, source: .utf8, target: .utf8, lineEndings: .crlf)?.convertedText, "a\r\nb\r\nc\r\nd\r\n")
        XCTAssertEqual(TextConverter.convert(input, source: .utf8, target: .utf8, lineEndings: .cr)?.convertedText, "a\rb\rc\rd\r")
        XCTAssertEqual(TextConverter.convert(input, source: .utf8, target: .utf8, lineEndings: .keep)?.convertedText, "a\r\nb\nc\rd\n")
    }

    func testLineEndingsAreConvertedForSingleByteTargetsToo() {
        let input = bytes("Å\r\nÄ\r\n", .macRoman)
        let result = TextConverter.convert(input, source: .macRoman, target: .windows1252, lineEndings: .lf)!
        XCTAssertEqual(result.data, bytes("Å\nÄ\n", .windows1252))
    }

    // MARK: Characters the target cannot represent

    func testUnconvertibleCharactersBecomeQuestionMarks() {
        let input = Data("Hej 😀 – å".utf8)

        let ascii = TextConverter.convert(input, source: .utf8, target: .ascii)!
        XCTAssertEqual(ascii.convertedText, "Hej ? ? ?")
        XCTAssertEqual(ascii.replacedCount, 3)
        XCTAssertEqual(ascii.replacedPositions, [4, 6, 8])
        XCTAssertEqual(ascii.replacedSamples, ["😀", "–", "å"])
        XCTAssertEqual(String(decoding: ascii.data, as: UTF8.self), "Hej ? ? ?")

        let windows = TextConverter.convert(input, source: .utf8, target: .windows1252)!
        XCTAssertEqual(windows.convertedText, "Hej ? – å")
        XCTAssertEqual(windows.replacedCount, 1)
        XCTAssertEqual(windows.replacedSamples, ["😀"])

        let mac = TextConverter.convert(input, source: .utf8, target: .macRoman)!
        XCTAssertEqual(mac.replacedCount, 1)
        XCTAssertEqual(mac.convertedText, "Hej ? – å")
    }

    func testOneLossyCharacterIsCountedOnce() {
        let input = Data("a😀😀😀b".utf8)
        let result = TextConverter.convert(input, source: .utf8, target: .windows1252)!
        XCTAssertEqual(result.convertedText, "a???b")
        XCTAssertEqual(result.replacedCount, 3)
        XCTAssertEqual(result.replacedSamples, ["😀"])
        XCTAssertEqual(result.replacedPositions, [1, 2, 3])
    }

    func testReplacingKeepsCharacterPositionsAligned() {
        let input = Data("å 😀 ä\r\nö 😀".utf8)
        let result = TextConverter.convert(input, source: .utf8, target: .ascii, lineEndings: .lf)!
        XCTAssertEqual(result.originalText.count, result.convertedText.count)
        for position in result.replacedPositions {
            XCTAssertEqual(Array(result.convertedText)[position], "?")
        }
        XCTAssertEqual(result.convertedText, "? ? ?\n? ?")
    }

    func testExistingQuestionMarksAreNotCounted() {
        let input = Data("Vad? 😀".utf8)
        let result = TextConverter.convert(input, source: .utf8, target: .windows1252)!
        XCTAssertEqual(result.convertedText, "Vad? ?")
        XCTAssertEqual(result.replacedCount, 1)
        XCTAssertEqual(result.replacedPositions, [5])
    }

    // MARK: Unchanged output

    func testUnchangedOutputIsDetected() {
        let ascii = Data("plain text\n".utf8)
        XCTAssertEqual(TextConverter.convert(ascii, source: .ascii, target: .utf8)?.isUnchanged, true)
        XCTAssertEqual(TextConverter.convert(ascii, source: .utf8, target: .windows1252)?.isUnchanged, true)
        XCTAssertEqual(TextConverter.convert(ascii, source: .ascii, target: .utf16LE)?.isUnchanged, false)

        let windows = bytes(swedish, .windows1252)
        XCTAssertEqual(TextConverter.convert(windows, source: .windows1252, target: .windows1252)?.isUnchanged, true)
        XCTAssertEqual(TextConverter.convert(windows, source: .windows1252, target: .utf8)?.isUnchanged, false)

        let withBOM = Data([0xEF, 0xBB, 0xBF]) + Data("å".utf8)
        XCTAssertEqual(TextConverter.convert(withBOM, source: .utf8, target: .utf8)?.isUnchanged, false, "the byte order mark is removed")
        XCTAssertEqual(TextConverter.convert(withBOM, source: .utf8, target: .utf8BOM)?.isUnchanged, true)
        XCTAssertEqual(TextConverter.convert(Data("å".utf8), source: .utf8, target: .utf8BOM)?.isUnchanged, false)
    }

    func testLineEndingChangeAloneMakesAFileChanged() {
        let input = Data("a\nb\n".utf8)
        XCTAssertEqual(TextConverter.convert(input, source: .utf8, target: .utf8, lineEndings: .keep)?.isUnchanged, true)
        XCTAssertEqual(TextConverter.convert(input, source: .utf8, target: .utf8, lineEndings: .crlf)?.isUnchanged, false)
        XCTAssertEqual(TextConverter.convert(input, source: .utf8, target: .utf8, lineEndings: .lf)?.isUnchanged, true)
    }

    // MARK: Invalid input

    func testInvalidInputIsRejected() {
        let windows = bytes("å", .windows1252)
        XCTAssertNil(TextConverter.convert(windows, source: .utf8, target: .utf16LE))
        XCTAssertNil(TextConverter.convert(windows, source: .ascii, target: .utf8))
        XCTAssertNil(TextConverter.convert(Data([0x00, 0xD8]), source: .utf16LE, target: .utf8))
    }

    func testUTF16TargetWritesBOMAndUTF16SourceLosesIt() {
        let result = TextConverter.convert(Data("å".utf8), source: .utf8, target: .utf16BE)!
        XCTAssertEqual(result.data, Data([0xFE, 0xFF, 0x00, 0xE5]))
        let back = TextConverter.convert(result.data, source: .utf16BE, target: .utf8)!
        XCTAssertEqual(back.data, Data("å".utf8))
        XCTAssertEqual(back.originalText, "å")
    }

    func testEmptyInput() {
        let result = TextConverter.convert(Data(), source: .utf8, target: .windows1252)!
        XCTAssertEqual(result.data, Data())
        XCTAssertEqual(result.isUnchanged, true)
        XCTAssertEqual(result.replacedCount, 0)
    }
}
