import Foundation

/// The result of converting a file's bytes from one encoding to another.
public struct ConversionResult: Sendable, Equatable {
    /// The converted bytes.
    public var data: Data
    /// The text as read from the original bytes.
    public var originalText: String
    /// The converted text, before it was written to bytes.
    public var convertedText: String
    /// Positions, counted in characters, where the original character could not be written in the target encoding and became "?". The two texts have the same number of characters, so a position applies to both.
    public var replacedPositions: [Int]
    /// A few of the characters that were replaced, for warning text.
    public var replacedSamples: [String]
    /// Whether the converted bytes equal the original bytes.
    public var isUnchanged: Bool

    /// How many characters became "?".
    public var replacedCount: Int {
        replacedPositions.count
    }
}

/// Converts bytes from one encoding to another, in memory.
public enum TextConverter {
    /// Converts `input` from `source` to `target`. Returns nil when the bytes are not valid in `source`.
    public static func convert(_ input: Data, source: TextEncoding, target: TextEncoding, lineEndings: LineEnding = .keep) -> ConversionResult? {
        guard let decoded = source.decode(input) else { return nil }
        return convert(decoded.text, input: input, target: target, lineEndings: lineEndings)
    }

    /// Converts text that was already decoded from `input`.
    public static func convert(_ original: String, input: Data, target: TextEncoding, lineEndings: LineEnding = .keep) -> ConversionResult? {
        var converted = original
        var replacedPositions = [Int]()
        var samples = [String]()

        if !target.canEncode(original) {
            var kept = [Character]()
            kept.reserveCapacity(original.count)
            for (position, character) in original.enumerated() where !target.canEncode(character) {
                replacedPositions.append(position)
                if samples.count < 5 {
                    let sample = String(character)
                    if !samples.contains(sample) {
                        samples.append(sample)
                    }
                }
            }
            let lost = Set(replacedPositions)
            for (position, character) in original.enumerated() {
                kept.append(lost.contains(position) ? "?" : character)
            }
            converted = String(kept)
        }

        var utf8 = Array(converted.utf8)
        if lineEndings != .keep {
            utf8 = lineEndings.normalize(utf8)
        }
        let convertedText = String(decoding: utf8, as: UTF8.self)
        guard let data = target.encode(convertedText) else { return nil }
        return ConversionResult(
            data: data,
            originalText: original,
            convertedText: convertedText,
            replacedPositions: replacedPositions,
            replacedSamples: samples,
            isUnchanged: data == input
        )
    }
}
