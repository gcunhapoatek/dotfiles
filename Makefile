# Makefile — day-to-day interface for this dotfiles repo.
# Run `make help` to see available targets.

DOTFILES_DIR := $(CURDIR)
# Every top-level directory is a stow package except these. `*/` never matches
# dot-directories (.git, .github, .claude, .playwright, .playwright-cli), so they need no entry.
EXCLUDE      := scripts
PACKAGES     := $(filter-out $(EXCLUDE),$(patsubst %/,%,$(wildcard */)))

# .stowrc passes --no-folding and an --ignore regex for nested .claude directories
# (runtime state). The regex needs a prefix before ".claude", so it does not
# match claude/.claude, which is that package's real payload.
STOW         := stow --target=$(HOME) --dir=$(DOTFILES_DIR)
CHECK_LINKS  := $(DOTFILES_DIR)/scripts/dangling-links.sh check
PRUNE_LINKS  := $(DOTFILES_DIR)/scripts/dangling-links.sh prune

# --- Output styling -------------------------------------------------------
# Colors are disabled automatically when stderr is not a TTY or NO_COLOR is set.
# Stderr, not stdout: $(shell) captures stdout in a pipe, so `test -t 1` is
# always false there.
ifeq ($(strip $(NO_COLOR)),)
  ifeq ($(shell test -t 2 && echo tty),tty)
    C_RESET  := \033[0m
    C_BOLD   := \033[1m
    C_DIM    := \033[2m
    C_BLUE   := \033[36m
    C_GREEN  := \033[32m
    C_YELLOW := \033[33m
    C_RED    := \033[31m
  endif
endif

OK    := $(C_GREEN)✓$(C_RESET)
FAIL  := $(C_RED)✗$(C_RESET)
ARROW := $(C_BLUE)▸$(C_RESET)

# $(call banner,Title) — print a bold section header.
define banner
	@printf "\n$(C_BOLD)$(C_BLUE)══ %s ══$(C_RESET)\n" "$(1)"
endef

# $(call count,N) — print a dim package count.
define count
	@printf "$(C_DIM)%s package(s)$(C_RESET)\n\n" "$(1)"
endef

# $(call require_pkg) — abort unless PKG names a discovered stow package.
define require_pkg
	@$(if $(filter $(PKG),$(PACKAGES)),,$(error PKG must be one of: $(PACKAGES)))
endef

.DEFAULT_GOAL := help
# Every target is listed here, including each check-* piece of `check`.
.PHONY: help install brew restow stow unstow check check-stow check-brew check-parity check-claude check-skills check-syntax check-ghostty check-icon-map status clean skills skills-update sketchybar-icon-map
# `check` prints sections in order; parallel jobs would interleave them.
.NOTPARALLEL:

help: ## Show this help
	@printf "$(C_BOLD)Usage:$(C_RESET) make $(C_BLUE)<target>$(C_RESET)\n\n$(C_BOLD)Targets:$(C_RESET)\n"
	@awk 'BEGIN {FS = ":.*## "} \
		/^[a-zA-Z0-9_.-]+:.*## / { printf "  $(C_BLUE)%-20s$(C_RESET) %s\n", $$1, $$2 }' $(MAKEFILE_LIST)
	@printf "\n$(C_DIM)Discovered packages: $(words $(PACKAGES))$(C_RESET)\n"

install: ## Full bootstrap: brew bundle + stow everything
	@# One failed cask must not leave a new machine without its configs.
	@brew_failed=0; \
	$(MAKE) --no-print-directory brew || brew_failed=1; \
	$(MAKE) --no-print-directory restow || exit 1; \
	exit $$brew_failed
	$(call banner,Bootstrap complete)
	@printf "  $(OK) Homebrew deps installed\n  $(OK) $(words $(PACKAGES)) package(s) stowed\n"

brew: ## Install/update Homebrew deps from Brewfile
	$(call banner,Homebrew bundle)
	@brew bundle --file=$(DOTFILES_DIR)/Brewfile \
		&& printf "  $(OK) Brewfile satisfied\n" \
		|| { printf "  $(FAIL) brew bundle failed\n"; exit 1; }

restow: ## Re-symlink every package (idempotent)
	$(call banner,Restow)
	$(call count,$(words $(PACKAGES)))
	@$(PRUNE_LINKS)
	@fail=0; for pkg in $(PACKAGES); do \
		if err=$$($(STOW) --restow "$$pkg" 2>&1); then \
			printf "  $(OK) %s\n" "$$pkg"; \
		else \
			printf "  $(FAIL) %s\n" "$$pkg"; \
			printf "$(C_DIM)%s$(C_RESET)\n" "$$err" | sed 's/^/      /'; \
			fail=1; \
		fi; \
	done; \
	if [ $$fail -eq 0 ]; then \
		printf "\n  $(C_GREEN)All packages stowed.$(C_RESET)\n"; \
	else \
		printf "\n  $(C_RED)Some packages failed — see above.$(C_RESET)\n"; exit 1; \
	fi

stow: ## Stow a single package: make stow PKG=nvim
	$(call require_pkg)
	@$(STOW) "$(PKG)" \
		&& printf "  $(OK) stowed $(C_BOLD)%s$(C_RESET)\n" "$(PKG)" \
		|| { printf "  $(FAIL) failed to stow %s\n" "$(PKG)"; exit 1; }

unstow: ## Unstow a single package: make unstow PKG=nvim
	$(call require_pkg)
	@$(STOW) -D "$(PKG)" \
		&& printf "  $(OK) unstowed $(C_BOLD)%s$(C_RESET)\n" "$(PKG)" \
		|| { printf "  $(FAIL) failed to unstow %s\n" "$(PKG)"; exit 1; }

check: ## Run every check (stow, brew, parity, claude config, skills, syntax, ghostty, icon map); fails if any fails
	@$(MAKE) --no-print-directory -k check-stow check-brew check-parity check-claude check-skills check-syntax check-ghostty check-icon-map

check-stow: ## Stow dry-run for every package, and no dangling links
	$(call banner,Stow dry-run)
	$(call count,$(words $(PACKAGES)))
	@fail=0; for pkg in $(PACKAGES); do \
		if [ -z "$$(git ls-files "$$pkg")" ]; then \
			printf "  $(C_YELLOW)!$(C_RESET) %s $(C_DIM)(no tracked files: stray directory?)$(C_RESET)\n" "$$pkg"; \
		fi; \
		if err=$$($(STOW) -n --restow "$$pkg" 2>&1); then \
			printf "  $(OK) %s\n" "$$pkg"; \
		else \
			printf "  $(FAIL) %s $(C_DIM)(conflict)$(C_RESET)\n" "$$pkg"; \
			printf "$(C_DIM)%s$(C_RESET)\n" "$$err" | sed 's/^/      /'; \
			fail=1; \
		fi; \
	done; \
	$(CHECK_LINKS) || { printf "  $(FAIL) dangling links — run $(C_BOLD)make restow$(C_RESET)\n"; fail=1; }; \
	exit $$fail

check-brew: ## Verify every Brewfile dependency is installed
	$(call banner,Brewfile check)
	@brew bundle check --file=$(DOTFILES_DIR)/Brewfile --verbose --no-upgrade \
		&& printf "  $(OK) all dependencies present\n" \
		|| { printf "  $(FAIL) missing dependencies — run $(C_BOLD)make brew$(C_RESET)\n"; exit 1; }

check-parity: ## AeroSpace and SketchyBar workspace lists agree
	$(call banner,Workspace parity)
	@$(DOTFILES_DIR)/scripts/check-aerospace-workspaces.sh \
		&& printf "  $(OK) aerospace persistent-workspaces match sketchybar pills\n" \
		|| { printf "  $(FAIL) aerospace.toml and sketchybar workspaces.sh differ\n"; exit 1; }

check-claude: ## Validate Claude settings, hooks, skills and hook tests
	$(call banner,Claude config)
	@$(DOTFILES_DIR)/scripts/check-claude-config.sh \
		&& printf "  $(OK) claude settings, hooks, skills and hook tests valid\n" \
		|| { printf "  $(FAIL) claude config invalid — see above\n"; exit 1; }

check-skills: ## Every locked agent skill is installed
	$(call banner,Agent skills)
	@$(DOTFILES_DIR)/scripts/agent-skills.sh check \
		&& printf "  $(OK) every locked agent skill is installed\n" \
		|| { printf "  $(FAIL) locked agent skills missing — run $(C_BOLD)make skills$(C_RESET)\n"; exit 1; }

# Mirrors the shellcheck, syntax, stylua and JSON jobs in
# .github/workflows/lint.yml so a green local check implies green CI.
check-syntax: ## shellcheck, bash -n, zsh -n, stylua and jq over tracked files (as in CI)
	$(call banner,Syntax)
	@fail=0; \
	for f in $$(git ls-files '*.sh') sketchybar/.config/sketchybar/sketchybarrc; do \
		bash -n "$$f" || { printf "  $(FAIL) bash -n %s\n" "$$f"; fail=1; }; \
		shellcheck -S error "$$f" || { printf "  $(FAIL) shellcheck %s\n" "$$f"; fail=1; }; \
	done; \
	for f in $$(git ls-files zsh); do \
		zsh -n "$$f" || { printf "  $(FAIL) zsh -n %s\n" "$$f"; fail=1; }; \
	done; \
	for f in $$(git ls-files '*.json'); do \
		jq empty "$$f" >/dev/null 2>&1 || { printf "  $(FAIL) invalid JSON %s\n" "$$f"; fail=1; }; \
	done; \
	stylua --check nvim/.config/nvim || { printf "  $(FAIL) stylua\n"; fail=1; }; \
	ci_stylua=$$(sed -n '/stylua-action/,/args:/s/.*version: v\([0-9.]*\).*/\1/p' .github/workflows/lint.yml); \
	[ "$$(stylua --version | awk '{print $$2}')" = "$$ci_stylua" ] \
		|| printf "  $(C_YELLOW)!$(C_RESET) local stylua differs from CI pin v%s\n" "$$ci_stylua"; \
	if [ $$fail -eq 0 ]; then \
		printf "  $(OK) bash, zsh, JSON and Lua syntax clean\n"; \
	else \
		exit 1; \
	fi

# The binary is not on PATH. Local only: CI runs on Linux.
GHOSTTY := /Applications/Ghostty.app/Contents/MacOS/ghostty

check-ghostty: ## Validate the Ghostty config
	$(call banner,Ghostty config)
	@# Captured: ghostty truncates its output when that is a file, wiping earlier checks.
	@if out=$$($(GHOSTTY) +validate-config --config-file=$(DOTFILES_DIR)/ghostty/.config/ghostty/config 2>&1); then \
		printf "  $(OK) ghostty config valid\n"; \
	else \
		printf "%s\n  $(FAIL) ghostty config invalid\n" "$$out"; exit 1; \
	fi

# Local only: CI has no casks.
check-icon-map: ## The sketchybar icon map matches the installed font cask
	$(call banner,Icon map)
	@$(DOTFILES_DIR)/scripts/check-icon-map.sh \
		&& printf "  $(OK) icon map matches the installed font\n" \
		|| { printf "  $(FAIL) icon map is stale — run $(C_BOLD)make sketchybar-icon-map$(C_RESET)\n"; exit 1; }

# Per-machine overrides the tracked configs source when present (see README).
LOCAL_FILES := .gitconfig.local .zshrc.local .zprofile.local

# A plain dry-run (no --restow) prints nothing for a fully stowed package, so any
# LINK/MKDIR line means the package has drifted since the last stow.
status: ## Show per-package stow state and per-machine override files
	$(call banner,Status)
	@printf "  $(ARROW) Dotfiles dir : $(C_BOLD)$(DOTFILES_DIR)$(C_RESET)\n"
	@printf "  $(ARROW) Target       : $(C_BOLD)$(HOME)$(C_RESET)\n"
	@printf "  $(ARROW) Packages     : $(C_BOLD)$(words $(PACKAGES))$(C_RESET)\n"
	@printf "  $(ARROW) Local files  :"; \
	for f in $(LOCAL_FILES); do \
		if [ -e "$(HOME)/$$f" ]; then printf " $(OK) %s" "$$f"; \
		else printf " $(C_DIM)✗ %s$(C_RESET)" "$$f"; fi; \
	done; printf "\n\n"
	@$(CHECK_LINKS) || printf "  $(C_YELLOW)~$(C_RESET) dangling links $(C_DIM)(run make restow)$(C_RESET)\n"
	@for pkg in $(PACKAGES); do \
		if out=$$($(STOW) -n -v "$$pkg" 2>&1); then \
			if printf "%s\n" "$$out" | grep -qE '^(LINK|MKDIR):'; then \
				printf "  $(C_YELLOW)~$(C_RESET) %s $(C_DIM)(drift: run make restow)$(C_RESET)\n" "$$pkg"; \
			else \
				printf "  $(OK) %s\n" "$$pkg"; \
			fi; \
		else \
			printf "  $(FAIL) %s $(C_DIM)(conflict)$(C_RESET)\n" "$$pkg"; \
		fi; \
	done

clean: ## Unstow every package (removes all symlinks)
	$(call banner,Clean — removing all symlinks)
	$(call count,$(words $(PACKAGES)))
	@fail=0; for pkg in $(PACKAGES); do \
		if err=$$($(STOW) -D "$$pkg" 2>&1); then \
			printf "  $(OK) %s\n" "$$pkg"; \
		else \
			printf "  $(FAIL) %s\n" "$$pkg"; \
			printf "$(C_DIM)%s$(C_RESET)\n" "$$err" | sed 's/^/      /'; \
			fail=1; \
		fi; \
	done; \
	$(PRUNE_LINKS) || fail=1; \
	exit $$fail

skills: ## Install the third-party agent skills in the tracked skills lock (needs Node)
	$(call banner,Agent skills)
	@$(DOTFILES_DIR)/scripts/agent-skills.sh install \
		&& printf "  $(OK) agent skills installed\n" \
		|| { printf "  $(FAIL) skills install failed\n"; exit 1; }

skills-update: ## Update the third-party agent skills and the tracked lock (needs Node)
	$(call banner,Agent skills update)
	@$(DOTFILES_DIR)/scripts/agent-skills.sh update \
		&& printf "  $(OK) agent skills updated — commit agents/.agents/.skill-lock.json if it changed\n" \
		|| { printf "  $(FAIL) skills update failed\n"; exit 1; }

sketchybar-icon-map: ## Refresh sketchybar app-font icon map for the installed font version
	$(call banner,Refresh sketchybar icon map)
	@$(DOTFILES_DIR)/scripts/refresh-sketchybar-icon-map.sh \
		&& printf "  $(OK) icon map refreshed\n" \
		|| { printf "  $(FAIL) refresh failed\n"; exit 1; }
