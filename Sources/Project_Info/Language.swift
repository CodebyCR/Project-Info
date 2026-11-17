/// How comments are written in a language. Used to split lines into code, comment and blank.
public struct CommentSyntax: Sendable {
    public struct Block: Sendable {
        public var start: String
        public var end: String
    }

    public var lineMarkers: [String]
    public var block: Block?

    public init(lineMarkers: [String] = [], block: Block? = nil) {
        self.lineMarkers = lineMarkers
        self.block = block
    }

    public static let none = CommentSyntax()
    public static let cStyle = CommentSyntax(lineMarkers: ["//"], block: Block(start: "/*", end: "*/"))
    public static let hash = CommentSyntax(lineMarkers: ["#"])
    public static let html = CommentSyntax(block: Block(start: "<!--", end: "-->"))
    public static let css = CommentSyntax(block: Block(start: "/*", end: "*/"))
    public static let sql = CommentSyntax(lineMarkers: ["--"], block: Block(start: "/*", end: "*/"))
    public static let lua = CommentSyntax(lineMarkers: ["--"], block: Block(start: "--[[", end: "]]"))
}

/// A language the scanner can recognize. Kinds and colors follow GitHub Linguist.
public struct Language: Sendable, Hashable {
    /// Like on GitHub, only `programming` and `markup` count towards the language bar by default.
    public enum Kind: String, Sendable, Codable, CaseIterable {
        case programming, markup, data, prose
    }

    public let name: String
    public let kind: Kind
    /// Hex color, e.g. `#F05138`.
    public let color: String
    public let extensions: [String]
    public let fileNames: [String]
    public let comments: CommentSyntax

    public static func == (lhs: Language, rhs: Language) -> Bool { lhs.name == rhs.name }
    public func hash(into hasher: inout Hasher) { hasher.combine(name) }
}

