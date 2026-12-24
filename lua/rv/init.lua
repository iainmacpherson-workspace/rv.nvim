local actions = require('rv.actions')
local config = require('rv.config')
local highlight = require('rv.highlight')
local panel = require('rv.panel')
local render = require('rv.render')
local review = require('rv.review')
local server = require('rv.server')
local util = require('rv.util')

local M = {
  submit = actions.submit,
  next = actions.next,
  prev = actions.prev,
  panel = panel.toggle,
  toggle = render.toggle,
}

-- In the list, these are for the entry under the cursor.
for _, name in ipairs({ 'accept', 'accept_file', 'revert', 'revert_file', 'comment' }) do
  M[name] = function(...)
    local place = panel.is_current() and panel or actions
    place[name](...)
  end
end

--- Sets options. It is not necessary to call this.
---@param options? table see :help rv-options
function M.setup(options)
  config.set(options)
end

--- Starts the server for the current folder.
function M.start()
  server.stopped = false
  server.start(server.find_root())
end

--- Stops the server until the user starts it again.
function M.stop()
  server.stop()
  server.stopped = true
end

--- Returns a short text for the status line. It is empty if there is nothing to
--- say.
---@return string
function M.status()
  if review.working then
    return 'The agent works'
  end
  local changes = #review.changes()
  return changes > 0 and util.count(changes, 'change') .. ' to review' or ''
end

--- Tells the user when the agent is done, or when a review waits at the start.
---@param was_working boolean? nil: rv has just started
local function tell_news(was_working)
  local changes = #review.changes()
  if review.working ~= false or was_working == false or (changes == 0 and not was_working) then
    return
  end
  local text = was_working and 'The agent is done. ' or ''
  if changes == 0 then
    text = text .. 'There are no changes to review.'
  else
    text = text .. ('To review: %s. %s shows them.'):format(review.summary(), util.key_or_command('panel'))
  end
  vim.cmd('redraw') -- otherwise the next redraw clears the message
  util.notify(text)
end

--- Loads a file again if it changed on disk. A buffer with unsaved edits stays
--- as it is, because Vim would interrupt the user with a question. When they
--- save, Vim warns them.
local function reload(buf)
  if vim.api.nvim_buf_is_loaded(buf) and not vim.bo[buf].modified then
    vim.cmd('silent! checktime ' .. buf)
  end
end

local was_working

--- Shows a new state of the review.
local function update()
  if not review.working then
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      reload(buf)
    end
  end
  render.draw_all()
  panel.draw()
  vim.cmd('redrawstatus!')
  tell_news(was_working)
  was_working = review.working
  actions.settle()
end

--- Starts the plugin. Neovim itself must be ready.
function M.load()
  highlight.define()
  review.on_update = update

  local group = vim.api.nvim_create_augroup('rv', { clear = true })
  --- Creates an autocommand of the plugin.
  local function on(events, fn)
    vim.api.nvim_create_autocmd(events, { group = group, callback = fn })
  end
  on('ColorScheme', highlight.define)
  on('BufWritePost', function(args)
    local path = util.buf_path(args.buf)
    if path then
      server.saved(path)
    end
  end)
  on({ 'BufWinEnter', 'FileChangedShellPost', 'FileType' }, function(args)
    render.draw(args.buf)
  end)
  -- An undo can lead back to the saved text.
  on('TextChanged', function(args)
    reload(args.buf)
    render.draw(args.buf)
  end)
  -- Old lines and comments are as wide as the window.
  on('WinResized', function()
    for _, win in ipairs(vim.v.event.windows) do
      render.draw(vim.api.nvim_win_get_buf(win))
    end
  end)
  on({ 'CursorMoved', 'BufEnter' }, function()
    -- The panel shows the hint in the code window itself.
    if not panel.is_current() then
      render.hint()
    end
  end)

  --- Starts the server if the options allow it and the user did not stop it.
  local function autostart()
    local root = config.options.autostart and server.find_root()
    if root and not server.stopped and not (server.active() and root == server.root) then
      server.start(root, true)
    end
  end
  on('DirChanged', function()
    if vim.v.event.scope == 'global' then
      autostart()
    end
  end)
  -- Another editor can have the review of this project. Try again when the user
  -- comes back to this one.
  on('FocusGained', autostart)
  autostart()
end

return M
