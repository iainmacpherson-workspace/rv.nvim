local comment = require('rv.comment')
local config = require('rv.config')
local review = require('rv.review')
local server = require('rv.server')
local util = require('rv.util')
local window = require('rv.window')

local M = {}

--- Reports whether the review is open, and tells the user if it is not.
local function open()
  if not server.running() then
    util.warn('rv does not run. ' .. server.problem)
  elseif review.working then
    util.warn('The review is closed while the agent works.')
  else
    return true
  end
  return false
end

--- Reports whether a file has no unsaved edits, and tells the user if it has.
--- The line numbers of rv belong to the saved file.
local function saved(path)
  local buf = util.loaded_buf(path)
  if buf and vim.bo[buf].modified then
    util.warn(vim.fs.basename(path) .. ' has unsaved edits.')
    return false
  end
  return true
end

--- Returns the path, the line (counted from 0) and the line count at the
--- cursor.
local function here()
  local buf = vim.api.nvim_get_current_buf()
  local line = vim.api.nvim_win_get_cursor(0)[1] - 1
  return util.buf_path(buf) or '', line, vim.api.nvim_buf_line_count(buf)
end

--- Returns the change under the cursor. If there is none, it tells the user.
local function change_here()
  if not open() then
    return
  end
  local path, line, line_count = here()
  local change = review.change_at(path, line, line_count)
  if change then
    return change
  end
  if #review.changes() == 0 then
    util.notify('There are no changes to review.')
  else
    util.warn(('There is no change here. %s goes to the next change.'):format(util.key_or_command('next')))
  end
end

local decided ---@type { changes: rv.Change[], reverted: boolean, stay?: boolean }?

--- Goes to the next change after a decision, or says that there is none. It
--- waits until the review without the changes is on the screen.
function M.settle()
  if not decided then
    return
  end
  local change = decided.changes[1]
  local stay, reverted = decided.stay, decided.reverted
  local last = decided.changes[#decided.changes]
  for _, c in ipairs(review.changes()) do
    if c.id == last.id then
      return
    end
  end
  decided = nil
  if #review.changes() == 0 then
    util.notify(('You decided on all changes. %s submits your feedback to the agent.'):format(util.key_or_command('submit')))
  elseif reverted and not stay then
    -- The cursor stays, so that "u" undoes the revert and not something else.
    util.notify(('Reverted. %s goes to the next change.'):format(util.key_or_command('next')))
  elseif config.options.auto_advance and not stay then
    window.go((window.next_change(change.path, change.start)))
  end
end

--- Sends a decision for each change, one after the other.
local function decide(changes, stay, method, params)
  decided = { changes = changes, reverted = method == 'rv/revert', stay = stay }
  local i = 0
  --- Sends the next decision.
  local function step()
    i = i + 1
    if changes[i] then
      server.request(method, vim.tbl_extend('force', { id = changes[i].id }, params), step)
    end
  end
  step()
end

--- Accepts changes of one file.
---@param changes rv.Change[]
---@param stay? boolean do not go to the next change
function M.accept_changes(changes, stay)
  if changes[1] and saved(changes[1].path) then
    decide(changes, stay, 'rv/accept', {})
  end
end

--- Asks for a reason and reverts changes of one file.
---@param changes rv.Change[]
---@param stay? boolean do not go to the next change
function M.revert_changes(changes, stay)
  if not (changes[1] and saved(changes[1].path)) then
    return
  end
  local prompt = #changes == 1 and 'Why revert? (optional) '
    or ('Why revert these %d changes? (optional) '):format(#changes)
  vim.ui.input({ prompt = prompt }, function(reason)
    vim.api.nvim_echo({}, false, {}) -- the question can stay in the message line
    if reason then -- nil: the user canceled
      decide(changes, stay, 'rv/revert', { reason = vim.trim(reason) })
    end
  end)
end

--- Returns the changes of the current file. If there are none, it tells the
--- user.
local function file_here()
  if not open() then
    return {}
  end
  local file = review.files[(here())]
  if file and #file.changes > 0 then
    return file.changes
  end
  util.warn('There are no changes in this file.')
  return {}
end

--- Accepts the change under the cursor.
function M.accept() M.accept_changes({ change_here() }) end

--- Reverts the change under the cursor.
function M.revert() M.revert_changes({ change_here() }) end

--- Accepts all changes in the current file.
function M.accept_file() M.accept_changes(file_here()) end

--- Reverts all changes in the current file.
function M.revert_file() M.revert_changes(file_here()) end

--- Opens the window to write a comment on some lines. Without lines, it is for
--- the deleted lines at the cursor, the comment there, or the current line.
---@param first? integer counted from 1
---@param last? integer
function M.comment(first, last)
  if not open() then
    return
  end
  local path, line, line_count = here()
  if path == '' or not vim.fs.relpath(server.root, path) then
    return util.warn('You can comment only on files of the project.')
  end
  if not saved(path) then
    return
  end
  local place = { path = path, start = (first or line + 1) - 1, stop = last or line + 1 }
  if not first then
    local change = review.change_at(path, line, line_count)
    local deleted = change and change.start == change.stop and change
    place = deleted or review.comment_at(path, line) or place
  end
  comment.open(vim.api.nvim_get_current_win(), place)
end

--- Submits the review to the agent.
function M.submit()
  if not open() then
    return
  end
  for path in pairs(review.files) do
    if not saved(path) then
      return
    end
  end
  server.request('rv/submit', nil, function(result)
    if result.woken then
      util.notify('The agent works on your feedback.')
    else
      util.notify('rv saved your feedback. The agent gets it with your next prompt.')
    end
  end)
end

--- Goes to the change that find returns. A count repeats this.
local function jump(find)
  if not open() then
    return
  end
  if #review.changes() == 0 then
    return util.notify('There are no changes to review.')
  end
  local path, line, line_count = here()
  local change = review.change_at(path, line, line_count)
  line = change and change.start or line
  local wrapped
  for _ = 1, vim.v.count1 do
    change, wrapped = find(path, line)
    path, line = change.path, change.start
  end
  window.go(change)
  if wrapped and #review.changes() > 1 then
    vim.api.nvim_echo({ { 'rv: continued at the other end of the review', 'RvHint' } }, false, {})
  end
end

--- Goes to the next change.
function M.next() jump(window.next_change) end

--- Goes to the previous change.
function M.prev() jump(window.prev_change) end

return M
