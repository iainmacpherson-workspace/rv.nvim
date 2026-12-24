-- Compares old and new lines, and draws old lines as virtual lines with the
-- colors of their language.
local M = {}

local WORD = '[%w_\128-\255]'

--- Compares two lists of texts. Returns the places that are different.
local function diff(a, b)
  --- Returns the list as one text with a line for each entry.
  local function text(list)
    return #list > 0 and table.concat(list, '\n') .. '\n' or ''
  end
  return vim.diff(text(a), text(b), { result_type = 'indices' })
end

--- Splits a line into words and other characters. Also returns where each
--- starts.
local function tokens(line)
  local out, starts, pos = {}, { 0 }, 0
  while pos < #line do
    local token = line:match('^' .. WORD .. '+', pos + 1) or line:sub(pos + 1, pos + 1)
    pos = pos + #token
    out[#out + 1], starts[#starts + 1] = token, pos
  end
  return out, starts
end

--- Returns how many bytes of a text are in words. All lines of code have the
--- same brackets and spaces, so only words show if two lines are similar.
local function word_bytes(text)
  return #text:gsub('[^%w_\128-\255]', '')
end

--- Compares two lines. Returns the parts that are different, as lists of {
--- from, to }, and how much is the same. If less than half of the words are the
--- same, it returns nil.
local function compare_lines(old, new)
  local a, a_starts = tokens(old)
  local b, b_starts = tokens(new)
  local changed = 0
  --- Adds the part of a line with the tokens from first on.
  local function add(parts, line, starts, first, count)
    if count > 0 then
      local from, to = starts[first], starts[first + count]
      local text = line:sub(from + 1, to)
      changed = changed + word_bytes(text)
      if text:match('%S') then -- without the spaces around it
        from, to = from + #text:match('^%s*'), to - #text:match('%s*$')
      end
      parts[#parts + 1] = { from, to }
    end
  end
  local old_parts, new_parts = {}, {}
  for _, h in ipairs(diff(a, b)) do
    add(old_parts, old, a_starts, h[1], h[2])
    add(new_parts, new, b_starts, h[3], h[4])
  end
  local total = word_bytes(old) + word_bytes(new)
  local alike = total > 0 and 1 - changed / total or 0
  return alike >= 0.5 and { alike = alike, old = old_parts, new = new_parts } or nil
end

--- Compares the lines of a change. Returns the parts that are different, for
--- each old line and for each new line. A line without an entry has no
--- counterpart: all of it is old or new.
---@param old string[]
---@param new string[]
---@return table<integer, integer[][]> old_parts
---@return table<integer, integer[][]> new_parts
function M.compare(old, new)
  if #old * #new > 10000 then
    return {}, {} -- too slow
  end
  -- best[i][j]: the most that the lines from i and j on have in common.
  local best, found = {}, {}
  for i = #old + 1, 1, -1 do
    best[i], found[i] = {}, {}
    for j = #new + 1, 1, -1 do
      best[i][j] = 0
      if i <= #old and j <= #new then
        local pair = compare_lines(old[i], new[j])
        found[i][j] = pair
        best[i][j] = math.max(best[i + 1][j], best[i][j + 1], pair and pair.alike + best[i + 1][j + 1] or 0)
      end
    end
  end
  local old_parts, new_parts, i, j = {}, {}, 1, 1
  while i <= #old and j <= #new do
    local pair = found[i][j]
    if pair and best[i][j] == pair.alike + best[i + 1][j + 1] then
      old_parts[i], new_parts[j] = pair.old, pair.new
      i, j = i + 1, j + 1
    elseif best[i][j] == best[i + 1][j] then
      i = i + 1
    else
      j = j + 1
    end
  end
  return old_parts, new_parts
end

--- Returns the syntax highlights of the old and the new lines: captures[change
--- id][line] is a list of { from, to, group }.
---@param buf integer
---@param changes rv.Change[]
---@return table old
---@return table new
function M.captures(buf, changes)
  local old_found, new_found = {}, {}
  local lang = vim.treesitter.language.get_lang(vim.bo[buf].filetype)
  local query = lang and vim.treesitter.language.add(lang) and vim.treesitter.query.get(lang, 'highlights')
  if not query or vim.api.nvim_buf_line_count(buf) > 10000 then -- too slow
    return old_found, new_found
  end

  --- Returns the highlights from the line first to the line before last.
  local function captures(root, source, first, last)
    local by_line = {}
    for id, node in query:iter_captures(root, source, first, last) do
      local name = query.captures[id]
      if name ~= 'spell' and name ~= 'nospell' and name:sub(1, 1) ~= '_' then
        local group = name:match('^comment') and 'RvCodeComment' or '@' .. name .. '.' .. lang
        local r1, c1, r2, c2 = node:range()
        for row = math.max(r1, first), math.min(r2, last - 1) do
          local i = row - first + 1
          by_line[i] = by_line[i] or {}
          table.insert(by_line[i], { row == r1 and c1 or 0, row == r2 and c2 or math.huge, group })
        end
      end
    end
    return by_line
  end

  -- To understand old lines, the parser needs the complete old file.
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local old, rows, next_line = {}, {}, 0
  for _, c in ipairs(changes) do
    vim.list_extend(old, lines, next_line + 1, c.start)
    rows[c.id] = #old
    vim.list_extend(old, c.old)
    next_line = c.stop
  end
  vim.list_extend(old, lines, next_line + 1)

  local text = table.concat(old, '\n')
  local tree = vim.treesitter.get_string_parser(text, lang):parse()[1]
  local new_tree = vim.treesitter.get_parser(buf, lang):parse()[1]
  for _, c in ipairs(changes) do
    old_found[c.id] = captures(tree:root(), text, rows[c.id], rows[c.id] + #c.old)
    new_found[c.id] = captures(new_tree:root(), buf, c.start, c.stop)
  end
  return old_found, new_found
end

--- Returns one old line as virtual text, wide enough for the whole window.
---@param line string
---@param captures? table[]
---@param parts? integer[][] the parts that changed, or nil if the whole line is old
---@param tabstop integer
---@return table[] chunks
function M.virtual_line(line, captures, parts, tabstop)
  local base = parts and 'RvDeleteLine' or 'RvDelete'
  local cuts = { [0] = true, [#line] = true }
  for _, list in ipairs({ captures or {}, parts or {} }) do
    for _, r in ipairs(list) do
      cuts[math.min(r[1], #line)] = true
      cuts[math.min(r[2], #line)] = true
    end
  end
  local points = vim.tbl_keys(cuts)
  table.sort(points)

  local chunks, width = {}, 0
  for i = 1, #points - 1 do
    local from, to = points[i], points[i + 1]
    local groups = { base }
    for _, r in ipairs(captures or {}) do
      if r[1] <= from and to <= r[2] then
        groups[2] = r[3] -- a later capture is more specific
      end
    end
    for _, r in ipairs(parts or {}) do
      if r[1] <= from and to <= r[2] then
        groups[#groups + 1] = line:sub(r[1] + 1, r[2]):match('%S') and 'RvDeleteText' or 'RvDelete'
      end
    end
    local text = line:sub(from + 1, to):gsub('[^\t]*\t', function(part)
      part = part:sub(1, -2)
      local column = width + vim.fn.strdisplaywidth(part)
      return part .. (' '):rep(tabstop - column % tabstop)
    end)
    width = width + vim.fn.strdisplaywidth(text)
    chunks[#chunks + 1] = { text, groups }
  end
  chunks[#chunks + 1] = { (' '):rep(math.max(vim.o.columns - width, 1)), base }
  return chunks
end

return M
