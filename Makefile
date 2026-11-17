PREFIX ?= $(HOME)/.local
BINDIR := $(PREFIX)/bin
BINARY := project-info

.PHONY: build install uninstall test clean completions

## Optimized release build
build:
	swift build -c release --product $(BINARY)

## Build and install into $(BINDIR) (override with PREFIX=/opt/homebrew)
install: build
	install -d "$(BINDIR)"
	install -m 755 "$$(swift build -c release --show-bin-path)/$(BINARY)" "$(BINDIR)/$(BINARY)"
	@echo "Installed $(BINARY) to $(BINDIR)/$(BINARY)"

uninstall:
	rm -f "$(BINDIR)/$(BINARY)"

test:
	swift test

## zsh completion into ~/.zfunc (add `fpath+=~/.zfunc; autoload -U compinit; compinit` to ~/.zshrc)
completions: install
	install -d "$(HOME)/.zfunc"
	"$(BINDIR)/$(BINARY)" --generate-completion-script zsh > "$(HOME)/.zfunc/_$(BINARY)"
	@echo "Wrote $(HOME)/.zfunc/_$(BINARY)"

clean:
	swift package clean
