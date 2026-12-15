-- Inline markdown rendering: headings, code-blocks, checkboxes, callouts,
-- tables. Active in `markdown` buffers.
-- Icon provider is mini.icons (already pulled in by plugins/icons.lua).
-- Treesitter parsers needed (already in plugins/treesitter.lua): markdown,
-- markdown_inline, html, yaml.

return {
	"MeanderingProgrammer/render-markdown.nvim",
	ft = { "markdown" },
	dependencies = {
		"nvim-treesitter/nvim-treesitter",
		"nvim-mini/mini.icons",
	},
	---@module 'render-markdown'
	---@type render.md.UserConfig
	opts = {
		completions = { lsp = { enabled = true } },
		-- No latex parser or converter installed.
		latex = { enabled = false },
		code = {
			sign = false,
			width = "block",
			right_pad = 1,
		},
		heading = {
			sign = false,
			icons = { "󰉫 ", "󰉬 ", "󰉭 ", "󰉮 ", "󰉯 ", "󰉰 " },
		},
		checkbox = {
			unchecked = { icon = "󰄱 " },
			checked = { icon = "󰱒 " },
		},
	},
	keys = {
		{ "<leader>um", "<cmd>RenderMarkdown toggle<cr>", desc = "Toggle markdown rendering" },
	},
}
