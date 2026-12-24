local BEFORE = 'one\ntwo\nthree\nfour\nfive\nsix\nseven\n'
local AFTER = 'one\nTWO\nthree\nfour\nFIVE\nsix\nseven\n'

--- The user has a.txt open, and the agent changed two lines of it.
local function reviewing(w)
  w:write('a.txt', BEFORE)
  local user = w:opens_neovim({ file = 'a.txt' })
  local hook = w:agent_edits({ ['a.txt'] = AFTER })
  user:sees('two', 'TWO')
  return user, hook
end

return {
  { 'shows old and new text when the agent stops', function(w)
    w:write('a.txt', BEFORE)
    local user = w:opens_neovim({ file = 'a.txt' })
    user:sees('one', 'two', 'seven')
    w:agent_edits({ ['a.txt'] = AFTER, ['b.txt'] = 'new\n' })
    user:sees('one', 'two', 'TWO', 'three', 'four', 'five', 'FIVE', 'six')
    user:sees('The agent is done. To review: 3 changes in 2 files.')
  end },

  { 'a strong color marks only the changed words of a line', function(w)
    w:write('a.txt', 'data = encode(message)\nwrite(client, data)\nread(client, 1024)\n')
    local user = w:opens_neovim({ file = 'a.txt' })
    w:agent_edits({ ['a.txt'] = 'payload = encode(message)\nwith lock:\n    write(client, payload)\nread(client, 4096)\n' })
    user:sees('1024', 'payload', 'with lock', '4096')
    local word, rest = user:look('4096'), user:look('read(client, 4096)')
    assert(word ~= rest)
    assert(user:look('payload = ') == word and user:look('payload)') == word)
    assert(user:look('with lock') ~= word and user:look('with lock') ~= rest, 'a new line looks like a changed line')
    assert(user:look('1024') ~= user:look('read(client, 1024)'))
  end },

  { 'old text has the colors of its language', function(w)
    w:write('a.lua', 'local one = 1\n')
    local user = w:opens_neovim({ file = 'a.lua' })
    w:agent_edits({ ['a.lua'] = 'local two = 1\n' })
    user:sees('local one = 1', 'local two = 1')
    assert(user:look('local one') ~= user:look(' = 1'))
  end },

  { 'goes through all changes, also in other files', function(w)
    w:write('a.txt', BEFORE)
    w:write('b.txt', BEFORE)
    local user = w:opens_neovim({ file = 'a.txt' })
    w:agent_edits({ ['a.txt'] = AFTER, ['b.txt'] = 'ONE' .. BEFORE:sub(4) })
    user:sees('TWO')
    user:types(']r')
    user:is_at('TWO')
    user:sees('1/3', 'accept')
    user:types(']r')
    user:is_at('FIVE')
    user:types(']r')
    user:is_at('ONE')
    user:sees('one', 'ONE', '3/3') -- old text above the first line is visible
    user:types(']r')
    user:is_at('TWO')
    user:types('[r')
    user:is_at('ONE')
    user:types('2[r')
    user:is_at('TWO')
  end },

  { 'deleted lines belong to the line below them, or to the last line', function(w)
    w:write('a.txt', BEFORE)
    local user = w:opens_neovim({ file = 'a.txt' })
    w:agent_edits({ ['a.txt'] = 'one\nthree\nfour\nfive\nsix\n' })
    user:sees('one', 'two', 'three', 'six', 'seven', 'The agent is done')
    user:types(']r')
    user:is_at('three')
    user:types('<Space>va')
    user:is_at('six')
    user:types('<Space>va')
    user:sees('You decided on all changes.')
  end },

  { 'deleted lines at the end of a file are visible', function(w)
    local lines = {}
    for i = 1, 60 do
      lines[i] = ('line %d.\n'):format(i)
    end
    w:write('a.txt', table.concat(lines))
    local user = w:opens_neovim({ file = 'a.txt' })
    w:agent_edits({ ['a.txt'] = table.concat(lines, '', 1, 50) })
    user:sees('The agent is done')
    user:types(']r')
    user:sees('line 50.', 'line 51.', 'line 60.')
    user:types('gg', '<Space>vv')
    user:sees('line 50.', 'line 51.', 'line 60.')
  end },

  { 'accept goes to the next change', function(w)
    local user = reviewing(w)
    user:types(']r', '<Space>va')
    user:is_at('FIVE')
    user:does_not_see('two')
    user:types('<Space>va')
    user:sees('You decided on all changes.')
    w:file_is('a.txt', AFTER)
    user:types('<Space>vs')
    user:sees('The agent gets it with your next prompt.')
    w:agent_reads(w:agent_starts(), 'accepted', 'accepted')
  end },

  { 'revert restores the file and sends the reason', function(w)
    local user = reviewing(w)
    user:types(']r', '<Space>vr')
    user:sees('Why revert?')
    user:types('no capitals<CR>')
    w:file_is('a.txt', (AFTER:gsub('TWO', 'two')))
    user:sees('Reverted. ]r goes to the next change.')
    user:is_at('two') -- the cursor stays, for "u"
    w:agent_reads(w:agent_starts(), 'reverted', 'no capitals')
  end },

  { 'the user can cancel and undo a revert', function(w)
    local user = reviewing(w)
    user:types(']r', '<Space>vr')
    user:sees('Why revert?')
    user:types('<Esc>', '<Space>va')
    user:is_at('FIVE')
    w:file_is('a.txt', AFTER)
    user:types('<Space>vr')
    user:sees('Why revert?')
    user:types('<CR>')
    w:file_is('a.txt', (AFTER:gsub('FIVE', 'five')))
    user:types('u', ':w<CR>')
    w:file_is('a.txt', AFTER)
  end },

  { 'an undo of a revert keeps the rest of the review in place', function(w)
    w:write('a.txt', BEFORE)
    local user = w:opens_neovim({ file = 'a.txt' })
    w:agent_edits({ ['a.txt'] = 'one\nNEW 1\nNEW 2\nNEW 3\ntwo\nthree\nfour\nFIVE\nsix\nseven\n' })
    user:sees('NEW 3', 'five', 'FIVE')
    user:types('10G', '<Space>vcLast.<C-s>')
    user:sees('seven', '┃ Last.')
    user:types('2G', '<Space>vr')
    user:sees('Why revert?')
    user:types('<CR>')
    user:sees('Reverted.')
    user:types('u', ':set filetype=markdown<CR>') -- the second one draws the review again
    user:sees('NEW 1', 'NEW 2', 'NEW 3', 'two', 'three', 'four', 'five', 'FIVE', 'six', 'seven', '┃ Last.')
  end },

  { 'an undo of an unsaved edit shows the change as before', function(w)
    local user = reviewing(w)
    local mark = user:look('TWO')
    user:types('2Gdd')
    user:does_not_see('TWO')
    user:types('u')
    user:sees('one', 'two', 'TWO', 'three')
    assert(user:look('TWO') == mark, 'the new line is not marked')
  end },

  { 'an edit of the user in a change decides about it', function(w)
    local user = reviewing(w)
    user:types(']r', 'ccZWEI<Esc>', 'ggOtop<Esc>', ':w<CR>')
    user:does_not_see('two')
    user:sees('top', 'one', 'ZWEI', 'five', 'FIVE')
    w:agent_reads(w:agent_starts(), 'edited', 'open')
  end },

  { 'accept and revert of a whole file', function(w)
    w:write('a.txt', BEFORE)
    w:write('b.txt', BEFORE)
    local user = w:opens_neovim({ file = 'a.txt' })
    w:agent_edits({ ['a.txt'] = AFTER, ['b.txt'] = AFTER })
    user:sees('TWO')
    user:types('<Space>vR')
    user:sees('Why revert these 2 changes?')
    user:types('<CR>')
    w:file_is('a.txt', BEFORE)
    user:sees('Reverted.')
    user:types(']r')
    user:is_at('TWO') -- in b.txt
    user:types('<Space>vA')
    user:sees('You decided on all changes.')
    w:file_is('b.txt', AFTER)
  end },

  { 'reverts give back exactly the old files', function(w)
    local before = {
      ['crlf.txt'] = 'a\r\nb\r\nc\r\n',
      ['emptied.txt'] = 'a\nb\n',
      ['filled.txt'] = '',
    }
    for name, text in pairs(before) do
      w:write(name, text)
    end
    local user = w:opens_neovim()
    w:agent_edits({ ['crlf.txt'] = 'a\r\nB\r\nc\r\n', ['emptied.txt'] = '', ['filled.txt'] = 'a\nb\n', ['sub/new.txt'] = 'a\n' })
    user:sees('The agent is done')
    user:types('<Space>vv')
    user:sees('filled.txt', 'new.txt', 'new file')
    for left = 4, 1, -1 do
      user:sees(left .. ' change')
      user:types('r')
      user:sees('Why revert?')
      user:types('<CR>')
    end
    user:sees('Nothing to review')
    user:does_not_see('new.txt') -- no window shows the deleted file
    for name, text in pairs(before) do
      w:file_is(name, text)
    end
    w:file_is('sub/new.txt', nil)
  end },

  { 'a comment on a line', function(w)
    local user, hook = reviewing(w)
    user:types(']r', '<Space>vc')
    user:sees('Comment on a.txt:2')
    user:types('Why capitals?<CR>Explain.<C-s>')
    user:sees('TWO', '┃ Why capitals?', '┃ Explain.', 'three')
    user:types('<Space>vs')
    user:sees('The agent works on your feedback.')
    w:agent_reads(hook:wait().stdout, 'Why capitals?\nExplain.')
    user:does_not_see('Why capitals?')
  end },

  { 'a comment on selected lines', function(w)
    local user = reviewing(w)
    user:types('3GVj', '<Space>vc')
    user:sees('Comment on a.txt:3-4')
    user:types('Both.<Esc><CR>')
    user:sees('four', '┃ Both.', 'five')
    w:agent_reads(w:agent_starts(), 'comment lines="3-4"', 'Both.')
  end },

  { 'a comment on deleted lines', function(w)
    w:write('a.txt', BEFORE)
    local user = w:opens_neovim({ file = 'a.txt' })
    w:agent_edits({ ['a.txt'] = 'two\nthree\nfive\nsix\n' })
    user:sees('one', 'two', 'three', 'four', 'five', 'six', 'seven', 'The agent is done')
    for _, keys in ipairs({ 'ggFirst.', '3GMiddle.', 'GLast.' }) do
      local go, text = keys:match('^(%d*[gG]+)(.*)$')
      user:types(go, '<Space>vc')
      user:sees('Comment on deleted lines at a.txt:')
      user:types(text .. '<C-s>')
      user:sees('┃ ' .. text)
    end
    user:types('gg')
    user:sees('one', '┃ First.', 'two', 'three', 'four', '┃ Middle.', 'five', 'six', 'seven', '┃ Last.')
    user:types('3G', '<Space>vc')
    user:sees('Change comment on deleted lines at a.txt:3')
    user:types('<Esc>q', '3GV', '<Space>vc')
    user:sees('Comment on a.txt:3')
    user:types('Line.<C-s>')
    user:sees('┃ Middle.', 'five', '┃ Line.')
    w:agent_reads(w:agent_starts(), 'First.', '-one', 'Middle.', '-four', 'Line.', 'Last.', '-seven')
  end },

  { 'a comment on deleted lines from the list', function(w)
    w:write('a.txt', BEFORE)
    local user = w:opens_neovim({ file = 'a.txt' })
    w:agent_edits({ ['a.txt'] = 'one\nthree\nfour\nfive\nsix\nseven\n' })
    user:sees('two', 'three', 'The agent is done')
    user:types('<Space>vv')
    user:is_at('- two')
    user:types('c')
    user:sees('Comment on deleted lines at a.txt:2')
    user:types('Why?<C-s>')
    user:sees('- two', '┃ Why?')
    w:agent_reads(w:agent_starts(), 'Why?', '-two')
  end },

  { 'the user can change and delete a comment', function(w)
    local user = reviewing(w)
    user:types('3G', '<Space>vc')
    user:sees('Comment on')
    user:types('First.<C-s>')
    user:sees('┃ First.')
    user:types('<Space>vc')
    user:sees('Change comment on')
    user:types('ccSecond.<C-s>')
    user:sees('┃ Second.')
    user:does_not_see('First.')
    user:types('<Space>vc')
    user:sees('Change comment on')
    user:types('dd<CR>')
    user:does_not_see('Second.')
  end },

  { 'the list shows all changes and the code follows', function(w)
    w:write('src/a.txt', BEFORE)
    w:write('b.txt', 'x\ny\nz\n')
    local user = w:opens_neovim()
    w:agent_edits({ ['src/a.txt'] = AFTER, ['b.txt'] = 'x\nz\n' })
    user:sees('The agent is done')
    user:types('<Space>vv')
    user:sees('3 changes in 2 files', 'b.txt', '- y', 'a.txt', 'src', '~ TWO')
    user:types('G')
    user:sees('seven') -- only in the code of a.txt
    user:types('gg')
    user:is_at('b.txt')
    user:types('jj') -- over the empty line
    user:is_at('a.txt')
    user:types('G<CR>')
    user:is_at('FIVE')
    assert(user:lua('return vim.fn.expand("%:t")') == 'a.txt')
    user:types('<Space>vv')
    user:does_not_see('go to the code')
  end },

  { 'the list opens at the change under the cursor', function(w)
    w:write('a.txt', BEFORE)
    local user = w:opens_neovim({ file = 'a.txt' })
    w:agent_edits({ ['a.txt'] = 'one\nTWO\nTHREE\nfour\nFIVE\nsix\nseven\n' })
    user:sees('THREE')
    user:types('3G', '<Space>vv')
    user:is_at('~ TWO')
  end },

  { 'q in the list leads back to where the user was', function(w)
    w:write('a.txt', BEFORE)
    w:write('b.txt', BEFORE)
    local user = w:opens_neovim({ file = 'a.txt' })
    w:agent_edits({ ['a.txt'] = AFTER, ['b.txt'] = AFTER })
    user:sees('TWO')
    user:types('7G', '<Space>vv')
    user:sees('3/4') -- the next change, in b.txt
    user:types('q')
    user:is_at('seven')
    assert(user:lua('return vim.fn.expand("%:t")') == 'a.txt')
  end },

  { 'the list opens from the help', function(w)
    w:write('a.txt', BEFORE)
    local user = w:opens_neovim()
    user:types(':help<CR>', ':only<CR>')
    user:sees('NVIM - help')
    w:agent_edits({ ['a.txt'] = AFTER })
    user:sees('To review')
    user:types('<Space>vv')
    user:is_at('~ TWO')
    user:sees('NVIM - help')
  end },

  { 'a long comment is visible as a whole, also next to the list', function(w)
    local user = reviewing(w)
    user:types('3G', '<Space>vc')
    user:sees('Comment on')
    user:types('This is a long comment that does not fit into one line when the list is open, end.<C-s>')
    user:sees('is open, end.')
    user:types('<Space>vv')
    user:sees('Review')
    user:sees('┃ This is a long', '┃ ', 'end.')
  end },

  { 'a review with only the list', function(w)
    w:write('a.txt', BEFORE)
    w:write('b.txt', BEFORE)
    local user = w:opens_neovim({ file = 'a.txt' })
    local hook = w:agent_edits({ ['a.txt'] = AFTER, ['b.txt'] = AFTER })
    user:sees('TWO')
    user:types('<Space>vv')
    user:is_at('TWO')
    user:types('<Space>va') -- the same as "a"
    user:is_at('FIVE')
    user:types('c')
    user:sees('Comment on a.txt:5')
    user:types('Hm.<C-s>')
    user:sees('┃ Hm.')
    user:types('j')
    user:is_at('Hm.')
    user:types('d')
    user:does_not_see('Hm.')
    user:types('/b.txt<CR>', 'j', '<Space>vR') -- on a change: all in its file
    user:sees('Why revert these 2 changes?')
    user:types('<Esc>', 'k', 'r')
    user:sees('Why revert these 2 changes?')
    user:types('no<CR>')
    w:file_is('b.txt', BEFORE)
    user:sees('1 change in 1 file')
    user:types('s')
    user:sees('The agent works.')
    w:agent_reads(hook:wait().stdout, 'accepted', 'open', 'b.txt', 'reverted', 'reverted')
  end },

  { 'the review is closed while the agent works', function(w)
    local user = reviewing(w)
    user:types('2G')
    w:agent_starts()
    user:does_not_see('two')
    user:types('<Space>va')
    user:sees('The review is closed while the agent works.')
    w:agent_stops()
    user:sees('two', 'TWO')
    user:types('<Space>va')
    user:is_at('FIVE')
  end },

  { 'the user must first save a file with unsaved edits', function(w)
    local user = reviewing(w)
    user:types('Goextra<Esc>', '2G', '<Space>vr')
    user:sees('a.txt has unsaved edits.')
    user:types(':w<CR>', '<Space>vr')
    user:sees('Why revert?')
    user:types('<CR>')
    w:file_is('a.txt', (AFTER:gsub('TWO', 'two')) .. 'extra\n')
  end },

  { 'the agent changes a file while the user types in it', function(w)
    w:write('a.txt', BEFORE)
    local user = w:opens_neovim({ file = 'a.txt' })
    user:types('Gomy t')
    w:agent_edits({ ['a.txt'] = AFTER })
    user:types('ale') -- "l" would load the file if Vim asked now
    user:sees('seven', 'my tale')
    user:types('<Esc>')
    user:sees('The agent is done')
    user:types('u') -- without unsaved edits, the file loads again
    user:sees('two', 'TWO', 'five', 'FIVE')
    user:does_not_see('my tale')
  end },

  { 'the user hears about a waiting review, and about a turn without changes', function(w)
    local user = reviewing(w)
    user:quits()
    user = w:opens_neovim()
    user:sees('To review: 2 changes in 1 file.')
    user:types('<Space>vv', '/a.txt<CR>', 'a')
    user:sees('Nothing to review.')
    w:agent_starts()
    user:sees('The agent works.')
    w:agent_stops()
    user:sees('The agent is done. There are no changes to review.')
  end },

  { 'the user can hide the review', function(w)
    local user = reviewing(w)
    user:types('<Space>vt')
    user:does_not_see('two')
    user:types('<Space>vt')
    user:sees('two', 'TWO')
  end },

  { 'a second Neovim does not disturb and can take over', function(w)
    local first = reviewing(w)
    local second = w:opens_neovim({ file = 'a.txt' })
    second:types(':Rv start<CR>')
    second:sees('Another editor has the review of this project.')
    first:types('2G', '<Space>va')
    first:is_at('FIVE')
    first:quits()
    second:types('<CR>', ':doautocmd FocusGained<CR>')
    second:sees('TWO', 'five', 'FIVE')
  end },

  { 'Neovim explains that the program is missing', function(w)
    w:write('a.txt', BEFORE)
    local user = w:opens_neovim({ file = 'a.txt', program = 'rv-is-not-here' })
    user:sees('one')
    user:does_not_see('rv-is-not-here') -- not at the start
    user:types('<Space>va')
    user:sees('is not installed or not in the PATH')
  end },

  { 'only the user sets keys for the code', function(w)
    w:write('a.txt', BEFORE)
    local user = w:opens_neovim({ file = 'a.txt', keys = "vim.keymap.set('n', '<F2>', '<Plug>(rv-revert)')" })
    w:agent_edits({ ['a.txt'] = AFTER })
    user:sees('To review: 2 changes in 1 file. :Rv panel shows them.')
    user:types(':Rv next<CR>')
    user:is_at('TWO')
    user:sees('<F2> revert')
    user:does_not_see(' accept')
    user:types('<F2>')
    user:sees('Why revert?')
  end },

  { 'the user can change the keys of the list and of a comment', function(w)
    w:write('../config/nvim/after/ftplugin/rvpanel.lua', [[
      vim.keymap.del('n', 'a', { buffer = true })
      vim.keymap.set('n', 'x', '<Plug>(rv-accept)', { buffer = true })
    ]])
    w:write('../config/nvim/after/ftplugin/rvcomment.lua', [[
      vim.keymap.del('i', '<C-s>', { buffer = true })
      vim.keymap.set('i', '<F2>', '<Plug>(rv-save)', { buffer = true })
    ]])
    local user = reviewing(w)
    user:types('<Space>vv')
    user:is_at('TWO')
    user:sees('x  accept')
    user:types('c')
    user:sees('<F2> saves')
    user:types('Hm.<F2>')
    user:sees('┃ Hm.')
    user:types('x')
    user:sees('1 change in 1 file')
  end },

  { 'the text for the status line', function(w)
    local user = reviewing(w)
    user:types(':set laststatus=2 statusline=%{v:lua.require\'rv\'.status()}<CR>')
    user:sees('2 changes to review')
    w:agent_starts()
    user:sees('The agent works')
  end },

  { 'the list names the files that rv cannot review', function(w)
    w:write('latin1.txt', 'caf\233\n')
    local user = w:opens_neovim()
    w:agent_edits({ ['latin1.txt'] = 'th\233\n' })
    user:types('<Space>vv')
    user:sees('Not in the review:', 'latin1.txt')
  end },

  { 'the health check', function(w)
    w:write('.claude/settings.json', '{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"rv","args":["hook","claude"]}]}]}}')
    local user = w:opens_neovim()
    user:types(':checkhealth rv<CR>')
    user:sees('The server runs', 'hooks are missing', 'PreToolUse', 'asyncRewake')
  end },

  { 'the list below the code', function(w)
    w:write('a.txt', BEFORE)
    local user = w:opens_neovim({ file = 'a.txt', position = 'bottom' })
    w:agent_edits({ ['a.txt'] = AFTER })
    user:types('<Space>vv')
    user:sees('TWO', 'Review', '2 changes', 'a.txt', 'accept', 'close')
    user:types('a')
    user:sees('TWO', 'Review', '1 change')
  end },

  { 'the settings in the README', function(w)
    local readme = table.concat(vim.fn.readfile(w.plugin .. '/README.md'), '\n')
    w:write('.claude/settings.json', readme:match('```json\n(.-)```'))
    local user = w:opens_neovim()
    user:types(':checkhealth rv<CR>')
    user:sees('The settings are complete.')
  end },
}
