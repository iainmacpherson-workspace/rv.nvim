local config = require('rv.config')
local server = require('rv.server')

local M = {}

function M.check()
  local health = vim.health
  health.start('rv: server')
  local program = config.options.cmd[1]
  if vim.fn.executable(program) == 0 then
    health.error(('The program "%s" is not installed or not in the PATH.'):format(program), 'See ":help rv-setup".')
    return
  end
  health.ok(('The program is %s.'):format(vim.fn.exepath(program)))
  if server.running() then
    health.ok(('The server is running for %s.'):format(server.root))
  else
    health.warn('The server is not running. ' .. server.problem, 'Start it with ":Rv start" in the folder of your project.')
  end

  health.start('rv: settings of Claude Code')
  local result = vim.system({ program, 'check' }, { cwd = server.root or server.find_root(), text = true }):wait()
  if result.stdout == '' and result.code ~= 0 then
    health.error('"rv check" does not work.', result.stderr)
  elseif result.code == 0 then
    health.ok('The settings are complete.')
  else
    health.error(vim.trim(result.stdout), 'See ":help rv-setup".')
  end
end

return M
