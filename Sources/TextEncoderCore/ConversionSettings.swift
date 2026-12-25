/// Which encoding files are read as.
public enum SourceChoice: Codable, Equatable, Sendable, Hashable {
    /// Work out the encoding of each file on its own.
    case auto
    /// Read every file as this encoding.
    case fixed(TextEncoding)
}

/// Everything that decides how a batch of files is converted.
public struct ConversionSettings: Codable, Equatable, Sendable, Hashable {
    public var source: SourceChoice = .auto
    public var target: TextEncoding = .utf8
    public var lineEndings: LineEnding = .keep
    public var output: OutputMode = .replaceWithBackup
    public var backupNaming: BackupNaming = .dashDashBackup
    public var keepModifiedDate = true
    public var includeSubfolders = true

    public init(
        source: SourceChoice = .auto,
        target: TextEncoding = .utf8,
        lineEndings: LineEnding = .keep,
        output: OutputMode = .replaceWithBackup,
        backupNaming: BackupNaming = .dashDashBackup,
        keepModifiedDate: Bool = true,
        includeSubfolders: Bool = true
    ) {
        self.source = source
        self.target = target
        self.lineEndings = lineEndings
        self.output = output
        self.backupNaming = backupNaming
        self.keepModifiedDate = keepModifiedDate
        self.includeSubfolders = includeSubfolders
    }

    /// Whether `other` would produce different bytes, and so change the preview and every file's status.
    public func convertsDifferently(than other: ConversionSettings) -> Bool {
        source != other.source || target != other.target || lineEndings != other.lineEndings
    }
}
