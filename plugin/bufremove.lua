-- Wipe out a buffer while keeping window layout (replaces mini.bufremove)
local function wipeout(buf, force)
  buf = (buf == nil or buf == 0) and vim.api.nvim_get_current_buf() or buf
  if not force and vim.bo[buf].modified then
    vim.notify("Buffer " .. buf .. " has unsaved changes", vim.log.levels.WARN)
    return
  end
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    vim.api.nvim_win_call(win, function()
      local alt = vim.fn.bufnr("#")
      if alt ~= buf and vim.fn.buflisted(alt) == 1 then
        vim.api.nvim_win_set_buf(win, alt)
      else
        vim.cmd("silent! bprevious")
      end
      if vim.api.nvim_win_get_buf(win) == buf then
        vim.api.nvim_win_set_buf(win, vim.api.nvim_create_buf(true, false))
      end
    end)
  end
  vim.cmd((force and "bwipeout! " or "bwipeout ") .. buf)
end

local on_buf_delete = function()
  local buf_id = vim.api.nvim_get_current_buf()
  local is_empty = vim.api.nvim_buf_get_name(buf_id) == "" and vim.bo[buf_id].filetype == ""
  if not is_empty then
    return
  end

  local orig_cwd = os.getenv("PWD")
  if orig_cwd ~= nil then
    vim.fn.chdir(orig_cwd)
  end
  -- WARN: Delete final buffer before opening oil
  vim.api.nvim_buf_delete(buf_id, {})

  local has_dashboard, dashboard = pcall(require, "dashboard")
  if has_dashboard then
    dashboard:instance()
    return
  end

  local has_oil, oil = pcall(require, "oil")
  if has_oil then
    oil.open()
    return
  end

  vim.notify("No dashboard or oil found to open after deleting the last buffer.", vim.log.levels.WARN)
end

vim.keymap.set("n", "<leader>bd", function()
  wipeout()
  on_buf_delete()
end, { desc = "Delete Buffer" })

vim.keymap.set("n", "<leader>bD", function()
  wipeout(nil, true)
  on_buf_delete()
end, { desc = "Delete Buffer (Force)" })

local delete_others = function(force)
  local current_buf = vim.api.nvim_get_current_buf()
  local bufs = vim.api.nvim_list_bufs()
  for _, buf in ipairs(bufs) do
    if buf ~= current_buf and vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].buflisted then
      pcall(wipeout, buf, force)
    end
  end
  on_buf_delete()
end

local delete_all = function(force)
  local current_buf = vim.api.nvim_get_current_buf()
  local bufs = vim.api.nvim_list_bufs()
  for _, buf in ipairs(bufs) do
    if buf ~= current_buf and vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].buflisted then
      pcall(wipeout, buf, force)
    end
  end
  pcall(wipeout, current_buf, force)
  on_buf_delete()
end

vim.keymap.set("n", "<leader>ba", function()
  delete_all(false)
end, { desc = "Delete buffers - All" })

vim.keymap.set("n", "<leader>bA", function()
  delete_all(true)
end, { desc = "Delete buffers - All (Force)" })

vim.keymap.set("n", "<leader>bo", function()
  delete_others(false)
end, { desc = "Delete buffers - Others" })

vim.keymap.set("n", "<leader>bO", function()
  delete_others(true)
end, { desc = "Delete buffers - Others (Force)" })
