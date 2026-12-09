vim.pack.add({
  {
    src = "https://www.github.com/nvim-lua/plenary.nvim",
    version = "master",
  },
  {
    src = "https://www.github.com/olimorris/codecompanion.nvim",
    version = "v20.5.0",
  },
})

require("codecompanion").setup({
  ---@type CodeCompanion.AdapterArgs
  adapters = {
    acp = {
      claude_code = function()
        return require("codecompanion.adapters").extend("claude_code", {
          defaults = {
            session_config_options = { model = "haiku" },
          },
        })
      end,
    },
  },
  interactions = {
    inline = {
      adapter = "claude_code",
    },
  },
})

vim.keymap.set("n", "<leader>ae", ":.CodeCompanion ", { desc = "Inline edit (line)" })
vim.keymap.set("x", "<leader>ae", ":CodeCompanion ", { desc = "Inline edit (selection)" })
