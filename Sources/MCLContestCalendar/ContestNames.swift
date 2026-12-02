import Foundation

/// The key under which contest names from different sources are compared: "CQ World Wide DX Contest, CW 2026" and
/// "CQ WW DX CW" are the same contest.
public enum ContestNames {
    /// Words that do not tell contests apart.
    static let fillerWords: Set<String> = ["the", "contest", "annual", "and"]

    /// Spelled-out forms and their usual abbreviation (single words; `world wide` is joined first).
    static let synonyms: [String: String] = ["worldwide": "ww", "international": "intl"]

    /// Latin letters without diacritics (Cyrillic and other scripts transliterated), lower case, punctuation as
    /// spaces, no years (`2026`), ordinals (`57th`) or filler words. The result is ASCII lower-case letters,
    /// digits and single spaces; `&` and `and` are dropped, so "Bands & Modes" and "Bands and Modes" compare equal.
    public static func normalised(_ name: String) -> String {
        let latin = name.applyingTransform(.toLatin, reverse: false) ?? name
        let folded = latin.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive],
                                   locale: Locale(identifier: "en_US_POSIX")).lowercased()
        let spaced = String(folded.unicodeScalars.map { scalar -> Character in
            scalar.isASCII && CharacterSet.alphanumerics.contains(scalar) ? Character(scalar) : " "
        })
        var words = spaced.split(separator: " ").map(String.init)
        var joined: [String] = []
        var index = 0
        while index < words.count {
            if words[index] == "world", index + 1 < words.count, words[index + 1] == "wide" {
                joined.append("ww")
                index += 2
            } else {
                joined.append(words[index])
                index += 1
            }
        }
        words = joined.map { synonyms[$0] ?? $0 }
        return words.filter { word in
            !fillerWords.contains(word) && !isYear(word) && !isOrdinal(word)
        }.joined(separator: " ")
    }

    static func isYear(_ word: String) -> Bool {
        word.count == 4 && word.allSatisfy(\.isASCII) && (word.hasPrefix("19") || word.hasPrefix("20"))
            && word.allSatisfy(\.isNumber)
    }

    static func isOrdinal(_ word: String) -> Bool {
        let suffixes = ["st", "nd", "rd", "th"]
        guard let suffix = suffixes.first(where: { word.hasSuffix($0) }) else { return false }
        let number = word.dropLast(suffix.count)
        return !number.isEmpty && number.allSatisfy { $0.isASCII && $0.isNumber }
    }
}
