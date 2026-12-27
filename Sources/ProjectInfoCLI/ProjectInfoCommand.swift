import ArgumentParser
import Foundation
import Project_Info

extension ShareMetric: ExpressibleByArgument {}

@main
struct ProjectInfoCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "project-info",
        abstract: "Language breakdown, lines of code, git stats and TODOs of a folder or repository.",
        version: "1.1.0"
    )

    @Argument(help: "Folder or repository to analyze.", completion: .directory)
    var path: String = "."

    @Option(help: "What the percentages are based on: 'bytes' (like GitHub) or 'lines' (lines of code).")
    var by: ShareMetric = .bytes

    @Flag(help: "Include data and prose (JSON, YAML, XML, Markdown, ...) in the percentage breakdown.")
    var includeData = false

    @Option(name: .customLong("exclude"), help: "Directory or file name to skip. Can be repeated.")
    var excludedNames: [String] = []

    @Option(help: "Number of largest files and hotspots to show.")
    var top = 5

    @Flag(help: "List all TODO, FIXME and HACK comments instead of the first five.")
    var todos = false

    @Flag(name: .customLong("no-git"), help: "Walk the directory instead of using git. Disables repository info and history.")
    var noGit = false

    @Flag(name: .customLong("no-history"), help: "Skip the lines-over-time chart and the hotspots (faster on huge repositories).")
    var noHistory = false

    @Flag(help: "Print the result as JSON.")
    var json = false

    @Flag(inversion: .prefixedNo, help: "Force or disable colors. Default: only in an interactive terminal.")
    var color: Bool?

    mutating func validate() throws {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw ValidationError("'\(path)' is not a directory.")
        }
        guard top >= 0 else {
            throw ValidationError("--top must not be negative.")
        }
    }

    mutating func run() async throws {
        let clock = ContinuousClock()
        let start = clock.now

        var scanner = ProjectScanner(root: URL(filePath: path, directoryHint: .isDirectory))
        scanner.useGit = !noGit
        scanner.includeHistory = !noHistory
        scanner.excludedNames = Set(excludedNames)
        scanner.largestFileCount = top
        scanner.hotspotCount = top
        let report = try await scanner.scan()

        let kinds: Set<Language.Kind> = includeData ? Set(Language.Kind.allCases) : [.programming, .markup]
        let shares = report.shares(by: by, kinds: kinds)

        if json {
            try printJSON(report: report, shares: shares)
        } else {
            let useColor = color ?? (Terminal.isInteractive && ProcessInfo.processInfo.environment["NO_COLOR"] == nil)
            let renderer = TextRenderer(
                report: report,
                shares: shares,
                metric: by,
                style: Style(enabled: useColor),
                width: min(max(Terminal.columns - 1, 64), 100),
                listAllTodos: todos,
                duration: clock.now - start
            )
            print(renderer.render())
        }
    }

    private func printJSON(report: ProjectReport, shares: [LanguageShare]) throws {
        struct Output: Encodable {
            let report: ProjectReport
            let shareMetric: ShareMetric
            let shares: [LanguageShare]
            let totalFiles: Int
            let totalBytes: Int
            let totalLines: LineCounts
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(Output(
            report: report,
            shareMetric: by,
            shares: shares,
            totalFiles: report.totalFiles,
            totalBytes: report.totalBytes,
            totalLines: report.totalLines
        ))
        print(String(decoding: data, as: UTF8.self))
    }
}
