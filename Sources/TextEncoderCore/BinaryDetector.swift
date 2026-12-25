import Foundation

/// What a file seems to hold.
public enum ContentKind: Sendable, Equatable {
    case empty
    case text
    case binary
}

/// Separates text files from the rest, so only text is ever converted.
public enum BinaryDetector {
    /// How much of a file is looked at.
    public static let sampleLimit = 64 * 1024

    /// Text files may have this share of odd control characters before they count as binary.
    public static let controlLimit = 0.10

    public static func classify(_ data: Data) -> ContentKind {
        guard !data.isEmpty else { return .empty }

        let sample = [UInt8](data.prefix(sampleLimit))
        let head = sample.prefix(4)
        if head.starts(with: [0xFF, 0xFE]) || head.starts(with: [0xFE, 0xFF]) || head.elementsEqual([0xEF, 0xBB, 0xBF]) {
            return .text // a byte order mark is a promise of text
        }

        var nulls = 0
        var nullsAtEvenOffsets = 0
        var controls = 0
        for (offset, byte) in sample.enumerated() {
            switch byte {
            case 0x00:
                nulls += 1
                if offset.isMultiple(of: 2) {
                    nullsAtEvenOffsets += 1
                }
            case 0x09, 0x0A, 0x0D, 0x0C, 0x1A, 0x1B:
                break // tab, line breaks, form feed, end of file marker, escape
            case 0x01...0x08, 0x0B, 0x0E...0x19, 0x1C...0x1F, 0x7F:
                controls += 1
            default:
                break
            }
        }

        if nulls > 0 {
            // UTF-16 text has a zero in every other byte; anything else with zeros is binary.
            let nullsAtOddOffsets = nulls - nullsAtEvenOffsets
            if nulls >= 4, Double(max(nullsAtEvenOffsets, nullsAtOddOffsets)) / Double(nulls) >= 0.9 {
                return .text
            }
            return .binary
        }
        if Double(controls) / Double(sample.count) > controlLimit {
            return .binary
        }
        return .text
    }
}
