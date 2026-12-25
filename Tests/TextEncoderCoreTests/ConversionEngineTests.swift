import XCTest
@testable import TextEncoderCore

final class ConversionEngineTests: XCTestCase {
    private let swedish = "Hej, jag heter Åke och kommer från Småland. Kan du träffa mig på tåget imorgon? Mvh, Björn"

    private var folder: URL!
    private var windowsFile: URL!
    private var macFile: URL!
    private var utf8File: URL!
    private var breaksFile: URL!
    private var binaryFile: URL!
    private var emptyFile: URL!

    override func setUpWithError() throws {
        folder = try makeTemporaryDirectory()
        windowsFile = try makeFile("windows.txt", bytes: TextEncoding.windows1252.encode(swedish)!, in: folder)
        macFile = try makeFile("mac.txt", bytes: TextEncoding.macRoman.encode(swedish)!, in: folder)
        utf8File = try makeFile("utf8.txt", bytes: Data(swedish.utf8), in: folder)
        breaksFile = try makeFile("breaks.txt", bytes: Data("a\nb\nc".utf8), in: folder)
        binaryFile = try makeFile("image.png", bytes: Data([0x89, 0x50, 0x4E, 0x47, 0x00]), in: folder)
        emptyFile = try makeFile("empty.txt", bytes: Data(), in: folder)
    }

    private func plan(_ url: URL, settings: ConversionSettings = ConversionSettings(), override: TextEncoding? = nil) -> FilePlan {
        ConversionEngine.analyze(url, settings: settings, override: override)
    }

    // MARK: Analysis

    func testReadyFileReportsStatusAndEncoding() throws {
        let p = plan(windowsFile)
        XCTAssertEqual(p.status, .ready)
        XCTAssertEqual(p.source, .windows1252)
        XCTAssertFalse(p.sourceIsChosen)
        XCTAssertEqual(p.size, TextEncoding.windows1252.encode(swedish)!.count)
        let lossy = p.warnings.first { if case .replacedCharacters = $0 { true } else { false } }
        XCTAssertNil(lossy, "converting to UTF-8 loses nothing")
    }

    func testFileAlreadyUTF8NeedsNothing() {
        let p = plan(utf8File)
        XCTAssertEqual(p.status, .noChangeNeeded)
        XCTAssertEqual(p.source, .utf8)
    }

    func testFileWithLineEndingChangeIsReady() throws {
        let p = plan(breaksFile, settings: ConversionSettings(lineEndings: .crlf))
        XCTAssertEqual(p.status, .ready)
        XCTAssertEqual(p.lineEndings.summary, "LF")
    }

    func testBinaryFileIsSkipped() {
        let p = plan(binaryFile)
        XCTAssertEqual(p.status, .skippedBinary)
    }

    func testEmptyFileIsSkipped() {
        let p = plan(emptyFile)
        XCTAssertEqual(p.status, .skippedEmpty)
    }

    func testUnreadableFileFails() {
        let p = plan(folder.appendingPathComponent("nope.txt"))
        guard case .failed(let reason) = p.status else { return XCTFail("expected .failed, got \(p.status)") }
        XCTAssertFalse(reason.isEmpty)
    }

    func testInvalidBytesInTheChosenEncodingFail() throws {
        let bad = try makeFile("bad.txt", bytes: Data([0xFF, 0xFE, 0xDD, 0xDD]), in: folder)
        let p = plan(bad, settings: ConversionSettings(source: .fixed(.ascii)))
        guard case .failed(let reason) = p.status else { return XCTFail("expected .failed, got \(p.status)") }
        XCTAssertTrue(reason.contains("ASCII"))
    }

    func testManualSourceOverrideIsMarkedAsChosen() throws {
        let p = plan(utf8File, settings: ConversionSettings(source: .fixed(.macRoman)), override: .macRoman)
        XCTAssertEqual(p.source, .macRoman)
        XCTAssertTrue(p.sourceIsChosen)
    }

    // MARK: Lossy conversion is warned about

