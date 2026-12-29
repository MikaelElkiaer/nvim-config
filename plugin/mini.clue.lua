vim.pack.add({
  {
    src = "https://github.com/nvim-mini/mini.clue",
    version = "main",
  },
})

local miniclue = require("mini.clue")

miniclue.setup({
  clues = {
    -- Enhance this by adding descriptions for <Leader> mapping groups
    miniclue.gen_clues.square_brackets(),
    miniclue.gen_clues.builtin_completion(),
    miniclue.gen_clues.g(),
    miniclue.gen_clues.marks(),
    miniclue.gen_clues.registers(),
    miniclue.gen_clues.windows(),
    miniclue.gen_clues.z(),
    -- Z
    {
      { mode = { "n" }, keys = "ZR", desc = "Restart" },
      { mode = { "n" }, keys = "ZQ", desc = "Close without writing" },
      { mode = { "n" }, keys = "ZZ", desc = "Write and close" },
    },
  },
  triggers = {
    -- Leader triggers
    { mode = { "n", "x" }, keys = "<Leader>" },
    { mode = { "n", "x" }, keys = "<Localleader>" },

    -- `[` and `]` keys
    { mode = "n", keys = "[" },
    { mode = "n", keys = "]" },

    -- Built-in completion
    { mode = "i", keys = "<C-x>" },

    -- `g` key
    { mode = { "n", "x" }, keys = "g" },

    -- Marks
    { mode = { "n", "x" }, keys = "'" },
    { mode = { "n", "x" }, keys = "`" },

    -- Registers
    { mode = { "n", "x" }, keys = '"' },
    { mode = { "i", "c" }, keys = "<C-r>" },

    -- Window commands
    { mode = "n", keys = "<C-w>" },

    -- `z` key
    { mode = { "n", "x" }, keys = "z" },

    -- `Z` key
    { mode = { "n", "x" }, keys = "Z" },
  },
  window = {
    config = {
      -- Compute window width automatically
      width = "auto",
    },
    delay = 300,
  },
})

-- Diffview buffers are unlisted and opened with BufWinEnter suppressed, so mini.clue skips them
local group = vim.api.nvim_create_augroup("MiniClueDiffview", {})
vim.api.nvim_create_autocmd("FileType", {
  group = group,
  pattern = { "DiffviewFiles", "DiffviewFileHistory" },
  callback = function(ev)
    vim.schedule(function()
      miniclue.ensure_buf_triggers(ev.buf)
    end)
  end,
})
vim.api.nvim_create_autocmd("User", {
  group = group,
  pattern = "DiffviewDiffBufWinEnter",
  callback = function(ev)
    miniclue.ensure_buf_triggers(ev.data.bufnr)
  end,
})
