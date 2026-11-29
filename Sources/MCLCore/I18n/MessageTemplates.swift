import Foundation
import os

/// Translation of a finished Czech text that the core built itself (an error message, a validation warning): the
/// text is matched against the translation keys with `%s` / `%d` placeholders, the most specific template that
/// covers the whole text wins, and its translation is rendered with the captured values (each translated the same
/// way first, so a nested cause is translated too). A text no template covers is split at the first `": "` (an
/// error with its cause) and both halves are tried; whatever stays unmatched is kept as it is.
///
/// The core keeps producing Czech, exactly as before (the Java parity tests compare those texts); only the UI
/// translates, when it shows the text.
enum MessageTemplates {

    /// One key with placeholders, cut into its literal parts.
    struct Template {
        let key: String
        /// The literal text around the placeholders (`parts.count == placeholders.count + 1`).
        let parts: [String]
        /// `s` or `d` for each placeholder.
        let placeholders: [Character]
        /// The length of the literal parts (the more fixed text matches, the more specific the template).
        let weight: Int
    }

    /// The templates of `keys`: the keys with only `%s` / `%d` placeholders and at least four characters of fixed
    /// text (a key like `%s: %s` would match anything).
    static func templates(_ keys: some Sequence<String>) -> [Template] {
        keys.compactMap(template).sorted { $0.weight > $1.weight }
    }

    static func template(_ key: String) -> Template? {
        guard key.contains("%") else { return nil }
        var parts: [String] = []
        var placeholders: [Character] = []
        var literal = ""
        var index = key.startIndex
        while index < key.endIndex {
            let character: Character = key[index]
            let next: String.Index = key.index(after: index)
            if character == "%" {
                guard next < key.endIndex else { return nil }
                let kind: Character = key[next]
                if kind == "%" {
                    literal.append("%")
                } else if kind == "s" || kind == "d" {
                    parts.append(literal)
                    literal = ""
                    placeholders.append(kind)
                } else {
                    return nil
                }
                index = key.index(after: next)
                continue
            }
            literal.append(character)
            index = next
        }
        parts.append(literal)
        let weight: Int = parts.reduce(0) { $0 + $1.count }
        guard !placeholders.isEmpty, weight >= 4 else { return nil }
        return Template(key: key, parts: parts, placeholders: placeholders, weight: weight)
    }

    /// The values the placeholders of `template` take in `text`, `nil` = the template does not cover the text.
    /// Placeholders take the shortest text up to the next literal part, except the last, which takes the rest.
    static func match(_ template: Template, _ text: String) -> [String]? {
        guard text.hasPrefix(template.parts[0]) else { return nil }
        var rest: Substring = text.dropFirst(template.parts[0].count)
        var values: [String] = []
        for (offset, kind) in template.placeholders.enumerated() {
            let following: String = template.parts[offset + 1]
            let value: Substring
            if offset == template.placeholders.count - 1 {
                guard rest.hasSuffix(following) else { return nil }
                value = rest.dropLast(following.count)
                rest = ""
            } else {
                guard !following.isEmpty, let range = rest.range(of: following) else { return nil }
                value = rest[rest.startIndex..<range.lowerBound]
                rest = rest[range.upperBound...]
            }
            if kind == "d" && (value.isEmpty || Int(value) == nil) {
                return nil
            }
            values.append(String(value))
        }
        return values
    }
}

extension Translator {

    /// A finished Czech text of the core in this language (see `MessageTemplates`); Czech returns it as it is.
    public func translateMessage(_ text: String) -> String {
        if JavaText.equals(language, LanguageCatalog.sourceCode) || text.isEmpty {
            return text
        }
        if let exact = translations[text] {
            return exact
        }
        for template in templateIndex.templates where template.weight <= text.count {
            guard let values = MessageTemplates.match(template, text),
                  let translated = translations[template.key] else { continue }
            let args: [Arg] = zip(values, template.placeholders).map { value, kind in
                kind == "d" ? .int(Int(value) ?? 0) : .string(translateMessage(value))
            }
            if let out = TranslationFormat.render(translated, args, decimalSeparator: ".") {
                return out
            }
        }
        if let range = text.range(of: ": ") {
            let head = String(text[text.startIndex..<range.lowerBound])
            let tail = String(text[range.upperBound...])
            let translatedHead: String = translateMessage(head)
            let translatedTail: String = translateMessage(tail)
            if translatedHead != head || translatedTail != tail {
                return translatedHead + ": " + translatedTail
            }
        }
        return text
    }

    /// The templates of this translator's keys (built once per set of translations).
    var templateIndex: MessageTemplateIndex {
        MessageTemplateIndex.index(for: translations)
    }
}

/// The templates of a set of translations, cached for the last set used (a language switch builds a new one).
final class MessageTemplateIndex: @unchecked Sendable {
    let templates: [MessageTemplates.Template]

    private init(_ translations: LanguageCatalog.Translations) {
        templates = MessageTemplates.templates(translations.entries.keys.compactMap(\.text))
    }

    private static let cache = OSAllocatedUnfairLock<(LanguageCatalog.Translations, MessageTemplateIndex)?>(
        initialState: nil)

    static func index(for translations: LanguageCatalog.Translations) -> MessageTemplateIndex {
        cache.withLock { cached in
            if let cached, cached.0 == translations {
                return cached.1
            }
            let index = MessageTemplateIndex(translations)
            cached = (translations, index)
            return index
        }
    }
}
