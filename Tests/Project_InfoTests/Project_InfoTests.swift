import Foundation
import Testing
@testable import Project_Info

@Suite struct LanguageDetectionTests {
    @Test(arguments: [
        ("main.swift", "Swift"),
        ("build.sh", "Shell"),
        ("Dockerfile", "Dockerfile"),
        ("Dockerfile.dev", "Dockerfile"),
        ("Makefile", "Makefile"),
        ("README.MD", "Markdown"),
        ("Podfile", "Ruby"),
    ])
    func detectsLanguage(fileName: String, expected: String) {
        #expect(Language.detect(fileName: fileName)?.name == expected)
    }

    @Test(arguments: ["LICENSE", ".gitignore", "image.png"])
    func ignoresUnknownFiles(fileName: String) {
        #expect(Language.detect(fileName: fileName) == nil)
    }
}

@Suite struct LineCounterTests {
    @Test func countsCodeCommentsAndBlankLines() {
        let source = """
        // Header
        import Foundation

        /* block
           comment */
        let x = 1 // trailing comment is code
        /** one-line doc */
        func f() {}

        """
        let counts = LineCounter.count(source, comments: .cStyle)
        #expect(counts == LineCounts(code: 3, comment: 4, blank: 1))
    }

    @Test func handlesWindowsLineEndings() {
        let counts = LineCounter.count("# comment\r\necho hi\r\n\r\n", comments: .hash)
        #expect(counts == LineCounts(code: 1, comment: 1, blank: 1))
    }

    @Test func luaBlockCommentIsNotALineComment() {
        let counts = LineCounter.count("--[[ start\nstill comment\n]]\nprint(1)", comments: .lua)
        #expect(counts == LineCounts(code: 1, comment: 3, blank: 0))
    }

    @Test func emptyFileHasNoLines() {
        #expect(LineCounter.count("", comments: .cStyle).total == 0)
    }
}

@Suite struct ProjectScannerTests {
    @Test func scansDirectory() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = [
            "Sources/App.swift": "import Foundation\n\n// comment\nprint(1)\n",
            "scripts/run.sh": "#!/bin/sh\necho hi\n",
            "Dockerfile": "FROM swift:6\n",
            "README.md": "# Readme\n",
            ".build/Generated.swift": "let ignored = true\n",
            "LICENSE": "MIT\n",
        ]
        for (path, content) in files {
            let url = root.appending(path: path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try content.write(to: url, atomically: true, encoding: .utf8)
        }
        try Data([0x00, 0x01, 0x02]).write(to: root.appending(path: "blob.bin"))

        var scanner = ProjectScanner(root: root)
        scanner.useGit = false
        let report = try await scanner.scan()

        let swift = try #require(report.languages.first { $0.language == "Swift" })
        #expect(swift.files == 1)
        #expect(swift.lines == LineCounts(code: 2, comment: 1, blank: 1))
        #expect(report.unrecognizedFiles == 1)
        #expect(report.binaryFiles == 1)
        #expect(report.totalFiles == 4)
        #expect(report.git == nil)
        #expect(report.largestFiles.first?.path == "Sources/App.swift")
        #expect(!report.largestFiles.contains { $0.language == "Markdown" })

        let shares = report.shares(by: .lines)
        #expect(Set(shares.map(\.language)) == ["Swift", "Shell", "Dockerfile"])
        #expect(abs(shares.reduce(0) { $0 + $1.share } - 1) < 0.0001)
    }
}

@Suite struct TodoScannerTests {
    @Test func findsMarkersAsWholeWords() {
        let source = """
        // TODO: Handle errors
        let todos = [] // not a marker: TODOS, todo
        /* FIXME broken */
        # HACK(chris) - temporary
        """
        let comments = CommentSyntax(lineMarkers: ["//", "#"], block: .init(start: "/*", end: "*/"))
        let found = TodoScanner.find(in: source, comments: comments)
        #expect(found.map(\.line) == [1, 3, 4])
        #expect(found.map(\.tag) == [.todo, .fixme, .hack])
        #expect(found.map(\.text) == ["Handle errors", "broken", "(chris) - temporary"])
    }

    @Test func ignoresMarkersOutsideComments() {
        let source = """
        print("TODO: not a comment")
        let x = 1 // TODO: trailing comment
        /*
         FIXME: inside a block
         */
        let label = "FIXME"
        """
        let found = TodoScanner.find(in: source, comments: .cStyle)
        #expect(found.map(\.line) == [2, 4])
    }
}

