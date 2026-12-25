import Foundation

/// What will happen to one file.
public enum PlanStatus: Sendable, Equatable {
    /// The file will be written.
    case ready
    /// The file already has the wanted bytes.
    case noChangeNeeded
    case skippedBinary
    case skippedEmpty
    case failed(String)
}

/// Something worth a second look before converting.
public enum PlanWarning: Sendable, Equatable {
    /// Characters the target encoding cannot represent will become "?".
    case replacedCharacters(count: Int, samples: [String])
    /// The detected encoding is a guess.
    case uncertainEncoding(message: String)
    /// JSON must be Unicode; the chosen target would make the file invalid.
    case jsonNotUnicode
}

/// What one file is and what will happen to it.
public struct FilePlan: Sendable, Equatable, Identifiable {
    public var url: URL
    public var size: Int
    public var detection: Detection?
    /// The encoding the file will be read with, once known.
    public var source: TextEncoding?
    /// Whether `source` was chosen by hand rather than detected.
    public var sourceIsChosen: Bool
    public var lineEndings: LineEndingStats
    public var status: PlanStatus
    public var warnings: [PlanWarning]
    public var convertedSize: Int?

    public var id: URL { url }

    public init(url: URL, size: Int, detection: Detection? = nil, source: TextEncoding? = nil, sourceIsChosen: Bool = false, lineEndings: LineEndingStats = LineEndingStats(), status: PlanStatus, warnings: [PlanWarning] = [], convertedSize: Int? = nil) {
        self.url = url
        self.size = size
        self.detection = detection
        self.source = source
        self.sourceIsChosen = sourceIsChosen
        self.lineEndings = lineEndings
        self.status = status
        self.warnings = warnings
        self.convertedSize = convertedSize
    }
}

/// How writing one file went.
public enum WriteOutcome: Sendable, Equatable {
    case written(WrittenFile)
    /// The file already had the wanted bytes after all.
    case unchanged
    case failed(String)
}

/// Reads files, works out the plan for each, and writes them when asked.
public enum ConversionEngine {
    /// Looks at one file and works out what will happen to it. Nothing is written. `override` reads the file as that encoding instead of detecting it.
    public static func analyze(_ url: URL, settings: ConversionSettings, override: TextEncoding? = nil) -> FilePlan {
        guard let data = try? Data(contentsOf: url) else {
            return FilePlan(url: url, size: 0, status: .failed("The file could not be read. It may have moved."))
        }
        return analyze(data, url: url, settings: settings, override: override)
    }

    /// Works out the plan for bytes that were already read.
    public static func analyze(_ data: Data, url: URL, settings: ConversionSettings, override: TextEncoding? = nil) -> FilePlan {
        var plan = FilePlan(url: url, size: data.count, status: .failed(""))

        switch BinaryDetector.classify(data) {
        case .empty:
            plan.status = .skippedEmpty
            return plan
        case .binary:
            plan.status = .skippedBinary
            return plan
        case .text:
            break
        }
        if EncodingDetector.hasUTF32ByteOrderMark(in: data) {
            plan.status = .failed("UTF-32 files are not supported.")
            return plan
        }

        // Which encoding to read with.
        if let override {
            plan.source = override
            plan.sourceIsChosen = true
        } else if case .fixed(let fixed) = settings.source {
            plan.source = fixed
            plan.sourceIsChosen = true
        } else if let found = EncodingDetector.detect(data) {
            plan.detection = found
            plan.source = found.encoding
        } else {
            plan.status = .failed("The encoding could not be worked out. Choose it under Source.")
            return plan
        }
        guard let source = plan.source else {
            plan.status = .failed("The encoding could not be worked out. Choose it under Source.")
            return plan
        }

        guard let result = TextConverter.convert(data, source: source, target: settings.target, lineEndings: settings.lineEndings) else {
            plan.status = .failed(invalidDataMessage(data, source: source))
            return plan
        }

        plan.lineEndings = LineEnding.stats(of: Array(result.originalText.utf8))
        if result.replacedCount > 0 {
            plan.warnings.append(.replacedCharacters(count: result.replacedCount, samples: result.replacedSamples))
        }
        if !plan.sourceIsChosen, let detection = plan.detection, detection.level == .low, let note = detection.note {
            plan.warnings.append(.uncertainEncoding(message: note))
        }
        if url.pathExtension.lowercased() == "json", !isUnicode(settings.target) {
            plan.warnings.append(.jsonNotUnicode)
        }

        plan.convertedSize = result.data.count
        plan.status = result.isUnchanged ? .noChangeNeeded : .ready
        return plan
    }

    /// Writes a file whose plan says it is ready. The bytes are read and converted again, so a file changed since it was checked is caught.
    public static func apply(_ plan: FilePlan, settings: ConversionSettings) -> WriteOutcome {
        guard plan.status == .ready || plan.status == .noChangeNeeded, let source = plan.source else {
            return .failed("There was nothing to convert.")
        }
        do {
            let data = try Data(contentsOf: plan.url)
            guard let result = TextConverter.convert(data, source: source, target: settings.target, lineEndings: settings.lineEndings) else {
                return .failed("The file changed since it was checked. Look at it again.")
            }
            if result.isUnchanged {
                return .unchanged
            }
            let written = try FileWriter.write(result.data, to: plan.url, mode: settings.output, backupNaming: settings.backupNaming, keepModifiedDate: settings.keepModifiedDate)
            return .written(written)
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    // MARK: Internals

    private static func isUnicode(_ encoding: TextEncoding) -> Bool {
        switch encoding {
        case .utf8, .utf8BOM, .utf16LE, .utf16BE: true
        case .windows1252, .macRoman, .isoLatin1, .dosLatin1, .ascii: false
        }
    }

    /// Why bytes are not valid in an encoding, with the position of the first bad byte when it can be found.
    static func invalidDataMessage(_ data: Data, source: TextEncoding) -> String {
        let bytes = [UInt8](data)
        switch source {
        case .utf8, .utf8BOM:
            let body = bytes.starts(with: [0xEF, 0xBB, 0xBF]) ? Array(bytes.dropFirst(3)) : bytes
            let offset = (UTF8Check.firstInvalidIndex(in: body) ?? 0) + (bytes.count - body.count)
            return "Not valid UTF-8 (first problem at byte \(offset + 1)). Choose another source encoding."
        case .ascii:
            let offset = bytes.firstIndex { $0 >= 0x80 } ?? 0
            return "Has characters outside ASCII (first at byte \(offset + 1)). Choose another source encoding."
        case .utf16LE, .utf16BE:
            if !bytes.count.isMultiple(of: 2) {
                return "Not valid UTF-16: the number of bytes is odd."
            }
            var units = [UInt16]()
            for index in stride(from: 0, to: bytes.count, by: 2) {
                units.append(UInt16(bytes[index]) | (UInt16(bytes[index + 1]) << 8))
            }
            let unit = UTF16Check.firstInvalidIndex(in: units) ?? 0
            return "Not valid UTF-16 (first problem at character \(unit + 1)). Choose another source encoding."
        case .windows1252, .macRoman, .isoLatin1, .dosLatin1:
            return "Not valid \(source.displayName)."
        }
    }
}
