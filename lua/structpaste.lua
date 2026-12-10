-- Structure-aware paste for YAML/JSON: pick depth (child/sibling/ancestor) with a highlighted preview.
local M = {}

local ns = vim.api.nvim_create_namespace("structpaste")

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
local function pad(chunks, width, hl)
  local used = 0
  for _, ch in ipairs(chunks) do
    used = used + vim.fn.strdisplaywidth(ch[1])
  end
  chunks[#chunks + 1] = { string.rep(" ", math.max(width - used, 0)), hl }
  return chunks
end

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

local function key_text(buf, item)
  local key = item:field("key")[1]
  if key then
    return (vim.treesitter.get_node_text(key, buf):gsub('^"(.*)"$', "%1"))
  end
  return vim.trim(vim.treesitter.get_node_text(item, buf):match("^[^\n]*")):sub(1, 20)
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
    return nil -- shortcut: item starts mid-line (e.g. first pair after `- `), can't insert above it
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
  -- `owner` is the item the target is described by and anchored to.
  local function add(t, pos, owner)
    if t then
      t.pos, t.name, t.anchor = pos, key_text(buf, owner), { first_row(buf, owner), last_row(buf, owner) }
      targets[#targets + 1] = t
    end
  end

  local c, empty = child_container(spec, node)
  if c then
    local first = up and named(c)[1]
    add(first and before(spec, buf, first) or append_to(spec, buf, c), "child of", node)
  elseif empty then
    local sr, sc = node:start()
    local indent = indent_of(buf, sr, sc) .. string.rep(" ", vim.fn.shiftwidth())
    add({ row = last_row(buf, node) + 1, indent = indent, kind = "any" }, "child of", node)
  end
  local default = empty and 1 or #targets + 1
  local item = node ---@type TSNode?
  while item do
    add((up and before or after)(spec, buf, item), up and "before" or "after", item)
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

-- Preview ---------------------------------------------------------------------

local function setup_hl()
  local function get(name)
    return vim.api.nvim_get_hl(0, { name = name, link = false })
  end
  local dim, visual, tab = get("Comment").fg, get("Visual").bg, get("TabLine")
  for name, val in pairs({
    StructPasteAdd = { bg = get("DiffAdd").bg }, -- inserted lines
    StructPasteAnchor = { bg = visual }, -- item the paste is relative to
    StructPasteAnchorNote = { bg = visual, fg = dim, italic = true }, -- "← comma added"
    -- Title bar recedes: subtle background, Comment colour; keys as keycaps, target name stands out.
    StructPasteBar = { bg = get("CursorLine").bg or get("StatusLineNC").bg, fg = dim, italic = true },
    StructPasteBarKey = { bg = visual, fg = dim },
    StructPasteTargetTitle = { bg = tab.bg or get("StatusLine").bg, fg = tab.fg or dim },
    StructPasteCursor = { blend = 100, nocombine = true }, -- TUI hides the cursor at blend=100
  }) do
    vim.api.nvim_set_hl(0, name, val)
  end
end
setup_hl()
vim.api.nvim_create_autocmd(
  "ColorScheme",
  { group = vim.api.nvim_create_augroup("structpaste_hl", {}), callback = setup_hl }
)

local hl_skip = { spell = true, nospell = true, conceal = true }

-- Syntax-highlighted virt line chunks on the StructPasteAdd background.
-- JSON fragments are wrapped (`{` for pairs, `[` for items) so keys parse; rows shift by one.
local function highlight(lines, lang, shape)
  local wrap = lang == "json" and (shape == "pairs" and { "{", "}" } or { "[", "]" })
  local src = wrap and table.concat({ wrap[1], table.concat(lines, "\n"), wrap[2] }, "\n") or table.concat(lines, "\n")
  local off = wrap and 1 or 0
  local hl = {}
  for i = 1, #lines do
    hl[i] = {}
  end
  local query = vim.treesitter.query.get(lang, "highlights")
  if query then
    local tree = vim.treesitter.get_string_parser(src, lang):parse()[1]
    for id, node in query:iter_captures(tree:root(), src) do
      local name = query.captures[id]
      if not name:match("^_") and not hl_skip[name] then
        local sr, sc, er, ec = node:range()
        sr, er = sr - off, er - off
        for r = math.max(sr, 0), math.min(er, #lines - 1) do
          for c = (r == sr and sc or 0), (r == er and ec or #lines[r + 1]) - 1 do
            hl[r + 1][c] = "@" .. name .. "." .. lang
          end
        end
      end
    end
  end
  local out = {}
  for i, line in ipairs(lines) do
    local chunks, cur, start = {}, nil, 0
    for c = 0, #line do
      local g = c < #line and hl[i][c] or false
      if c == #line or g ~= cur then
        if c > start then
          chunks[#chunks + 1] = { line:sub(start + 1, c), { cur or "Normal", "StructPasteAdd" } }
        end
        cur, start = g, c
      end
    end
    out[i] = chunks
  end
  return out
end

-- `key` (p/P) confirms; `f` is only listed when there's more than one variant.
local function title_bar(t, idx, n, variant, can_format, key, width)
  local bar = {
    { " 󰆒 ", "StructPasteBar" },
    { t.pos .. " ", "StructPasteBar" },
    { " " .. t.name .. " ", "StructPasteTargetTitle" },
    { ("  %d/%d · %s   "):format(idx, n, variant), "StructPasteBar" },
  }
  for _, k in ipairs({ { key, "paste" }, { "<Tab>", "move" }, { "f", "format" }, { "<Esc>", "cancel" } }) do
    if k[1] ~= "f" or can_format then
      vim.list_extend(bar, { { " " .. k[1] .. " ", "StructPasteBarKey" }, { " " .. k[2] .. "  ", "StructPasteBar" } })
    end
  end
  return pad(bar, width, "StructPasteBar")
end

-- Park the (hidden) cursor where the virt lines hang (below row-1, or above row 0), then scroll
-- down until that row plus its `n` virtual lines fit in the window.
local function scroll_into_view(win, row, n)
  local attach = math.max(row - 1, 0)
  vim.api.nvim_win_set_cursor(win, { attach + 1, 0 })
  if row == 0 then
    return vim.fn.winrestview({ topline = 1, topfill = n })
  end
  local h = vim.api.nvim_win_get_height(win)
  local top = math.min(vim.fn.line("w0", win), attach + 1)
  -- text_height counts virt lines as filler of the *next* row, so add them explicitly.
  while top < attach + 1 and vim.api.nvim_win_text_height(win, { start_row = top - 1, end_row = attach }).all + n > h do
    top = top + 1
  end
  vim.fn.winrestview({ topline = top })
end

-- Hide cursor, cursorline, window matches (e.g. cursorword) and treesitter-context's sticky header
-- (it doesn't update during the getcharstr loop). Returns a function restoring all of it plus the view.
local function suspend_ui()
  local guicursor, matches, cursorline, view =
    vim.o.guicursor, vim.fn.getmatches(), vim.wo.cursorline, vim.fn.winsaveview()
  local tsc = package.loaded["treesitter-context"]
  local tsc_on = tsc and tsc.enabled()
  vim.o.guicursor = "a:StructPasteCursor"
  vim.fn.clearmatches()
  vim.wo.cursorline = false
  if tsc_on then
    tsc.disable()
  end
  return function()
    vim.o.guicursor = guicursor
    vim.fn.setmatches(matches)
    vim.wo.cursorline = cursorline
    vim.fn.winrestview(view)
    if tsc_on then
      tsc.enable()
    end
  end
end

-- Paste flow ------------------------------------------------------------------

local function fallback(reg, key)
  vim.cmd(('normal! "%s%d%s'):format(reg, vim.v.count1, key))
end

function M.paste(reg, up)
  local key = up and "P" or "p"
  local buf, win = vim.api.nvim_get_current_buf(), vim.api.nvim_get_current_win()
  local lang = vim.treesitter.language.get_lang(vim.bo[buf].filetype)
  local raw_lines, linewise = vim.fn.getreg(reg, 1, true), vim.fn.getregtype(reg) == "V"
  if not specs[lang] or #raw_lines == 0 then
    return fallback(reg, key)
  end
  lang = lang == "yaml" and "yaml" or "json"
  local lines = normalize(raw_lines)

  local cur = vim.api.nvim_win_get_cursor(win)
  local line = vim.api.nvim_get_current_line()
  local col = line:sub(cur[2] + 1, cur[2] + 1):match("%S") and cur[2] or #(line:match("^%s*"))
  local all, default = M.targets(buf, cur[1] - 1, col, up)

  -- Each variant gets its own compatible targets (copies with `body` and original index `i`);
  -- variants without any are dropped.
  local variants = {}
  for _, v in ipairs(M.variants(lines, lang)) do
    v.targets = {}
    for i, t in ipairs(all) do
      local body = shape_body(v.lines, v.shape, t.kind, lang)
      if body then
        v.targets[#v.targets + 1] = vim.tbl_extend("force", t, { body = body, i = i })
      end
    end
    if #v.targets > 0 then
      variants[#variants + 1] = v
    end
  end
  -- Raw = plain p/P, always last. Linewise: lines below/above the cursor line as-is.
  -- shortcut: charwise preview = first line inline at the cursor, the rest as lines below; blockwise
  -- registers are previewed the same way (commit is always the real p/P, so only the preview is approximate).
  local char = vim.fn.strcharpart(line:sub(cur[2] + 1), 0, 1)
  variants[#variants + 1] = {
    label = "raw",
    targets = {
      {
        raw = true,
        pos = up and "before" or "after",
        name = "cursor",
        i = 0,
        indent = "",
        body = linewise and raw_lines or vim.list_slice(raw_lines, 2),
        row = (linewise and up) and cur[1] - 1 or cur[1],
        inline = not linewise and { cur[1] - 1, up and cur[2] or cur[2] + #char, raw_lines[1] } or nil,
      },
    },
  }

  -- Default variant: raw for a single-line charwise yank (inline edit), else the first one.
  local vi = (not linewise and #raw_lines == 1) and #variants or 1
  -- Target index in the current variant: same original target as `prev` if it fits, else the
  -- default (first compatible at or after the wanted one).
  local function pick(prev)
    local ts = variants[vi].targets
    for k, t in ipairs(ts) do
      if t.i == prev then
        return k
      end
    end
    for k, t in ipairs(ts) do
      if t.i >= default then
        return k
      end
    end
    return #ts
  end
  local idx = pick(nil)

  local function show()
    vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    local v = variants[vi]
    local targets, t = v.targets, v.targets[idx]
    if t.comma_at then
      -- JSON comma on an existing line: inline "," + ghost note at EOL, both on the anchor background.
      vim.api.nvim_buf_set_extmark(buf, ns, t.comma_at[1], t.comma_at[2], {
        virt_text = { { ",", { "@punctuation.delimiter.json", "StructPasteAnchor" } } },
        virt_text_pos = "inline",
      })
      vim.api.nvim_buf_set_extmark(buf, ns, t.comma_at[1], 0, {
        virt_text = { { "  ← comma added ", "StructPasteAnchorNote" } },
        virt_text_pos = "eol",
      })
    end

    if t.inline then
      local irow, icol, itext = unpack(t.inline)
      vim.api.nvim_buf_set_extmark(
        buf,
        ns,
        irow,
        icol,
        { virt_text = highlight({ itext }, lang)[1], virt_text_pos = "inline" }
      )
    end

    local width = vim.api.nvim_win_get_width(win) - vim.fn.getwininfo(win)[1].textoff
    local virt = highlight(render(t.body, t), lang, v.shape)
    for _, chunks in ipairs(virt) do
      pad(chunks, width, "StructPasteAdd")
    end
    -- Title bar on the side away from the anchor: top for P (before), bottom for p (after) and inline.
    local bar = title_bar(t, idx, #targets, v.label, #variants > 1, key, width)
    table.insert(virt, (up and not t.inline) and 1 or #virt + 1, bar)
    vim.api.nvim_buf_set_extmark(
      buf,
      ns,
      math.max(t.row - 1, 0),
      0,
      { virt_lines = virt, virt_lines_above = t.row == 0 }
    )
    scroll_into_view(win, t.row, #virt)

    if t.anchor then
      vim.api.nvim_buf_set_extmark(
        buf,
        ns,
        t.anchor[1],
        0,
        { end_row = t.anchor[2] + 1, hl_group = "StructPasteAnchor", hl_eol = true, priority = 210 }
      )
    end
    vim.cmd.redraw()
  end

  local tab, stab = vim.keycode("<Tab>"), vim.keycode("<S-Tab>")
  local restore = suspend_ui()
  local ok, ch = pcall(function()
    while true do
      show()
      local c = vim.fn.getcharstr()
      local n = #variants[vi].targets
      if c == tab then
        idx = idx % n + 1
      elseif c == stab then
        idx = (idx - 2) % n + 1
      elseif c == "f" then
        local prev = variants[vi].targets[idx].i
        vi = vi % #variants + 1 -- no-op with a single variant
        idx = pick(prev)
      else
        return c
      end
    end
  end)
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  restore()
  if not ok or ch ~= key then
    return
  end

  local t = variants[vi].targets[idx]
  if t.raw then
    return fallback(reg, key)
  end
  if t.comma_at then
    vim.api.nvim_buf_set_text(buf, t.comma_at[1], t.comma_at[2], t.comma_at[1], t.comma_at[2], { "," })
  end
  vim.api.nvim_buf_set_lines(buf, t.row, t.row, false, render(t.body, t))
  vim.api.nvim_win_set_cursor(win, { t.row + 1, #t.indent })
end

return M
