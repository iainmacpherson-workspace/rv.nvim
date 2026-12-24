local config = require('rv.config')
local oldtext = require('rv.oldtext')
local review = require('rv.review')
local util = require('rv.util')

local M = {}

local ns = vim.api.nvim_create_namespace('rv')
local ns_hint = vim.api.nvim_create_namespace('rv.hint')

M.visible = true

--- Sets an extmark of the review.
local function mark(buf, line, opts)
  opts.priority = opts.priority or 90 -- below syntax, so that text keeps its color
  opts.strict = false
  opts.undo_restore = false -- otherwise an undo moves other marks to wrong lines
  local col = opts.col or 0
  opts.col = nil
  vim.api.nvim_buf_set_extmark(buf, ns, line, col, opts)
end

--- Shows a sign next to a line.
local function sign(buf, line, text, group, priority)
  mark(buf, line, { sign_text = text, sign_hl_group = group, priority = priority or 20 })
end

--- Returns the text of a comment as virtual lines.
local function comment_lines(buf, comment)
  local lines = {}
  local width = 90
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    width = math.min(width, vim.api.nvim_win_get_width(win) - vim.fn.getwininfo(win)[1].textoff - 5)
  end
  for _, text in ipairs(util.wrap(comment.text, width)) do
    lines[#lines + 1] = { { '  ┃ ', 'RvComment' }, { text, 'RvComment' } }
  end
  return lines
end

--- Shows a change: the old lines, the new lines and the signs. If the change
--- only deletes lines, it can have a comment.
local function draw_change(buf, change, comment, old_captures, new_captures, line_count)
  local added = change.stop - change.start
  local lines = vim.api.nvim_buf_get_lines(buf, change.start, change.stop, false)

  local old_parts, new_parts = oldtext.compare(change.old, lines)
  local old = {}
  for i, line in ipairs(change.old) do
    old[i] = oldtext.virtual_line(line, old_captures and old_captures[i], old_parts[i], vim.bo[buf].tabstop)
  end
  for i, text in ipairs(lines) do
    local line = change.start + i - 1
    mark(buf, line, { end_row = line + 1, hl_group = new_parts[i] and 'RvAddLine' or 'RvAdd', hl_eol = true })
    -- Neovim itself draws the syntax of new lines. Only comments need a lighter
    -- color.
    for _, r in ipairs(new_captures and new_captures[i] or {}) do
      if r[3] == 'RvCodeComment' then
        mark(buf, line, { col = r[1], end_col = math.min(r[2], #text), hl_group = r[3], priority = 129 })
      end
    end
    for _, r in ipairs(new_parts[i] or {}) do
      -- Spaces get the softer color: a block that moves to the right has many.
      local group = text:sub(r[1] + 1, r[2]):match('%S') and 'RvAddText' or 'RvAdd'
      mark(buf, line, { col = r[1], end_col = r[2], hl_group = group, priority = 130 }) -- above syntax, so that it sets the text color
    end
  end

  -- Lines at the end of the file are below the last line, because there is no
  -- line after them.
  local at_end = change.start >= line_count
  local anchor = at_end and line_count - 1 or change.start
  if comment then
    -- Neovim can mix up the order of two marks, so the comment is in the same
    -- mark as the old lines.
    vim.list_extend(old, comment_lines(buf, comment))
    sign(buf, anchor, '●', 'RvComment', 21)
  end
  if #old > 0 then
    mark(buf, anchor, { virt_lines = old, virt_lines_above = not at_end, virt_lines_overflow = 'scroll' })
  end
  if added == 0 then
    sign(buf, anchor, at_end and '▁' or '▔', 'RvSignDelete')
  end
  local group = #change.old == 0 and 'RvSignAdd' or 'RvSignChange'
  for line = change.start, math.min(change.stop, line_count) - 1 do
    sign(buf, line, '▎', group)
  end
end

--- Shows a comment below its lines.
local function draw_comment(buf, comment, line_count)
  local last = math.max(0, math.min(math.max(comment.stop, 1), line_count) - 1)
  mark(buf, last, { virt_lines = comment_lines(buf, comment), virt_lines_overflow = 'scroll', priority = 91 })
  for line = math.min(comment.start, last), last do
    sign(buf, line, '●', 'RvComment', 21)
  end
end

--- Makes old lines and comments above the first line of a file visible. Neovim
--- hides virtual lines there.
local function show_top(buf)
  local above = 0
  for _, m in ipairs(vim.api.nvim_buf_get_extmarks(buf, ns, { 0, 0 }, { 0, -1 }, { details = true })) do
    above = above + (m[4].virt_lines_above and #m[4].virt_lines or 0)
  end
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    vim.api.nvim_win_call(win, function()
      local view = vim.fn.winsaveview()
      if view.topline == 1 and view.topfill < above then
        vim.fn.winrestview({ topfill = math.min(above, vim.api.nvim_win_get_height(win) - 1) })
      end
    end)
  end
end

--- Shows the review of one buffer.
---@param buf integer
function M.draw(buf)
  if not vim.api.nvim_buf_is_loaded(buf) then
    return
  end
  local path = util.buf_path(buf)
  local file = path and review.files[path]
  -- While the agent works, the places are not correct any more.
  local shown = file and not review.working and M.visible
  if shown and vim.bo[buf].modified then
    return -- the places belong to the saved file, but the old marks move with the text
  end
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  if not shown then
    return
  end
  local line_count = vim.api.nvim_buf_line_count(buf)
  local old, new = oldtext.captures(buf, file.changes)
  local on_deletion = {} ---@type table<integer, rv.Comment> the first line: the comment
  for _, comment in ipairs(file.comments) do
    if comment.start == comment.stop then
      on_deletion[comment.start] = comment
    end
  end
  for _, change in ipairs(file.changes) do
    local comment = change.start == change.stop and on_deletion[change.start] or nil
    if comment then
      on_deletion[change.start] = nil
    end
    draw_change(buf, change, comment, old[change.id], new[change.id], line_count)
  end
  for _, comment in ipairs(file.comments) do
    if comment.start < comment.stop or on_deletion[comment.start] then
      draw_comment(buf, comment, line_count)
    end
  end
  show_top(buf)
end

--- Shows the review in all buffers.
function M.draw_all()
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    M.draw(buf)
  end
  M.hint()
end

local hint_buf

--- Shows the position and the keys at the change under the cursor.
---@param win? integer another window than the current one: the keys do not work there
function M.hint(win)
  if hint_buf and vim.api.nvim_buf_is_valid(hint_buf) then
    vim.api.nvim_buf_clear_namespace(hint_buf, ns_hint, 0, -1)
  end
  local current = vim.api.nvim_get_current_win()
  win = win or current
  local buf = vim.api.nvim_win_get_buf(win)
  if not config.options.hints or not M.visible or review.working or not next(review.files) then
    return
  end
  local path = util.buf_path(buf)
  local line, line_count = vim.api.nvim_win_get_cursor(win)[1] - 1, vim.api.nvim_buf_line_count(buf)
  local change = path and not vim.bo[buf].modified and review.change_at(path, line, line_count)
  if not change then
    return
  end
  local all = review.changes()
  local index = 0
  for i, c in ipairs(all) do
    index = c.id == change.id and i or index
  end
  local chunks = { { (' %d/%d '):format(index, #all), 'RvHint' } }
  for _, action in ipairs({ 'accept', 'revert', 'comment' }) do
    local key = util.key(action)
    if key and win == current then
      vim.list_extend(chunks, { { ' ' .. key, 'RvHintKey' }, { ' ' .. action .. ' ', 'RvHint' } })
    end
  end
  hint_buf = buf
  vim.api.nvim_buf_set_extmark(buf, ns_hint, math.min(change.start, line_count - 1), 0, {
    virt_text = chunks,
    virt_text_pos = 'eol_right_align',
    hl_mode = 'combine',
    priority = 200,
  })
end

--- Hides or shows the review in the code.
function M.toggle()
  M.visible = not M.visible
  M.draw_all()
  util.notify(M.visible and 'The review is visible.' or 'The review is hidden.')
end

return M
