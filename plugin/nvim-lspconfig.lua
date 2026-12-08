vim.pack.add({
  {
    src = "https://github.com/neovim/nvim-lspconfig",
    version = "v2.13.0",
  },
})

local capabilities = vim.lsp.protocol.make_client_capabilities()
capabilities.textDocument.completion.completionItem.snippetSupport = false
vim.lsp.config("*", { capabilities = capabilities })

-- Enable every server that has a config in after/lsp/ (file name = server name)
local lsp_dir = vim.fn.stdpath("config") .. "/after/lsp"
vim.lsp.enable(vim
  .iter(vim.fs.dir(lsp_dir))
  :map(function(name)
    return name:match("^(.+)%.lua$")
  end)
  :totable())

-- Edit matching ranges together (e.g. HTML open/close tags)
vim.lsp.linked_editing_range.enable(true)

vim.api.nvim_create_autocmd("LspAttach", {
  group = vim.api.nvim_create_augroup("lsp-attach", { clear = true }),
  callback = function(event)
    local bufnr = event.buf

    vim.keymap.set("n", "<leader>ci", "<cmd>LspInfo<cr>", { buffer = bufnr, remap = false, desc = "LSP Info" })
    vim.keymap.set("n", "<leader>cc", function()
      vim.lsp.codelens.enable(not vim.lsp.codelens.is_enabled())
    end, { buffer = bufnr, remap = false, desc = "Toggle codelens" })
    vim.keymap.set("n", "<leader>ch", function()
      vim.lsp.inlay_hint.enable(not vim.lsp.inlay_hint.is_enabled())
    end, { buffer = bufnr, remap = false, desc = "Toggle inlay hints" })

    local client = vim.lsp.get_client_by_id(event.data.client_id)
    if client and client:supports_method("textDocument/completion") then
      -- Enable built-in LSP autocompletion for this buffer
      vim.lsp.completion.enable(true, client.id, bufnr)
    end
  end,
})

-- TODO: Replace with core functionality
-- - see https://github.com/neovim/neovim/issues/38248
-- 'pumborder' does not cover the completion info popup, so add a border to it here
local function set_popup_border(winid)
  if winid and winid >= 0 and vim.api.nvim_win_is_valid(winid) then
    pcall(vim.api.nvim_win_set_config, winid, { border = "rounded" })
  end
end

-- Case 1: item already has `info` — popup is created by C code before CompleteChanged
-- Lua callbacks fire; grab preview_winid after yielding to the event loop.
vim.api.nvim_create_autocmd("CompleteChanged", {
  group = vim.api.nvim_create_augroup("CompletionPopupBorder", { clear = true }),
  callback = function()
    vim.schedule(function()
      local info = vim.fn.complete_info({ "selected" })
      set_popup_border(info.preview_winid)
    end)
  end,
})

-- Case 2: async LSP completionItem/resolve — popup is created via nvim__complete_set
-- after a network round-trip, long after CompleteChanged has already fired.
if vim.api.nvim__complete_set then
  local orig = vim.api.nvim__complete_set
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.api.nvim__complete_set = function(index, opts)
    local windata = orig(index, opts)
    set_popup_border(windata and windata.winid)
    return windata
  end
end
