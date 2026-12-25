import XCTest
@testable import TextEncoderCore

final class BinaryDetectorTests: XCTestCase {
    private func classify(_ bytes: [UInt8]) -> ContentKind {
        BinaryDetector.classify(Data(bytes))
    }

    func testEmpty() {
        XCTAssertEqual(classify([]), .empty)
    }

    func testTextFiles() {
        XCTAssertEqual(classify(Array("Hello, world!".utf8)), .text)
        XCTAssertEqual(classify(Array("Hej, jag heter Åke och kommer från Småland.\n".utf8)), .text)
        XCTAssertEqual(classify(Array("Rad ett\r\nRad två\nRad tre\r".utf8)), .text, "every line break style")
        XCTAssertEqual(classify(Array("col\tcol\tcol\u{0C}page".utf8)), .text, "tabs and form feed")
        XCTAssertEqual(classify(Array("{\n  \"name\": \"Björn\",\n  \"ok\": true\n}\n".utf8)), .text)
        XCTAssertEqual(classify(Array("Hej\r\n".utf8) + [0x1A]), .text, "end of file marker")
    }

    func testUTF16IsText() {
        XCTAssertEqual(classify([0xFF, 0xFE, 0x61, 0x00, 0xE5, 0x00]), .text, "little endian with mark")
        XCTAssertEqual(classify([0xFE, 0xFF, 0x00, 0x61, 0x00, 0xE5]), .text, "big endian with mark")
        let units = Array("Hello, world!".utf16)
        let littleEndian = units.flatMap { [UInt8(truncatingIfNeeded: $0), UInt8(truncatingIfNeeded: $0 >> 8)] }
        let bigEndian = units.flatMap { [UInt8(truncatingIfNeeded: $0 >> 8), UInt8(truncatingIfNeeded: $0)] }
        XCTAssertEqual(classify(littleEndian), .text, "little endian without mark")
        XCTAssertEqual(classify(bigEndian), .text, "big endian without mark")
    }

    func testUTF8ByteOrderMarkIsText() {
        XCTAssertEqual(classify([0xEF, 0xBB, 0xBF, 0x61]), .text)
    }

    func testBinaryFiles() {
        let png: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52]
        XCTAssertEqual(classify(png), .binary)
        XCTAssertEqual(classify([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46]), .binary, "JPEG")
        XCTAssertEqual(classify([0x25, 0x50, 0x44, 0x46, 0x2D, 0x31, 0x2E, 0x34, 0x00]), .binary, "PDF with a zero")
        XCTAssertEqual(classify(Array("abc".utf8) + [0x00] + Array("def".utf8)), .binary, "one zero is enough")
    }

    func testZerosInEveryOtherBytePositionAreText() {
        XCTAssertEqual(classify([0x61, 0x00, 0x62, 0x00, 0x63, 0x00, 0x64, 0x00]), .text)
        XCTAssertEqual(classify([0x00, 0x61, 0x00, 0x62, 0x00, 0x63, 0x00, 0x64]), .text)
        XCTAssertEqual(classify([0x61, 0x00, 0x62, 0x00, 0x63, 0x00, 0x64, 0x00, 0x00, 0x00, 0x00]), .binary, "zeros on both sides of the odd bytes")
    }

    func testManyControlCharactersMeanBinary() {
        let text = [UInt8](repeating: 0x41, count: 90)
        let fewControls = text + [UInt8](repeating: 0x01, count: 9)
        let manyControls = text + [UInt8](repeating: 0x01, count: 12)
        XCTAssertEqual(classify(fewControls), .text)
        XCTAssertEqual(classify(manyControls), .binary)
    }

    func testRandomBytesAreBinary() {
        var state: UInt64 = 7
        var bytes = [UInt8]()
        for _ in 0..<4096 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            bytes.append(UInt8(truncatingIfNeeded: state >> 33))
        }
        XCTAssertEqual(classify(bytes), .binary)
    }

    func testOnlyTheFirst64KilobytesAreLookedAt() {
        let longText = [UInt8](repeating: 0x61, count: BinaryDetector.sampleLimit + 1000)
        XCTAssertEqual(classify(longText), .text)
        var textThenZero = longText
        textThenZero[BinaryDetector.sampleLimit + 500] = 0
        XCTAssertEqual(classify(textThenZero), .text, "a zero past the sample is not seen")
    }
}
