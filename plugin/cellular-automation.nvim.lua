vim.pack.add({
  {
    src = "https://github.com/eandrju/cellular-automaton.nvim",
    version = "main",
  },
})

vim.api.nvim_create_user_command("FML", "CellularAutomaton make_it_rain", { desc = "Make it rain" })
