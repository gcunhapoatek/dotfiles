# Makefile — day-to-day interface for this dotfiles repo.
# Run `make help` to see available targets.

DOTFILES_DIR := $(CURDIR)
# Every top-level directory is a stow package except these. `*/` never matches
# dot-directories (.git, .github, .claude, .playwright-cli), so they need no entry.
EXCLUDE      := scripts
PACKAGES     := $(filter-out $(EXCLUDE),$(patsubst %/,%,$(wildcard */)))

STOW         := stow --target=$(HOME) --dir=$(DOTFILES_DIR)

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

.DEFAULT_GOAL := help
.PHONY: help install brew restow stow unstow check check-stow check-brew check-parity check-claude check-skills status clean skills skills-update sketchybar-icon-map
# `check` prints sections in order; parallel jobs would interleave them.
.NOTPARALLEL:

help: ## Show this help
	@printf "$(C_BOLD)Usage:$(C_RESET) make $(C_BLUE)<target>$(C_RESET)\n\n$(C_BOLD)Targets:$(C_RESET)\n"
	@awk 'BEGIN {FS = ":.*##"} \
		/^[a-zA-Z_-]+:.*?##/ { printf "  $(C_BLUE)%-20s$(C_RESET) %s\n", $$1, $$2 }' $(MAKEFILE_LIST)
	@printf "\n$(C_DIM)Discovered packages: $(words $(PACKAGES))$(C_RESET)\n"

install: brew restow ## Full bootstrap: brew bundle + stow everything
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
	@fail=0; for pkg in $(PACKAGES); do \
		if err=$$($(STOW) --restow "$$pkg" 2>&1); then \
			printf "  $(OK) %s\n" "$$pkg"; \
		else \
			printf "  $(FAIL) %s\n" "$$pkg"; \
			printf "$(C_DIM)%s$(C_RESET)\n" "$$err" | sed 's/^/      /'; \
			fail=1; \
		fi; \
	done; \
	[ $$fail -eq 0 ] && printf "\n  $(C_GREEN)All packages stowed.$(C_RESET)\n" \
		|| { printf "\n  $(C_RED)Some packages failed — see above.$(C_RESET)\n"; exit 1; }

stow: ## Stow a single package: make stow PKG=nvim
	@test -n "$(PKG)" || { printf "$(FAIL) Usage: make stow PKG=<name>\n"; exit 1; }
	@$(STOW) "$(PKG)" \
		&& printf "  $(OK) stowed $(C_BOLD)$(PKG)$(C_RESET)\n" \
		|| { printf "  $(FAIL) failed to stow $(PKG)\n"; exit 1; }

unstow: ## Unstow a single package: make unstow PKG=nvim
	@test -n "$(PKG)" || { printf "$(FAIL) Usage: make unstow PKG=<name>\n"; exit 1; }
	@$(STOW) -D "$(PKG)" \
		&& printf "  $(OK) unstowed $(C_BOLD)$(PKG)$(C_RESET)\n" \
		|| { printf "  $(FAIL) failed to unstow $(PKG)\n"; exit 1; }

check: ## Run every check (stow dry-run, brew, parity, claude config, skills); fails if any fails
	@$(MAKE) --no-print-directory -k check-stow check-brew check-parity check-claude check-skills

check-stow:
	$(call banner,Stow dry-run)
	$(call count,$(words $(PACKAGES)))
	@fail=0; for pkg in $(PACKAGES); do \
		if err=$$($(STOW) -n --restow "$$pkg" 2>&1); then \
			printf "  $(OK) %s\n" "$$pkg"; \
		else \
			printf "  $(FAIL) %s $(C_DIM)(conflict)$(C_RESET)\n" "$$pkg"; \
			printf "$(C_DIM)%s$(C_RESET)\n" "$$err" | sed 's/^/      /'; \
			fail=1; \
		fi; \
	done; exit $$fail

check-brew:
	$(call banner,Brewfile check)
	@brew bundle check --file=$(DOTFILES_DIR)/Brewfile --verbose \
		&& printf "  $(OK) all dependencies present\n" \
		|| { printf "  $(FAIL) missing dependencies — run $(C_BOLD)make brew$(C_RESET)\n"; exit 1; }

check-parity:
	$(call banner,Workspace parity)
	@$(DOTFILES_DIR)/scripts/check-aerospace-workspaces.sh \
		&& printf "  $(OK) aerospace persistent-workspaces match sketchybar pills\n" \
		|| { printf "  $(FAIL) aerospace.toml and sketchybar workspaces.sh differ\n"; exit 1; }

check-claude:
	$(call banner,Claude config)
	@$(DOTFILES_DIR)/scripts/check-claude-config.sh \
		&& printf "  $(OK) claude settings, hooks, skills and hook tests valid\n" \
		|| { printf "  $(FAIL) claude config invalid — see above\n"; exit 1; }

check-skills:
	$(call banner,Agent skills)
	@$(DOTFILES_DIR)/scripts/agent-skills.sh check \
		&& printf "  $(OK) every locked agent skill is installed\n" \
		|| { printf "  $(FAIL) locked agent skills missing — run $(C_BOLD)make skills$(C_RESET)\n"; exit 1; }

status: ## List discovered packages
	$(call banner,Status)
	@printf "  $(ARROW) Dotfiles dir : $(C_BOLD)$(DOTFILES_DIR)$(C_RESET)\n"
	@printf "  $(ARROW) Target       : $(C_BOLD)$(HOME)$(C_RESET)\n"
	@printf "  $(ARROW) Packages     : $(C_BOLD)$(words $(PACKAGES))$(C_RESET)\n\n"
	@for pkg in $(PACKAGES); do printf "      $(C_DIM)•$(C_RESET) %s\n" "$$pkg"; done

clean: ## Unstow every package (removes all symlinks)
	$(call banner,Clean — removing all symlinks)
	$(call count,$(words $(PACKAGES)))
	@for pkg in $(PACKAGES); do \
		if err=$$($(STOW) -D "$$pkg" 2>&1); then \
			printf "  $(OK) %s\n" "$$pkg"; \
		else \
			printf "  $(FAIL) %s\n" "$$pkg"; \
			printf "$(C_DIM)%s$(C_RESET)\n" "$$err" | sed 's/^/      /'; \
		fi; \
	done

skills: ## Install the third-party agent skills in the tracked skills lock (needs Node)
	$(call banner,Agent skills)
	@$(DOTFILES_DIR)/scripts/agent-skills.sh install \
		&& printf "  $(OK) agent skills installed\n" \
		|| { printf "  $(FAIL) skills install failed\n"; exit 1; }

skills-update: ## Update the third-party agent skills and the tracked lock (needs Node)
	$(call banner,Agent skills update)
	@command -v npx >/dev/null || { printf "  $(FAIL) npx not found: install Node first\n"; exit 1; }
	@npx -y skills update -g \
		&& printf "  $(OK) agent skills updated — commit agents/.agents/.skill-lock.json if it changed\n" \
		|| { printf "  $(FAIL) skills update failed\n"; exit 1; }

sketchybar-icon-map: ## Refresh sketchybar app-font icon map from latest upstream release
	$(call banner,Refresh sketchybar icon map)
	@$(DOTFILES_DIR)/scripts/refresh-sketchybar-icon-map.sh \
		&& printf "  $(OK) icon map refreshed\n" \
		|| { printf "  $(FAIL) refresh failed\n"; exit 1; }
