import Foundation

/// A run of lines: either the preamble (everything before the first `Host`/`Match`)
/// or one `Host`/`Match` section.
public struct ConfigBlock: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case preamble
        case host
        case match
    }

    public let id: UUID
    public private(set) var kind: Kind
    /// Comment lines directly above the header (no blank line in between).
    /// They describe this block and move with it.
    public var leading: [ConfigLine]
    public var header: ConfigLine?
    public var body: [ConfigLine]

    public init(id: UUID = UUID(), kind: Kind, leading: [ConfigLine] = [], header: ConfigLine?, body: [ConfigLine] = []) {
        self.id = id
        self.kind = kind
        self.leading = leading
        self.header = header
        self.body = body
    }

    public var allLines: [ConfigLine] {
        leading + (header.map { [$0] } ?? []) + body
    }

    // MARK: Header

    /// Raw header value: host patterns for `Host`, criteria for `Match`.
    public var headerValue: String {
        get { header?.directive?.value ?? "" }
        set {
            guard var line = header, var d = line.directive else { return }
            guard d.value != newValue else { return }
            d.value = newValue
            if d.separator.isEmpty { d.separator = " " }
            line.setDirective(d)
            header = line
        }
    }

    public var patterns: [String] { SSHArguments.split(headerValue) }

    /// True if the block's first pattern contains glob characters or negation,
    /// i.e. it is not a concrete host you can connect to by name.
    public var isWildcard: Bool {
        guard kind == .host, let first = patterns.first else { return true }
        return first.contains("*") || first.contains("?") || first.hasPrefix("!")
    }

    // MARK: Directives

    public var directiveLines: [ConfigLine] { body.filter { $0.directive != nil } }

    public func firstValue(for key: String) -> String? {
        let k = key.lowercased()
        return body.lazy.compactMap(\.directive).first { $0.normalizedKey == k }?.value
    }

    public func values(for key: String) -> [String] {
        let k = key.lowercased()
        return body.compactMap(\.directive).filter { $0.normalizedKey == k }.map(\.value)
    }

    public func firstLineID(for key: String) -> UUID? {
        let k = key.lowercased()
        return body.first { $0.directive?.normalizedKey == k }?.id
    }

    /// Sets the first occurrence of `key`. `nil` or empty removes it; a missing key is appended.
    public mutating func setFirstValue(_ value: String?, for key: String) {
        let k = key.lowercased()
        let index = body.firstIndex { $0.directive?.normalizedKey == k }
        let newValue = value ?? ""
        if let index {
            if newValue.isEmpty {
                body.remove(at: index)
            } else if var d = body[index].directive, d.value != newValue {
                d.value = newValue
                if d.separator.isEmpty { d.separator = " " }
                body[index].setDirective(d)
            }
        } else if !newValue.isEmpty {
            appendDirective(key: key, value: newValue)
        }
    }

    /// Updates key and/or value of a specific line, keeping its indentation and separator.
    public mutating func updateLine(id: UUID, key: String? = nil, value: String? = nil) {
        guard let index = body.firstIndex(where: { $0.id == id }), var d = body[index].directive else { return }
        let newKey = key ?? d.key
        let newValue = value ?? d.value
        guard newKey != d.key || newValue != d.value else { return }
        d.key = newKey
        d.value = newValue
        if d.separator.isEmpty { d.separator = " " }
        body[index].setDirective(d)
    }

    public mutating func removeLine(id: UUID) {
        body.removeAll { $0.id == id }
    }

    /// Appends a directive after the last existing one, using the block's indentation.
    @discardableResult
    public mutating func appendDirective(key: String, value: String) -> UUID {
        let line = ConfigLine(directive: Directive(indent: indentUnit, key: key, separator: " ", value: value))
        if let last = body.lastIndex(where: { $0.directive != nil }) {
            body.insert(line, at: last + 1)
        } else {
            // After any leading comments in the body, before trailing blank lines.
            let insertAt = body.lastIndex(where: { !$0.isBlank }).map { $0 + 1 } ?? 0
            body.insert(line, at: insertAt)
        }
        return line.id
    }

    /// Indentation used by existing directives, or four spaces for host blocks.
    public var indentUnit: String {
        if let d = body.lazy.compactMap(\.directive).first { return d.indent }
        return kind == .preamble ? "" : "    "
    }

    // MARK: Note

    /// The leading comment lines as plain text, used as a human description.
    public var note: String {
        get { leading.compactMap(\.commentText).joined(separator: "\n") }
        set {
            guard kind != .preamble else { return }
            guard newValue != note else { return }
            let lines = newValue.isEmpty ? [] : newValue.components(separatedBy: "\n")
            leading = lines.map { ConfigLine(raw: $0.isEmpty ? "#" : "# \($0)") }
        }
    }

    // MARK: Copying

    /// A copy with fresh identities for the block and every line.
    public func duplicated() -> ConfigBlock {
        ConfigBlock(kind: kind, leading: leading.map { $0.copy() }, header: header?.copy(), body: body.map { $0.copy() })
    }
}
