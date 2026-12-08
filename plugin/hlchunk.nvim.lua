vim.pack.add({
  {
    src = "https://github.com/shellRaining/hlchunk.nvim",
    version = "main",
  },
})

require("hlchunk").setup({
  chunk = {
    chars = {
      right_arrow = "─", -- U+2500 (box drawing, not dash)
    },
    duration = 0,
    enable = true,
    style = {
      { link = "@comment" },
      { link = "@exception" },
    },
  },
  indent = {
    enable = true,
    style = {
      { link = "EndOfBuffer" },
    },
  },
})