    func testAFileThatLosesCharactersWarns() throws {
        let p = try planFile(text: "Hej 😀 – å", savedAs: .utf8, target: .ascii)
        guard case .replacedCharacters(let count, let samples) = p.warnings.first! else { return XCTFail("expected replacedCharacters") }
        XCTAssertEqual(count, 3)
        XCTAssertEqual(samples, ["😀", "–", "å"])
        XCTAssertEqual(p.status, .ready)
    }

    // MARK: Conversion write

    func testConvertWritesAndKeepsDates() throws {
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000_000_000)], ofItemAtPath: windowsFile.path)
        let p = plan(windowsFile)
        let outcome = ConversionEngine.apply(p, settings: ConversionSettings())
        guard case .written(let written) = outcome else { return XCTFail("expected .written, got \(outcome)") }
        XCTAssertEqual(try contents(written.converted), Data(swedish.utf8))
        XCTAssertEqual(try contents(written.backup!), TextEncoding.windows1252.encode(swedish)!)
        let date = try FileManager.default.attributesOfItem(atPath: written.converted.path)[.modificationDate] as? Date
        XCTAssertEqual(try XCTUnwrap(date).timeIntervalSince1970, 1_000_000_000, accuracy: 2)
    }

    func testConvertRespectsOutputMode() throws {
        let p = plan(windowsFile)
        let settings = ConversionSettings(output: .saveCopy)
        let outcome = ConversionEngine.apply(p, settings: settings)
        guard case .written(let written) = outcome else { return XCTFail("expected .written, got \(outcome)") }
        XCTAssertEqual(try contents(written.converted), Data(swedish.utf8))
        XCTAssertEqual(try contents(windowsFile), TextEncoding.windows1252.encode(swedish)!)
        XCTAssertNil(written.backup)
    }

    func testConvertReflectsLineEndings() throws {
        let settings = ConversionSettings(source: .fixed(.utf8), lineEndings: .crlf)
        let outcome = ConversionEngine.apply(plan(breaksFile, settings: settings), settings: settings)
        guard case .written(let written) = outcome else { return XCTFail("expected .written, got \(outcome)") }
        XCTAssertEqual(try contents(written.converted), Data("a\r\nb\r\nc".utf8))
    }

    func testAlreadyConvertedFileReportsUnchanged() throws {
        let p = plan(utf8File)
        let outcome = ConversionEngine.apply(p, settings: ConversionSettings())
        guard case .unchanged = outcome else { return XCTFail("expected .unchanged, got \(outcome)") }
        XCTAssertEqual(try contents(utf8File), Data(swedish.utf8))
    }

    func testFileChangedSinceAnalysisFails() throws {
        // Analyzed as UTF-8 text to convert to UTF-16, then replaced with bytes that are not UTF-8.
        let p = plan(utf8File, settings: ConversionSettings(target: .utf16LE))
        try Data([0xFF, 0xFE]).write(to: utf8File)
        let outcome = ConversionEngine.apply(p, settings: ConversionSettings(source: .fixed(.utf8), target: .utf16LE))
        guard case .failed = outcome else { return XCTFail("expected .failed, got \(outcome)") }
    }

    func testUTF16FileWithoutMarkIsConverted() throws {
        let bytes = TextEncoding.utf16LE.encode(swedish)!
        let utf16 = try makeFile("utf16.txt", bytes: Data(bytes.dropFirst(2)), in: folder)
        let p = plan(utf16)
        XCTAssertEqual(p.status, .ready)
        XCTAssertEqual(p.source, .utf16LE)
    }

    // MARK: Pieces

    private func planFile(text: String, savedAs: TextEncoding, target: TextEncoding = .utf8) throws -> FilePlan {
        let settings = ConversionSettings(target: target)
        return plan(try makeFile("f.txt", bytes: savedAs.encode(text)!, in: folder), settings: settings)
    }

    private func contents(_ url: URL) throws -> Data {
        try Data(contentsOf: url)
    }
}
