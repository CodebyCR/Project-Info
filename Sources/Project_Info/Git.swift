import Foundation

/// Thin wrapper around the `git` command line tool.
enum Git {
    /// Runs `git -C root <arguments>` and returns stdout, or `nil` if git fails or isn't installed.
    static func run(_ arguments: [String], in root: URL) -> String? {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/env")
        process.arguments = ["git", "-C", root.path(percentEncoded: false), "-c", "core.quotePath=false"] + arguments
        // Read-only commands like `git status` shouldn't take the index lock.
        process.environment = ProcessInfo.processInfo.environment.merging(["GIT_OPTIONAL_LOCKS": "0"]) { _, new in new }
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return nil
        }
        // Read before waiting, otherwise a full pipe buffer deadlocks large repositories.
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    static func line(_ arguments: [String], in root: URL) -> String? {
        guard let output = run(arguments, in: root)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !output.isEmpty
        else { return nil }
        return output
    }
}

// MARK: - Repository info

public struct GitInfo: Sendable, Codable {
    public struct Commit: Sendable, Codable {
        public let hash: String
        public let subject: String
        public let author: String
        public let date: Date
    }

    public struct Contributor: Sendable, Codable {
        public let name: String
        public let commits: Int
    }

    public let branch: String?
    /// `origin` without credentials, e.g. `github.com/apple/swift-argument-parser`.
    public let remote: String?
    public let latestTag: String?
    public let commitCount: Int
    /// Modified, staged and untracked files.
    public let uncommittedChanges: Int
    public let firstCommitDate: Date?
    public let lastCommit: Commit?
    /// Sorted by commit count, most active first. Merge commits are not counted.
    public let contributors: [Contributor]

    /// Returns `nil` if `root` isn't inside a git work tree.
    public static func inspect(_ root: URL) -> GitInfo? {
        guard Git.line(["rev-parse", "--is-inside-work-tree"], in: root) == "true" else {
            return nil
        }

        var branch = Git.line(["rev-parse", "--abbrev-ref", "HEAD"], in: root)
        if branch == "HEAD" {
            branch = Git.line(["rev-parse", "--short", "HEAD"], in: root).map { "detached at \($0)" }
        }

        let lastCommit = Git.line(["log", "-1", "--format=%h%x1f%s%x1f%an%x1f%ct"], in: root).flatMap { line -> Commit? in
            let fields = line.split(separator: "\u{1F}", omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 4, let timestamp = TimeInterval(fields[3]) else { return nil }
            return Commit(hash: fields[0], subject: fields[1], author: fields[2], date: Date(timeIntervalSince1970: timestamp))
        }

        // A repository can have several root commits (e.g. after merging unrelated histories).
        let firstCommitDate = Git.run(["log", "--max-parents=0", "--format=%ct", "HEAD"], in: root)?
            .split(whereSeparator: \.isNewline)
            .compactMap { TimeInterval($0) }
            .min()
            .map { Date(timeIntervalSince1970: $0) }

        let contributors = (Git.run(["shortlog", "-sn", "--no-merges", "HEAD"], in: root) ?? "")
            .split(whereSeparator: \.isNewline)
            .compactMap { line -> Contributor? in
                let parts = line.split(separator: "\t", maxSplits: 1)
                guard parts.count == 2, let commits = Int(parts[0].trimmingCharacters(in: .whitespaces)) else { return nil }
                return Contributor(name: String(parts[1]), commits: commits)
            }

        return GitInfo(
            branch: branch,
            remote: Git.line(["remote", "get-url", "origin"], in: root).map(displayRemote),
            latestTag: Git.line(["describe", "--tags", "--abbrev=0"], in: root),
            commitCount: Git.line(["rev-list", "--count", "HEAD"], in: root).flatMap { Int($0) } ?? 0,
            uncommittedChanges: Git.run(["status", "--porcelain"], in: root)?.split(whereSeparator: \.isNewline).count ?? 0,
            firstCommitDate: firstCommitDate,
            lastCommit: lastCommit,
            contributors: contributors
        )
    }

    /// `https://user:token@github.com/a/b.git` and `git@github.com:a/b.git` both become `github.com/a/b`.
    static func displayRemote(_ url: String) -> String {
        var remote = url
        if let scheme = remote.range(of: "://") {
            remote = String(remote[scheme.upperBound...])
        }
        // Drop credentials or the `git@` user.
        if let at = remote.firstIndex(of: "@"), remote[..<at].firstIndex(of: "/") == nil {
            remote = String(remote[remote.index(after: at)...])
        }
        // scp-like syntax: `host:owner/repo`
        if let colon = remote.firstIndex(of: ":"), remote[..<colon].firstIndex(of: "/") == nil {
            remote.replaceSubrange(colon...colon, with: "/")
        }
        if remote.hasSuffix(".git") {
            remote.removeLast(4)
        }
        return remote
    }
}

// MARK: - Growth over time

/// Total lines of recognized source files over the project's history.
public struct LineHistory: Sendable, Codable {
    public struct Point: Sendable, Codable {
        public let date: Date
        public let lines: Int
    }

