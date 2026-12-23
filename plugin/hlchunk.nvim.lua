vim.pack.add({
  {
    -- FIXME: Move to upstream
    src = "https://github.com/MikaelElkiaer/hlchunk.nvim",
    version = "fix/chunk-unclosed-blocks",
  },
})

require("hlchunk").setup({
  chunk = {
    duration = 0,
    enable = true,
    straight = true,
    indent_scope = true,
    style = {
      { link = "@comment" },
      { link = "@exception" },
    },
  },
  indent = {
    enable = true,
  },
})
