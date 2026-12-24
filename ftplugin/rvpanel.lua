-- The keys of the list of changes. To change them: |rv-panel-keys|.
local panel = require('rv.panel')

--- Sets a mapping for the list.
local function map(lhs, rhs, desc)
  vim.keymap.set('n', lhs, rhs, { buffer = true, nowait = true, desc = desc })
end

map('<Plug>(rv-goto)', panel.goto_code, 'Go to the code')
map('<Plug>(rv-delete_comment)', panel.delete_comment, 'Delete the comment')

map('<CR>', '<Plug>(rv-goto)', 'Go to the code')
map('<2-LeftMouse>', '<Plug>(rv-goto)', 'Go to the code')
map('o', '<Plug>(rv-goto)', 'Go to the code')
map('a', '<Plug>(rv-accept)', 'Accept')
map('r', '<Plug>(rv-revert)', 'Revert')
map('c', '<Plug>(rv-comment)', 'Comment')
map('d', '<Plug>(rv-delete_comment)', 'Delete the comment')
map('s', '<Plug>(rv-submit)', 'Submit to the agent')
map('q', '<Plug>(rv-panel)', 'Close the list')
