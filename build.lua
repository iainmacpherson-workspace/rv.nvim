-- Installs the version of rv that this plugin needs. lazy.nvim runs this file
-- when it installs or updates the plugin.
local rv = 'github.com/iainmacpherson-workspace/rv-core/cmd/rv@v0.1.0'

local result = vim.system({ 'go', 'install', rv }, { text = true }):wait()
if result.code ~= 0 then
  error(result.stderr)
end
