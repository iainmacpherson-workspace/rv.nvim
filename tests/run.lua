-- Runs the tests: nvim -l tests/run.lua [part of a name]
-- Each test has its own Neovim, project and state folder.
local here = vim.fs.dirname(vim.fs.abspath(debug.getinfo(1, 'S').source:sub(2)))
package.path = here .. '/?.lua;' .. package.path

local rv = vim.env.RV or vim.fn.exepath('rv')
if vim.fn.executable(rv) == 0 then
  io.stderr:write('rv is not in the PATH. Set RV to the path of the program.\n')
  os.exit(1)
end

local passed, failed = 0, 0
for _, test in ipairs(require('tests')) do
  local name, run = test[1], test[2]
  if name:find(arg[1] or '', 1, true) then
    local world = require('play').new(rv, vim.fs.dirname(here))
    local ok, err = xpcall(run, debug.traceback, world)
    if ok then
      passed = passed + 1
    else
      failed = failed + 1
      io.write(('FAIL %s\n%s\nThe screen:\n%s\n'):format(name, err, world:last_screens()))
    end
    world:clean()
  end
end
io.write(('%d passed, %d failed\n'):format(passed, failed))
os.exit(failed == 0 and passed > 0 and 0 or 1)
