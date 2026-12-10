-- Structure-aware paste in YAML/JSON; buffer-local maps shadow smart-paste's global p/P there.
vim.api.nvim_create_autocmd("FileType", {
  group = vim.api.nvim_create_augroup("structpaste", {}),
  pattern = { "yaml", "json", "jsonc" },
  callback = function(args)
    local function map(lhs, reg, up)
      vim.keymap.set("n", lhs, function()
        require("structpaste").paste(reg or vim.v.register, up)
      end, { buffer = args.buf, desc = "Paste - structural" .. (reg == "+" and " clipboard" or "") })
    end
    map("p", nil, false)
    map("P", nil, true)
    map("<leader>p", "+", false)
    map("<leader>P", "+", true)
  end,
})
vim.api.nvim_create_autocmd("TextYankPost", {
  group = "structpaste",
  callback = function()
    require("structpaste").yanked()
  end,
})
