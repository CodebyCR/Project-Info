import Foundation
import Project_Info

/// Renders a report as a stack of rounded cards: languages, lines, repository, growth, files, hotspots and TODOs.
struct TextRenderer {
    let report: ProjectReport
    let shares: [LanguageShare]
    let metric: ShareMetric
    let style: Style
    /// Total width of a card including its border.
    let width: Int
    let listAllTodos: Bool
    let duration: Duration

    private var innerWidth: Int { width - 4 }

    func render() -> String {
        var out = header()

        guard !report.languages.isEmpty else {
            out += card("Languages", [style.dim("No recognized source files found.")])
            return out.joined(separator: "\n")
        }

        out += card("Languages", languagesBody())
        out += card("Lines of code", linesBody(), subtitle: "\(number(report.totalLines.total)) lines total")
        if let git = report.git {
            out += card("Repository", repositoryBody(git))
        }
        if let history = report.history, history.points.count > 1 {
            out += card("Growth", growthBody(history), subtitle: "total lines over time")
        }
        if !report.largestFiles.isEmpty {
            out += card("Largest files", largestFilesBody(), subtitle: "by lines of code")
        }
        if let hotspots = report.hotspots, !hotspots.isEmpty {
            out += card("Hotspots", hotspotsBody(hotspots), subtitle: "large files that change often")
        }
        out += card("TODO · FIXME · HACK", todosBody())
        out.append(footer())
        return out.joined(separator: "\n")
    }

    // MARK: - Layout

    private func card(_ title: String, _ body: [String], subtitle: String? = nil) -> [String] {
        let border = { (text: String) in style.fg(Palette.border, text) }
        var heading = " " + style.bold(style.fg(Palette.accent, title)) + " "
        if let subtitle {
            heading += style.dim(subtitle) + " "
        }
        let top = border("╭─") + heading + border(String(repeating: "─", count: max(width - 3 - heading.visibleWidth, 0)) + "╮")
        let bottom = border("╰" + String(repeating: "─", count: width - 2) + "╯")
        let lines = body.map { border("│") + " " + $0.padded(to: innerWidth) + " " + border("│") }
        return [top] + lines + [bottom]
    }

    private func header() -> [String] {
        let name = URL(filePath: report.root).lastPathComponent
        var title = style.badge(name, background: Palette.accent)
        if let branch = report.git?.branch {
            title += "  " + style.fg(Palette.accentEnd, "⎇ " + branch)
        }
        var path = report.root
        let home = FileManager.default.homeDirectoryForCurrentUser.path(percentEncoded: false)
        if path.hasPrefix(home) {
            path = "~/" + path.dropFirst(home.count)
        }
        return ["", " " + title, " " + style.dim(path.truncatedHead(to: width - 2)), ""]
    }

    private func footer() -> String {
        var parts = ["\(number(report.totalFiles)) files", "\(report.usedGit ? "git tracked" : "directory scan")"]
        var skipped: [String] = []
        if report.unrecognizedFiles > 0 { skipped.append("\(number(report.unrecognizedFiles)) unrecognized") }
        if report.binaryFiles > 0 { skipped.append("\(number(report.binaryFiles)) binary") }
        if !skipped.isEmpty { parts.append("skipped " + skipped.joined(separator: ", ")) }
        let seconds = Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
        parts.append(String(format: "%.2fs", seconds))
        return " " + style.dim(parts.joined(separator: " · ")) + "\n"
    }

    // MARK: - Languages

    private func languagesBody() -> [String] {
        guard !shares.isEmpty else {
            return [style.dim("Only data and prose files found. Use --include-data to include them.")]
        }
        var lines: [String] = []
        if style.enabled {
            lines.append(bar())
            lines.append("")
        }

        // Legend, wrapped to the card width.
        var row = ""
        for share in shares {
            let item = style.fg(share.color, "●") + " " + style.bold(share.language) + " " + style.dim(percent(share.share))
            if !row.isEmpty, row.visibleWidth + 3 + item.visibleWidth > innerWidth {
                lines.append(row)
                row = ""
            }
            row += (row.isEmpty ? "" : "   ") + item
        }
        lines.append(row)
        lines.append(style.dim(metric == .bytes ? "Based on file size, like GitHub." : "Based on lines of code."))
        return lines
    }

