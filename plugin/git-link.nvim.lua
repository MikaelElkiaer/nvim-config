vim.pack.add({
  {
    src = "https://github.com/juacker/git-link.nvim",
    version = "main",
  },
})

vim.keymap.set({ "n", "x" }, "<leader>glc", function()
  require("git-link.main").copy_line_url()
end, { desc = "Copy code link to clipboard" })
vim.keymap.set({ "n", "x" }, "<leader>glo", function()
  require("git-link.main").open_line_url()
end, { desc = "Open code link in browser" })