extension Language {
    public static let all: [Language] = [
        Language(name: "Swift", kind: .programming, color: "#F05138", extensions: ["swift"], fileNames: [], comments: .cStyle),
        Language(name: "Objective-C", kind: .programming, color: "#438EFF", extensions: ["m"], fileNames: [], comments: .cStyle),
        Language(name: "Objective-C++", kind: .programming, color: "#6866FB", extensions: ["mm"], fileNames: [], comments: .cStyle),
        Language(name: "C", kind: .programming, color: "#555555", extensions: ["c", "h"], fileNames: [], comments: .cStyle),
        Language(name: "C++", kind: .programming, color: "#F34B7D", extensions: ["cpp", "cc", "cxx", "hpp", "hh", "hxx"], fileNames: [], comments: .cStyle),
        Language(name: "C#", kind: .programming, color: "#178600", extensions: ["cs"], fileNames: [], comments: .cStyle),
        Language(name: "Metal", kind: .programming, color: "#8F14E9", extensions: ["metal"], fileNames: [], comments: .cStyle),
        Language(name: "Shell", kind: .programming, color: "#89E051", extensions: ["sh", "bash", "zsh", "ksh", "fish"], fileNames: [], comments: .hash),
        Language(name: "Dockerfile", kind: .programming, color: "#384D54", extensions: ["dockerfile"], fileNames: ["Dockerfile", "Containerfile"], comments: .hash),
        Language(name: "Makefile", kind: .programming, color: "#427819", extensions: ["mk", "mak"], fileNames: ["Makefile", "GNUmakefile", "makefile"], comments: .hash),
        Language(name: "CMake", kind: .programming, color: "#DA3434", extensions: ["cmake"], fileNames: ["CMakeLists.txt"], comments: .hash),
        Language(name: "Python", kind: .programming, color: "#3572A5", extensions: ["py", "pyw"], fileNames: [], comments: .hash),
        Language(name: "Ruby", kind: .programming, color: "#701516", extensions: ["rb"], fileNames: ["Gemfile", "Rakefile", "Podfile", "Fastfile", "Appfile", "Brewfile"], comments: .hash),
        Language(name: "JavaScript", kind: .programming, color: "#F1E05A", extensions: ["js", "mjs", "cjs", "jsx"], fileNames: [], comments: .cStyle),
        Language(name: "TypeScript", kind: .programming, color: "#3178C6", extensions: ["ts", "mts", "cts", "tsx"], fileNames: [], comments: .cStyle),
        Language(name: "Go", kind: .programming, color: "#00ADD8", extensions: ["go"], fileNames: [], comments: .cStyle),
        Language(name: "Rust", kind: .programming, color: "#DEA584", extensions: ["rs"], fileNames: [], comments: .cStyle),
        Language(name: "Kotlin", kind: .programming, color: "#A97BFF", extensions: ["kt", "kts"], fileNames: [], comments: .cStyle),
        Language(name: "Java", kind: .programming, color: "#B07219", extensions: ["java"], fileNames: [], comments: .cStyle),
        Language(name: "Dart", kind: .programming, color: "#00B4AB", extensions: ["dart"], fileNames: [], comments: .cStyle),
        Language(name: "PHP", kind: .programming, color: "#4F5D95", extensions: ["php"], fileNames: [], comments: CommentSyntax(lineMarkers: ["//", "#"], block: .init(start: "/*", end: "*/"))),
        Language(name: "Perl", kind: .programming, color: "#0298C3", extensions: ["pl", "pm"], fileNames: [], comments: .hash),
        Language(name: "Lua", kind: .programming, color: "#000080", extensions: ["lua"], fileNames: [], comments: .lua),
        Language(name: "SQL", kind: .data, color: "#E38C00", extensions: ["sql"], fileNames: [], comments: .sql),
        Language(name: "PowerShell", kind: .programming, color: "#012456", extensions: ["ps1", "psm1"], fileNames: [], comments: CommentSyntax(lineMarkers: ["#"], block: .init(start: "<#", end: "#>"))),
        Language(name: "HTML", kind: .markup, color: "#E34C26", extensions: ["html", "htm"], fileNames: [], comments: .html),
        Language(name: "CSS", kind: .markup, color: "#663399", extensions: ["css"], fileNames: [], comments: .css),
        Language(name: "SCSS", kind: .markup, color: "#C6538C", extensions: ["scss", "sass"], fileNames: [], comments: .cStyle),
        Language(name: "YAML", kind: .data, color: "#CB171E", extensions: ["yml", "yaml"], fileNames: [], comments: .hash),
        Language(name: "JSON", kind: .data, color: "#292929", extensions: ["json"], fileNames: [], comments: .none),
        Language(name: "TOML", kind: .data, color: "#9C4221", extensions: ["toml"], fileNames: [], comments: .hash),
        Language(name: "XML", kind: .data, color: "#0060AC", extensions: ["xml", "plist", "xib", "storyboard"], fileNames: [], comments: .html),
        Language(name: "Markdown", kind: .prose, color: "#083FA1", extensions: ["md", "markdown"], fileNames: [], comments: .none),
    ]

    private static let byFileName: [String: Language] = Dictionary(
        all.flatMap { language in language.fileNames.map { ($0, language) } },
        uniquingKeysWith: { first, _ in first }
    )

    private static let byExtension: [String: Language] = Dictionary(
        all.flatMap { language in language.extensions.map { ($0, language) } },
        uniquingKeysWith: { first, _ in first }
    )

    /// Detects the language from a file name (not a path), e.g. `main.swift` or `Dockerfile.dev`.
    public static func detect(fileName: String) -> Language? {
        if let language = byFileName[fileName] {
            return language
        }
        // `Dockerfile.dev`, `Dockerfile.prod`, ...
        if fileName.hasPrefix("Dockerfile.") || fileName.hasPrefix("Containerfile.") {
            return byFileName["Dockerfile"]
        }
        guard let dot = fileName.lastIndex(of: "."), dot != fileName.startIndex else {
            return nil
        }
        let ext = fileName[fileName.index(after: dot)...].lowercased()
        return byExtension[ext]
    }
}
