vim.pack.add({
  {
    src = "https://github.com/dlyongemallo/diffview-plus.nvim",
    version = "main",
  },
})

require("diffview").setup({
  view = {
    cycle_layouts = {
      default = { "diff2_horizontal", "diff1_inline" },
    },
  },
})

vim.keymap.set("n", "<leader>gdd", ":DiffviewOpen ", { desc = "diffview cmdopen" })
vim.keymap.set("n", "<leader>gdo", "<cmd>DiffviewOpen<cr>", { desc = "diffview open" })
vim.keymap.set("n", "<leader>gdO", "<cmd>DiffviewOpen origin/HEAD..HEAD --imply-local<cr>", { desc = "diffview open local" })
vim.keymap.set("n", "<leader>gdc", "<cmd>DiffviewClose<cr>", { desc = "diffview close" })
vim.keymap.set("n", "<leader>gdh", "<cmd>DiffviewFileHistory %<cr>", { desc = "diffview history" })
vim.keymap.set("n", "<leader>gdH", "<cmd>DiffviewFileHistory<cr>", { desc = "diffview history - all" })
