-- The review as rv last sent it. rv always sends the complete state, so this
-- module only keeps it and tells the others when it changes.
local util = require('rv.util')

local M = {}

---@class rv.Change
---@field id integer
---@field path string
---@field start integer first line in the file, counted from 0
---@field stop integer the line after the change
---@field old string[]

---@class rv.Comment
---@field path string
---@field start integer
---@field stop integer
---@field text string

---@class rv.File
---@field path string
---@field created boolean Claude created the file
---@field changes rv.Change[]
---@field comments rv.Comment[]

M.working = nil ---@type boolean? nil until rv has sent it
---@type table<string, rv.File>
M.files = {}
---@type { path: string, reason: string }[]
M.not_reviewable = {}

--- Runs after a change of the review.
function M.on_update() end

local scheduled = false

--- Several messages that arrive together give one update.
function M.updated()
  if scheduled then
    return
  end
  scheduled = true
  vim.schedule(function()
    scheduled = false
    M.on_update()
  end)
end

function M.reset()
  M.working, M.files, M.not_reviewable = nil, {}, {}
  M.updated()
end

local function split(text)
  if text == '' then
    return {}
  end
  return vim.split((text:gsub('\n$', '')), '\n', { plain = true })
end

--- Handles the message rv/status.
function M.set_status(params)
  M.working = params.working
  M.not_reviewable = vim.tbl_map(function(file)
    return { path = util.real(vim.uri_to_fname(file.uri)), reason = file.reason }
  end, params.notReviewable)
  M.updated()
end

--- Handles the message rv/changes.
function M.set_changes(params)
  local path = util.real(vim.uri_to_fname(params.uri))
  local file = { path = path, created = params.created, changes = {}, comments = {} }
  for i, c in ipairs(params.changes) do
    file.changes[i] = {
      id = c.id,
      path = path,
      start = c.range.start.line,
      stop = c.range['end'].line,
      old = split(c.oldText),
    }
  end
  for i, c in ipairs(params.comments) do
    file.comments[i] = { path = path, start = c.range.start.line, stop = c.range['end'].line, text = c.text }
  end
  M.files[path] = (#file.changes + #file.comments > 0) and file or nil
  M.updated()
end

--- The files in the review, in alphabetical order.
function M.sorted_files()
  local files = vim.tbl_values(M.files)
  table.sort(files, function(a, b)
    return a.path < b.path
  end)
  return files
end

--- All open changes, in the order of the review.
---@return rv.Change[]
function M.changes()
  local all = {}
  for _, file in ipairs(M.sorted_files()) do
    vim.list_extend(all, file.changes)
  end
  return all
end

--- For example "3 changes in 2 files".
function M.summary()
  local files = {}
  for _, c in ipairs(M.changes()) do
    files[c.path] = true
  end
  return util.count(#M.changes(), 'change') .. ' in ' .. util.count(vim.tbl_count(files), 'file')
end

--- The change at a line (counted from 0). Deleted lines have no line of their
--- own: they belong to the line below them, or to the last line of the file.
---@return rv.Change?
function M.change_at(path, line, line_count)
  local file = M.files[path]
  if not file then
    return nil
  end
  for _, c in ipairs(file.changes) do
    if c.start <= line and line < c.stop then
      return c
    end
  end
  for _, c in ipairs(file.changes) do
    if c.start == c.stop and (c.start == line or (c.start >= line_count and line == line_count - 1)) then
      return c
    end
  end
end

--- The comment at a line (counted from 0).
---@return rv.Comment?
function M.comment_at(path, line)
  for _, c in ipairs(M.files[path] and M.files[path].comments or {}) do
    if c.start <= line and line < math.max(c.stop, c.start + 1) then
      return c
    end
  end
end

return M