    private func bar() -> String {
        let width = innerWidth
        // Largest remainder rounding, so the segments add up to exactly `width`.
        let exact = shares.map { $0.share * Double(width) }
        var widths = exact.map { Int($0) }
        let order = exact.indices.sorted { exact[$0] - Double(widths[$0]) > exact[$1] - Double(widths[$1]) }
        for index in order.prefix(width - widths.reduce(0, +)) {
            widths[index] += 1
        }
        return zip(shares, widths)
            .map { style.fg($0.color, String(repeating: "━", count: $1)) }
            .joined()
    }

    // MARK: - Lines of code

    private func linesBody() -> [String] {
        let shareByLanguage = Dictionary(uniqueKeysWithValues: shares.map { ($0.language, $0.share) })
        let header = ["Language", "Files", "Code", "Comments", "Blank", "Total", "Share"]
        let rows: [[String]] = report.languages.map { stats in
            [
                stats.language,
                number(stats.files),
                number(stats.lines.code),
                number(stats.lines.comment),
                number(stats.lines.blank),
                number(stats.lines.total),
                shareByLanguage[stats.language].map(percent) ?? "–",
            ]
        }
        let totals = report.totalLines
        let footer = ["Total", number(report.totalFiles), number(totals.code), number(totals.comment), number(totals.blank), number(totals.total), ""]

        // The language column gets a "● " prefix.
        var widths = header.indices.map { column in ([header, footer] + rows).map { $0[column].count }.max() ?? 0 }
        widths[0] += 2
        let gap = max(2, min(4, (innerWidth - widths.reduce(0, +)) / (widths.count - 1)))

        func line(_ cells: [String]) -> String {
            cells.enumerated()
                .map { column, cell in cell.padded(to: widths[column], alignRight: column > 0) }
                .joined(separator: String(repeating: " ", count: gap))
        }

        var lines = [style.dim(line(header))]
        for (stats, row) in zip(report.languages, rows) {
            var cells = row
            cells[0] = style.fg(stats.color, "●") + " " + row[0]
            cells[2] = style.bold(row[2])
            if row[6] == "–" { cells[6] = style.dim(row[6]) }
            lines.append(line(cells))
        }
        let tableWidth = widths.reduce(0, +) + gap * (widths.count - 1)
        lines.append(style.fg(Palette.border, String(repeating: "─", count: tableWidth)))
        lines.append(style.bold(line(["  " + footer[0]] + footer.dropFirst())))

        let commentRatio = totals.code + totals.comment > 0 ? Double(totals.comment) / Double(totals.code + totals.comment) : 0
        lines.append("")
        lines.append(style.dim("Comment ratio \(percent(commentRatio)) · \(bytes(report.totalBytes)) of source"))
        return lines
    }

    // MARK: - Repository

    private func repositoryBody(_ git: GitInfo) -> [String] {
        let keyWidth = 11
        let valueWidth = innerWidth - keyWidth
        func row(_ key: String, _ value: String) -> String {
            style.dim(key.padded(to: keyWidth)) + value
        }

        var lines: [String] = []
        if let branch = git.branch {
            let state = git.uncommittedChanges == 0
                ? style.fg(Palette.green, "✓ clean")
                : style.fg(Palette.yellow, "● \(number(git.uncommittedChanges)) uncommitted")
            lines.append(row("Branch", style.bold(branch.truncated(to: valueWidth - 20)) + "  " + state))
        }
        if let remote = git.remote {
            lines.append(row("Remote", remote.truncated(to: valueWidth)))
        }

        var commits = style.bold(number(git.commitCount))
        if let tag = git.latestTag {
            commits += style.dim("  ·  latest tag ") + tag.truncated(to: 30)
        }
        lines.append(row("Commits", commits))

        if let last = git.lastCommit {
            let hash = style.fg(Palette.yellow, last.hash)
            lines.append(row("Latest", hash + " " + last.subject.truncated(to: valueWidth - last.hash.count - 1)))
            let meta = "\(last.author) · \(relative(last.date))"
            lines.append(row("", style.dim(meta.truncated(to: valueWidth))))
        }
        if let first = git.firstCommitDate {
            lines.append(row("Started", first.formatted(.dateTime.year().month(.abbreviated).day().locale(Self.locale)) + style.dim("  ·  " + relative(first))))
        }
        if !git.contributors.isEmpty {
            let top = git.contributors.prefix(3).map { "\($0.name) \(style.dim(number($0.commits)))" }
            var value = style.bold(number(git.contributors.count)) + style.dim("  ·  ") + top.joined(separator: style.dim(", "))
            if value.visibleWidth > valueWidth {
                value = style.bold(number(git.contributors.count)) + style.dim("  ·  ") + (git.contributors.first?.name ?? "").truncated(to: valueWidth - 12)
            }
            lines.append(row("Authors", value))
        }
        return lines
    }

