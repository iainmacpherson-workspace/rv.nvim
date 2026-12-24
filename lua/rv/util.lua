local M = {}

--- Shows a message. In Insert mode, the user would not see it, so it waits
--- until they leave Insert mode.
---@param message string
---@param level? integer
function M.notify(message, level)
  --- Shows the message now.
  local function show()
    vim.notify(message, level or vim.log.levels.INFO, { title = 'rv' })
  end
  if vim.fn.mode() == 'i' then
    vim.api.nvim_create_autocmd('InsertLeave', { once = true, callback = vim.schedule_wrap(show) })
  else
    show()
  end
end

--- Shows a warning.
---@param message string
function M.warn(message)
  M.notify(message, vim.log.levels.WARN)
end

--- Shows an error.
---@param message string
function M.error(message)
  M.notify(message, vim.log.levels.ERROR)
end

--- Returns the user's shortest key for the <Plug> mapping of an action, or nil.
--- A key of the buffer comes before a key for all buffers.
---@param action string for example "accept"
---@param buf? integer
---@param mode? string
---@return string?
function M.key(action, buf, mode)
  local plug = ('<Plug>(rv-%s)'):format(action)
  for _, maps in ipairs({ vim.api.nvim_buf_get_keymap(buf or 0, mode or 'n'), vim.api.nvim_get_keymap(mode or 'n') }) do
    local key
    for _, map in ipairs(maps) do
      if map.rhs == plug and (not key or #map.lhs < #key) then
        key = map.lhs
      end
    end
    if key then
      return key
    end
  end
end

--- Returns the key for an action, or its command if it has no key.
---@param action string
---@return string
function M.key_or_command(action)
  return M.key(action) or ':Rv ' .. action
end

--- Returns a number with its noun, for example "1 change" or "2 changes".
---@param n integer
---@param noun string
---@return string
function M.count(n, noun)
  return ('%d %s%s'):format(n, noun, n == 1 and '' or 's')
end

--- Returns one name for a file, even if a path has a symbolic link.
---@param path string
---@return string
function M.real(path)
  local folder = vim.uv.fs_realpath(vim.fs.dirname(path))
  if folder then
    path = vim.fs.joinpath(folder, vim.fs.basename(path))
  end
  return vim.fs.normalize(path)
end

--- Returns the path of a buffer, or nil if it is not a file.
---@param buf integer
---@return string?
function M.buf_path(buf)
  if vim.bo[buf].buftype ~= '' then
    return nil
  end
  local name = vim.api.nvim_buf_get_name(buf)
  if name == '' or name:match('^%a[%w+.-]+://') then
    return nil
  end
  return M.real(name)
end

--- Returns the loaded buffer of a file, or nil.
---@param path string
---@return integer?
function M.loaded_buf(path)
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(buf) and M.buf_path(buf) == path then
      return buf
    end
  end
end

--- Breaks a text into lines that are not wider than width.
---@param text string
---@param width integer
---@return string[]
function M.wrap(text, width)
  local out = {}
  for _, line in ipairs(vim.split(text, '\n', { plain = true })) do
    local current = ''
    for word in line:gmatch('%s*%S+') do
      if current ~= '' and vim.fn.strdisplaywidth(current .. word) > width then
        out[#out + 1] = current
        word = word:gsub('^%s+', '')
        current = ''
      end
      current = current .. word
    end
    out[#out + 1] = current
  end
  return out
end

return M
