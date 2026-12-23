import Foundation

/// A `key=value` text file kept line by line, so changing one value leaves every other character of
/// the file alone: comments, blank lines, unknown keys, line endings. `#` starts a comment.
public struct ConfFile: Equatable, Sendable {
    private enum Line: Equatable, Sendable {
        case other(String)
        /// `prefix` is everything up to the value, `suffix` everything after it.
        case entry(key: String, prefix: String, value: String, suffix: String)

        init(_ line: String) {
            let body = line.prefix { $0 != "#" }
            guard let equals = body.firstIndex(of: "=") else { self = .other(line); return }
            let key = body[..<equals].trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else { self = .other(line); return }
            let after = body[body.index(after: equals)...]
            let start = after.firstIndex { !$0.isWhitespace } ?? after.startIndex
            let value = after[start...].trimmingCharacters(in: .whitespacesAndNewlines)
            let end = line.index(start, offsetBy: value.count)
            self = .entry(key: key, prefix: String(line[..<start]), value: value, suffix: String(line[end...]))
        }

        var text: String {
            switch self {
            case .other(let line): line
            case .entry(_, let prefix, let value, let suffix): prefix + value + suffix
            }
        }
    }

    private var lines: [Line]

    public init(text: String) {
        lines = text.split(separator: "\n", omittingEmptySubsequences: false).map { Line(String($0)) }
    }

    public var text: String { lines.map(\.text).joined(separator: "\n") }

    /// The last value a key is given, if any.
    public subscript(key: String) -> String? {
        for case .entry(key, _, let value, _) in lines.reversed() { return value }
        return nil
    }

    /// Changes the last line that sets this key, or adds one at the end.
    public mutating func set(_ key: String, _ value: String) {
        let i = lines.lastIndex { if case .entry(key, _, _, _) = $0 { true } else { false } }
        if let i, case .entry(_, let prefix, _, let suffix) = lines[i] {
            lines[i] = .entry(key: key, prefix: prefix, value: value, suffix: suffix)
        } else {
            let entry = Line.entry(key: key, prefix: key + "=", value: value, suffix: "")
            if lines.last == .other("") { lines.insert(entry, at: lines.count - 1) } else { lines += [entry, .other("")] }
        }
    }
}
