-- Structure-aware paste for YAML/JSON: pastes as sibling of the item under the cursor (child into an
-- empty container), converting JSON<->YAML when needed; falls back to plain p/P otherwise.
local M = {}

local specs = {
  yaml = {
    items = { block_mapping_pair = true, block_sequence_item = true },
    containers = { block_mapping = "pairs", block_sequence = "items" },
  },
  json = {
    json = true,
    items = { pair = true },
    containers = { object = "pairs", array = "items" },
  },
}
specs.jsonc = specs.json

-- Helpers ---------------------------------------------------------------------

local function getline(buf, row)
  return vim.api.nvim_buf_get_lines(buf, row, row + 1, false)[1] or ""
end

local function comment_line(l)
  return l:match("^%s*#") or l:match("^%s*//")
end

local function indent_of(buf, row, col)
  return (getline(buf, row):sub(1, col):gsub("%S", " "))
end

-- Named children of a node, without comments.
local function named(node)
  local out = {}
  for c in node:iter_children() do
    if c:named() and c:type() ~= "comment" then
      out[#out + 1] = c
    end
  end
  return out
end

-- Last row with real content. Node ranges may end at col 0 of the next line, and tree-sitter-yaml
-- puts trailing comments inside the preceding node; those belong to the next item, so skip them.
local function last_row(buf, node)
  local sr, _, er, ec = node:range()
  local r = (ec == 0 and er > sr) and er - 1 or er
  while r > sr and (comment_line(getline(buf, r)) or not getline(buf, r):match("%S")) do
    r = r - 1
  end
  return r
end

-- First row of the item including comment lines directly above it.
local function first_row(buf, node)
  local r = node:start()
  while r > 0 and comment_line(getline(buf, r - 1)) do
    r = r - 1
  end
  return r
end

-- Append a space chunk so the line reaches `width` display cells.
-- Tree-sitter targets -----------------------------------------------------------
-- A target inserts lines at `row` with `indent`; `kind` is what the container accepts.
-- JSON: `comma_at` = {row, col} to append "," to the previous item, `trailing` = pasted text needs a ",".

local function is_item(spec, node)
  if spec.items[node:type()] then
    return true
  end
  local parent = node:parent()
  return spec.json and node:named() and node:type() ~= "comment" and parent ~= nil and parent:type() == "array"
end

-- Container directly under an item (its value), or nil + whether the value is empty (`foo:`).
local function child_container(spec, item)
  local v
  if spec.json and spec.containers[item:type()] then
    v = item
  elseif item:type() == "block_sequence_item" then
    v = item:named_child(0)
  else
    v = item:field("value")[1]
    if not v then
      return nil, item:type() == "block_mapping_pair"
    end
  end
  if v and v:type() == "block_node" then
    v = v:named_child(0)
  end
  if v and spec.containers[v:type()] then
    return v, false
  end
  return nil, false
end

-- Insert as last child of container `c`.
local function append_to(spec, buf, c)
  local kind, kids = spec.containers[c:type()], named(c)
  local last = kids[#kids]
  if not spec.json then
    return { row = last_row(buf, c) + 1, indent = indent_of(buf, c:start()), kind = kind }
  end
  local cr, cc = assert(c:child(c:child_count() - 1)):start()
  if last and select(3, last:range()) == cr or c:start() == cr then
    return nil -- shortcut: single-line containers are not targets
  end
  if not last then
    return { row = cr, kind = kind, indent = indent_of(buf, cr, cc) .. string.rep(" ", vim.fn.shiftwidth()) }
  end
  local _, _, er, ec = last:range()
  return { row = cr, kind = kind, indent = indent_of(buf, last:start(), select(2, last:start())), comma_at = { er, ec } }
end

-- Kind accepted by the container holding `item`, or nil when it has no parent.
local function parent_kind(spec, item)
  local p = item:parent()
  return p and spec.containers[p:type()]
end

local function after(spec, buf, item)
  local _, _, er, ec = item:range()
  local row = last_row(buf, item)
  local line = getline(buf, row)
  local rest = (row == er and line:sub(ec + 1) or ""):gsub("^%s*,?%s*", "")
  if rest ~= "" and not comment_line(rest) then
    return nil -- something else follows on the same line
  end
  local sr, sc = item:start()
  local t = { row = row + 1, indent = indent_of(buf, sr, sc), kind = parent_kind(spec, item) }
  if spec.json then
    local sibs = named(item:parent())
    if not item:equal(sibs[#sibs]) then
      t.trailing = true
    else
      -- Trailing comments were trimmed off: comma goes at the end of the last content line.
      t.comma_at = row == er and { er, ec } or { row, #(line:gsub("%s+$", "")) }
    end
  end
  return t
end

local function before(spec, buf, item)
  local sr, sc = item:start()
  if getline(buf, sr):sub(1, sc):match("%S") then
    if spec.json then
      return nil -- shortcut: JSON item sharing a line with its predecessor, can't insert above it
    end
    -- First pair after `- `: the paste takes over the `- ` and the pair moves to the next line.
    return { row = sr, indent = indent_of(buf, sr, sc), kind = parent_kind(spec, item), split = sc }
  end
  return {
    row = first_row(buf, item),
    indent = indent_of(buf, sr, sc),
    kind = parent_kind(spec, item),
    trailing = spec.json,
  }
end

-- Returns targets (child first, then each depth's sibling) and the default index.
-- `up`: insert before (child = first child, siblings = before item); else after (child = last child).
function M.targets(buf, row, col, up)
  local parser = vim.treesitter.get_parser(buf, nil, { error = false })
  local spec = parser and specs[parser:lang()]
  if not parser or not spec then
    return {}, 1
  end
  parser:parse()
  local node = vim.treesitter.get_node({ bufnr = buf, pos = { row, col }, ignore_injections = true })
  while node and not is_item(spec, node) do
    node = node:parent()
  end
  if not node then
    return {}, 1
  end

  local targets = {}
  local function add(t)
    targets[#targets + 1] = t
  end

  local c, empty = child_container(spec, node)
  if c then
    local first = up and named(c)[1]
    add(first and before(spec, buf, first) or append_to(spec, buf, c))
  elseif empty then
    local sr, sc = node:start()
    local indent = indent_of(buf, sr, sc) .. string.rep(" ", vim.fn.shiftwidth())
    add({ row = last_row(buf, node) + 1, indent = indent, kind = "any" })
  end
  local default = empty and 1 or #targets + 1
  local item = node ---@type TSNode?
  while item do
    add((up and before or after)(spec, buf, item))
    repeat
      item = item:parent()
    until not item or is_item(spec, item)
  end
  return targets, default
end

-- Register --------------------------------------------------------------------

-- Copy of `lines` without trailing blank lines and common indent.
-- shortcut: charwise yanks starting mid-line keep the wrong relative indent on the first line.
local function normalize(lines)
  local n = #lines
  while n > 0 and vim.trim(lines[n]) == "" do
    n = n - 1
  end
  local min
  for i = 1, n do
    if lines[i]:match("%S") then
      min = math.min(min or math.huge, #lines[i]:match("^%s*"))
    end
  end
  local out = {}
  for i = 1, n do
    out[i] = lines[i]:sub((min or 0) + 1)
  end
  return out
end

local yaml_wrappers = { stream = true, document = true, block_node = true, flow_node = true }
local yaml_skip = { comment = true, anchor = true, tag = true }

local function parses(text, lang)
  local root = vim.treesitter.get_string_parser(text, lang):parse()[1]:root()
  return not root:has_error() and root:named_child_count() > 0
end

-- JSON text kind: "value" (one value), "pairs" (`"k": v` fragment), "values" (`a, b` fragment), or nil.
local function json_kind(text)
  return parses(text, "json") and "value"
    or parses("{" .. text .. "}", "json") and "pairs"
    or parses("[" .. text .. "]", "json") and "values"
    or nil
end

-- YAML shape "pairs" | "items" | "scalar", or nil if not parseable.
local function yaml_shape(text)
  local n = vim.treesitter.get_string_parser(text, "yaml"):parse()[1]:root()
  if n:has_error() then
    return nil
  end
  while n and yaml_wrappers[n:type()] do
    local inner
    for c in n:iter_children() do
      if c:named() and not yaml_skip[c:type()] then
        inner = c
        break
      end
    end
    n = inner
  end
  local t = n and n:type()
  return t and (t == "block_mapping" and "pairs" or t == "block_sequence" and "items" or "scalar")
end

-- Shape of register lines when pasted into a `lang` buffer, or nil if they don't parse as `lang`.
function M.detect(lines, lang)
  local text = table.concat(lines, "\n")
  if lang == "yaml" then
    return yaml_shape(text)
  end
  local kind = json_kind(text)
  return kind and (kind == "pairs" and "pairs" or "items")
end

-- Convert lines from `src` to `dst` format with yq. `kind` is the source's json_kind / yaml_shape.
-- Fragments are wrapped for yq and unwrapped again for JSON output, so a YAML mapping becomes
-- `"k": v` pairs and a YAML list becomes comma-separated values.
local function convert(lines, src, dst, kind)
  if vim.fn.executable("yq") == 0 then
    return nil
  end
  local text = table.concat(lines, "\n")
  local wrap = src == "json" and ({ pairs = { "{", "}" }, values = { "[", "]" } })[kind]
  local args = { "yq", "-p", src, "-o", dst, "-I", tostring(vim.fn.shiftwidth()) }
  if dst == "yaml" then
    args[#args + 1] = "-P" -- block style, also for flow-style input
  end
  local res = vim.system(args, { stdin = wrap and wrap[1] .. text .. wrap[2] or text, text = true }):wait(2000)
  if res.code ~= 0 then
    return nil
  end
  local out = vim.split(res.stdout:gsub("%s+$", ""), "\n")
  local fragment = kind ~= "value" and kind ~= "scalar"
  if dst == "json" and fragment and #out >= 2 and out[1]:match("^[%[{]$") and out[#out]:match("^[%]}]$") then
    out = normalize(vim.list_slice(out, 2, #out - 1))
  end
  return out
end

-- Paste variants toggled with `f`: { label, lines, shape }. A foreign format (JSON in YAML or vice
-- versa) defaults to converted, then as-is; an escaped string literal is always last (and the only
-- one when the text doesn't parse).
function M.variants(lines, lang)
  local out = {}
  local function add(label, l)
    local shape = l and M.detect(l, lang)
    local dup = vim.iter(out):any(function(v)
      return vim.deep_equal(v.lines, l)
    end)
    if shape and not dup then
      out[#out + 1] = { label = label, lines = l, shape = shape }
    end
  end

  local text = table.concat(lines, "\n")
  local kind = json_kind(text)
  if not kind then
    -- A JSON fragment yanked with its trailing comma: drop the comma.
    local stripped = text:gsub(",%s*$", "")
    kind = json_kind(stripped)
    if kind then
      text, lines = stripped, vim.split(stripped, "\n")
    end
  end
  local src = kind and "json"
  if not src then
    kind = yaml_shape(text)
    -- Any plain text is a YAML scalar; in a JSON buffer treat it as unparsed text.
    src = kind and not (lang == "json" and kind == "scalar") and "yaml" or nil
  end
  -- A JSON string is also a valid YAML double-quoted scalar, so one encoding serves both.
  local literal = { vim.json.encode(text) }

  local conv = src and src ~= lang and convert(lines, src, lang, kind)
  if conv and vim.deep_equal(conv, lines) then
    conv, src = nil, lang -- conversion changes nothing (e.g. a plain number): treat as native
  end
  if conv then
    add(src .. " → " .. lang, conv)
  end
  if src then
    add(src == lang and "as-is" or src .. " as-is", lines)
  end
  add("literal", literal)
  return out
end

-- Register lines → body lines (relative indent) fitting target kind, or nil if incompatible.
-- `any` = value of an empty key: mapping, list or scalar on the next line.
local function shape_body(lines, shape, kind, lang)
  if kind == "any" or kind == shape then
    return lines
  end
  if lang == "yaml" and kind == "items" then
    local out = {}
    for i, l in ipairs(lines) do
      out[i] = (i == 1 and "- " or (l == "" and "" or "  ")) .. l
    end
    return out
  end
end

-- Final lines for a target (indent applied, JSON trailing comma).
local function render(body, t)
  local out = {}
  for i, l in ipairs(body) do
    out[i] = l == "" and "" or t.indent .. l
  end
  if t.trailing then
    out[#out] = out[#out] .. ","
  end
  return out
end

-- Paste -----------------------------------------------------------------------

-- Last multi-line charwise yank and the indent its first line lost (text before the start, as
-- whitespace), so `van`-style yanks dedent like whole lines. Set from TextYankPost (plugin/).
local last_yank

function M.yanked()
  local e = vim.v.event
  last_yank = nil
  if e.regtype == "v" and #e.regcontents > 1 then
    local start = vim.api.nvim_buf_get_mark(0, "[")
    last_yank = { lines = e.regcontents, indent = indent_of(0, start[1] - 1, start[2]) }
  end
end

local function fallback(reg, key)
  vim.cmd(('normal! "%s%d%s'):format(reg, vim.v.count1, key))
end

-- `want`: variant label to use (e.g. "literal"); default is the first (converted if foreign).
function M.paste(reg, up, want)
  local key = up and "P" or "p"
  local buf, win = vim.api.nvim_get_current_buf(), vim.api.nvim_get_current_win()
  local lang = vim.treesitter.language.get_lang(vim.bo[buf].filetype)
  local raw_lines, linewise = vim.fn.getreg(reg, 1, true), vim.fn.getregtype(reg) == "V"
  -- A single-line charwise yank is an inline edit: plain p/P.
  if not specs[lang] or #raw_lines == 0 or (not linewise and #raw_lines == 1 and not want) then
    return fallback(reg, key)
  end
  lang = lang == "yaml" and "yaml" or "json"

  local cur = vim.api.nvim_win_get_cursor(win)
  local line = vim.api.nvim_get_current_line()
  local col = line:sub(cur[2] + 1, cur[2] + 1):match("%S") and cur[2] or #(line:match("^%s*"))
  local targets, default = M.targets(buf, cur[1] - 1, col, up)

  -- First wanted variant with a compatible target: default (sibling), then ancestors' siblings, then child.
  local order = {}
  for i = default, #targets do
    order[#order + 1] = targets[i]
  end
  for i = 1, default - 1 do
    order[#order + 1] = targets[i]
  end
  local src = raw_lines
  if not linewise and last_yank and vim.deep_equal(raw_lines, last_yank.lines) then
    src = vim.list_extend({ last_yank.indent .. raw_lines[1] }, raw_lines, 2)
  end
  for _, v in ipairs(M.variants(normalize(src), lang)) do
    if not want or v.label == want then
      for _, t in ipairs(order) do
        local body = shape_body(v.lines, v.shape, t.kind, lang)
        if body then
          -- No-op change on the cursor line first: undo returns the cursor to where it started (as with
          -- p/P) instead of to the first changed line.
          vim.api.nvim_buf_set_text(buf, cur[1] - 1, 0, cur[1] - 1, 0, { "" })
          if t.comma_at then
            vim.api.nvim_buf_set_text(buf, t.comma_at[1], t.comma_at[2], t.comma_at[1], t.comma_at[2], { "," })
          end
          local lines, replace = render(body, t), 0
          if t.split then
            local l = getline(buf, t.row)
            lines[1] = l:sub(1, t.split) .. lines[1]:sub(#t.indent + 1)
            lines[#lines + 1] = t.indent .. l:sub(t.split + 1)
            replace = 1
          end
          vim.api.nvim_buf_set_lines(buf, t.row, t.row + replace, false, lines)
          vim.api.nvim_win_set_cursor(win, { t.row + 1, #t.indent })
          return
        end
      end
    end
  end
  fallback(reg, key)
end

return M
