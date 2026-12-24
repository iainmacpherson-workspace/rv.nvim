-- The keys of the window of a comment. To change them: |rv-comment-keys|.
local function map(mode, lhs, rhs, desc)
  vim.keymap.set(mode, lhs, rhs, { buffer = true, nowait = true, desc = desc })
end

map({ 'n', 'i' }, '<Plug>(rv-save)', '<Cmd>stopinsert | wq<CR>', 'Save the comment')
map('n', '<Plug>(rv-cancel)', '<Cmd>quit!<CR>', 'Close without saving')

map({ 'n', 'i' }, '<C-s>', '<Plug>(rv-save)', 'Save the comment')
map('n', '<CR>', '<Plug>(rv-save)', 'Save the comment')
map('n', 'q', '<Plug>(rv-cancel)', 'Close without saving')
