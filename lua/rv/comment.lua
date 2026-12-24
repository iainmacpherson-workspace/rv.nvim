local review = require('rv.review')
local server = require('rv.server')
local util = require('rv.util')

local M = {}

local ns = vim.api.nvim_create_namespace('rv.comment')

--- Returns a name for the title, for example "a.txt:3-4".
local function place_name(place)
  local name = vim.fs.basename(place.path) .. ':' .. place.start + 1
  if place.start == place.stop then
    return 'deleted lines at ' .. name
  elseif place.stop - place.start > 1 then
    return name .. '-' .. place.stop
  end
  return name
end

--- Sends the text of a comment to rv.
local function send(place, text)
  server.request('rv/comment', {
    uri = vim.uri_from_fname(place.path),
    range = {
      start = { line = place.start, character = 0 },
      ['end'] = { line = place.stop, character = 0 },
    },
    text = text,
  })
end

--- Deletes a comment.
---@param comment rv.Comment
function M.delete(comment)
  send(comment, '')
end

--- Opens the window to write a comment below its lines.
---@param win integer the window that shows the file
---@param place rv.Place
function M.open(win, place)
  local existing
  for _, c in ipairs(review.files[place.path] and review.files[place.path].comments or {}) do
    if c.start == place.start and c.stop == place.stop then
      existing = c.text
    end
  end
  local name = place_name(place)
  local code = vim.api.nvim_win_get_buf(win)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_name(buf, 'rv://comment/' .. name)
  vim.bo[buf].buftype = 'acwrite'
  vim.bo[buf].bufhidden = 'wipe'
  local text = existing or ''
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(text, '\n', { plain = true }))
  vim.bo[buf].modified = false

  local last = math.min(math.max(place.stop - 1, place.start), vim.api.nvim_buf_line_count(code) - 1)
  if place.start < place.stop then
    vim.api.nvim_buf_set_extmark(code, ns, place.start, 0, {
      end_row = last + 1,
      hl_group = 'Visual',
      hl_eol = true,
      strict = false,
      priority = 150,
    })
  end

  local width = math.min(80, math.max(40, vim.api.nvim_win_get_width(win) - 10))
  --- Returns the height of the window for its text.
  local function height()
    return math.max(3, math.min(12, vim.api.nvim_buf_line_count(buf)))
  end
  -- Leave room below the lines.
  vim.api.nvim_win_call(win, function()
    vim.api.nvim_win_set_cursor(win, { last + 1, 0 })
    if vim.api.nvim_win_get_height(win) - vim.fn.winline() < height() + 2 then
      vim.cmd('normal! zz')
    end
  end)
  local float = vim.api.nvim_open_win(buf, true, {
    relative = 'win',
    win = win,
    bufpos = { last, 0 },
    row = 1,
    col = 2,
    width = width,
    height = height(),
    style = 'minimal',
    border = 'rounded',
    title = (' %s %s '):format(existing and 'Change comment on' or 'Comment on', name),
  })
  vim.wo[float].wrap = true
  vim.wo[float].linebreak = true
  vim.wo[float].winhighlight = 'NormalFloat:Normal,FloatBorder:RvComment,FloatTitle:RvComment,FloatFooter:RvHint'

  --- Sends the text if it is different.
  local function save()
    text = vim.trim(table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n'))
    vim.bo[buf].modified = false
    if text ~= (existing or '') then
      send(place, text)
    end
  end
  local group = vim.api.nvim_create_augroup('rv.comment', { clear = true })
  vim.api.nvim_create_autocmd('BufWriteCmd', { group = group, buffer = buf, callback = save })
  vim.api.nvim_create_autocmd({ 'TextChanged', 'TextChangedI' }, {
    group = group,
    buffer = buf,
    callback = function()
      vim.api.nvim_win_set_height(float, height())
    end,
  })
  vim.api.nvim_create_autocmd('BufWipeout', {
    group = group,
    buffer = buf,
    callback = function()
      vim.api.nvim_buf_clear_namespace(code, ns, 0, -1)
    end,
  })
  -- This sets the keys. It comes last, so that the user can change all of the
  -- above.
  vim.bo[buf].filetype = 'markdown.rvcomment'
  vim.api.nvim_win_set_config(float, {
    footer = (' %s saves · %s cancels%s '):format(
      util.key('save', buf, 'i') or ':wq',
      util.key('cancel', buf) or ':q!',
      existing and ' · empty deletes' or ''
    ),
    footer_pos = 'right',
  })
  if text == '' then
    vim.cmd('startinsert')
  else
    vim.cmd('normal! G$')
  end
end

return M
