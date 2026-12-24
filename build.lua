-- Installs rv from its main branch. lazy.nvim runs this file when it installs or
-- updates the plugin.
local result = vim.system({ 'go', 'install', 'github.com/iainmacpherson-workspace/rv-core/cmd/rv@main' }, {
  env = { GONOPROXY = 'github.com/iainmacpherson-workspace/*' }, -- the proxy of Go can be behind the branch
  text = true,
}):wait()
if result.code ~= 0 then
  error(result.stderr)
end
