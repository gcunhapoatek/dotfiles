---
paths:
  - "nvim/**"
---

# Nvim config

`nvim/.config/nvim/` follows lazy.nvim conventions: `init.lua` loads `lua/config/`, and `lua/plugins/` holds one file per plugin or plugin group.

Plugin groups, one file each under `lua/plugins/`:

| Area          | Plugins                                                             |
| ------------- | ------------------------------------------------------------------- |
| Core UI       | `snacks.nvim` (explorer, picker, notifier, terminal, dashboard, toggles, lazygit), `bufferline`, `lualine`, `catppuccin`, `mini.icons`, `which-key` |
| LSP / tooling | `nvim-lspconfig` + `mason` + `mason-lspconfig` + `mason-tool-installer`, `blink.cmp`, `lazydev` (lua_ls types for this config), `SchemaStore` (json/yaml schemas), `conform` (format), `nvim-lint` (lint), `trouble` |
| Treesitter    | `nvim-treesitter` (**`main` branch** — different API from `master`), `-textobjects`, `-context`, `nvim-ts-autotag` |
| Editing       | `flash`, `mini.pairs`, `nvim-surround`, `gitsigns`, `todo-comments`, `render-markdown` |

Conventions worth knowing before editing:

- **Leader keys live in `lua/config/options.lua`**, with the global `vim.opt` settings.
- **Plugin-independent autocmds** go in `lua/config/autocmds.lua`, all under `user_*` augroups.
- **Float borders come from `vim.o.winborder`** (`config/options.lua`), not per-plugin `border` options. blink.cmp, mason, gitsigns previews and native LSP/diagnostic floats all inherit it — don't reintroduce per-plugin borders.
- **Keymaps are single-owner.** Where two plugins could claim a key, the loser carries a comment naming the winner (e.g. `]]`/`[[` → snacks.words, `<C-k>` → blink.cmp, `<leader>bo` → snacks.bufdelete). Grep for "owned by" before adding a binding.
- **`nvim-treesitter` is on `main`**: no `opts.ensure_installed`/`highlight`/`indent`, parsers via `require('nvim-treesitter').install{}`, highlighting via a `FileType` autocmd. Check `plugins/treesitter.lua`'s header comment before touching it.
- **`nvim-ts-autotag`'s `ft` list must stay a subset of the installed parsers** — it is treesitter-driven and silently inert otherwise.

The picker and explorer sources (`files`, `grep`, `smart`, `explorer`) all have `hidden = true` — essential since all configs live under `.config/`, a hidden (not gitignored) directory. Only `explorer` also has `ignored = true`; on the pickers it would crawl `node_modules`/`dist`/`.venv` (toggle per-picker with `<a-i>`).
