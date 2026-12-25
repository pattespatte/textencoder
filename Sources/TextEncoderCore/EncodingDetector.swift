import Foundation

/// How sure the detector is about an encoding.
public enum ConfidenceLevel: Sendable, Equatable, Comparable {
    case low
    case medium
    case high

    public init(confidence: Double) {
        if confidence >= 0.85 {
            self = .high
        } else if confidence >= 0.6 {
            self = .medium
        } else {
            self = .low
        }
    }

    private var rank: Int {
        switch self {
        case .low: 0
        case .medium: 1
        case .high: 2
        }
    }

    public static func < (lhs: ConfidenceLevel, rhs: ConfidenceLevel) -> Bool {
        lhs.rank < rhs.rank
    }
}

/// What the detector found in a file's bytes.
public struct Detection: Sendable, Equatable {
    public var encoding: TextEncoding
    public var hadBOM: Bool
    /// Between 0 and 1.
    public var confidence: Double
    /// A short explanation for the list.
    public var note: String?

    public init(encoding: TextEncoding, hadBOM: Bool, confidence: Double, note: String?) {
        self.encoding = encoding
        self.hadBOM = hadBOM
        self.confidence = confidence
        self.note = note
    }

    public var level: ConfidenceLevel {
        ConfidenceLevel(confidence: confidence)
    }

    /// The encoding as shown to the user, with "with BOM" when a byte order mark was found.
    public var label: String {
        if encoding == .utf8, hadBOM {
            return TextEncoding.utf8BOM.displayName
        }
        return encoding.displayName
    }
}

/// Works out which encoding a file is in.
public enum EncodingDetector {
    /// The single-byte encodings considered once byte order marks, UTF-16 and UTF-8 are ruled out. The first is the favourite when scores tie.
    public static let singleByteCandidates: [TextEncoding] = [.windows1252, .macRoman, .dosLatin1]

    /// How much of a file is read when scoring the single-byte encodings.
    public static let scoringLimit = 256 * 1024

    private static let utf16SniffLength = 8192

    /// Whether the bytes start with a UTF-32 byte order mark, an encoding TextEncoder does not handle.
    public static func hasUTF32ByteOrderMark(in data: Data) -> Bool {
        let head = [UInt8](data.prefix(4))
        return head == [0xFF, 0xFE, 0x00, 0x00] || head == [0x00, 0x00, 0xFE, 0xFF]
    }

    /// Guesses the encoding of the bytes. Returns nil for empty bytes and for UTF-32, which has to be checked with `hasUTF32ByteOrderMark(in:)`.
    public static func detect(_ data: Data) -> Detection? {
        guard !data.isEmpty, !hasUTF32ByteOrderMark(in: data) else { return nil }

        // 1. A byte order mark settles it.
        let head = [UInt8](data.prefix(4))
        if head.starts(with: [0xEF, 0xBB, 0xBF]) {
            return Detection(encoding: .utf8, hadBOM: true, confidence: 1, note: "Byte order mark")
        }
        if head.starts(with: [0xFF, 0xFE]) {
            return Detection(encoding: .utf16LE, hadBOM: true, confidence: 1, note: "Byte order mark")
        }
        if head.starts(with: [0xFE, 0xFF]) {
            return Detection(encoding: .utf16BE, hadBOM: true, confidence: 1, note: "Byte order mark")
        }

        // 2. UTF-16 without a mark: every other byte is zero.
        if let utf16 = sniffUTF16WithoutMark(data) {
            return utf16
        }

        // 3. Valid UTF-8, or plain ASCII.
        let bytes = [UInt8](data)
        if UTF8Check.firstInvalidIndex(in: bytes) == nil {
            if bytes.contains(where: { $0 >= 0x80 }) {
                return Detection(encoding: .utf8, hadBOM: false, confidence: 0.95, note: "Valid UTF-8")
            }
            return Detection(encoding: .ascii, hadBOM: false, confidence: 1, note: "ASCII only")
        }

        // 4. One of the single-byte encodings.
        return bestSingleByteEncoding(Array(bytes.prefix(scoringLimit)))
    }

