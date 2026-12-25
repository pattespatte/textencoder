import Foundation

/// What happens to a converted file.
public enum OutputMode: String, CaseIterable, Codable, Sendable, Hashable {
    /// The converted file takes the original's name and the original is kept next to it under a backup name.
    case replaceWithBackup
    /// The converted file takes the original's name and nothing is kept of the original.
    case replace
    /// The original is not touched and the converted file is saved next to it as `name--converted.ext`.
    case saveCopy

    public var displayName: String {
        switch self {
        case .replaceWithBackup: "Replace originals and keep backups"
        case .replace: "Replace originals (no backup)"
        case .saveCopy: "Keep originals, save copies"
        }
    }
}

/// How backup files are named. A taken name gets a number before the extension, as in "name--backup 2.txt".
public enum BackupNaming: String, CaseIterable, Codable, Sendable, Hashable {
    case dashDashBackup
    case bakBeforeExtension
    case bakAfterExtension

    public var displayName: String {
        switch self {
        case .dashDashBackup: "name--backup.txt"
        case .bakBeforeExtension: "name.bak.txt"
        case .bakAfterExtension: "name.txt.bak"
        }
    }
}

/// A file that was written.
public struct WrittenFile: Sendable, Equatable {
    /// The converted file.
    public var converted: URL
    /// The untouched original, when a backup was made.
    public var backup: URL?

    public init(converted: URL, backup: URL?) {
        self.converted = converted
        self.backup = backup
    }
}

/// Writes converted files the safe way: to a temporary file first, then into place in one step.
public enum FileWriter {
    /// Writes `data` as the converted form of `original`, following `mode`.
    public static func write(_ data: Data, to original: URL, mode: OutputMode, backupNaming: BackupNaming = .dashDashBackup, keepModifiedDate: Bool = true) throws -> WrittenFile {
        let fileManager = FileManager.default
        let attributes = try fileManager.attributesOfItem(atPath: original.path)
        let temporary = original.deletingLastPathComponent()
            .appendingPathComponent(".\(original.lastPathComponent).textencoder-\(UUID().uuidString)")
        defer {
            try? fileManager.removeItem(at: temporary)
        }
        try data.write(to: temporary, options: .atomic)

        switch mode {
        case .saveCopy:
            let copy = availableSibling(of: original) { variantName($0, counter: $1, kind: .copy) }
            try fileManager.moveItem(at: temporary, to: copy)
            try apply(attributes, to: copy, keepModifiedDate: keepModifiedDate, isNewFile: true)
            return WrittenFile(converted: copy, backup: nil)

        case .replaceWithBackup:
            let backup = availableSibling(of: original) { variantName($0, counter: $1, kind: .backup(backupNaming)) }
            // A copy keeps the original's dates and everything else Finder knows about it.
            try fileManager.copyItem(at: original, to: backup)
            let replaced = try put(temporary, at: original)
            try apply(attributes, to: replaced, keepModifiedDate: keepModifiedDate, isNewFile: false)
            return WrittenFile(converted: replaced, backup: backup)

        case .replace:
            let replaced = try put(temporary, at: original)
            try apply(attributes, to: replaced, keepModifiedDate: keepModifiedDate, isNewFile: false)
            return WrittenFile(converted: replaced, backup: nil)
        }
    }

    // MARK: Internals

    enum NameKind {
        case copy
        case backup(BackupNaming)
    }

    /// Splits "name.ext" into its parts. A hidden file such as ".gitignore" has no extension.
    static func nameParts(of name: String) -> (base: String, extension: String) {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex, name.index(after: dot) != name.endIndex else {
            return (name, "")
        }
        return (String(name[..<dot]), String(name[name.index(after: dot)...]))
    }

    /// The name for a backup or a copy. The counter goes before the extension: "name--backup 2.txt".
    static func variantName(_ name: String, counter: Int, kind: NameKind) -> String {
        let parts = nameParts(of: name)
        let number = counter > 1 ? " \(counter)" : ""
        let fileExtension = parts.extension.isEmpty ? "" : "." + parts.extension
        switch kind {
        case .copy:
            return parts.base + "--converted" + number + fileExtension
        case .backup(let naming):
            switch naming {
            case .dashDashBackup:
                return parts.base + "--backup" + number + fileExtension
            case .bakBeforeExtension:
                return parts.base + ".bak" + number + fileExtension
            case .bakAfterExtension:
                return parts.base + number + fileExtension + ".bak"
            }
        }
    }

    /// A name next to `url` that nobody uses yet.
    static func availableSibling(of url: URL, naming: (String, Int) -> String) -> URL {
        let directory = url.deletingLastPathComponent()
        let name = url.lastPathComponent
        let fileManager = FileManager.default
        for counter in 1...10_000 {
            let candidate = directory.appendingPathComponent(naming(name, counter))
            if !fileManager.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return directory.appendingPathComponent(naming(name, Int.random(in: 10_001...1_000_000)))
    }

    /// Moves the finished file onto the original's name in one step, keeping the original's extra attributes such as Finder tags.
    private static func put(_ temporary: URL, at destination: URL) throws -> URL {
        do {
            return try FileManager.default.replaceItemAt(destination, withItemAt: temporary) ?? destination
        } catch {
            // Some volumes cannot swap files the safe way; a rename is still a single step.
            guard rename(temporary.path, destination.path) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            return destination
        }
    }

    /// Gives the new file the original's permissions and, unless told otherwise, its modification date.
    private static func apply(_ attributes: [FileAttributeKey: Any], to new: URL, keepModifiedDate: Bool, isNewFile: Bool) throws {
        var toApply: [FileAttributeKey: Any] = [:]
        if let permissions = attributes[.posixPermissions] {
            toApply[.posixPermissions] = permissions
        }
        if keepModifiedDate, let date = attributes[.modificationDate] {
            toApply[.modificationDate] = date
        } else {
            toApply[.modificationDate] = Date()
        }
        if !isNewFile, let creationDate = attributes[.creationDate] {
            toApply[.creationDate] = creationDate
        }
        guard !toApply.isEmpty else { return }
        try FileManager.default.setAttributes(toApply, ofItemAtPath: new.path)
    }
}
