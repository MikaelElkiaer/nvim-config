vim.pack.add({
  {
    src = "https://github.com/folke/lazydev.nvim",
    version = "main",
  },
})

require("lazydev").setup({
  library = {
    -- lspconfig.settings.* types for after/lsp/*.lua
    { path = "nvim-lspconfig", words = { "lspconfig" } },
  },
})
