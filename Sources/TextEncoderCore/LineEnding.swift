/// How line breaks in converted files are written.
public enum LineEnding: String, CaseIterable, Codable, Sendable, Hashable {
    case keep
    case cr
    case lf
    case crlf

    public var displayName: String {
        switch self {
        case .keep: "Keep original"
        case .cr: "Mac (CR)"
        case .lf: "Unix (LF)"
        case .crlf: "Windows (CRLF)"
        }
    }

    /// The bytes of one line break in this style, or nil when line breaks are left alone.
    var lineBreakBytes: [UInt8]? {
        switch self {
        case .keep: nil
        case .cr: [0x0D]
        case .lf: [0x0A]
        case .crlf: [0x0D, 0x0A]
        }
    }

    /// Rewrites every line break in `bytes` to this style. The bytes must be UTF-8, where 0x0D and 0x0A only ever appear as line breaks.
    public func normalize(_ bytes: [UInt8]) -> [UInt8] {
        guard let lineBreak = lineBreakBytes else { return bytes }
        let stats = LineEnding.stats(of: bytes)
        guard stats.total > 0 else { return bytes }
        if stats.lf == stats.total, self == .lf { return bytes }
        if stats.cr == stats.total, self == .cr { return bytes }
        if stats.crlf == stats.total, self == .crlf { return bytes }

        var output = [UInt8]()
        output.reserveCapacity(bytes.count + stats.total * (lineBreak.count - 1))
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            if byte == 0x0D {
                if index + 1 < bytes.count, bytes[index + 1] == 0x0A {
                    index += 1 // CR LF is a single line break
                }
                output.append(contentsOf: lineBreak)
            } else if byte == 0x0A {
                output.append(contentsOf: lineBreak)
            } else {
                output.append(byte)
            }
            index += 1
        }
        return output
    }

    /// Counts the line breaks in UTF-8 bytes.
    public static func stats(of bytes: [UInt8]) -> LineEndingStats {
        var stats = LineEndingStats()
        var index = 0
        while index < bytes.count {
            if bytes[index] == 0x0D {
                if index + 1 < bytes.count, bytes[index + 1] == 0x0A {
                    stats.crlf += 1
                    index += 1
                } else {
                    stats.cr += 1
                }
            } else if bytes[index] == 0x0A {
                stats.lf += 1
            }
            index += 1
        }
        return stats
    }
}

/// The line breaks found in a file.
public struct LineEndingStats: Sendable, Equatable {
    /// Line breaks written as CR LF.
    public var crlf = 0
    /// Line breaks written as a bare LF.
    public var lf = 0
    /// Line breaks written as a bare CR.
    public var cr = 0

    public init(crlf: Int = 0, lf: Int = 0, cr: Int = 0) {
        self.crlf = crlf
        self.lf = lf
        self.cr = cr
    }

    public var total: Int {
        crlf + lf + cr
    }

    /// The style most line breaks use, or nil when there are none.
    public var dominant: LineEnding? {
        guard total > 0 else { return nil }
        if crlf >= lf, crlf >= cr { return .crlf }
        if lf >= cr { return .lf }
        return .cr
    }

    /// Whether the file mixes line break styles.
    public var isMixed: Bool {
        [crlf, lf, cr].filter { $0 > 0 }.count > 1
    }

    /// A short name for the list, such as "CRLF", "LF + CR" or "No line breaks".
    public var summary: String {
        guard total > 0 else { return "No line breaks" }
        var parts = [String]()
        if crlf > 0 { parts.append("CRLF") }
        if lf > 0 { parts.append("LF") }
        if cr > 0 { parts.append("CR") }
        return parts.joined(separator: " + ")
    }
}
