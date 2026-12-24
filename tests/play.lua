local M = {}

--- Waits until fn returns true. After some time, it fails with the problem.
local function eventually(problem, fn)
  if not vim.wait(2000, fn, 10) then
    error(problem(), 3)
  end
end

--- Returns the first of the texts that is not in all, or not after the one
--- before it.
local function missing(all, texts)
  local pos = 1
  for _, text in ipairs(texts) do
    local _, stop = all:find(text, pos, true)
    if not stop then
      return text
    end
    pos = stop + 1
  end
end

---------------------------------------------------------------------- project

local World = {}
World.__index = World

--- Returns a world with an empty project.
---@param rv string the program
---@param plugin string its folder
function M.new(rv, plugin)
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir .. '/project/.git', 'p')
  dir = vim.uv.fs_realpath(dir)
  return setmetatable({ rv = rv, plugin = plugin, dir = dir, root = dir .. '/project', users = {}, jobs = {} }, World)
end

--- Returns the environment for the programs of this world.
function World:env()
  return {
    XDG_STATE_HOME = self.dir .. '/state',
    XDG_DATA_HOME = self.dir .. '/data',
    XDG_CONFIG_HOME = self.dir .. '/config',
    LocalAppData = self.dir .. '/state',
    CLAUDE_CONFIG_DIR = self.dir,
    CLAUDE_PROJECT_DIR = self.root,
  }
end

--- Writes a file of the project.
function World:write(name, text)
  local path = self.root .. '/' .. name
  vim.fn.mkdir(vim.fs.dirname(path), 'p')
  local f = assert(io.open(path, 'wb'))
  f:write(text)
  f:close()
end

--- Waits until a file has a text. If the text is nil, it waits until the file
--- does not exist.
function World:file_is(name, want)
  local got
  eventually(function()
    return ('%s is\n%s\nwant\n%s'):format(name, vim.inspect(got), vim.inspect(want))
  end, function()
    local f = io.open(self.root .. '/' .. name, 'rb')
    got = f and f:read('*a')
    if f then
      f:close()
    end
    return got == want
  end)
end

