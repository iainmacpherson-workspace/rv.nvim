-- The review as rv last sent it. rv always sends the complete state, so this
-- module only keeps it, and calls on_update when it changes.
local util = require('rv.util')

local M = {}

---@class rv.Place
---@field path string
---@field start integer first line in the file, counted from 0
---@field stop integer the line after the last one

---@class rv.Change: rv.Place
---@field id integer
---@field old string[]

---@class rv.Comment: rv.Place
---@field text string

---@class rv.File
---@field path string
---@field created boolean the agent created the file
---@field changes rv.Change[]
---@field comments rv.Comment[]

M.working = nil ---@type boolean? nil until rv has sent it
---@type table<string, rv.File>
M.files = {}
---@type { path: string, reason: string }[]
M.not_reviewable = {}

--- Runs after a change of the review. The user of this module replaces it.
function M.on_update() end

local scheduled = false

--- Calls on_update soon. Several messages that arrive together give one update.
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

--- Forgets the review.
function M.reset()
  M.working, M.files, M.not_reviewable = nil, {}, {}
  M.updated()
end

--- Splits a text into lines.
local function split(text)
  if text == '' then
    return {}
  end
  return vim.split((text:gsub('\n$', '')), '\n', { plain = true })
end

--- Stores the message rv/status.
---@param params table
function M.set_status(params)
  M.working = params.working
  M.not_reviewable = vim.tbl_map(function(file)
    return { path = util.real(vim.uri_to_fname(file.uri)), reason = file.reason }
  end, params.notReviewable)
  M.updated()
end

--- Stores the message rv/changes, which has the review of one file.
---@param params table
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

--- Returns the files in the review, in alphabetical order.
---@return rv.File[]
function M.sorted_files()
  local files = vim.tbl_values(M.files)
  table.sort(files, function(a, b)
    return a.path < b.path
  end)
  return files
end

--- Returns all open changes, in the order of the files and lines.
---@return rv.Change[]
function M.changes()
  local all = {}
  for _, file in ipairs(M.sorted_files()) do
    vim.list_extend(all, file.changes)
  end
  return all
end

--- Returns the size of the review, for example "3 changes in 2 files".
---@return string
function M.summary()
  local files = {}
  for _, c in ipairs(M.changes()) do
    files[c.path] = true
  end
  return util.count(#M.changes(), 'change') .. ' in ' .. util.count(vim.tbl_count(files), 'file')
end

--- Returns the change at a line. Deleted lines have no line of their own: they
--- belong to the line below them, or to the last line of the file.
---@param path string
---@param line integer counted from 0
---@param line_count integer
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

--- Returns the comment at a line.
---@param path string
---@param line integer counted from 0
---@return rv.Comment?
function M.comment_at(path, line)
  for _, c in ipairs(M.files[path] and M.files[path].comments or {}) do
    if c.start <= line and line < math.max(c.stop, c.start + 1) then
      return c
    end
  end
end

return M
