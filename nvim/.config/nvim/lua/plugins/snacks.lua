return {
	"folke/snacks.nvim",
	priority = 1000,
	lazy = false,
	---@type snacks.Config
	opts = {
		bigfile = { enabled = true },
		dashboard = {
			enabled = true,
			sections = {
				{ section = "header" },
				{ section = "keys", gap = 1, padding = 1 },
				{ icon = " ", title = "Recent Files", section = "recent_files", indent = 2, padding = 1 },
				{ section = "startup" },
			},
		},
		explorer = { enabled = true },
		-- Keep the theme in lazygit's own config instead of one derived from highlights.
		lazygit = { configure = false },
		indent = { enabled = true },
		input = { enabled = true },
		picker = {
			enabled = true,
			sources = {
				-- `hidden` shows dotfiles (essential when editing this dotfiles
				-- repo: every config lives under .config/). Only the explorer
				-- shows gitignored files too; for files/grep/smart that would
				-- crawl node_modules, dist, .venv, etc. Toggle with `<a-i>`.
				explorer = {
					hidden = true,
					ignored = true,
					exclude = { ".git", ".DS_Store" },
				},
				files = { hidden = true, exclude = { ".git", ".DS_Store" } },
				grep = { hidden = true, exclude = { ".git", ".DS_Store" } },
				smart = { hidden = true, exclude = { ".git", ".DS_Store" } },
				projects = {
					-- Override the default dev paths ({"~/dev","~/projects"})
					-- to match this machine's layout.
					dev = { "~/Developer" },
				},
			},
			-- AeroSpace takes the default Alt keys for these toggles.
			win = {
				input = {
					keys = {
						["<c-s-h>"] = { "toggle_hidden", mode = { "i", "n" } },
						["<c-s-f>"] = { "toggle_follow", mode = { "i", "n" } },
						["<c-s-m>"] = { "toggle_maximize", mode = { "i", "n" } },
						["<c-s-p>"] = { "toggle_preview", mode = { "i", "n" } },
						["<c-s-r>"] = { "toggle_regex", mode = { "i", "n" } },
						["<c-s-d>"] = { "inspect", mode = { "i", "n" } },
						["<c-s-w>"] = { "cycle_win", mode = { "i", "n" } },
					},
				},
				list = {
					keys = {
						["<c-s-h>"] = "toggle_hidden",
						["<c-s-f>"] = "toggle_follow",
						["<c-s-m>"] = "toggle_maximize",
						["<c-s-p>"] = "toggle_preview",
						["<c-s-d>"] = "inspect",
						["<c-s-w>"] = "cycle_win",
					},
				},
				preview = {
					keys = {
						["<c-s-w>"] = "cycle_win",
					},
				},
			},
		},
		notifier = { enabled = true },
		quickfile = { enabled = true },
		scope = { enabled = true },
		scroll = { enabled = true },
		statuscolumn = { enabled = true },
		words = { enabled = true },
	},
	keys = {
		-- Explorer
		{
			"<leader>e",
			function()
				Snacks.explorer()
			end,
			desc = "Toggle file explorer",
		},
		{
			"<leader>E",
			function()
				Snacks.explorer.reveal()
			end,
			desc = "Reveal current file in explorer",
		},

		-- Picker (file/text/buffer search)
		{
			"<leader><space>",
			function()
				Snacks.picker.smart()
			end,
			desc = "Smart find (files + buffers + recent)",
		},
		{
			"<leader>ff",
			function()
				Snacks.picker.files()
			end,
			desc = "Find files",
		},
		{
			"<leader>fr",
			function()
				Snacks.picker.recent()
			end,
			desc = "Recent files",
		},
		{
			"<leader>fb",
			function()
				Snacks.picker.buffers()
			end,
			desc = "Buffers",
		},
		{
			"<leader>/",
			function()
				Snacks.picker.grep()
			end,
			desc = "Live grep",
		},
		{
			"<leader>fw",
			function()
				Snacks.picker.grep_word()
			end,
			desc = "Grep word under cursor",
			mode = { "n", "x" },
		},
		{
			"<leader>fh",
			function()
				Snacks.picker.help()
			end,
			desc = "Help tags",
		},
		{
			"<leader>fk",
			function()
				Snacks.picker.keymaps()
			end,
			desc = "Keymaps",
		},
		{
			"<leader>fc",
			function()
				Snacks.picker.command_history()
			end,
			desc = "Command history",
		},
		{
			"<leader>fR",
			function()
				Snacks.picker.resume()
			end,
			desc = "Resume picker",
		},
		{
			"<leader>fp",
			function()
				Snacks.picker.projects()
			end,
			desc = "Projects",
		},

		-- Notifier
		{
			"<leader>n",
			function()
				Snacks.notifier.show_history()
			end,
			desc = "Notification history",
		},
		{
			"<leader>un",
			function()
				Snacks.notifier.hide()
			end,
			desc = "Dismiss all notifications",
		},

		-- Buffer
		{
			"<leader>bd",
			function()
				Snacks.bufdelete()
			end,
			desc = "Delete buffer (keep window)",
		},
		{
			"<leader>bo",
			function()
				Snacks.bufdelete.other()
			end,
			desc = "Delete other buffers",
		},

		-- Git
		{
			"<leader>gg",
			function()
				Snacks.lazygit()
			end,
			desc = "Lazygit",
		},
		{
			"<leader>gl",
			function()
				Snacks.lazygit.log()
			end,
			desc = "Lazygit log (cwd)",
		},
		{
			"<leader>gf",
			function()
				Snacks.lazygit.log_file()
			end,
			desc = "Lazygit log (file)",
		},
		{
			"<leader>gb",
			function()
				Snacks.gitbrowse()
			end,
			desc = "Open in browser",
			mode = { "n", "v" },
		},

		-- Terminal
		{
			"<C-/>",
			function()
				Snacks.terminal()
			end,
			desc = "Toggle terminal",
			-- Also in terminal mode so one press closes it: Snacks.terminal() is
			-- toggle(), which hides the window when called from inside it.
			mode = { "n", "t" },
		},
		{
			-- Many terminals send `<C-_>` for `<C-/>`.
			"<C-_>",
			function()
				Snacks.terminal()
			end,
			desc = "which_key_ignore",
			mode = { "n", "t" },
		},
		{
			"<leader>tt",
			function()
				Snacks.terminal()
			end,
			desc = "Toggle terminal",
		},

		-- Zen
		{
			"<leader>z",
			function()
				Snacks.zen()
			end,
			desc = "Toggle zen mode",
		},
		{
			"<leader>Z",
			function()
				Snacks.zen.zoom()
			end,
			desc = "Toggle zoom",
		},

		-- Word jumping. Normal mode only: in terminal mode these would swallow
		-- shell `[[ ... ]]` tests typed into the snacks terminal.
		{
			"]]",
			function()
				Snacks.words.jump(vim.v.count1)
			end,
			desc = "Next reference",
		},
		{
			"[[",
			function()
				Snacks.words.jump(-vim.v.count1)
			end,
			desc = "Prev reference",
		},

		-- Rename current file (and update references via LSP if attached)
		{
			"<leader>cR",
			function()
				Snacks.rename.rename_file()
			end,
			desc = "Rename file",
		},

		-- Scratch buffers
		{
			"<leader>.",
			function()
				Snacks.scratch()
			end,
			desc = "Toggle scratch buffer",
		},
		{
			"<leader>S",
			function()
				Snacks.scratch.select()
			end,
			desc = "Select scratch buffer",
		},

		-- Profiler
		{
			"<leader>ps",
			function()
				Snacks.profiler.scratch()
			end,
			desc = "Profiler scratch buffer",
		},
	},
	init = function()
		vim.api.nvim_create_autocmd("User", {
			group = vim.api.nvim_create_augroup("user_snacks_toggles", { clear = true }),
			pattern = "VeryLazy",
			callback = function()
				-- Toggle suite — registers <leader>u-prefixed keys
				Snacks.toggle.option("spell", { name = "Spelling" }):map("<leader>us")
				Snacks.toggle.option("wrap", { name = "Wrap" }):map("<leader>uw")
				Snacks.toggle.option("relativenumber", { name = "Relative Number" }):map("<leader>uL")
				Snacks.toggle.diagnostics():map("<leader>ud")
				Snacks.toggle.line_number():map("<leader>ul")
				Snacks.toggle
					.option("conceallevel", { off = 0, on = vim.o.conceallevel > 0 and vim.o.conceallevel or 2 })
					:map("<leader>uc")
				Snacks.toggle.treesitter():map("<leader>uT")
				Snacks.toggle.option("background", { off = "light", on = "dark", name = "Dark Background" }):map("<leader>ub")
				Snacks.toggle.inlay_hints():map("<leader>uh")
				Snacks.toggle.dim():map("<leader>uD")
				Snacks.toggle.profiler():map("<leader>pp")
				Snacks.toggle.profiler_highlights():map("<leader>ph")
			end,
		})
	end,
}
