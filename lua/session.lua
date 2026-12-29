-- Per-directory sessions (replaces persistence.nvim, same file names so old sessions still load)
local M = {}

local dir = vim.fn.stdpath("state") .. "/sessions/"

local function file()
  local name = vim.fn.getcwd():gsub("[\\/:]+", "%%")
  if vim.uv.fs_stat(".git") then
    local branch = vim.fn.systemlist("git branch --show-current")[1]
    if vim.v.shell_error == 0 and branch and branch ~= "main" and branch ~= "master" then
      name = name .. "%%" .. branch:gsub("[\\/:]+", "%%")
    end
  end
  return dir .. name .. ".vim"
end

function M.load()
  local f = file()
  if vim.fn.filereadable(f) == 0 then
    vim.notify("No session for " .. vim.fn.getcwd(), vim.log.levels.WARN)
    return
  end
  vim.cmd("silent! source " .. vim.fn.fnameescape(f))
end

local discard = false

-- Delete the session on the way out, so an aborted restart (unsaved changes) keeps it
function M.clear_and_restart()
  discard = true
  local ok, err = pcall(vim.api.nvim_command, "restart!")
  discard = false
  if not ok then
    vim.notify(tostring(err), vim.log.levels.ERROR)
  end
end

vim.api.nvim_create_autocmd("VimLeavePre", {
  group = vim.api.nvim_create_augroup("session", { clear = true }),
  callback = function()
    if discard then
      vim.fn.delete(file())
      return
    end
    local named = vim.tbl_filter(function(b)
      return vim.bo[b].buflisted and vim.api.nvim_buf_get_name(b) ~= ""
    end, vim.api.nvim_list_bufs())
    if #named == 0 then
      return
    end
    vim.fn.mkdir(dir, "p")
    vim.cmd("mksession! " .. vim.fn.fnameescape(file()))
  end,
})

M.file = file
return M
