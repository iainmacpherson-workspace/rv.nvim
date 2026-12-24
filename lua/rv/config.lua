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
    height = 12,
  },
}

M.options = vim.deepcopy(defaults)

--- Sets the options. The others get their defaults.
---@param options? table
function M.set(options)
  M.options = vim.tbl_deep_extend('force', vim.deepcopy(defaults), options or {})
end

return M
