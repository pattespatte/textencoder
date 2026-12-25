import XCTest
@testable import TextEncoderCore

final class FileWriterTests: XCTestCase {
    private var folder: URL!
    private var original: URL!
    private let old = Data("gammal".utf8)
    private let new = Data("ny".utf8)

    override func setUpWithError() throws {
        folder = try makeTemporaryDirectory()
        original = try makeFile("name.txt", bytes: old, in: folder)
    }

    private func contents(_ url: URL) throws -> Data {
        try Data(contentsOf: url)
    }

    private func siblings() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
    }

    private func modificationDate(of url: URL) throws -> Date {
        try XCTUnwrap(FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date)
    }

    func testReplaceWithBackup() throws {
        let written = try FileWriter.write(new, to: original, mode: .replaceWithBackup)
        XCTAssertEqual(written.converted, original)
        XCTAssertEqual(written.backup?.lastPathComponent, "name--backup.txt")
        XCTAssertEqual(try contents(original), new)
        XCTAssertEqual(try contents(written.backup!), old)
        XCTAssertEqual(try siblings(), ["name--backup.txt", "name.txt"])
    }

    func testReplaceWithoutBackupLeavesNoExtraFile() throws {
        let written = try FileWriter.write(new, to: original, mode: .replace)
        XCTAssertNil(written.backup)
        XCTAssertEqual(written.converted, original)
        XCTAssertEqual(try contents(original), new)
        XCTAssertEqual(try siblings(), ["name.txt"])
    }

    func testSaveCopyLeavesTheOriginalAlone() throws {
        let written = try FileWriter.write(new, to: original, mode: .saveCopy)
        XCTAssertEqual(written.converted.lastPathComponent, "name--converted.txt")
        XCTAssertNil(written.backup)
        XCTAssertEqual(try contents(original), old)
        XCTAssertEqual(try contents(written.converted), new)
    }

    func testTakenBackupNamesGetANumber() throws {
        try makeFile("name--backup.txt", bytes: Data("first".utf8), in: folder)
        try makeFile("name--backup 2.txt", bytes: Data("second".utf8), in: folder)
        let written = try FileWriter.write(new, to: original, mode: .replaceWithBackup)
        XCTAssertEqual(written.backup?.lastPathComponent, "name--backup 3.txt")
        XCTAssertEqual(try contents(written.backup!), old)
        XCTAssertEqual(try contents(folder.appendingPathComponent("name--backup.txt")), Data("first".utf8), "an earlier backup is never overwritten")
    }

    func testTakenCopyNamesGetANumber() throws {
        try makeFile("name--converted.txt", bytes: Data("first".utf8), in: folder)
        let written = try FileWriter.write(new, to: original, mode: .saveCopy)
        XCTAssertEqual(written.converted.lastPathComponent, "name--converted 2.txt")
    }

    func testBackupNamingStyles() throws {
        let styles: [(BackupNaming, String)] = [
            (.dashDashBackup, "name--backup.txt"),
            (.bakBeforeExtension, "name.bak.txt"),
            (.bakAfterExtension, "name.txt.bak"),
        ]
        for (naming, expected) in styles {
            let written = try FileWriter.write(new, to: original, mode: .replaceWithBackup, backupNaming: naming)
            XCTAssertEqual(written.backup?.lastPathComponent, expected)
        }
    }

    func testNamesForAllKindsOfFile() {
        let naming = FileWriter.variantName
        XCTAssertEqual(naming(".gitignore", 1, .backup(.dashDashBackup)), ".gitignore--backup")
        XCTAssertEqual(naming(".gitignore", 2, .copy), ".gitignore--converted 2")
        XCTAssertEqual(naming("archive.tar.gz", 1, .backup(.bakAfterExtension)), "archive.tar.gz.bak")
        XCTAssertEqual(naming("archive.tar.gz", 3, .backup(.bakBeforeExtension)), "archive.tar.bak 3.gz")
        XCTAssertEqual(naming("notes.", 1, .copy), "notes.--converted")
        XCTAssertEqual(naming("README", 2, .backup(.bakAfterExtension)), "README 2.bak")
        XCTAssertEqual(naming("a.b.c", 1, .copy), "a.b--converted.c")
    }

    func testModificationDateIsKeptOrRenewed() throws {
        let oldDate = Date(timeIntervalSince1970: 1_000_000_000)
        try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: original.path)

        try FileWriter.write(new, to: original, mode: .replaceWithBackup, keepModifiedDate: true)
        XCTAssertEqual(try modificationDate(of: original).timeIntervalSince1970, oldDate.timeIntervalSince1970, accuracy: 2)
        XCTAssertEqual(try modificationDate(of: folder.appendingPathComponent("name--backup.txt")).timeIntervalSince1970, oldDate.timeIntervalSince1970, accuracy: 2)

        try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: original.path)
        try FileWriter.write(old, to: original, mode: .replace, keepModifiedDate: false)
        XCTAssertEqual(try modificationDate(of: original).timeIntervalSinceNow, 0, accuracy: 60)

        try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: original.path)
        try FileManager.default.removeItem(at: folder.appendingPathComponent("name--backup.txt"))
        let copy = try FileWriter.write(new, to: original, mode: .saveCopy, keepModifiedDate: true)
        XCTAssertEqual(try modificationDate(of: copy.converted).timeIntervalSince1970, oldDate.timeIntervalSince1970, accuracy: 2)
    }

    func testPermissionsAreKept() throws {
        try FileManager.default.setAttributes([.posixPermissions: 0o754], ofItemAtPath: original.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: original.path)
        let written = try FileWriter.write(new, to: original, mode: .replaceWithBackup)
        let mode = try FileManager.default.attributesOfItem(atPath: written.converted.path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o600)
        try FileManager.default.setAttributes([.posixPermissions: 0o754], ofItemAtPath: original.path)
        let executable = try FileWriter.write(new, to: original, mode: .replace)
        let executableMode = try FileManager.default.attributesOfItem(atPath: executable.converted.path)[.posixPermissions] as? Int
        XCTAssertEqual(executableMode, 0o754, "an executable bit must survive")
    }

    func testAnUnwritableFolderLeavesTheOriginalUntouched() throws {
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        addTeardownBlock { [folder] in
            guard let folder else { return }
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        }
        XCTAssertThrowsError(try FileWriter.write(new, to: original, mode: .replaceWithBackup))
        XCTAssertEqual(try contents(original), old)
        XCTAssertEqual(try siblings(), ["name.txt"])
    }

    func testAMissingOriginalIsAnError() throws {
        let missing = folder.appendingPathComponent("gone.txt")
        XCTAssertThrowsError(try FileWriter.write(new, to: missing, mode: .replace))
    }
}