--- Returns the screens of all users, for the message of a failed test.
function World:last_screens()
  local all = {}
  for _, user in ipairs(self.users) do
    local ok, screen = pcall(user.screen, user)
    all[#all + 1] = ok and screen or '(closed)'
  end
  return table.concat(all, '\n' .. ('='):rep(80) .. '\n')
end

--- Ends all programs and deletes the project.
function World:clean()
  for _, user in ipairs(self.users) do
    vim.fn.jobstop(user.channel)
  end
  for _, job in ipairs(self.jobs) do
    job:kill('sigterm')
  end
  vim.fn.delete(self.dir, 'rf')
end

------------------------------------------------------------------ the agent

--- Starts the hook of an event, as Claude Code does.
function World:hook(event, extra)
  local input = vim.tbl_extend('force', { hook_event_name = event, session_id = 'session' }, extra or {})
  local job = vim.system({ self.rv, 'hook', 'claude' }, { stdin = vim.json.encode(input), text = true, env = self:env() })
  self.jobs[#self.jobs + 1] = job
  return job
end

--- Plays one turn of the agent: a prompt, edits, and the end of the turn.
--- Returns the hook that waits for a submit.
function World:agent_edits(files)
  self:agent_starts()
  for name, text in pairs(files) do
    self:hook('PreToolUse', { tool_input = { file_path = self.root .. '/' .. name } }):wait()
    self:write(name, text)
  end
  return self:agent_stops()
end

--- Sends a prompt. Returns the text that the agent gets with it.
function World:agent_starts()
  return self:hook('UserPromptSubmit'):wait().stdout
end

--- Ends the turn of the agent. Returns the hook that waits for a submit.
function World:agent_stops()
  return self:hook('Stop')
end

--- Checks that the feedback file, which a text for the agent names, has these
--- texts, in this order.
function World:agent_reads(text, ...)
  local path = assert(text:match('The feedback is in `(.-)`'), 'no feedback in: ' .. text)
  local feedback = table.concat(vim.fn.readfile(path), '\n')
  local problem = missing(feedback, { ... })
  assert(not problem, ('the feedback does not have %q:\n%s'):format(problem, feedback))
end

----------------------------------------------------------------- the user

local User = {}
User.__index = User

local KEYS = [[
  vim.keymap.set('n', '<leader>vv', '<Plug>(rv-panel)')
  vim.keymap.set('n', ']r', '<Plug>(rv-next)')
  vim.keymap.set('n', '[r', '<Plug>(rv-prev)')
  vim.keymap.set('n', '<leader>va', '<Plug>(rv-accept)')
  vim.keymap.set('n', '<leader>vA', '<Plug>(rv-accept_file)')
  vim.keymap.set('n', '<leader>vr', '<Plug>(rv-revert)')
  vim.keymap.set('n', '<leader>vR', '<Plug>(rv-revert_file)')
  vim.keymap.set({ 'n', 'x' }, '<leader>vc', '<Plug>(rv-comment)')
  vim.keymap.set('n', '<leader>vs', '<Plug>(rv-submit)')
  vim.keymap.set('n', '<leader>vt', '<Plug>(rv-toggle)')
]]

--- Starts Neovim with a config, and returns its user.
---@param opts? { file?: string, program?: string, keys?: string, position?: string }
function World:opens_neovim(opts)
  opts = opts or {}
  self:write('../config/nvim/init.lua', ([[
    vim.g.mapleader = ' '
    vim.opt.runtimepath:prepend(%q)
    require('rv').setup({ cmd = { %q, 'serve' }, panel = { position = %q } })
    %s
  ]]):format(self.plugin, opts.program or self.rv, opts.position or 'right', opts.keys or KEYS))
  local args = {
    vim.v.progpath, '--embed', '--headless', '-n', '-i', 'NONE',
    '--cmd', 'set columns=100 lines=30 termguicolors',
    opts.file,
  }
  local user = setmetatable({}, User)
  user.channel = vim.fn.jobstart(args, { rpc = true, cwd = self.root, env = self:env() })
  self.users[#self.users + 1] = user
  if not opts.program then
    eventually(function() return 'rv does not start' end, function()
      return self:hook('SessionStart'):wait().stdout ~= '' -- rv only answers when an editor is open
    end)
  end
  return user
end

--- Runs Lua code in Neovim and returns its result.
function User:lua(code, ...)
  assert(not vim.rpcrequest(self.channel, 'nvim_get_mode').blocking, 'Neovim waits for a key') -- a request would wait forever
  return vim.rpcrequest(self.channel, 'nvim_exec_lua', code, { ... })
end

--- Presses keys, for example "]r" or "<Space>va".
function User:types(...)
  vim.rpcrequest(self.channel, 'nvim_input', table.concat({ ... }))
end

--- Returns the screen as text.
function User:screen()
  return self:lua([[
    vim.cmd('redraw')
    local rows = {}
    for row = 1, vim.o.lines do
      local cells = {}
      for col = 1, vim.o.columns do
        cells[col] = vim.fn.screenstring(row, col)
      end
      rows[row] = table.concat(cells)
    end
    return table.concat(rows, '\n')
  ]])
end

--- Waits until the screen has these texts, in this order.
function User:sees(...)
  local wanted, problem = { ... }, nil
  eventually(function()
    return ('the user does not see %q'):format(problem)
  end, function()
    problem = missing(self:screen(), wanted)
    return not problem
  end)
end

--- Waits until a text is not on the screen.
function User:does_not_see(text)
  eventually(function()
    return ('the user still sees %q'):format(text)
  end, function()
    return not self:screen():find(text, 1, true)
  end)
end

--- Returns how the first character of a text on the screen looks: a number that
--- is the same for the same colors.
function User:look(text)
  for row, line in ipairs(vim.split(self:screen(), '\n')) do
    local byte = line:find(text, 1, true)
    if byte then
      return self:lua('return vim.fn.screenattr(...)', row, vim.fn.strchars(line:sub(1, byte)))
    end
  end
  error(('%q is not on the screen'):format(text), 2)
end

--- Waits until the cursor is on a line with this text.
function User:is_at(text)
  local line
  eventually(function()
    return ('the cursor is on %q, want %q'):format(line, text)
  end, function()
    line = self:lua('return vim.api.nvim_get_current_line()')
    return line:find(text, 1, true) ~= nil
  end)
end

--- Quits Neovim and waits until it ends.
function User:quits()
  vim.rpcnotify(self.channel, 'nvim_input', '<Esc>:qa!<CR>') -- there is no answer to wait for
  vim.fn.jobwait({ self.channel }, 5000)
end

return M
