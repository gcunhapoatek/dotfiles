-- Formatter pipeline. format_on_save falls back to LSP when no formatter is
-- configured; per-buffer / global flags let you disable autoformat via
-- :FormatDisable and :FormatEnable.

-- Shared by every web/data filetype.
local prettier = { "prettierd" }

return {
	"stevearc/conform.nvim",
	-- Loaded with the buffer: loading on BufWritePre alone is too late for conform
	-- to format that first save.
	event = { "BufReadPre", "BufNewFile", "BufWritePre" },
	cmd = { "ConformInfo" },
	keys = {
		{
			"<leader>cf",
			function()
				require("conform").format({ async = true })
			end,
			mode = { "n", "v" },
			desc = "Format buffer",
		},
	},
	opts = {
		formatters_by_ft = {
			lua = { "stylua" },
			python = { "ruff_format", "ruff_organize_imports" },
			javascript = prettier,
			javascriptreact = prettier,
			typescript = prettier,
			typescriptreact = prettier,
			vue = prettier,
			json = prettier,
			jsonc = prettier,
			yaml = prettier,
			html = prettier,
			htmlangular = prettier,
			css = prettier,
			scss = prettier,
			markdown = prettier,
			go = { "goimports", "gofumpt" },
			sh = { "shfmt" },
			bash = { "shfmt" },
			-- shfmt has no zsh parser and rewrites zsh syntax, and an LSP fallback
			-- would do the same.
			zsh = { lsp_format = "never" },
		},
		default_format_opts = {
			lsp_format = "fallback",
			timeout_ms = 1500,
		},
		format_on_save = function(bufnr)
			if vim.b[bufnr].disable_autoformat or vim.g.disable_autoformat then
				return
			end
			-- ESLint fixes first, so prettier has the last word on layout.
			if vim.api.nvim_buf_get_commands(bufnr, {}).LspEslintFixAll then
				vim.api.nvim_buf_call(bufnr, function()
					vim.cmd("LspEslintFixAll")
				end)
			end
			return { timeout_ms = 1500 }
		end,
		formatters = {
			shfmt = { prepend_args = { "-i", "2", "-ci" } },
		},
	},
	init = function()
		vim.api.nvim_create_user_command("FormatDisable", function(args)
			if args.bang then
				vim.b.disable_autoformat = true
			else
				vim.g.disable_autoformat = true
			end
		end, { desc = "Disable autoformat-on-save", bang = true })

		vim.api.nvim_create_user_command("FormatEnable", function()
			vim.b.disable_autoformat = false
			vim.g.disable_autoformat = false
		end, { desc = "Enable autoformat-on-save" })
	end,
}
