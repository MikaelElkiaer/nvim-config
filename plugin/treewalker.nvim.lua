vim.pack.add({
  {
    src = "https://github.com/aaronik/treewalker.nvim",
    version = "main",
  },
})

vim.keymap.set("n", "<C-k>", "<cmd>Treewalker Up<cr>", { desc = "Treewalker Up" })
vim.keymap.set("n", "<C-j>", "<cmd>Treewalker Down<cr>", { desc = "Treewalker Down" })
vim.keymap.set("n", "<C-h>", "<cmd>Treewalker Left<cr>", { desc = "Treewalker Left" })
vim.keymap.set("n", "<C-l>", "<cmd>Treewalker Right<cr>", { desc = "Treewalker Right" })

vim.keymap.set("n", "<M-k>", "<cmd>Treewalker SwapUp<cr>", { desc = "Treewalker SwapUp" })
vim.keymap.set("n", "<M-j>", "<cmd>Treewalker SwapDown<cr>", { desc = "Treewalker SwapDown" })
vim.keymap.set("n", "<M-h>", "<cmd>Treewalker SwapLeft<cr>", { desc = "Treewalker SwapLeft" })
vim.keymap.set("n", "<M-l>", "<cmd>Treewalker SwapRight<cr>", { desc = "Treewalker SwapRight" })
