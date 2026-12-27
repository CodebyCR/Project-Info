import Foundation

public struct ProjectScanner: Sendable {
    /// Directories that are never counted (dependencies, build output, VCS metadata).
    public static let defaultExcludedDirectories: Set<String> = [
        ".git", ".build", ".swiftpm", "node_modules", "Pods", "Carthage",
        "DerivedData", "build", "dist", "vendor", ".venv", "venv", "__pycache__",
    ]

    public var root: URL
    /// Use `git ls-files` when the folder is a git repository, so `.gitignore` is respected.
    /// Also enables the repository info and the history.
    public var useGit = true
    /// Compute lines over time and hotspots from the git history. Can take a moment on very large repositories.
    public var includeHistory = true
    /// Additional directory or file names to skip, matched against every path component.
    public var excludedNames: Set<String> = []
    /// How many entries `ProjectReport.largestFiles` contains. Only programming and markup files are ranked.
    public var largestFileCount = 5
    /// How many entries `ProjectReport.hotspots` contains. Only programming and markup files are ranked.
    public var hotspotCount = 5

    public init(root: URL) {
        self.root = root.standardizedFileURL
    }

    private var allExcludedNames: Set<String> {
        Self.defaultExcludedDirectories.union(excludedNames)
    }

    public func scan() async throws -> ProjectReport {
        let root = root
        let excluded = allExcludedNames
        let useGit = useGit
        let includeHistory = includeHistory

        // Git info and history only need git, so they run alongside the file scan.
        async let gitInfo = useGit ? GitInfo.inspect(root) : nil
        async let history = useGit && includeHistory ? LineHistory.load(root: root, excludedNames: excluded) : nil
        async let churn = useGit && includeHistory ? FileChurn.load(root: root) : nil

        let gitFiles = useGit ? Self.gitFiles(in: root) : nil
        let paths = try (gitFiles ?? walkDirectory()).filter { path in
            !path.split(separator: "/").contains { excluded.contains(String($0)) }
        }
        let results = await Self.analyze(paths, root: root)

        var stats: [String: LanguageStats] = [:]
        var files: [FileStats] = []
        var todos: [TodoItem] = []
        var unrecognized = 0
        var binary = 0

        for result in results {
            switch result {
            case .binary:
                binary += 1
            case .unrecognized:
                unrecognized += 1
            case let .source(file, language, fileTodos):
                stats[language.name, default: LanguageStats(language: language.name, kind: language.kind, color: language.color)]
                    .add(file)
                if language.kind == .programming || language.kind == .markup {
                    files.append(file)
                }
                todos.append(contentsOf: fileTodos)
            }
        }

        let hotspots = await churn.map { Array(Hotspot.rank(files, churn: $0).prefix(hotspotCount)) }

        return ProjectReport(
            root: root.path(percentEncoded: false),
            usedGit: gitFiles != nil,
            languages: stats.values.sorted { $0.bytes > $1.bytes },
            largestFiles: Array(files.sorted { $0.lines.code > $1.lines.code }.prefix(largestFileCount)),
            todos: todos.sorted { ($0.path, $0.line) < ($1.path, $1.line) },
            unrecognizedFiles: unrecognized,
            binaryFiles: binary,
            git: await gitInfo,
            history: await history,
            hotspots: hotspots
        )
    }

    // MARK: - File analysis

    enum FileResult: Sendable {
        case binary
        case unrecognized
        case source(FileStats, Language, [TodoItem])
    }

    /// Reads and analyzes files in parallel, keeping about one file per core in flight.
    static func analyze(_ paths: [String], root: URL) async -> [FileResult] {
        await withTaskGroup(of: FileResult?.self) { group in
            var remaining = paths.makeIterator()
            for _ in 0..<ProcessInfo.processInfo.activeProcessorCount {
                guard let path = remaining.next() else { break }
                group.addTask { analyzeFile(path, root: root) }
            }

            var results: [FileResult] = []
            results.reserveCapacity(paths.count)
            while let result = await group.next() {
                if let result {
                    results.append(result)
                }
                if let path = remaining.next() {
                    group.addTask { analyzeFile(path, root: root) }
                }
            }
            return results
        }
    }

    /// Returns `nil` for anything that isn't a readable regular file.
    static func analyzeFile(_ path: String, root: URL) -> FileResult? {
        let url = root.appending(path: path)
        // git also lists submodules, symlinks and deleted-but-unstaged files.
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
              values.isRegularFile == true, values.isSymbolicLink != true,
              let data = try? Data(contentsOf: url)
        else { return nil }

        if looksBinary(data) {
            return .binary
        }
        guard let language = Language.detect(fileName: url.lastPathComponent) else {
            return .unrecognized
        }

        let text = String(decoding: data, as: UTF8.self)
        let file = FileStats(
            path: path,
            language: language.name,
            color: language.color,
            bytes: data.count,
            lines: LineCounter.count(text, comments: language.comments)
        )
        // TODOs in JSON, YAML or Markdown (changelogs, issue templates) are rarely actionable.
        let todos = language.kind == .programming || language.kind == .markup
            ? TodoScanner.find(in: text, comments: language.comments).map { TodoItem(path: path, line: $0.line, tag: $0.tag, text: $0.text) }
            : []
        return .source(file, language, todos)
    }

    /// Same heuristic as git: a NUL byte in the first 8 KB means binary.
    static func looksBinary(_ data: Data) -> Bool {
        data.prefix(8000).contains(0)
    }

    // MARK: - File listing

    /// Paths relative to `root`, or `nil` if `root` isn't inside a git work tree.
    static func gitFiles(in root: URL) -> [String]? {
        Git.run(["ls-files", "-z", "--cached", "--others", "--exclude-standard"], in: root)?
            .split(separator: "\0")
            .map(String.init)
    }

    func walkDirectory() throws -> [String] {
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            throw CocoaError(.fileReadNoSuchFile, userInfo: [NSFilePathErrorKey: root.path(percentEncoded: false)])
        }

        let excluded = allExcludedNames
        let rootPath = root.path(percentEncoded: false)
        let prefixLength = rootPath.hasSuffix("/") ? rootPath.count : rootPath.count + 1
        var paths: [String] = []

        for case let url as URL in enumerator {
            if excluded.contains(url.lastPathComponent) {
                enumerator.skipDescendants()
                continue
            }
            if (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true {
                paths.append(String(url.standardizedFileURL.path(percentEncoded: false).dropFirst(prefixLength)))
            }
        }
        return paths
    }
}

extension LanguageStats {
    mutating func add(_ file: FileStats) {
        files += 1
        bytes += file.bytes
        lines += file.lines
    }
}
