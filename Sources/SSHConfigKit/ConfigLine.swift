import Foundation

/// A `Keyword value` line, split so that every piece of the original text is kept.
///
/// `indent + key + separator + value + trailing` always equals the original line.
public struct Directive: Equatable, Sendable {
    public var indent: String
    public var key: String
    /// Whitespace and/or a single `=` between keyword and value.
    public var separator: String
    public var value: String
    /// Trailing whitespace (including a stray `\r`) after the value.
    public var trailing: String

    public init(indent: String = "", key: String, separator: String = " ", value: String, trailing: String = "") {
        self.indent = indent
        self.key = key
        self.separator = separator
        self.value = value
        self.trailing = trailing
    }

    public var normalizedKey: String { key.lowercased() }

    public func render() -> String { indent + key + separator + value + trailing }

    /// Parses a non-blank, non-comment line.
    public static func parse(_ raw: String) -> Directive {
        var rest = Substring(raw)
        let indent = rest.prefix { $0 == " " || $0 == "\t" }
        rest = rest.dropFirst(indent.count)
        let key = rest.prefix { !$0.isWhitespace && $0 != "=" }
        rest = rest.dropFirst(key.count)

        var sepEnd = rest.startIndex
        var seenEquals = false
        while sepEnd < rest.endIndex {
            let c = rest[sepEnd]
            if c == " " || c == "\t" {
                sepEnd = rest.index(after: sepEnd)
            } else if c == "=" && !seenEquals {
                seenEquals = true
                sepEnd = rest.index(after: sepEnd)
            } else {
                break
            }
        }
        let separator = rest[rest.startIndex..<sepEnd]
        let tail = rest[sepEnd...]

        var valueEnd = tail.endIndex
        while valueEnd > tail.startIndex {
            let prev = tail.index(before: valueEnd)
            if tail[prev].isWhitespace { valueEnd = prev } else { break }
        }
        return Directive(
            indent: String(indent),
            key: String(key),
            separator: String(separator),
            value: String(tail[..<valueEnd]),
            trailing: String(tail[valueEnd...])
        )
    }
}

/// One physical line of an ssh config file. `raw` is the exact original text
/// (without the line terminator) and is what gets written back.
public struct ConfigLine: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case blank
        case comment
        case directive(Directive)
    }

    public let id: UUID
    public private(set) var raw: String
    public private(set) var kind: Kind

    public init(raw: String) {
        self.id = UUID()
        self.raw = raw
        self.kind = ConfigLine.classify(raw)
    }

    public init(directive: Directive) {
        self.id = UUID()
        self.raw = directive.render()
        self.kind = .directive(directive)
    }

    /// Same content, new identity (used when duplicating blocks).
    public func copy() -> ConfigLine { ConfigLine(raw: raw) }

    public var directive: Directive? {
        if case .directive(let d) = kind { return d }
        return nil
    }

    public var isBlank: Bool { kind == .blank }
    public var isComment: Bool { kind == .comment }

    /// Text after the `#`, with one following space removed.
    public var commentText: String? {
        guard isComment else { return nil }
        var text = raw.drop { $0 == " " || $0 == "\t" }.dropFirst()
        if text.first == " " { text = text.dropFirst() }
        return String(text).trimmingCharacters(in: .newlines)
    }

    public mutating func setDirective(_ directive: Directive) {
        kind = .directive(directive)
        raw = directive.render()
    }

    static func classify(_ raw: String) -> Kind {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .blank }
        if trimmed.hasPrefix("#") { return .comment }
        return .directive(Directive.parse(raw))
    }
}

public enum SSHArguments {
    /// Splits a value into arguments the way ssh does: whitespace separated,
    /// double quotes group words and are removed.
    public static func split(_ value: String) -> [String] {
        var result: [String] = []
        var current = ""
        var inQuotes = false
        var hasToken = false
        for c in value {
            if c == "\"" {
                inQuotes.toggle()
                hasToken = true
            } else if c.isWhitespace && !inQuotes {
                if hasToken { result.append(current) }
                current = ""
                hasToken = false
            } else {
                current.append(c)
                hasToken = true
            }
        }
        if hasToken { result.append(current) }
        return result
    }

    /// Joins arguments, quoting the ones that contain whitespace.
    public static func join(_ args: [String]) -> String {
        args.map { arg in
            arg.contains(where: \.isWhitespace) ? "\"\(arg)\"" : arg
        }.joined(separator: " ")
    }
}
