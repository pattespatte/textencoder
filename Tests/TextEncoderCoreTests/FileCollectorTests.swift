import XCTest
@testable import TextEncoderCore

final class FileCollectorTests: XCTestCase {
    private var root: URL!
    private var a: URL!
    private var b: URL!
    private var c: URL!
    private var d: URL!
    private var image: URL!
    private var hidden: URL!

    override func setUpWithError() throws {
        root = try makeTemporaryDirectory()
        let sub = root.appendingPathComponent("sub", isDirectory: true)
        let deep = sub.appendingPathComponent("deep", isDirectory: true)
        let app = root.appendingPathComponent("Tool.app", isDirectory: true)
        let resources = app.appendingPathComponent("Contents", isDirectory: true)
        for folder in [sub, deep, app, resources] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        a = try makeFile("a.txt", bytes: Data("a".utf8), in: root)
        b = try makeFile("B.md", bytes: Data("b".utf8), in: root)
        hidden = try makeFile(".hidden.txt", bytes: Data("h".utf8), in: root)
        c = try makeFile("c.txt", bytes: Data("c".utf8), in: sub)
        d = try makeFile("d.txt", bytes: Data("d".utf8), in: deep)
        image = try makeFile("image.png", bytes: Data([0x89, 0x50, 0x4E, 0x47, 0x00]), in: deep)
        try makeFile("inside.txt", bytes: Data("x".utf8), in: resources)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("link.txt"), withDestinationURL: a)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("linkdir"), withDestinationURL: sub)
    }

    private func names(_ urls: [URL]) -> [String] {
        urls.map(\.lastPathComponent)
    }

    func testFoldersAreWalkedRecursively() {
        XCTAssertEqual(names(FileCollector.collect([root!], includeSubfolders: true)), ["a.txt", "B.md", "c.txt", "d.txt", "image.png"])
    }

    func testRecursionCanBeTurnedOff() {
        XCTAssertEqual(names(FileCollector.collect([root!], includeSubfolders: false)), ["a.txt", "B.md"])
    }

    func testFilesAndFoldersCanBeMixedAndAreSortedAndUnique() {
        let urls = [d!, root!, a!, root!, image!]
        XCTAssertEqual(names(FileCollector.collect(urls, includeSubfolders: true)), ["a.txt", "B.md", "c.txt", "d.txt", "image.png"])
    }

    func testASingleFileIsItself() {
        XCTAssertEqual(FileCollector.collect([a!], includeSubfolders: true), [a!])
    }

    func testHiddenPackagesAndSymbolicLinksInsideAFolderAreSkipped() {
        let found = FileCollector.collect([root!], includeSubfolders: true)
        XCTAssertFalse(found.contains(hidden!))
        XCTAssertTrue(found.filter { $0.path.contains("Tool.app") }.isEmpty)
        XCTAssertFalse(found.contains { $0.lastPathComponent == "link.txt" })
        XCTAssertFalse(found.contains { $0.lastPathComponent == "linkdir" })
    }

    func testItemsDroppedByThemselvesAreTakenUnlessTheyArePackagesOrLinks() {
        XCTAssertEqual(FileCollector.collect([hidden!], includeSubfolders: true), [hidden!])
        XCTAssertTrue(FileCollector.collect([root!.appendingPathComponent("Tool.app")], includeSubfolders: true).isEmpty)
        XCTAssertTrue(FileCollector.collect([root!.appendingPathComponent("link.txt")], includeSubfolders: true).isEmpty)
        XCTAssertTrue(FileCollector.collect([root!.appendingPathComponent("linkdir")], includeSubfolders: true).isEmpty)
    }

    func testAMissingItemGivesNothing() {
        XCTAssertTrue(FileCollector.collect([root!.appendingPathComponent("nope.txt")], includeSubfolders: true).isEmpty)
    }

    func testEmptyInputGivesNothing() {
        XCTAssertTrue(FileCollector.collect([], includeSubfolders: true).isEmpty)
    }
}
