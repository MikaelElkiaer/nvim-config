-- Headless smoke test: load the config, catch errors/deprecations, run :checkhealth.
-- Run before init.lua via: nvim --headless --cmd "luafile .github/scripts/smoke.lua"
local problems = {}

-- Health lines matching these are not failures (e.g. tools not installed in CI)
local ignore = {
  "redirecting to https://", -- git noise on first install
  "tree%-sitter parser for %w+ not installed", -- parsers are not installed in CI
  "Graphics protocol: not supported", -- headless has no terminal
  "%$TERM should be", -- depends on the terminal running the test
}

local function ignored(line)
  for _, pat in ipairs(ignore) do
    if line:find(pat) then
      return true
    end
  end
  return false
end

local seen = {}
local function add(msg)
  if not ignored(msg) and not seen[msg] then
    seen[msg] = true
    table.insert(problems, msg)
  end
end

-- Plugins report deprecated options/APIs through these
local notify = vim.notify
vim.notify = function(msg, level, opts)
  if (level or 0) >= vim.log.levels.WARN then
    add("notify: " .. tostring(msg))
  end
  return notify(msg, level, opts)
end
local deprecate = vim.deprecate
vim.deprecate = function(name, alt, ver, plugin, ...)
  -- First frame outside nvim's runtime is the culprit
  local where = debug.traceback():match("\n%s*([^\n]*/pack/[^\n]-:%d+:)") or "?"
  add(("deprecated: %s -> %s (%s %s) at %s"):format(name, alt or "?", plugin or "nvim", ver or "?", where))
  return deprecate(name, alt, ver, plugin, ...)
end

vim.api.nvim_create_autocmd("VimEnter", {
  once = true,
  callback = function()
    vim.schedule(function()
      -- Trigger FileType autocmds and lazy-loaded plugins
      for _, f in ipairs({ "init.lua", "README.md", "renovate.json5", ".github/workflows/smoke.yml" }) do
        local ok, err = pcall(vim.cmd.edit, f)
        if not ok then
          add("edit " .. f .. ": " .. err)
        end
      end

      vim.cmd("checkhealth")
      -- checkhealth runs async; it sets the filetype when done
      local buf = vim.api.nvim_get_current_buf()
      if not vim.wait(120000, function()
        return vim.bo[buf].filetype == "checkhealth"
      end, 200) then
        add("checkhealth timed out")
      end
      local section = ""
      for _, line in ipairs(vim.api.nvim_buf_get_lines(0, 0, -1, false)) do
        section = line:match("^(%S+):") or section
        if line:find("ERROR") or (section == "vim.deprecated" and line:find("WARNING")) then
          add(("health[%s]: %s"):format(section, line))
        end
      end
      -- Catches errors from async callbacks too
      for line in vim.api.nvim_exec2("messages", { output = true }).output:gmatch("[^\n]+") do
        if line:find("E%d+:") or line:find("Error") then
          add("message: " .. line)
        end
      end
      print(table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n") .. "\n")

      io.stdout:write("\n" .. #problems .. " problem(s)\n" .. table.concat(problems, "\n") .. "\n")
      vim.cmd(#problems == 0 and "qa!" or "cquit 1")
    end)
  end,
})
