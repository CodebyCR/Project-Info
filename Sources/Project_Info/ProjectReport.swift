/// What a language's share of the project is measured in.
public enum ShareMetric: String, Sendable, Codable, CaseIterable {
    /// File size in bytes, like GitHub's language bar.
    case bytes
    /// Lines of code (without comments and blank lines).
    case lines
}

public struct LanguageStats: Sendable, Codable {
    public let language: String
    public let kind: Language.Kind
    public let color: String
    public var files = 0
    public var bytes = 0
    public var lines = LineCounts()

    public func value(for metric: ShareMetric) -> Int {
        switch metric {
        case .bytes: bytes
        case .lines: lines.code
        }
    }
}

public struct LanguageShare: Sendable, Codable {
    public let language: String
    public let color: String
    /// 0...1
    public let share: Double
}

public struct FileStats: Sendable, Codable {
    public let path: String
    public let language: String
    public let color: String
    public let bytes: Int
    public let lines: LineCounts
}

public struct ProjectReport: Sendable, Codable {
    public let root: String
    /// `true` if the file list came from `git ls-files` (respects `.gitignore`).
    public let usedGit: Bool
    /// Sorted by size, largest first.
    public let languages: [LanguageStats]
    /// Sorted by lines of code, largest first.
    public let largestFiles: [FileStats]
    /// Sorted by path and line.
    public let todos: [TodoItem]
    /// Text files whose language wasn't recognized.
    public let unrecognizedFiles: Int
    /// Files skipped because they look binary.
    public let binaryFiles: Int
    public let git: GitInfo?
    public let history: LineHistory?
    /// Large files that change often, highest score first. `nil` without git history.
    public let hotspots: [Hotspot]?

    public var totalFiles: Int { languages.reduce(0) { $0 + $1.files } }
    public var totalBytes: Int { languages.reduce(0) { $0 + $1.bytes } }

    public var totalLines: LineCounts {
        languages.reduce(into: LineCounts()) { $0 += $1.lines }
    }

    /// Percentage breakdown like GitHub's language bar, restricted to the given kinds.
    public func shares(
        by metric: ShareMetric,
        kinds: Set<Language.Kind> = [.programming, .markup]
    ) -> [LanguageShare] {
        let included = languages.filter { kinds.contains($0.kind) && $0.value(for: metric) > 0 }
        let total = included.reduce(0) { $0 + $1.value(for: metric) }
        guard total > 0 else { return [] }
        return included
            .map { LanguageShare(language: $0.language, color: $0.color, share: Double($0.value(for: metric)) / Double(total)) }
            .sorted { $0.share > $1.share }
    }
}