@Suite struct GitTests {
    @Test(arguments: [
        ("https://github.com/apple/swift-argument-parser.git", "github.com/apple/swift-argument-parser"),
        ("https://user:secret@github.com/a/b.git", "github.com/a/b"),
        ("git@github.com:a/b.git", "github.com/a/b"),
        ("ssh://git@gitlab.com/group/project", "gitlab.com/group/project"),
    ])
    func cleansRemoteURL(url: String, expected: String) {
        #expect(GitInfo.displayRemote(url) == expected)
    }

    @Test func readsRepositoryInfoAndHistory() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        func git(_ arguments: String...) throws {
            #expect(Git.run(["-c", "user.name=Tester", "-c", "user.email=t@example.com"] + arguments, in: root) != nil)
        }
        try git("init", "-q", "-b", "main")
        try "let a = 1\nlet b = 2\n".write(to: root.appending(path: "a.swift"), atomically: true, encoding: .utf8)
        try git("add", ".")
        try git("commit", "-q", "-m", "First")
        try "echo hi\n".write(to: root.appending(path: "run.sh"), atomically: true, encoding: .utf8)
        try "not tracked\n".write(to: root.appending(path: "notes.txt"), atomically: true, encoding: .utf8)
        try git("add", "run.sh")
        try git("commit", "-q", "-m", "Second")

        let report = try await ProjectScanner(root: root).scan()
        let info = try #require(report.git)
        #expect(report.usedGit)
        #expect(info.branch == "main")
        #expect(info.commitCount == 2)
        #expect(info.uncommittedChanges == 1)
        #expect(info.lastCommit?.subject == "Second")
        #expect(info.contributors.map(\.name) == ["Tester"])

        let history = try #require(report.history)
        #expect(history.points.map(\.lines) == [2, 3])
    }
    @Test func ranksHotspotsAcrossRenamesAndMerges() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        func git(_ arguments: String...) throws {
            #expect(Git.run(["-c", "user.name=Tester", "-c", "user.email=t@example.com"] + arguments, in: root) != nil)
        }
        func commit(_ path: String, lines: Int) throws {
            let content = (0..<lines).map { "let value\($0) = \($0)\n" }.joined()
            try content.write(to: root.appending(path: path), atomically: true, encoding: .utf8)
            try git("add", ".")
            try git("commit", "-q", "-m", "Change \(path)")
        }
        try git("init", "-q", "-b", "main")
        try commit("old.swift", lines: 10)
        try commit("old.swift", lines: 11)
        try commit("gone.swift", lines: 50)
        try commit("gone.swift", lines: 60)
        try commit("once.swift", lines: 90)
        try git("rm", "-q", "gone.swift")
        try git("mv", "old.swift", "Größe neu.swift")
        try git("commit", "-q", "-m", "Rename and delete")
        try git("switch", "-q", "-c", "feature")
        try commit("Größe neu.swift", lines: 12)
        try commit("Größe neu.swift", lines: 13)
        try commit("small.swift", lines: 1)
        try commit("small.swift", lines: 2)
        try git("switch", "-q", "main")
        try git("merge", "-q", "--no-ff", "-m", "Merge", "feature")

        var scanner = ProjectScanner(root: root)
        let hotspots = try #require(try await scanner.scan().hotspots)
        #expect(hotspots.map(\.path) == ["Größe neu.swift", "small.swift"])
        let first = try #require(hotspots.first)
        // Two commits as old.swift, the rename and two on the merged branch.
        #expect(first.commits == 5)
        #expect(first.addedLines == 13)
        #expect(first.deletedLines == 0)
        #expect(first.score == 5 * 13)

        scanner.hotspotCount = 1
        #expect(try await scanner.scan().hotspots?.count == 1)
        scanner.includeHistory = false
        #expect(try await scanner.scan().hotspots == nil)
    }

    @Test func churnKeepsSwappedFilesApart() {
        // Newest first: a and b swap their names, before that only a was changed.
        let log = "\u{1}200\0\n0\t0\t\0a.swift\0b.swift\00\t0\t\0b.swift\0a.swift\0"
            + "\u{1}100\0\n3\t1\ta.swift\0-\t-\tlogo.png\0"
        let churn = FileChurn.parse(log)
        #expect(churn["b.swift"]?.commits == 2)
        #expect(churn["b.swift"]?.addedLines == 3)
        #expect(churn["b.swift"]?.deletedLines == 1)
        #expect(churn["b.swift"]?.lastChange == Date(timeIntervalSince1970: 200))
        #expect(churn["a.swift"]?.commits == 1)
        #expect(churn["logo.png"]?.commits == 1)
    }
}
