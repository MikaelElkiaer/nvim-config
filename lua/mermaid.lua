-- Render ```mermaid blocks as text diagrams (termaid) through render-markdown custom handlers.
local M = {}

local ns = vim.api.nvim_create_namespace("mermaid")
local query = vim.treesitter.query.parse(
  "markdown",
  [[(fenced_code_block (info_string (language) @lang) (code_fence_content) @content) @block]]
)
-- shortcut: never evicted, grows with unique block edits per session; add an LRU if memory matters.
local cache = {}
local pending = {} -- buf -> diagnostics collected across markdown roots
local diagnostics = {} -- buf -> diagnostics from the last full parse

local function render(source, width)
  local key = source .. "\0" .. width
  if not cache[key] then
    local res = vim.system({ "termaid", "--width", tostring(width) }, { stdin = source, text = true }):wait(2000)
    if res.code ~= 0 then
      local msg = vim.split(res.stderr or "", "\n", { trimempty = true })[1]
      cache[key] = { err = msg or ("termaid failed (exit " .. res.code .. ")") }
    else
      local lines = vim.split(res.stdout, "\n", { trimempty = true })
      for _, l in ipairs(lines) do
        if vim.fn.strdisplaywidth(l) > width then
          cache[key] = { err = "diagram wider than window (" .. width .. " columns)" }
          break
        end
      end
      cache[key] = cache[key] or { lines = lines }
    end
  end
  return cache[key]
end

local function width_for(buf)
  local win = vim.fn.bufwinid(buf)
  if win == -1 then
    return 80
  end
  return vim.api.nvim_win_get_width(win) - vim.fn.getwininfo(win)[1].textoff
end

---@param ctx render.md.handler.Context
---@return render.md.Mark[]
local function parse(ctx)
  local marks = {}
  if vim.fn.executable("termaid") == 0 then
    return marks
  end
  local diags = pending[ctx.buf] or {}
  pending[ctx.buf] = diags
  local width = width_for(ctx.buf)

  for _, match in query:iter_matches(ctx.root, ctx.buf, 0, -1) do
    local lang, content, block
    for id, nodes in pairs(match) do
      local name = query.captures[id]
      if name == "lang" then
        lang = vim.treesitter.get_node_text(nodes[1], ctx.buf)
      elseif name == "content" then
        content = nodes[1]
      else
        block = nodes[1]
      end
    end
    if lang == "mermaid" then
      local start_row, _, end_row, end_col = block:range()
      -- block range ends at col 0 of the line after the closing fence
      local last_row = end_col == 0 and end_row - 1 or end_row
      local out = render(vim.treesitter.get_node_text(content, ctx.buf), width)
      local anchorable = start_row > 0 or last_row + 1 < vim.api.nvim_buf_line_count(ctx.buf)
      if not anchorable then
        -- block is the whole buffer: nowhere to attach the diagram, leave the source
      elseif out.err then
        diags[#diags + 1] = {
          lnum = start_row,
          end_lnum = last_row,
          col = 0,
          severity = vim.diagnostic.severity.ERROR,
          message = out.err,
          source = "termaid",
        }
      else
        local virt = vim.tbl_map(function(l)
          return { { l, "RenderMarkdownCode" } }
        end, out.lines)
        -- Hide fence + source; cursor anywhere in the range reveals it (anti-conceal).
        marks[#marks + 1] = {
          conceal = true,
          start_row = start_row,
          start_col = 0,
          opts = { end_row = last_row, conceal_lines = "" },
        }
        -- virt_lines on a concealed row are hidden too, so anchor on a neighbouring row.
        -- Never anti-concealed: anti-conceal keys off the anchor row, which is outside the block.
        local below = last_row + 1 < vim.api.nvim_buf_line_count(ctx.buf)
        marks[#marks + 1] = {
          conceal = false,
          start_row = below and last_row + 1 or start_row - 1,
          start_col = 0,
          opts = { virt_lines = virt, virt_lines_above = below },
        }
      end
    end
  end

  if ctx.last then
    diagnostics[ctx.buf] = diags
    pending[ctx.buf] = nil
  end
  return marks
end

M.handler = { extends = true, parse = parse }

-- render-markdown fires on.clear right after parsing, so diagnostics are set on render, not in parse.
---@param ctx render.md.on.render.Context
function M.render(ctx)
  vim.diagnostic.set(ns, ctx.buf, diagnostics[ctx.buf] or {})
end

---@param ctx render.md.on.render.Context
function M.clear(ctx)
  vim.diagnostic.reset(ns, ctx.buf)
end

return M
