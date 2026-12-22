vim.pack.add({
  {
    src = "https://github.com/shellRaining/hlchunk.nvim",
    version = "main",
  },
})

require("hlchunk").setup({
  chunk = {
    duration = 0,
    enable = true,
    straight = true,
    style = {
      { link = "@comment" },
      { link = "@exception" },
    },
  },
  indent = {
    enable = true,
  },
})
