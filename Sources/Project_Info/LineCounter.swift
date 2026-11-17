import Foundation

public struct LineCounts: Sendable, Codable, Equatable {
    public var code = 0
    public var comment = 0
    public var blank = 0

    public init(code: Int = 0, comment: Int = 0, blank: Int = 0) {
        self.code = code
        self.comment = comment
        self.blank = blank
    }

    public var total: Int { code + comment + blank }

    public static func += (lhs: inout LineCounts, rhs: LineCounts) {
        lhs.code += rhs.code
        lhs.comment += rhs.comment
        lhs.blank += rhs.blank
    }
}

/// Classifies lines as code, comment or blank.
///
/// This is a heuristic: a line counts as comment only if it *starts* with a comment marker
/// (`let x = 1 // note` is code), and comment markers inside string literals are not detected.
public enum LineCounter {
    public static func count(_ text: String, comments: CommentSyntax) -> LineCounts {
        var counts = LineCounts()
        var lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        // A trailing newline does not start another line.
        if lines.last?.isEmpty == true {
            lines.removeLast()
        }

        var inBlock = false
        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespaces)

            if inBlock {
                counts.comment += 1
                if let block = comments.block, line.contains(block.end) {
                    inBlock = false
                }
                continue
            }

            if line.isEmpty {
                counts.blank += 1
            } else if let block = comments.block, line.hasPrefix(block.start) {
                // Checked before line markers so that Lua's `--[[` isn't taken for `--`.
                counts.comment += 1
                inBlock = !line.dropFirst(block.start.count).contains(block.end)
            } else if comments.lineMarkers.contains(where: { line.hasPrefix($0) }) {
                counts.comment += 1
            } else {
                counts.code += 1
            }
        }
        return counts
    }
}
