import Foundation

/// ANSI styling that turns into plain text when color is disabled.
struct Style {
    let enabled: Bool

    func bold(_ text: String) -> String { sgr("1", text) }
    func dim(_ text: String) -> String { sgr("2", text) }
    func italic(_ text: String) -> String { sgr("3", text) }

    func fg(_ hex: String, _ text: String) -> String {
        guard let (r, g, b) = Self.rgb(hex) else { return text }
        return sgr("38;2;\(r);\(g);\(b)", text)
    }

    /// A pill with colored background, e.g. for the project name.
    func badge(_ text: String, background: String, foreground: String = "#11111B") -> String {
        guard enabled, let (br, bg, bb) = Self.rgb(background), let (fr, fg, fb) = Self.rgb(foreground) else {
            return "[\(text)]"
        }
        return "\u{1B}[1;48;2;\(br);\(bg);\(bb);38;2;\(fr);\(fg);\(fb)m \(text) \u{1B}[0m"
    }

    private func sgr(_ code: String, _ text: String) -> String {
        enabled ? "\u{1B}[\(code)m\(text)\u{1B}[0m" : text
    }

    static func rgb(_ hex: String) -> (Int, Int, Int)? {
        guard let value = Int(hex.trimmingPrefix("#"), radix: 16) else { return nil }
        return ((value >> 16) & 0xFF, (value >> 8) & 0xFF, value & 0xFF)
    }

    /// Linear blend between two hex colors, `t` in 0...1.
    static func mix(_ from: String, _ to: String, _ t: Double) -> String {
        guard let a = rgb(from), let b = rgb(to) else { return from }
        func channel(_ x: Int, _ y: Int) -> Int { Int((Double(x) + (Double(y) - Double(x)) * t).rounded()) }
        return String(format: "#%02X%02X%02X", channel(a.0, b.0), channel(a.1, b.1), channel(a.2, b.2))
    }
}

enum Palette {
    static let accent = "#89B4FA"
    static let accentEnd = "#CBA6F7"
    static let border = "#585B70"
    static let muted = "#9399B2"
    static let green = "#A6E3A1"
    static let yellow = "#F9E2AF"
    static let red = "#F38BA8"
    static let cyan = "#89DCEB"
}

enum Terminal {
    static var isInteractive: Bool { isatty(STDOUT_FILENO) != 0 }

    static var columns: Int {
        var size = winsize()
        if ioctl(STDOUT_FILENO, TIOCGWINSZ, &size) == 0, size.ws_col > 0 {
            return Int(size.ws_col)
        }
        return ProcessInfo.processInfo.environment["COLUMNS"].flatMap(Int.init) ?? 100
    }
}

// MARK: - Text measuring

extension String {
    /// Width on screen, ignoring ANSI escape sequences.
    var visibleWidth: Int {
        var width = 0
        var inEscape = false
        for scalar in unicodeScalars {
            if inEscape {
                if scalar == "m" { inEscape = false }
            } else if scalar == "\u{1B}" {
                inEscape = true
            } else {
                width += 1
            }
        }
        return width
    }

    /// Cuts plain text to `width` columns, ending with `…`.
    func truncated(to width: Int) -> String {
        guard count > width else { return self }
        guard width > 1 else { return String(prefix(max(width, 0))) }
        return prefix(width - 1) + "…"
    }

    /// Cuts plain text from the front, keeping the end (useful for paths).
    func truncatedHead(to width: Int) -> String {
        guard count > width else { return self }
        guard width > 1 else { return String(suffix(max(width, 0))) }
        return "…" + suffix(width - 1)
    }

    func padded(to width: Int, alignRight: Bool = false) -> String {
        let padding = String(repeating: " ", count: max(width - visibleWidth, 0))
        return alignRight ? padding + self : self + padding
    }
}
