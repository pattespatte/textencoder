import Foundation

/// Text read from bytes: the string without its byte order mark, plus whether one was there.
public struct DecodedText: Sendable, Equatable {
    public var text: String
    public var hadBOM: Bool

    public init(text: String, hadBOM: Bool) {
        self.text = text
        self.hadBOM = hadBOM
    }
}

/// A character encoding TextEncoder can read and write.
public enum TextEncoding: String, CaseIterable, Codable, Sendable, Hashable {
    case utf8
    case utf8BOM
    case utf16LE
    case utf16BE
    case windows1252
    case macRoman
    case isoLatin1
    case dosLatin1
    case ascii

    /// The name shown in menus.
    public var displayName: String {
        switch self {
        case .utf8: "UTF-8"
        case .utf8BOM: "UTF-8 with BOM"
        case .utf16LE: "UTF-16 LE"
        case .utf16BE: "UTF-16 BE"
        case .windows1252: "Windows-1252"
        case .macRoman: "Mac Roman"
        case .isoLatin1: "ISO 8859-1"
        case .dosLatin1: "DOS Latin-1"
        case .ascii: "ASCII"
        }
    }

    /// Where the encoding comes from, shown under the name in menus.
    public var origin: String {
        switch self {
        case .utf8, .utf8BOM: "Unicode, the macOS default"
        case .utf16LE: "Unicode, little endian (Windows)"
        case .utf16BE: "Unicode, big endian"
        case .windows1252: "Western Windows"
        case .macRoman: "Classic Mac OS"
        case .isoLatin1: "Western ISO standard"
        case .dosLatin1: "Western DOS, code page 850"
        case .ascii: "7-bit, English only"
        }
    }

    /// The name `/usr/bin/iconv` uses, for the encodings it knows.
    var iconvName: String? {
        switch self {
        case .utf8, .utf8BOM: "UTF-8"
        case .utf16LE: "UTF-16LE"
        case .utf16BE: "UTF-16BE"
        case .windows1252: "WINDOWS-1252"
        case .macRoman: "MACINTOSH"
        case .isoLatin1: "ISO-8859-1"
        case .dosLatin1: "CP850"
        case .ascii: "ASCII"
        }
    }

    /// The encodings a picker lists, in order, grouped under a title.
    public static let groups: [(title: String, encodings: [TextEncoding])] = [
        ("Unicode", [.utf8, .utf8BOM, .utf16LE, .utf16BE]),
        ("Western", [.windows1252, .macRoman, .isoLatin1, .dosLatin1, .ascii]),
    ]

    /// The table that maps each byte of a single-byte encoding to a Unicode scalar.
    var singleByteTable: [UInt32]? {
        switch self {
        case .windows1252: EncodingTables.windows1252
        case .macRoman: EncodingTables.macRoman
        case .isoLatin1: EncodingTables.isoLatin1
        case .dosLatin1: EncodingTables.dosLatin1
        case .utf8, .utf8BOM, .utf16LE, .utf16BE, .ascii: nil
        }
    }

    /// The reverse of `singleByteTable`: Unicode scalar to byte.
    var scalarToByte: [UInt32: UInt8]? {
        switch self {
        case .windows1252: ReverseTables.windows1252
        case .macRoman: ReverseTables.macRoman
        case .isoLatin1: ReverseTables.isoLatin1
        case .dosLatin1: ReverseTables.dosLatin1
        case .utf8, .utf8BOM, .utf16LE, .utf16BE, .ascii: nil
        }
    }