    /// One point per commit on the first-parent chain, oldest first.
    public let points: [Point]

    /// Computes the history from `git log --numstat` (added minus deleted lines per commit),
    /// so no old revisions have to be checked out.
    static func load(root: URL, excludedNames: Set<String>) -> LineHistory? {
        // `--first-parent` + `--diff-merges=first-parent` turns the history into a straight line
        // where every commit's diff applies on top of the previous one. `--relative` limits it to `root`.
        guard let log = Git.run(
            ["log", "--first-parent", "--diff-merges=first-parent", "--no-renames", "--numstat", "--relative", "--format=@%ct", "HEAD"],
            in: root
        ) else { return nil }

        var changes: [(date: Date, delta: Int)] = []
        var currentDate: Date?
        var currentDelta = 0

        func flush() {
            if let currentDate {
                changes.append((currentDate, currentDelta))
            }
        }

        for line in log.split(whereSeparator: \.isNewline) {
            if line.hasPrefix("@") {
                flush()
                currentDate = TimeInterval(line.dropFirst()).map { Date(timeIntervalSince1970: $0) }
                currentDelta = 0
                continue
            }
            let fields = line.split(separator: "\t", maxSplits: 2)
            // Binary files show `-` instead of numbers.
            guard fields.count == 3, let added = Int(fields[0]), let deleted = Int(fields[1]) else { continue }
            let path = fields[2].trimmingCharacters(in: .init(charactersIn: "\""))
            let components = path.split(separator: "/")
            guard let fileName = components.last,
                  !components.contains(where: { excludedNames.contains(String($0)) }),
                  Language.detect(fileName: String(fileName)) != nil
            else { continue }
            currentDelta += added - deleted
        }
        flush()

        guard !changes.isEmpty else { return nil }

        // `git log` lists newest first.
        var total = 0
        let points = changes.reversed().map { change in
            total += change.delta
            return Point(date: change.date, lines: max(total, 0))
        }
        return LineHistory(points: points.sorted { $0.date < $1.date })
    }

    /// `count` evenly spaced samples between the first and the last commit.
    public func resampled(count: Int) -> [Point] {
        guard let first = points.first, let last = points.last, count > 1 else {
            return points.last.map { [$0] } ?? []
        }
        let span = last.date.timeIntervalSince(first.date)
        guard span > 0 else { return [last] }

        var samples: [Point] = []
        var index = 0
        for step in 1...count {
            let date = first.date.addingTimeInterval(span * Double(step) / Double(count))
            while index + 1 < points.count, points[index + 1].date <= date {
                index += 1
            }
            samples.append(Point(date: date, lines: points[index].lines))
        }
        return samples
    }

    /// Change in total lines since `date`.
    public func change(since date: Date) -> Int {
        guard let current = points.last?.lines else { return 0 }
        let before = points.last { $0.date < date }?.lines ?? 0
        return current - before
    }
}