    // MARK: - Growth

    private func growthBody(_ history: LineHistory) -> [String] {
        let height = 7
        let current = history.points.last?.lines ?? 0
        let labels = [compact(current), compact(current / 2), "0"]
        let labelWidth = labels.map(\.count).max() ?? 1
        let columns = innerWidth - labelWidth - 2
        let samples = history.resampled(count: columns)
        let maxValue = max(samples.map(\.lines).max() ?? 0, 1)

        // Height of every column in eighths of a cell.
        let levels = samples.map { sample -> Int in
            let level = Int((Double(sample.lines) / Double(maxValue) * Double(height * 8)).rounded())
            return sample.lines > 0 ? max(level, 1) : 0
        }
        let blocks = Array(" ▁▂▃▄▅▆▇█")

        var lines: [String] = []
        for row in 0..<height {
            let floor = (height - 1 - row) * 8
            let color = Style.mix(Palette.accentEnd, Palette.accent, Double(row) / Double(height - 1))
            let cells = String(levels.map { blocks[min(max($0 - floor, 0), 8)] })
            let label: String = switch row {
            case 0: labels[0]
            case height / 2: labels[1]
            case height - 1: labels[2]
            default: ""
            }
            let axis = row == 0 || row == height / 2 || row == height - 1 ? "┤" : "│"
            lines.append(style.dim(label.padded(to: labelWidth, alignRight: true) + " " + axis) + style.fg(color, cells))
        }

        let dateStyle = Date.FormatStyle.dateTime.year().month(.abbreviated).locale(Self.locale)
        let start = history.points.first.map { $0.date.formatted(dateStyle) } ?? ""
        let end = history.points.last.map { $0.date.formatted(dateStyle) } ?? ""
        let axis = String(repeating: " ", count: labelWidth + 2) + start.padded(to: columns - end.count) + end
        lines.append(style.dim(axis))

        let monthAgo = Date.now.addingTimeInterval(-30 * 24 * 3600)
        let change = history.change(since: monthAgo)
        let changeText = change == 0
            ? style.dim("no change")
            : style.fg(change > 0 ? Palette.green : Palette.red, (change > 0 ? "▲ +" : "▼ ") + number(change))
        lines.append("")
        lines.append(style.bold(number(current)) + style.dim(" lines now  ·  ") + changeText + style.dim(" in the last 30 days"))
        return lines
    }

    // MARK: - Largest files

    private func largestFilesBody() -> [String] {
        let files = report.largestFiles
        let languageWidth = files.map(\.language.count).max() ?? 0
        let countWidth = files.map { number($0.lines.code).count }.max() ?? 0
        // rank(3) + gap(1) + path + gap(2) + language + gap(2) + count + gap(1) + spark(6)
        let pathWidth = innerWidth - 3 - 1 - 2 - (languageWidth + 2) - 2 - countWidth - 1 - 6
        let maxLines = max(files.first?.lines.code ?? 1, 1)

        return files.enumerated().map { index, file in
            let rank = style.dim("\(index + 1).".padded(to: 3))
            let path = file.path.truncatedHead(to: pathWidth)
            // A tiny inline bar relative to the largest file.
            let barLength = max(1, Int(Double(file.lines.code) / Double(maxLines) * 6))
            let spark = style.fg(file.color, String(repeating: "▪", count: barLength)).padded(to: 6)
            return rank + " " + style.dim(directory(of: path)) + fileName(of: path).padded(to: pathWidth - directory(of: path).count)
                + "  " + (style.fg(file.color, "●") + " " + file.language).padded(to: languageWidth + 2)
                + "  " + number(file.lines.code).padded(to: countWidth, alignRight: true) + " " + spark
        }
    }

    // MARK: - Hotspots

