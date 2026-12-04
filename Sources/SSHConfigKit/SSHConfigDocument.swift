import Foundation

public enum LineEnding: String, Sendable {
    case lf = "\n"
    case crlf = "\r\n"
}

/// A whole ssh config file. Parsing then rendering returns the input byte for byte;
/// edits only rewrite the lines they touch.
public struct SSHConfigDocument: Equatable, Sendable {
    /// `blocks[0]` is always the preamble (possibly empty).
    public private(set) var blocks: [ConfigBlock]
    public var lineEnding: LineEnding
    public var hasTrailingNewline: Bool

    public init() {
        blocks = [ConfigBlock(kind: .preamble, header: nil)]
        lineEnding = .lf
        hasTrailingNewline = true
    }

    public init(parsing text: String) {
        let crlfCount = text.components(separatedBy: "\r\n").count - 1
        let lfCount = text.components(separatedBy: "\n").count - 1
        // Only use CRLF when every newline is CRLF; otherwise split on LF and
        // keep any stray `\r` inside the line text so nothing is lost.
        lineEnding = (crlfCount > 0 && crlfCount == lfCount) ? .crlf : .lf

        var rawLines = text.isEmpty ? [] : text.components(separatedBy: lineEnding.rawValue)
        if let last = rawLines.last, last.isEmpty {
            rawLines.removeLast()
            hasTrailingNewline = true
        } else {
            hasTrailingNewline = text.isEmpty
        }

        var result: [ConfigBlock] = []
        var current = ConfigBlock(kind: .preamble, header: nil)
        for raw in rawLines {
            let line = ConfigLine(raw: raw)
            let key = line.directive?.normalizedKey
            if key == "host" || key == "match" {
                var leading: [ConfigLine] = []
                while let last = current.body.last, last.isComment {
                    leading.insert(current.body.removeLast(), at: 0)
                }
                result.append(current)
                current = ConfigBlock(kind: key == "host" ? .host : .match, leading: leading, header: line)
            } else {
                current.body.append(line)
            }
        }
        result.append(current)
        blocks = result
    }

    public func render() -> String {
        let lines = blocks.flatMap(\.allLines)
        if lines.isEmpty { return "" }
        let joined = lines.map(\.raw).joined(separator: lineEnding.rawValue)
        return hasTrailingNewline ? joined + lineEnding.rawValue : joined
    }

    // MARK: Access

    public var preamble: ConfigBlock { blocks[0] }

    /// All `Host` and `Match` blocks in file order.
    public var sections: [ConfigBlock] { Array(blocks.dropFirst()) }

    public func block(id: UUID) -> ConfigBlock? { blocks.first { $0.id == id } }

    public func index(of id: UUID) -> Int? { blocks.firstIndex { $0.id == id } }

    /// Applies `change` to the block with `id`. Returns false if not found.
    @discardableResult
    public mutating func update(_ id: UUID, _ change: (inout ConfigBlock) -> Void) -> Bool {
        guard let i = index(of: id) else { return false }
        change(&blocks[i])
        return true
    }

    /// Values of every `Include` directive in the file (including inside blocks).
    public var includePatterns: [String] {
        blocks.flatMap(\.body).compactMap(\.directive)
            .filter { $0.normalizedKey == "include" }
            .flatMap { SSHArguments.split($0.value) }
    }

    // MARK: Structural edits

    /// Adds a new `Host` section. It goes before a trailing `Host *` section if there is one,
    /// because ssh uses the first value it finds and `Host *` is meant as a fallback.
    @discardableResult
    public mutating func addHost(patterns: [String], options: [(key: String, value: String)] = [], note: String = "") -> UUID {
        let indent = sections.lazy.flatMap(\.body).compactMap(\.directive).first?.indent ?? "    "
        var block = ConfigBlock(
            kind: .host,
            header: ConfigLine(directive: Directive(key: "Host", value: SSHArguments.join(patterns))),
            body: options.filter { !$0.value.isEmpty }.map {
                ConfigLine(directive: Directive(indent: indent, key: $0.key, value: $0.value))
            }
        )
        block.note = note
        var insertAt = blocks.count
        if let catchAll = blocks.lastIndex(where: { $0.kind == .host && $0.patterns == ["*"] }), catchAll > 0 {
            insertAt = catchAll
        }
        structuralChange { $0.insert(block, at: insertAt) }
        return block.id
    }

    @discardableResult
    public mutating func duplicate(_ id: UUID) -> UUID? {
        guard let i = index(of: id), i > 0 else { return nil }
        var copy = blocks[i].duplicated()
        if copy.kind == .host {
            var p = copy.patterns
            if !p.isEmpty { p[0] += "-copy" }
            copy.headerValue = SSHArguments.join(p)
        }
        structuralChange { $0.insert(copy, at: i + 1) }
        return copy.id
    }

    public mutating func remove(_ id: UUID) {
        guard let i = index(of: id), i > 0 else { return }
        structuralChange { $0.remove(at: i) }
    }

    /// Moves sections; offsets are indices into `sections` (preamble excluded).
    public mutating func moveSections(fromOffsets source: IndexSet, toOffset destination: Int) {
        structuralChange { blocks in
            var tail = Array(blocks.dropFirst())
            let moving = source.sorted().map { tail[$0] }
            let before = source.filter { $0 < destination }.count
            for i in source.sorted(by: >) { tail.remove(at: i) }
            tail.insert(contentsOf: moving, at: destination - before)
            blocks = [blocks[0]] + tail
        }
    }

    /// Runs a reorder/insert/remove, then adds a blank line between blocks that
    /// became neighbours, if the file separates sections with blank lines.
    private mutating func structuralChange(_ change: (inout [ConfigBlock]) -> Void) {
        let separate = usesBlankSeparators
        let before = predecessorMap()
        change(&blocks)
        guard separate else { return }
        let after = predecessorMap()
        for i in blocks.indices.dropFirst() where after[blocks[i].id] != before[blocks[i].id] {
            ensureBlankLine(before: i)
        }
    }

    private func predecessorMap() -> [UUID: UUID] {
        var map: [UUID: UUID] = [:]
        for i in blocks.indices.dropFirst() { map[blocks[i].id] = blocks[i - 1].id }
        return map
    }

    private var usesBlankSeparators: Bool {
        var blank = 0, compact = 0
        for i in blocks.indices.dropFirst() {
            guard let last = blocks[i - 1].allLines.last else { continue }
            if last.isBlank { blank += 1 } else { compact += 1 }
        }
        return blank >= compact
    }

    private mutating func ensureBlankLine(before i: Int) {
        guard i > 0, let last = blocks[i - 1].allLines.last, !last.isBlank else { return }
        blocks[i - 1].body.append(ConfigLine(raw: ""))
    }
}
