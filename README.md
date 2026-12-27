# project-info

A small, fast command line tool that tells you what a folder or git repository is made of:

- **Languages:** GitHub-style percentage bar (e.g. 90% Swift, 8% Shell, 2% Dockerfile)
- **Lines of code:** in total and per language, split into code, comments and blank lines
- **Repository:** branch, uncommitted changes, remote, commits, latest tag, last commit, start date, contributors
- **Growth:** chart of total lines over the whole git history
- **Largest files:** ranked by lines of code
- **Hotspots:** large files that change often, a hint at architecture problems
- **TODO / FIXME / HACK:** counts and locations

```
 Project-Info   ⎇ main
 ~/Code/Project-Info

╭─ Languages ──────────────────────────────────────────────────────────╮
│ ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━ │
│ ● Swift 93.6%   ● Shell 5.4%   ● CMake 1.0%                          │
╰──────────────────────────────────────────────────────────────────────╯
╭─ Lines of code 42,490 lines total ───────────────────────────────────╮
│ Language      Files      Code    Comments    Blank     Total   Share │
│ ● Swift         165    22,589       6,155    4,185    32,929   93.6% │
│ ...                                                                  │
╰──────────────────────────────────────────────────────────────────────╯
```

## Install

Requires macOS 13+ and Swift 6.4 (Xcode 27).

```bash
make install          # release build → ~/.local/bin/project-info
```

`~/.local/bin` must be in your `PATH`. To install somewhere else:

```bash
make install PREFIX=/opt/homebrew      # → /opt/homebrew/bin/project-info
```

After changing the code, run `make install` again to update the global binary.

| Command            | What it does                                              |
| ------------------ | --------------------------------------------------------- |
| `make build`       | Release build only                                        |
| `make install`     | Release build and copy into `$PREFIX/bin`                 |
| `make uninstall`   | Remove the installed binary                               |
| `make test`        | Run the tests                                             |
| `make completions` | Install zsh tab completion into `~/.zfunc`                |
| `make clean`       | Remove build artifacts                                    |

For zsh completion, add this to `~/.zshrc` once:

```bash
fpath+=~/.zfunc
autoload -U compinit && compinit
```

## Usage

```bash
project-info                       # current folder
project-info ~/Code/MyApp          # any folder or repository
```

| Option                 | Description                                                                        |
| ---------------------- | ---------------------------------------------------------------------------------- |
| `--by bytes\|lines`    | Base the percentages on file size (default, like GitHub) or on lines of code       |
| `--include-data`       | Also count JSON, YAML, XML, SQL and Markdown in the percentages                    |
| `--exclude <name>`     | Skip a directory or file name, can be repeated (`--exclude Generated --exclude Mocks`) |
| `--top <n>`            | Number of largest files and hotspots to show (default 5, `0` hides both)           |
| `--todos`              | List all TODO/FIXME/HACK comments instead of the first five                        |
| `--no-history`         | Skip the growth chart and the hotspots (faster on huge repositories)               |
| `--no-git`             | Don't use git: scan the folder directly, no repository info or history             |
| `--json`               | Machine-readable output                                                            |
| `--color / --no-color` | Force colors on or off (default: on in an interactive terminal, honors `NO_COLOR`) |
| `--version`, `--help`  |                                                                                    |

### Examples

```bash
# Percentages by lines of code instead of file size
project-info --by lines

# All open TODOs in a project
project-info ~/Code/MyApp --todos

# Keep colors when paging
project-info --color | less -R

# Total lines of code as a number, e.g. for scripts
project-info --json | jq '.totalLines.code'

# Language shares as "Swift 93.6%"
project-info --json | jq -r '.shares[] | "\(.language) \(.share * 100 | floor)%"'

# Hotspots: changes, lines of code and path of the 20 highest ranked files
project-info --top 20 --json | jq -r '.report.hotspots[]? | "\(.commits)\t\(.codeLines)\t\(.path)"'

# Last commit
project-info --json | jq -r '.report.git.lastCommit | "\(.hash) \(.subject) (\(.author))"'
```

## How it counts

- **Which files:** In a git repository only files from `git ls-files` are counted (tracked plus untracked, but not ignored), so `.gitignore` is respected. Outside git, the folder is walked and hidden files are skipped. In both cases `.build`, `node_modules`, `Pods`, `Carthage`, `DerivedData`, `build`, `dist`, `vendor` and virtualenvs are excluded.
- **Languages:** Detected by file extension and well-known file names (`Dockerfile`, `Makefile`, `Podfile`, `Gemfile`, ...). Colors and categories follow GitHub Linguist. As on GitHub, only programming and markup languages count towards the percentages unless `--include-data` is set. Data and prose still show up in the table and in the totals.
- **Code, comments, blank:** A line counts as a comment only if it *starts* with a comment marker. `let x = 1 // note` is code. Comment markers inside string literals aren't detected.
- **Skipped files:** Binary files (NUL byte in the first 8 KB) and files of unknown type (`LICENSE`, `.txt`, ...) are not counted. The footer shows how many were skipped.
- **Growth:** Computed from `git log --numstat` along the first-parent chain (added minus deleted lines per commit), so no old revisions need to be checked out. It covers recognized source files and is therefore close to, but not always identical with, today's total (e.g. untracked files aren't in the history).
- **Largest files:** Only programming and markup files are ranked, so JSON snapshots or changelogs don't crowd out real code.
- **Hotspots:** Ranked by commits × lines of code, so a file ranks high if it is large *and* changes often. Every commit that touched the file counts, also on merged branches and under former names (as far as git detects the rename); merge commits don't. Only programming and markup files that still exist and changed at least once after they were added are ranked. In a shallow clone only the fetched commits count.
- **TODOs:** Upper case `TODO`, `FIXME` and `HACK` as whole words inside comments of programming and markup files. Markers in single-line string literals are ignored, but text inside multi-line strings that looks like a comment (e.g. test fixtures) can still match.
- **Remote:** Shown without credentials (`https://user:token@host/...` becomes `host/...`).
- **Speed:** Files are read and analyzed in parallel on all cores. Git info and history are computed at the same time as the file scan.

## Project layout

```
Sources/
  Project_Info/            Library: everything that analyzes
    Language.swift           Language table, detection, comment syntax
    LineCounter.swift        Code / comment / blank classification
    TodoScanner.swift        TODO / FIXME / HACK detection
    Git.swift                Repository info and line history
    Hotspots.swift           Changes per file and hotspot ranking
    ProjectScanner.swift     File listing and parallel analysis
    ProjectReport.swift      Result model and percentage calculation
  ProjectInfoCLI/          Executable `project-info`
    ProjectInfoCommand.swift Arguments and JSON output
    TextRenderer.swift       Terminal UI (cards, bar, chart, tables)
    Terminal.swift           ANSI styling, terminal width, text helpers
Tests/Project_InfoTests/   Swift Testing tests
```

## Use as a library

The analysis is available as a library for macOS 13+. Add the package to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/CodebyCR/Project-Info.git", from: "1.0.0"),
],
targets: [
    .target(
        name: "MyApp",
        dependencies: [
            .product(name: "Project-Info", package: "Project-Info"),
        ]
    ),
]
```

The product is called `Project-Info`, the module `Project_Info`:

```swift
import Project_Info

let report = try await ProjectScanner(root: URL(filePath: "~/Code/MyApp")).scan()
print(report.shares(by: .bytes).map { "\($0.language) \($0.share)" })
```

## Development

```bash
swift build
swift run project-info .
swift test
```
