-- The list of all changes, next to the code. The code window follows the cursor
-- in the list.
local actions = require('rv.actions')
local comment = require('rv.comment')
local config = require('rv.config')
local render = require('rv.render')
local review = require('rv.review')
local server = require('rv.server')
local util = require('rv.util')
local window = require('rv.window')

local M = {}

local ns = vim.api.nvim_create_namespace('rv.panel')
local buf ---@type integer?
local items = {} -- line: { file?, change?, comment? }

--- Returns the window of the list, or nil.
local function panel_win()
  local win = buf and vim.fn.bufwinid(buf) or -1
  return win ~= -1 and win or nil
end

--- Reports whether the user is in the list.
---@return boolean
function M.is_current()
  return buf == vim.api.nvim_get_current_buf()
end

--- Returns the first line with text, to say what a change is about.
local function summary(change, lines)
  for _, line in ipairs(vim.list_extend(vim.list_slice(lines, change.start + 1, change.stop), change.old)) do
    if line:match('%S') then
      return (vim.trim(line):gsub('%s+', ' '))
    end
  end
  return '(empty)'
end

local HELP = {
  { 'goto', 'go to the code' },
  { 'accept', 'accept (on a file: all)' },
  { 'revert', 'revert (on a file: all)' },
  { 'comment', 'comment' },
  { 'delete_comment', 'delete a comment' },
  { 'submit', 'submit to the agent' },
  { 'panel', 'close' },
}

