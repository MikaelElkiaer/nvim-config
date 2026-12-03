vim.pack.add({
  {
    src = "https://github.com/mfussenegger/nvim-lint",
    version = "master",
  },
})

local lint = require("lint")
lint.linters.hush = {
  args = { "--check" },
  cmd = "hush",
  ignore_exitcode = true,
  name = "hush",
  parser = require("lint.parser").from_pattern(
    [[^(.*): (.*) %(line (%d+), column (%d+)%) %- (.*)$]],
    { "severity", "file", "lnum", "col", "message" },
    { ["Error"] = vim.diagnostic.severity.ERROR }
  ),
  stdin = false,
  stream = "stderr",
}
local mdl_default = require("lint.linters.markdownlint-cli2")
local mdl_config = vim.fn.stdpath("config") .. "/markdownlint/.markdownlint.yaml"
-- Use nvim's config unless the project has its own .markdownlint*
lint.linters["markdownlint-cli2"] = function()
  local has_project = vim.fs.find(function(name)
    return name:match("^%.markdownlint")
  end, { upward = true, path = vim.fn.expand("%:p:h") })[1]
  if has_project then
    return mdl_default
  end
  return vim.tbl_extend("force", mdl_default, { args = { "--config", mdl_config, "-" } })
end
lint.linters_by_ft = {
  dockerfile = { "hadolint" },
  go = { "golangcilint" },
  html = { "htmlhint" },
  hush = { "hush" },
  markdown = { "markdownlint-cli2" },
  yaml = { "yamllint" },
}

vim.api.nvim_create_autocmd({ "BufWritePost", "BufReadPost", "InsertLeave" }, {
  callback = function()
    require("lint").try_lint()
  end,
})
