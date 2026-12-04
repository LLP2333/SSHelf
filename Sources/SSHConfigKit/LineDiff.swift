import Foundation

public struct DiffLine: Equatable, Sendable, Identifiable {
    public enum Kind: Sendable { case same, added, removed }
    public let id: Int
    public let kind: Kind
    public let text: String
    public let oldNumber: Int?
    public let newNumber: Int?
}

public enum LineDiff {
    /// Line-based diff using longest common subsequence. Config files are small,
    /// so the quadratic table is fine.
    public static func diff(old: String, new: String) -> [DiffLine] {
        let a = splitLines(old)
        let b = splitLines(new)
        let n = a.count, m = b.count
        var lcs = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
        if n > 0 && m > 0 {
            for i in stride(from: n - 1, through: 0, by: -1) {
                for j in stride(from: m - 1, through: 0, by: -1) {
                    lcs[i][j] = a[i] == b[j] ? lcs[i + 1][j + 1] + 1 : max(lcs[i + 1][j], lcs[i][j + 1])
                }
            }
        }
        var result: [DiffLine] = []
        var i = 0, j = 0
        func add(_ kind: DiffLine.Kind, _ text: String, _ o: Int?, _ nn: Int?) {
            result.append(DiffLine(id: result.count, kind: kind, text: text, oldNumber: o, newNumber: nn))
        }
        while i < n || j < m {
            if i < n && j < m && a[i] == b[j] {
                add(.same, a[i], i + 1, j + 1); i += 1; j += 1
            } else if i < n && (j == m || lcs[i + 1][j] >= lcs[i][j + 1]) {
                add(.removed, a[i], i + 1, nil); i += 1
            } else {
                add(.added, b[j], nil, j + 1); j += 1
            }
        }
        return result
    }

    private static func splitLines(_ s: String) -> [String] {
        guard !s.isEmpty else { return [] }
        var lines = s.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        return lines
    }
}