    /// Reads bytes as this encoding. Returns nil when the bytes are not valid in it.
    public func decode(_ data: Data) -> DecodedText? {
        data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) -> DecodedText? in
            let bytes = [UInt8](buffer)
            switch self {
            case .utf8, .utf8BOM:
                let hadBOM = bytes.starts(with: ByteOrderMark.utf8)
                let body = hadBOM ? Array(bytes.dropFirst(ByteOrderMark.utf8.count)) : bytes
                guard UTF8Check.firstInvalidIndex(in: body) == nil else { return nil }
                return DecodedText(text: String(decoding: body, as: UTF8.self), hadBOM: hadBOM)

            case .utf16LE:
                return decodeUTF16(bytes, littleEndian: true)

            case .utf16BE:
                return decodeUTF16(bytes, littleEndian: false)

            case .ascii:
                guard bytes.allSatisfy({ $0 < 0x80 }) else { return nil }
                return DecodedText(text: String(decoding: bytes, as: UTF8.self), hadBOM: false)

            case .windows1252, .macRoman, .isoLatin1, .dosLatin1:
                let table = singleByteTable!
                var scalars = String.UnicodeScalarView()
                scalars.reserveCapacity(bytes.count)
                for byte in bytes {
                    scalars.append(Unicode.Scalar(table[Int(byte)])!)
                }
                return DecodedText(text: String(scalars), hadBOM: false)
            }
        }
    }

    /// Writes text in this encoding. Returns nil when the text has a character the encoding cannot represent.
    public func encode(_ text: String) -> Data? {
        switch self {
        case .utf8:
            return Data(text.utf8)

        case .utf8BOM:
            return Data(ByteOrderMark.utf8) + Data(text.utf8)

        case .utf16LE, .utf16BE:
            let littleEndian = self == .utf16LE
            var bytes = [UInt8]()
            bytes.reserveCapacity(2 + text.utf16.count * 2)
            bytes.append(contentsOf: littleEndian ? ByteOrderMark.utf16LE : ByteOrderMark.utf16BE)
            for unit in text.utf16 {
                if littleEndian {
                    bytes.append(UInt8(truncatingIfNeeded: unit))
                    bytes.append(UInt8(truncatingIfNeeded: unit >> 8))
                } else {
                    bytes.append(UInt8(truncatingIfNeeded: unit >> 8))
                    bytes.append(UInt8(truncatingIfNeeded: unit))
                }
            }
            return Data(bytes)

        case .ascii:
            var bytes = [UInt8]()
            bytes.reserveCapacity(text.unicodeScalars.count)
            for scalar in text.unicodeScalars {
                guard scalar.value < 0x80 else { return nil }
                bytes.append(UInt8(scalar.value))
            }
            return Data(bytes)

        case .windows1252, .macRoman, .isoLatin1, .dosLatin1:
            let reverse = scalarToByte!
            var bytes = [UInt8]()
            bytes.reserveCapacity(text.unicodeScalars.count)
            for scalar in text.unicodeScalars {
                guard let byte = reverse[scalar.value] else { return nil }
                bytes.append(byte)
            }
            return Data(bytes)
        }
    }

    /// Whether one character can be written in this encoding.
    public func canEncode(_ scalar: Unicode.Scalar) -> Bool {
        switch self {
        case .utf8, .utf8BOM, .utf16LE, .utf16BE:
            return true
        case .ascii:
            return scalar.value < 0x80
        case .windows1252, .macRoman, .isoLatin1, .dosLatin1:
            return scalarToByte![scalar.value] != nil
        }
    }

    /// Whether a whole string can be written in this encoding without losing anything.
    public func canEncode(_ text: some StringProtocol) -> Bool {
        text.unicodeScalars.allSatisfy(canEncode)
    }

    /// Whether a character can be written in this encoding without losing anything.
    public func canEncode(_ character: Character) -> Bool {
        character.unicodeScalars.allSatisfy(canEncode)
    }
}

// MARK: - Internals

private enum ByteOrderMark {
    static let utf8: [UInt8] = [0xEF, 0xBB, 0xBF]
    static let utf16LE: [UInt8] = [0xFF, 0xFE]
    static let utf16BE: [UInt8] = [0xFE, 0xFF]
}