--- Builds the text: lines of { text, group } chunks, and what each line is.
local function build(width)
  local lines, meaning = {}, {}
  --- Adds a line and what it is.
  local function add(chunks, item)
    lines[#lines + 1] = chunks
    meaning[#lines] = item
  end
  --- Adds a text that can need more than one line.
  local function message(text, group)
    for _, line in ipairs(util.wrap(text, width - 2)) do
      add({ { ' ' .. line, group or 'RvHint' } })
    end
  end

  if not server.running() then
    message('rv does not run.', 'DiagnosticWarn')
    message(server.problem)
    return lines, meaning
  end
  if review.working then
    message('The agent works.', 'Title')
    message('The review opens when it stops.')
    return lines, meaning
  end

  local files = review.sorted_files()
  if #files == 0 and #review.not_reviewable == 0 then
    message('Nothing to review.', 'Title')
    message('Changes appear here when the agent stops.')
    return lines, meaning
  end
  for i, file in ipairs(files) do
    if i > 1 then
      add({})
    end
    local relative = vim.fs.relpath(server.root, file.path) or file.path
    local folder = vim.fs.dirname(relative)
    add({
      { ' ' .. vim.fs.basename(relative), 'Directory' },
      { folder ~= '.' and '  ' .. folder or '', 'Comment' },
      { file.created and '  new file' or '', 'RvSignAdd' },
    }, { file = file, key = file.path })

    local text = vim.fn.filereadable(file.path) == 1 and vim.fn.readfile(file.path) or {}
    local entries = {}
    for _, c in ipairs(file.changes) do
      entries[#entries + 1] = { line = c.start, change = c, key = c.id }
    end
    for _, c in ipairs(file.comments) do
      entries[#entries + 1] = { line = math.max(c.stop - 1, 0), comment = c, key = c.path .. ':' .. c.start }
    end
    table.sort(entries, function(a, b)
      if a.line ~= b.line then
        return a.line < b.line
      end
      return a.change ~= nil and b.change == nil
    end)
    for _, e in ipairs(entries) do
      if e.change then
        local c = e.change
        local kind = #c.old == 0 and { '+', 'RvSignAdd' }
          or c.start == c.stop and { '-', 'RvSignDelete' }
          or { '~', 'RvSignChange' }
        add({
          { ('%5d '):format(c.start + 1), 'LineNr' },
          kind,
          { ' ' .. summary(c, text), c.start == c.stop and 'RvHint' or 'Normal' },
        }, e)
      else
        local first = vim.split(e.comment.text, '\n', { plain = true })[1]
        add({ { ('%5d '):format(e.line + 1), 'LineNr' }, { '┃ ' .. first, 'RvComment' } }, e)
      end
    end
  end
  if #review.not_reviewable > 0 then
    add({})
    message('Not in the review:', 'DiagnosticWarn')
    for _, file in ipairs(review.not_reviewable) do
      message(('%s: %s'):format(vim.fs.relpath(server.root, file.path) or file.path, file.reason))
    end
  end

  add({})
  local column, chunks = 32, {}
  local per_line = math.max(math.floor(width / column), 1)
  for _, h in ipairs(HELP) do
    local key = util.key(h[1], buf)
    if key then
      if #chunks == 2 * per_line then
        add(chunks)
        chunks = {}
      end
      key = (' %s '):format(key)
      vim.list_extend(chunks, { { key, 'RvHintKey' }, { (' %-' .. column - #key - 1 .. 's'):format(h[2]), 'RvHint' } })
    end
  end
  add(chunks)
  return lines, meaning
end

--- Returns the text above the list.
local function title()
  local text = '%#Title# Review'
  if not review.working and #review.changes() > 0 then
    text = text .. '  %#RvHint#' .. review.summary()
  end
  return text
end

local preview
local origin ---@type { win: integer, buf: integer, view: table }? where the user opened the list

--- Returns the entry under the cursor. The list must be the current window.
local function item_here()
  return items[vim.api.nvim_win_get_cursor(0)[1]]
end

--- Returns the nearest row with an entry, from a row on in one direction.
local function find_row(row, step)
  while row >= 1 and row <= vim.api.nvim_buf_line_count(buf) do
    if items[row] then
      return row
    end
    row = row + step
  end
end

--- Draws the list again. The cursor stays on its entry, or goes to the change
--- that takes its place.
---@param key? any go to this entry
function M.draw(key)
  local win = panel_win()
  if not win then
    return
  end
  local row = vim.api.nvim_win_get_cursor(win)[1]
  key = key or (items[row] or {}).key
  local lines
  lines, items = build(vim.api.nvim_win_get_width(win))

  local text = vim.tbl_map(function(chunks)
    return table.concat(vim.tbl_map(function(c) return c[1] end, chunks))
  end, lines)
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, text)
  vim.bo[buf].modifiable = false
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  for i, chunks in ipairs(lines) do
    local col = 0
    for _, c in ipairs(chunks) do
      if c[2] and #c[1] > 0 then
        vim.api.nvim_buf_set_extmark(buf, ns, i - 1, col, { end_col = col + #c[1], hl_group = c[2] })
      end
      col = col + #c[1]
    end
  end
  vim.wo[win].winbar = title()

  local target
  for i, item in pairs(items) do
    if item.key == key then
      target = i
    end
  end
  local moved = not target
  if moved then
    -- The nearest entry below, or else the last one. It must not be a file,
    -- because one more key would decide about all its changes.
    for i = 1, #lines do
      if items[i] and not items[i].file and (not target or target < row) then
        target = i
      end
    end
  end
  vim.api.nvim_win_set_cursor(win, { target or 1, 0 })
  -- The code follows, even if another entry is now on the same line.
  if moved and win == vim.api.nvim_get_current_win() then
    preview()
  end
end

local last_row = 1

--- Moves the cursor over lines that are not an entry, in the same direction.
local function skip()
  local row = vim.api.nvim_win_get_cursor(0)[1]
  local step = row < last_row and -1 or 1
  last_row = find_row(row, step) or find_row(row, -step) or row
  if last_row ~= row then
    vim.api.nvim_win_set_cursor(0, { last_row, 0 })
  end
end

--- Shows the entry under the cursor in the code window, and returns that
--- window.
function preview()
  local item = item_here()
  local place = item and (item.change or item.comment or item.file.changes[1])
  if place and not review.working then
    local win = window.show(place)
    render.hint(win)
    return win
  end
end

--- Returns the change under the cursor, or all changes of the file there.
local function changes_here()
  local item = item_here()
  if item and item.change then
    return { item.change }
  elseif item and item.file then
    return item.file.changes
  end
  return {}
end

--- Returns all changes of the file that the entry under the cursor belongs to.
local function file_changes()
  local item = item_here()
  local place = item and (item.change or item.comment or item.file)
  return place and review.files[place.path].changes or {}
end

--- Accepts the change under the cursor, or all changes of the file there.
function M.accept() actions.accept_changes(changes_here(), true) end

--- Reverts the change under the cursor, or all changes of the file there.
function M.revert() actions.revert_changes(changes_here(), true) end

--- Accepts all changes in the file of the entry.
function M.accept_file() actions.accept_changes(file_changes(), true) end

--- Reverts all changes in the file of the entry.
function M.revert_file() actions.revert_changes(file_changes(), true) end

--- Goes to the entry in the code.
function M.goto_code()
  local win = preview()
  if win then
    origin = nil
    vim.api.nvim_set_current_win(win)
  end
end

--- Opens the window to write a comment on the entry.
function M.comment()
  local item = item_here()
  local place = item and (item.comment or item.change)
  local win = place and preview()
  if win and item.change and place.start == place.stop then
    -- Deleted lines: the comment belongs to the line below them, or to the
    -- last.
    local first = math.min(place.start, vim.api.nvim_buf_line_count(vim.api.nvim_win_get_buf(win)) - 1)
    place = { path = place.path, start = first, stop = first + 1 }
  end
  if win then
    comment.open(win, place)
  end
end

--- Deletes the comment under the cursor.
function M.delete_comment()
  local item = item_here()
  if item and item.comment then
    comment.delete(item.comment)
  end
end

local SPLIT = {
  left = 'topleft vsplit',
  right = 'botright vsplit',
  top = 'topleft split',
  bottom = 'botright split',
}

--- Opens the list, or goes to it.
function M.open()
  local win = panel_win()
  if win then
    return vim.api.nvim_set_current_win(win)
  end
  origin = { win = vim.api.nvim_get_current_win(), buf = vim.api.nvim_get_current_buf(), view = vim.fn.winsaveview() }
  local path, line = util.buf_path(0) or '', vim.api.nvim_win_get_cursor(0)[1] - 1
  local change = review.change_at(path, line, vim.api.nvim_buf_line_count(0)) or window.next_change(path, line)
  if not (buf and vim.api.nvim_buf_is_valid(buf)) then
    buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_name(buf, 'rv://review')
    vim.bo[buf].modifiable = false
    vim.api.nvim_create_autocmd('CursorMoved', {
      buffer = buf,
      nested = true, -- a file that opens needs its own events, for example for syntax
      callback = function()
        skip()
        preview()
      end,
    })
  end
  local opts = config.options.panel
  local beside = opts.position == 'left' or opts.position == 'right'
  vim.cmd(SPLIT[opts.position])
  win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(win, buf)
  if beside then
    vim.api.nvim_win_set_width(win, math.min(opts.width, math.floor(vim.o.columns * 0.4)))
  else
    vim.api.nvim_win_set_height(win, math.min(opts.height, math.floor(vim.o.lines * 0.4)))
  end
  for option, value in pairs({
    number = false, relativenumber = false, signcolumn = 'no', foldcolumn = '0', wrap = false, list = false,
    spell = false, cursorline = true, winfixwidth = beside, winfixheight = not beside, winfixbuf = true, statuscolumn = '', colorcolumn = '', fillchars = 'eob: ',
  }) do
    vim.api.nvim_set_option_value(option, value, { win = win, scope = 'local' })
  end
  -- This sets the keys. It comes last, so that the user can change all of the
  -- above.
  vim.bo[buf].filetype = 'rvpanel'
  M.draw(change and change.id)
  preview()
end

--- Closes the list. From inside the list, the user comes back to the place
--- where they opened it.
function M.close()
  local win = panel_win()
  if not win or #vim.api.nvim_tabpage_list_wins(0) == 1 then
    return
  end
  local back = win == vim.api.nvim_get_current_win() and origin
  vim.api.nvim_win_close(win, true)
  if back and vim.api.nvim_win_is_valid(back.win) and vim.api.nvim_buf_is_valid(back.buf) then
    vim.api.nvim_set_current_win(back.win)
    vim.api.nvim_win_set_buf(back.win, back.buf)
    vim.fn.winrestview(back.view)
    render.hint()
  end
end

--- Opens or closes the list.
function M.toggle()
  if panel_win() then
    M.close()
  else
    M.open()
  end
end

return M
