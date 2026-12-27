import Foundation

/// A file that is both large and changed often.
///
/// Such files tend to have too many responsibilities, so they are good places to look for
/// architecture problems.
public struct Hotspot: Sendable, Codable {
    public let path: String
    public let language: String
    public let color: String
    /// Lines of code today, without comments and blank lines.
    public let codeLines: Int
    /// Commits that touched the file, including those under its former names. Merge commits are not counted.
    public let commits: Int
    /// Lines added over all those commits.
    public let addedLines: Int
    /// Lines deleted over all those commits.
    public let deletedLines: Int
    public let lastChange: Date
    /// `commits * codeLines`, only meaningful relative to other files of the same project.
    public let score: Int

    /// Ranks files by score, highest first. Files that never changed after they were added are left out.
    static func rank(_ files: [FileStats], churn: [String: FileChurn]) -> [Hotspot] {
        files
            .compactMap { file -> Hotspot? in
                guard let churn = churn[file.path], churn.commits > 1, file.lines.code > 0 else { return nil }
                return Hotspot(
                    path: file.path,
                    language: file.language,
                    color: file.color,
                    codeLines: file.lines.code,
                    commits: churn.commits,
                    addedLines: churn.addedLines,
                    deletedLines: churn.deletedLines,
                    lastChange: churn.lastChange,
                    score: churn.commits * file.lines.code
                )
            }
            .sorted { $0.score != $1.score ? $0.score > $1.score : $0.path < $1.path }
    }
}

/// How often a single file was changed.
struct FileChurn: Sendable, Equatable {
    var commits = 0
    var addedLines = 0
    var deletedLines = 0
    var lastChange = Date.distantPast

    /// Changes per current path, relative to `root`. Returns `nil` if there is no git history.
    static func load(root: URL) -> [String: FileChurn]? {
        // Unlike `LineHistory` this visits the commits of merged branches too, otherwise a merged
        // pull request would count as a single change. Children come before their parents, so a
        // rename is known before the commits that still use the old name.
        Git.run(
            ["log", "--topo-order", "--no-merges", "--find-renames", "--numstat", "-z", "--relative", "--format=%x01%ct", "HEAD"],
            in: root
        ).map(parse)
    }

    /// Parses `git log --numstat -z --format=%x01%ct`, newest commit first.
    ///
    /// Entries are NUL-separated: `\u{1}<timestamp>` starts a commit, `added\tdeleted\tpath` is a
    /// changed file, and a rename has an empty path followed by the old and the new path.
    static func parse(_ log: String) -> [String: FileChurn] {
        var churn: [String: FileChurn] = [:]
        // Former path → current path.
        var currentPaths: [String: String] = [:]
        // Applied after the commit, so files that swap their names don't affect each other.
        var renames: [(old: String, current: String)] = []
        var date = Date.distantPast

        func finishCommit() {
            for rename in renames {
                currentPaths[rename.old] = rename.current
            }
            renames.removeAll()
        }

        var entries = log.split(separator: "\0", omittingEmptySubsequences: false).makeIterator()
        while let rawEntry = entries.next() {
            // git puts a line break between the commit and its first file.
            let entry = rawEntry.drop { $0 == "\n" }
            if entry.first == "\u{1}" {
                finishCommit()
                date = TimeInterval(entry.dropFirst()).map { Date(timeIntervalSince1970: $0) } ?? .distantPast
                continue
            }

            let fields = entry.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
            guard fields.count == 3 else { continue }
            var path = String(fields[2])
            if path.isEmpty {
                guard let old = entries.next(), let new = entries.next() else { break }
                path = currentPaths[String(new)] ?? String(new)
                renames.append((String(old), path))
            } else {
                path = currentPaths[path] ?? path
            }

            // Binary files show `-` instead of numbers.
            churn[path, default: FileChurn()].add(
                added: Int(fields[0]) ?? 0,
                deleted: Int(fields[1]) ?? 0,
                date: date
            )
        }
        return churn
    }

    private mutating func add(added: Int, deleted: Int, date: Date) {
        commits += 1
        addedLines += added
        deletedLines += deleted
        lastChange = max(lastChange, date)
    }
}
