local render = require('rv.render')
local review = require('rv.review')
local util = require('rv.util')

local M = {}

--- Returns a window for code: the current one, the last one, or any other.
local function code_window()
  --- Reports whether a window can show code.
  local function usable(win)
    return vim.api.nvim_win_get_config(win).relative == ''
      and vim.bo[vim.api.nvim_win_get_buf(win)].buftype == ''
      and not vim.wo[win].winfixbuf
  end
  local candidates = { vim.api.nvim_get_current_win(), vim.fn.win_getid(vim.fn.winnr('#')) }
  vim.list_extend(candidates, vim.api.nvim_tabpage_list_wins(0))
  for _, win in ipairs(candidates) do
    if usable(win) then
      return win
    end
  end
end

--- Scrolls so that a number of screen lines above and below the cursor line is
--- visible.
local function reveal(above, below)
  local height = vim.api.nvim_win_get_height(0)
  local row = vim.fn.winline()
  if row - 1 >= above and row + below <= height then
    return
  end
  vim.cmd('normal! zz')
  row = vim.fn.winline()
  if row - 1 < above or row + below > height then
    -- Too large for the middle: start a few lines above the old lines.
    local context = math.max(0, math.min(3, height - above - below - 1))
    vim.cmd('normal! zt')
    vim.cmd(('exe "normal! %d\\<C-y>"'):format(math.max(math.min(above + context, height - 2), 1)))
  end
end

--- Shows a place in a window for code, and returns that window. The current
--- window stays the same.
---@param place rv.Place|rv.Change
---@return integer win
function M.show(place)
  local win = code_window()
  if not win then
    local current = vim.api.nvim_get_current_win()
    vim.cmd('leftabove vnew')
    win = vim.api.nvim_get_current_win()
    vim.bo.bufhidden = 'wipe'
    vim.api.nvim_set_current_win(current)
  end
  local buf = util.loaded_buf(place.path) or vim.fn.bufadd(place.path)
  vim.api.nvim_win_call(win, function()
    vim.cmd("normal! m'")
    if vim.api.nvim_win_get_buf(win) ~= buf then
      vim.bo[buf].buflisted = true
      vim.api.nvim_win_set_buf(win, buf)
    end
    local line_count = vim.api.nvim_buf_line_count(buf)
    local line = math.min(place.start + 1, line_count)
    local text = vim.api.nvim_buf_get_lines(buf, line - 1, line, false)[1] or ''
    vim.api.nvim_win_set_cursor(win, { line, #text:match('^%s*') })
    vim.fn.winrestview({ leftcol = 0 })
    vim.cmd('normal! zv')
    local old, new = place.old and #place.old or 0, math.max(place.stop - place.start, 1)
    if place.start >= line_count then
      reveal(0, old) -- old lines at the end of the file are below the last line
    else
      reveal(old, new - 1 + math.min(3, line_count - place.start - new)) -- with some of the code after them
    end
  end)
  return win
end

--- Goes to a place, in the current window if possible.
---@param place rv.Place|rv.Change
function M.go(place)
  vim.api.nvim_set_current_win(M.show(place))
  render.hint()
end

--- Returns the first change after a line. If there is none, it returns the
--- first change of the review and true.
---@param path string
---@param line integer counted from 0
---@return rv.Change
---@return boolean wrapped
function M.next_change(path, line)
  local all = review.changes()
  for _, c in ipairs(all) do
    if c.path > path or (c.path == path and c.start > line) then
      return c, false
    end
  end
  return all[1], true
end

--- Returns the last change before a line. If there is none, it returns the last
--- change of the review and true.
---@param path string
---@param line integer counted from 0
---@return rv.Change
---@return boolean wrapped
function M.prev_change(path, line)
  local all = review.changes()
  for i = #all, 1, -1 do
    local c = all[i]
    if c.path < path or (c.path == path and c.start < line) then
      return c, false
    end
  end
  return all[#all], true
end

return M