private enum ReverseTables {
    static let windows1252 = reverse(of: EncodingTables.windows1252)
    static let macRoman = reverse(of: EncodingTables.macRoman)
    static let isoLatin1 = reverse(of: EncodingTables.isoLatin1)
    static let dosLatin1 = reverse(of: EncodingTables.dosLatin1)

    private static func reverse(of table: [UInt32]) -> [UInt32: UInt8] {
        var result = [UInt32: UInt8](minimumCapacity: table.count)
        for (byte, scalar) in table.enumerated() {
            result[scalar] = UInt8(byte)
        }
        return result
    }
}

private func decodeUTF16(_ bytes: [UInt8], littleEndian chosenLittleEndian: Bool) -> DecodedText? {
    var littleEndian = chosenLittleEndian
    var hadBOM = false
    var body = bytes[...]
    // A byte order mark decides the byte order, whatever encoding was chosen.
    if bytes.starts(with: ByteOrderMark.utf16LE) {
        littleEndian = true
        hadBOM = true
        body = bytes.dropFirst(2)
    } else if bytes.starts(with: ByteOrderMark.utf16BE) {
        littleEndian = false
        hadBOM = true
        body = bytes.dropFirst(2)
    }
    guard body.count.isMultiple(of: 2) else { return nil }

    var units = [UInt16]()
    units.reserveCapacity(body.count / 2)
    var index = body.startIndex
    while index < body.endIndex {
        let first = UInt16(body[index])
        let second = UInt16(body[index + 1])
        units.append(littleEndian ? first | (second << 8) : (first << 8) | second)
        index += 2
    }
    guard UTF16Check.firstInvalidIndex(in: units) == nil else { return nil }
    return DecodedText(text: String(decoding: units, as: UTF16.self), hadBOM: hadBOM)
}

enum UTF8Check {
    /// Index of the first byte that is not valid UTF-8, or nil when every byte is valid. Rejects overlong forms, surrogates and values above U+10FFFF.
    static func firstInvalidIndex(in bytes: [UInt8]) -> Int? {
        var index = 0
        let count = bytes.count
        while index < count {
            let lead = bytes[index]
            if lead < 0x80 {
                index += 1
                continue
            }
            let width: Int
            switch lead {
            case 0xC2...0xDF:
                width = 2
            case 0xE0...0xEF:
                width = 3
            case 0xF0...0xF4:
                width = 4
            default:
                // A continuation byte, an overlong lead (0xC0, 0xC1) or a lead above U+10FFFF.
                return index
            }
            guard index + width <= count else { return index }
            let second = Int(bytes[index + 1])
            guard second & 0xC0 == 0x80 else { return index }

            switch width {
            case 2:
                break
            case 3:
                guard Int(bytes[index + 2]) & 0xC0 == 0x80 else { return index }
                // 0xE0 with a second byte below 0xA0 is overlong; 0xED with one above 0x9F is a surrogate.
                let lowest = lead == 0xE0 ? 0xA0 : 0x80
                let highest = lead == 0xED ? 0x9F : 0xBF
                guard (lowest...highest).contains(second) else { return index }
            default:
                guard Int(bytes[index + 2]) & 0xC0 == 0x80, Int(bytes[index + 3]) & 0xC0 == 0x80 else { return index }
                let lowest = lead == 0xF0 ? 0x90 : 0x80
                let highest = lead == 0xF4 ? 0x8F : 0xBF
                guard (lowest...highest).contains(second) else { return index }
            }
            index += width
        }
        return nil
    }
}

enum UTF16Check {
    /// Index of the first code unit that does not form valid UTF-16: a lone high or low surrogate.
    static func firstInvalidIndex(in units: [UInt16]) -> Int? {
        var index = 0
        while index < units.count {
            let unit = units[index]
            if (0xD800...0xDBFF).contains(unit) {
                guard index + 1 < units.count, (0xDC00...0xDFFF).contains(units[index + 1]) else { return index }
                index += 2
            } else if (0xDC00...0xDFFF).contains(unit) {
                return index
            } else {
                index += 1
            }
        }
        return nil
    }
}