    private static func sniffUTF16WithoutMark(_ data: Data) -> Detection? {
        var nulls = 0
        var evenNulls = 0
        for (index, byte) in data.prefix(utf16SniffLength).enumerated() where byte == 0 {
            nulls += 1
            if index.isMultiple(of: 2) {
                evenNulls += 1
            }
        }
        guard nulls >= 4 else { return nil }
        let oddNulls = nulls - evenNulls
        guard Double(max(evenNulls, oddNulls)) / Double(nulls) >= 0.9 else { return nil }

        let encoding: TextEncoding = oddNulls > evenNulls ? .utf16LE : .utf16BE
        guard let decoded = encoding.decode(data), !decoded.hadBOM else { return nil }
        return Detection(encoding: encoding, hadBOM: false, confidence: 0.9, note: "No byte order mark, byte order guessed")
    }

    private struct Candidate {
        let order: Int
        let encoding: TextEncoding
        let text: String
        let score: Double
    }

    static func bestSingleByteEncoding(_ bytes: [UInt8]) -> Detection? {
        guard !bytes.isEmpty else { return nil }
        let data = Data(bytes)
        let language = languageHint(in: singleByteCandidates[0].decode(data)!.text)
        var ranked: [Candidate] = []
        for (order, encoding) in singleByteCandidates.enumerated() {
            let text = encoding.decode(data)!.text
            ranked.append(Candidate(order: order, encoding: encoding, text: text, score: score(text, language: language)))
        }
        ranked.sort { lhs, rhs in
            if lhs.score != rhs.score {
                return lhs.score > rhs.score
            }
            return lhs.order < rhs.order
        }

        guard let best = ranked.first else { return nil }
        let rest = ranked.dropFirst()
        let runnerUp = rest.first { $0.text != best.text } ?? rest.first

        guard best.score > 0 else {
            return Detection(encoding: best.encoding, hadBOM: false, confidence: 0.4, note: "Uncertain. Check the preview.")
        }
        if let runnerUp, runnerUp.score > 0 {
            let margin = best.score - runnerUp.score
            if margin < 2 {
                return Detection(encoding: best.encoding, hadBOM: false, confidence: 0.5, note: "Could also be \(runnerUp.encoding.displayName). Check the preview.")
            }
            if margin < 4 {
                return Detection(encoding: best.encoding, hadBOM: false, confidence: 0.72, note: "Probably not \(runnerUp.encoding.displayName)")
            }
        }
        return Detection(encoding: best.encoding, hadBOM: false, confidence: 0.9, note: nil)
    }

    // MARK: Scoring

    enum LanguageHint {
        case nordic, english, german, french, spanish
    }

    private static let markerWords: [String: LanguageHint] = {
        var words: [String: LanguageHint] = [:]
        func add(_ language: LanguageHint, _ list: [String]) {
            // A word already claimed by an earlier language is left alone.
            for word in list where words[word] == nil {
                words[word] = language
            }
        }
        add(.english, ["the", "and", "that", "with", "this", "you", "are", "not", "have", "they", "which", "from", "were", "their", "would", "will", "was", "for", "his", "her", "about", "into", "when", "what"])
        add(.nordic, ["och", "att", "det", "som", "inte", "jag", "med", "kan", "ska", "vi", "har", "eller", "mig", "sig", "av", "til", "deres", "jeg", "ikke", "ett", "hade", "vad", "hur", "bara"])
        add(.german, ["und", "der", "das", "nicht", "mit", "ein", "eine", "auf", "sind", "auch", "als", "bei", "durch", "wir", "sie", "nach", "noch", "wurde", "haben"])
        add(.french, ["les", "est", "dans", "pour", "une", "avec", "sur", "par", "pas", "mais", "nous", "vous", "cette", "sont", "aux", "leur", "elle"])
        add(.spanish, ["los", "las", "por", "con", "una", "del", "para", "como", "pero", "ese", "esta", "cuando", "muy", "sin", "sobre", "tiene", "este"])
        return words
    }()

