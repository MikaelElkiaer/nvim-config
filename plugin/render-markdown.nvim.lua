vim.pack.add({
  {
    src = "https://github.com/nvim-tree/nvim-web-devicons",
    version = "master",
  },
  {
    src = "https://github.com/nvim-treesitter/nvim-treesitter",
    version = "main",
  },
  {
    src = "https://github.com/MeanderingProgrammer/render-markdown.nvim",
    version = "main",
  },
})

require("render-markdown").setup({
  file_types = { "markdown" },
  html = {
    comment = {
      conceal = false,
    },
  },
  latex = { enabled = false },
  yaml = { enabled = false },
  custom_handlers = { markdown = require("mermaid").handler },
  on = { render = require("mermaid").render, clear = require("mermaid").clear },
  sign = {
    enabled = false,
  },
  pipe_table = {
    grid = true,
  },
})

vim.keymap.set("n", "<leader>um", "<cmd>RenderMarkdown toggle<cr>", { desc = "Toggle Render Markdown" })
