public struct TodoItem: Sendable, Codable {
    public enum Tag: String, Sendable, Codable, CaseIterable {
        case todo = "TODO"
        case fixme = "FIXME"
        case hack = "HACK"
    }

    public let path: String
    /// 1-based line number.
    public let line: Int
    public let tag: Tag
    public let text: String
}

/// Finds the markers from `TodoItem.Tag` inside comments. Only upper case, whole-word matches count,
/// so a marker inside a string literal or a variable named `todos` is ignored.
public enum TodoScanner {
    public static func find(in text: String, comments: CommentSyntax) -> [(line: Int, tag: TodoItem.Tag, text: String)] {
        // Cheap pre-check, most files have no markers at all.
        guard TodoItem.Tag.allCases.contains(where: { text.contains($0.rawValue) }) else {
            return []
        }

        var results: [(line: Int, tag: TodoItem.Tag, text: String)] = []
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        var inBlock = false
        for (index, line) in lines.enumerated() {
            guard let commentStart = commentStart(in: line, comments: comments, inBlock: &inBlock) else { continue }
            let comment = line[commentStart...]
            for tag in TodoItem.Tag.allCases {
                guard let range = wordRange(of: tag.rawValue, in: comment) else { continue }
                let note = line[range.upperBound...]
                    .trimmingCharacters(in: .init(charactersIn: " \t:-"))
                    .replacing(/\s*(\*\/|-->)\s*$/, with: "")
                results.append((index + 1, tag, note))
                break
            }
        }
        return results
    }

    /// Where the comment part of `line` begins, or `nil` if the line has no comment.
    /// Tracks block comments spanning several lines through `inBlock`.
    private static func commentStart(in line: Substring, comments: CommentSyntax, inBlock: inout Bool) -> Substring.Index? {
        if inBlock {
            if let block = comments.block, line.contains(block.end) {
                inBlock = false
            }
            return line.startIndex
        }

        let lineComment = comments.lineMarkers.compactMap { line.range(of: $0)?.lowerBound }.min()
        if let block = comments.block,
           let range = line.range(of: block.start),
           lineComment.map({ range.lowerBound <= $0 }) ?? true {
            inBlock = !line[range.upperBound...].contains(block.end)
            return range.lowerBound
        }
        return lineComment
    }

    private static func wordRange(of word: String, in line: Substring) -> Range<Substring.Index>? {
        var searchStart = line.startIndex
        while let range = line[searchStart...].range(of: word) {
            let before = range.lowerBound > line.startIndex ? line[line.index(before: range.lowerBound)] : nil
            let after = range.upperBound < line.endIndex ? line[range.upperBound] : nil
            if !isWordCharacter(before), !isWordCharacter(after) {
                return range
            }
            searchStart = range.upperBound
        }
        return nil
    }

    private static func isWordCharacter(_ character: Character?) -> Bool {
        guard let character else { return false }
        return character.isLetter || character.isNumber || character == "_"
    }
}
