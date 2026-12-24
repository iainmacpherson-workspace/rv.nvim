-- The connection to "rv serve". It uses the RPC client of Neovim. An LSP client
-- would start the user's LspAttach settings in each buffer, and rv has no
-- completion or diagnostics.
local config = require('rv.config')
local review = require('rv.review')
local util = require('rv.util')

local M = {}

---@type vim.lsp.rpc.PublicClient?
local client
local ready = false

M.root = nil ---@type string?
M.stopped = false -- the user stopped it
M.problem = 'It did not start yet.'

--- Returns the project folder for the current folder.
---@return string?
function M.find_root()
  local cwd = vim.uv.cwd()
  return cwd and util.real(vim.fs.root(cwd, '.git') or cwd)
end

--- Reports whether the server runs or starts.
---@return boolean
function M.active()
  return client ~= nil
end

--- Reports whether the server is ready.
---@return boolean
function M.running()
  return ready
end

--- Replaces lines of a file and saves it.
local function replace(uri, edits)
  local buf = vim.uri_to_bufnr(uri)
  vim.fn.bufload(buf)
  for _, edit in ipairs(edits) do
    local first, last = edit.range.start.line, edit.range['end'].line
    local lines = edit.newText == '' and {} or vim.split((edit.newText:gsub('\n$', '')), '\n', { plain = true })
    -- A buffer always has a line, even if the file is empty.
    if last == 0 and vim.fn.getfsize(vim.api.nvim_buf_get_name(buf)) <= 0 then
      last = 1
    end
    vim.api.nvim_buf_set_lines(buf, first, last, false, lines)
  end
  vim.api.nvim_buf_call(buf, function()
    vim.cmd('silent write')
  end)
end

--- Deletes a file. Windows that show it stay open.
local function delete(uri)
  local path = vim.uri_to_fname(uri)
  assert(vim.uv.fs_unlink(path))
  local buf = util.loaded_buf(util.real(path))
  if buf then
    for _, win in ipairs(vim.fn.win_findbuf(buf)) do
      vim.api.nvim_win_call(win, function()
        if not pcall(vim.cmd.buffer, '#') then
          vim.cmd.enew()
        end
      end)
    end
    vim.api.nvim_buf_delete(buf, { force = true })
  end
end

--- Does the edit of a workspace/applyEdit request.
local function apply_edit(edit)
  for uri, edits in pairs(edit.changes or {}) do
    replace(uri, edits)
  end
  for _, change in ipairs(edit.documentChanges or {}) do -- rv only sends deletes
    delete(change.uri)
  end
end

--- Starts the server for a project.
---@param root string
---@param quiet? boolean do not tell the user about a problem
function M.start(root, quiet)
  M.stop()
  --- Records why the server does not run.
  local function fail(problem)
    M.problem = problem
    if not quiet then
      util.error(problem)
    end
    review.updated()
  end
  if vim.fn.executable(config.options.cmd[1]) == 0 then
    return fail(('"%s" is not installed or not in the PATH.'):format(config.options.cmd[1]))
  end

  local this
  this = vim.lsp.rpc.start(config.options.cmd, {
    notification = function(method, params)
      if method == 'rv/status' then
        review.set_status(params)
      elseif method == 'rv/changes' then
        review.set_changes(params)
      elseif method == 'window/showMessage' then
        util.error((params.message:gsub('^rv: ', '')))
      end
    end,
    server_request = function(_, params) -- workspace/applyEdit
      local ok, err = pcall(apply_edit, params.edit)
      return { applied = ok, failureReason = not ok and tostring(err) or nil }
    end,
    on_exit = vim.schedule_wrap(function()
      if client ~= this then
        return -- M.stop ended it, or a new server runs
      end
      local was_ready = ready
      client, ready = nil, false
      review.reset()
      if was_ready then
        M.problem = 'It stopped unexpectedly.'
        util.error('rv stopped unexpectedly. ":Rv start" starts it again.')
      end
    end),
  }, { cwd = root })
  client = this
  M.root = root
  M.problem = 'It starts now.'

  client.request('initialize', { rootUri = vim.uri_from_fname(root) }, function(err)
    if client ~= this then
      return
    end
    if err then
      client = nil
      this.terminate()
      return fail(err.message:sub(1, 1):upper() .. err.message:sub(2) .. '.')
    end
    ready = true
    this.notify('initialized', vim.empty_dict())
    review.updated()
  end)
end

--- Stops the server and forgets the review.
function M.stop()
  local old = client
  client, ready = nil, false
  M.problem = 'It is stopped.'
  if old then
    old.notify('exit')
  end
  review.reset()
end

--- Sends a request. If there is an error, the user sees it, and fn does not
--- run.
---@param method string
---@param params? table
---@param fn? fun(result: any)
function M.request(method, params, fn)
  if not ready then
    return util.warn('rv does not run. ' .. M.problem)
  end
  client.request(method, params or vim.empty_dict(), function(err, result)
    if err then
      util.error(err.message)
    elseif fn then
      fn(result)
    end
  end)
end

--- Tells the server that the user saved a file.
---@param path string
function M.saved(path)
  if ready then
    client.notify('textDocument/didSave', { textDocument = { uri = vim.uri_from_fname(path) } })
  end
end

return M
