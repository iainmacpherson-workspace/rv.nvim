local M = {}

---@class rv.Config see :help rv-options
local defaults = {
  cmd = { 'rv', 'serve' },
  autostart = true,
  auto_advance = true,
  hints = true,
  panel = {
    position = 'right',
    width = 44,
  },
}

M.options = vim.deepcopy(defaults)

function M.set(options)
  M.options = vim.tbl_deep_extend('force', vim.deepcopy(defaults), options or {})
end

return M
