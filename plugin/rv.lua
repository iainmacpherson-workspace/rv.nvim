if vim.g.loaded_rv then
  return
end
vim.g.loaded_rv = true

if vim.fn.has('nvim-0.11') == 0 then
  vim.notify('rv needs Neovim 0.11 or later.', vim.log.levels.ERROR)
  return
end

local commands = {
  panel = 'List of changes',
  next = 'Next change',
  prev = 'Previous change',
  accept = 'Accept the change',
  accept_file = 'Accept all changes in the file',
  revert = 'Revert the change',
  revert_file = 'Revert all changes in the file',
  comment = 'Comment',
  submit = 'Submit to the agent',
  toggle = 'Show or hide the review in the code',
  start = 'Start the server',
  stop = 'Stop the server',
}

-- <Plug>(rv-accept) does the same as ":Rv accept". The user maps keys to these.
for name, desc in pairs(commands) do
  vim.keymap.set('n', ('<Plug>(rv-%s)'):format(name), function()
    require('rv')[name]()
  end, { desc = desc })
end
vim.keymap.set('x', '<Plug>(rv-comment)', ':Rv comment<CR>', { silent = true, desc = commands.comment })

vim.api.nvim_create_user_command('Rv', function(args)
  local name = args.args == '' and 'panel' or args.args
  if not commands[name] then
    return vim.notify(('rv: "%s" is not a command.'):format(name), vim.log.levels.ERROR)
  end
  if name == 'comment' and args.range > 0 then
    return require('rv').comment(args.line1, args.line2)
  end
  require('rv')[name]()
end, {
  nargs = '?',
  range = true,
  desc = 'Review the changes of the agent',
  complete = function(lead)
    local names = vim.tbl_filter(function(name)
      return vim.startswith(name, lead)
    end, vim.tbl_keys(commands))
    table.sort(names)
    return names
  end,
})

--- Starts the plugin after the config of the user.
local function load()
  vim.schedule(function()
    require('rv').load()
  end)
end

if vim.v.vim_did_enter == 1 then
  load()
else
  vim.api.nvim_create_autocmd('VimEnter', { once = true, callback = load })
end