    private func hotspotsBody(_ hotspots: [Hotspot]) -> [String] {
        let changes = ["Changes"] + hotspots.map { number($0.commits) }
        let code = ["Code"] + hotspots.map { number($0.codeLines) }
        let changesWidth = changes.map(\.count).max() ?? 0
        let codeWidth = code.map(\.count).max() ?? 0
        // rank(3) + gap(1) + path + gap(2) + changes + gap(2) + code + gap(1) + spark(6)
        let pathWidth = innerWidth - 3 - 1 - 2 - changesWidth - 2 - codeWidth - 1 - 6
        let maxScore = max(hotspots.first?.score ?? 1, 1)

        func line(rank: String, path: String, row: Int, spark: String) -> String {
            rank.padded(to: 3) + " " + path.padded(to: pathWidth)
                + "  " + changes[row].padded(to: changesWidth, alignRight: true)
                + "  " + code[row].padded(to: codeWidth, alignRight: true) + " " + spark.padded(to: 6)
        }

        let header = style.dim(line(rank: "", path: "File", row: 0, spark: ""))
        return [header] + hotspots.enumerated().map { index, hotspot in
            let path = hotspot.path.truncatedHead(to: pathWidth)
            // A tiny inline bar relative to the highest score.
            let barLength = max(1, Int(Double(hotspot.score) / Double(maxScore) * 6))
            return line(
                rank: style.dim("\(index + 1)."),
                path: style.dim(directory(of: path)) + fileName(of: path),
                row: index + 1,
                spark: style.fg(hotspot.color, String(repeating: "▪", count: barLength))
            )
        }
    }

    private func directory(of path: String) -> String {
        guard let slash = path.lastIndex(of: "/") else { return "" }
        return String(path[...slash])
    }

    private func fileName(of path: String) -> String {
        guard let slash = path.lastIndex(of: "/") else { return path }
        return String(path[path.index(after: slash)...])
    }

    // MARK: - TODOs

    private func todosBody() -> [String] {
        let todos = report.todos
        guard !todos.isEmpty else {
            return [style.fg(Palette.green, "✓ ") + "No TODO, FIXME or HACK comments."]
        }

        let counts = TodoItem.Tag.allCases.compactMap { tag -> String? in
            let count = todos.count { $0.tag == tag }
            return count > 0 ? style.fg(color(of: tag), "■") + " " + style.bold(number(count)) + " " + tag.rawValue : nil
        }
        var lines = [counts.joined(separator: "   "), ""]

        let shown = listAllTodos ? todos[...] : todos.prefix(5)
        let locations = shown.map { "\($0.path):\($0.line)" }
        let locationWidth = min(locations.map(\.count).max() ?? 0, innerWidth / 2)
        for (todo, location) in zip(shown, locations) {
            let tag = style.fg(color(of: todo.tag), todo.tag.rawValue.padded(to: 5))
            let textWidth = innerWidth - locationWidth - 2 - 5 - 2
            let text = todo.text.isEmpty ? style.dim("—") : todo.text.truncated(to: textWidth)
            lines.append(style.dim(location.truncatedHead(to: locationWidth).padded(to: locationWidth)) + "  " + tag + "  " + text)
        }
        if shown.count < todos.count {
            lines.append(style.dim("… \(number(todos.count - shown.count)) more, use --todos to list all"))
        }
        return lines
    }

    private func color(of tag: TodoItem.Tag) -> String {
        switch tag {
        case .todo: Palette.cyan
        case .fixme: Palette.red
        case .hack: Palette.yellow
        }
    }

    // MARK: - Formatting

    private static let locale = Locale(identifier: "en_US")

    private func number(_ value: Int) -> String {
        value.formatted(.number.locale(Self.locale))
    }

    private func percent(_ share: Double) -> String {
        String(format: "%.1f%%", share * 100)
    }

    private func bytes(_ count: Int) -> String {
        Int64(count).formatted(.byteCount(style: .file).locale(Self.locale))
    }

    /// 1234 → 1.2k, 2_500_000 → 2.5M
    private func compact(_ value: Int) -> String {
        switch value {
        case ..<1_000: "\(value)"
        case ..<1_000_000: String(format: "%.1fk", Double(value) / 1_000)
        default: String(format: "%.1fM", Double(value) / 1_000_000)
        }
    }

    private func relative(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Self.locale
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: .now)
    }
}