    /// The language of a text judged by its plain ASCII words, or nil when the words do not tell.
    static func languageHint(in text: String) -> LanguageHint? {
        var counts: [LanguageHint: Int] = [:]
        var word = [UInt8]()
        func flush() {
            if (2...8).contains(word.count), let language = markerWords[String(decoding: word, as: UTF8.self)] {
                counts[language, default: 0] += 1
            }
            word.removeAll(keepingCapacity: true)
        }
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x61...0x7A:
                word.append(UInt8(scalar.value))
            case 0x41...0x5A:
                word.append(UInt8(scalar.value + 0x20))
            default:
                flush()
            }
        }
        flush()
        guard let (best, bestCount) = counts.max(by: { $0.value < $1.value }), bestCount >= 2 else { return nil }
        let runnerUp = counts.filter { $0.key != best }.values.max() ?? 0
        return bestCount > runnerUp ? best : nil
    }

    private static let commonPunctuation: Set<UInt32> = [
        0x00AB, 0x00BB,             // « »
        0x2018, 0x2019, 0x201A, 0x201B, 0x201C, 0x201D, 0x201E, 0x201F, // quotes
        0x2013, 0x2014, 0x2026, 0x2022, 0x2039, 0x203A, // dashes, ellipsis, bullet, ‹ ›
    ]

    private static func isLetter(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: true
        default: false
        }
    }

    private static func isConsonant(_ scalar: Unicode.Scalar) -> Bool {
        guard scalar.isASCII, isLetter(scalar) else { return false }
        return !"aeiouAEIOU".unicodeScalars.contains(scalar)
    }

    /// How plausible one non-ASCII letter is where it stands.
    private static func letterScore(_ scalar: Unicode.Scalar, before: Unicode.Scalar?, after: Unicode.Scalar?) -> Double {
        let value = scalar.value
        let beforeIsLetter = before.map(isLetter) ?? false
        let afterIsLetter = after.map(isLetter) ?? false
        let inWord = beforeIsLetter && afterIsLetter
        let startsWord = !beforeIsLetter && afterIsLetter
        let endsWord = beforeIsLetter && !afterIsLetter
        let latinBasic = (0xC0...0xFF).contains(value)
        let latinExtended = (0x100...0x17F).contains(value)
        guard latinBasic || latinExtended else { return -6 } // another script: Greek, Cyrillic, and the like
        let weight = latinBasic ? 3.0 : 1.0

        if scalar.properties.isUppercase {
            if !beforeIsLetter && !afterIsLetter { return -1.5 } // a lone capital
            if endsWord { return -5 }                            // a word does not end with a capital
            if inWord {
                let betweenCapitals = (before.map { $0.properties.isUppercase } ?? false) && (after.map { $0.properties.isUppercase } ?? false)
                return betweenCapitals ? 1 : -5                  // fine in ALL CAPS, odd otherwise
            }
            return 2.5                                           // the start of a name or a sentence
        }
        if !latinBasic { return weight }

        if inWord {
            // No Western language puts an accented i between two consonants.
            let accentedI = [0xEC, 0xED, 0xEE, 0xEF].contains(value)
            if accentedI, let before, let after, isConsonant(before), isConsonant(after) { return -3 }
            return weight
        }
        if startsWord { return wordStartLetters.contains(value) ? weight : -4 }
        if endsWord { return wordEndLetters.contains(value) ? weight : -4 }
        return loneLetters.contains(value) ? 2 : -4
    }

    /// Lowercase letters that begin words in Western languages.
    private static let wordStartLetters: Set<UInt32> = [
        0xE0, 0xE1, 0xE2, 0xE4, 0xE5, 0xE6, 0xE7, 0xE8, 0xE9, 0xEA, 0xEB, 0xED, 0xEE, 0xF3, 0xF6, 0xF8, 0xFA, 0xFC, 0xFD, 0xFE,
    ]

    /// Lowercase letters that end words.
    private static let wordEndLetters: Set<UInt32> = [
        0xE0, 0xE1, 0xE3, 0xE4, 0xE5, 0xE7, 0xE8, 0xE9, 0xEC, 0xED, 0xF0, 0xF3, 0xF6, 0xF8, 0xFA, 0xFC, 0xFD,
    ]

    /// Lowercase letters that can be a word of their own: Swedish "å", French "à".
    private static let loneLetters: Set<UInt32> = [0xE0, 0xE1, 0xE5]

    /// Extra points for letters typical of the language, and a penalty for letters it never uses.
    private static func languagePrior(_ scalar: Unicode.Scalar, language: LanguageHint?) -> Double {
        guard let language else { return 0 }
        let lowered = String(scalar).lowercased()
        let value = lowered.unicodeScalars.first!.value
        switch language {
        case .nordic:
            if [0xE5, 0xE4, 0xF6, 0xE6, 0xF8].contains(value) { return 2 }          // å ä ö æ ø
            if [0xE3, 0xF1, 0xE7, 0x153, 0x161, 0x17E, 0xF0, 0xFE, 0xE2, 0xEA, 0xEE, 0xF4, 0xFB, 0xEF].contains(value) { return -3 }
        case .english:
            return -1.5
        case .german:
            if [0xE4, 0xF6, 0xFC, 0xDF].contains(value) { return 2 }                 // ä ö ü ß
            if [0xE5, 0xE6, 0xF8, 0xE3, 0xF1, 0x153, 0x161, 0x17E, 0xF0, 0xFE].contains(value) { return -3 }
        case .french:
            if [0xE9, 0xE8, 0xEA, 0xEB, 0xE0, 0xE7, 0xF9, 0xE2, 0xEE, 0xF4, 0xFB, 0xEF, 0x153].contains(value) { return 1.5 }
            if [0xE5, 0xE4, 0xF6, 0xE6, 0xF8, 0xDF, 0x160, 0x161, 0x17D, 0x17E, 0xE3, 0xF5].contains(value) { return -3 }
        case .spanish:
            if [0xF1, 0xE1, 0xE9, 0xED, 0xF3, 0xFA, 0xFC].contains(value) { return 1.5 }
            if [0xE5, 0xE4, 0xF6, 0xE6, 0xF8, 0xDF, 0xE7, 0xEA, 0xE2].contains(value) { return -3 }
        }
        return 0
    }

    /// How plausible a decoded text is as Western prose. Only characters outside printable ASCII count, since the rest is the same in every candidate.
    static func score(_ text: String, language: LanguageHint? = nil) -> Double {
        let language = language ?? languageHint(in: text)
        let scalars = Array(text.unicodeScalars)
        var total = 0.0
        for (index, scalar) in scalars.enumerated() {
            let value = scalar.value
            if (0x20...0x7E).contains(value) { continue }
            if [0x09, 0x0A, 0x0D, 0x0C, 0xA0, 0xAD].contains(value) { continue } // tabs, line breaks, spaces, soft hyphen
            if value < 0x20 || (0x7F...0x9F).contains(value) {
                total -= 10 // a control character in the middle of text
                continue
            }
            if isLetter(scalar) {
                total += letterScore(scalar, before: index > 0 ? scalars[index - 1] : nil, after: index + 1 < scalars.count ? scalars[index + 1] : nil)
                total += languagePrior(scalar, language: language)
            } else if commonPunctuation.contains(value) {
                total += 2
            } else if (0x2000...0x2BFF).contains(value) {
                total -= 3 // maths, arrows and box drawing are rare in prose
            }
        }
        return total
    }
}
