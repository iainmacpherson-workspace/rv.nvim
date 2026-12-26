local M = {}

--- Returns a color of a highlight group.
local function color(group, attribute)
  return vim.api.nvim_get_hl(0, { name = group, link = false })[attribute]
end

--- Mixes two colors. The amount is the part of the front color, from 0 to 1.
local function blend(front, back, amount)
  local result = 0
  for shift = 16, 0, -8 do
    local f, b = bit.band(bit.rshift(front, shift), 255), bit.band(bit.rshift(back, shift), 255)
    result = result * 256 + math.floor(f * amount + b * (1 - amount) + 0.5)
  end
  return result
end

--- Returns the same color without the grey in it. On a dark background, grey
--- makes a band so light that comments, which are often grey, disappear in it.
local function pure(c)
  local r, g, b = bit.rshift(c, 16), bit.band(bit.rshift(c, 8), 255), bit.band(c, 255)
  local grey = math.floor(math.min(r, g, b) * 0.7)
  return c - grey * 0x010101
end

--- Defines the highlight groups from the colorscheme. Groups that already exist
--- stay as they are.
function M.define()
  local dark = vim.o.background == 'dark'
  local back = color('Normal', 'bg') or (dark and 0x1c1c1c or 0xffffff)
  local front = color('Normal', 'fg') or (dark and 0xd0d0d0 or 0x303030)
  local add, delete, change = color('Added', 'fg'), color('Removed', 'fg'), color('Changed', 'fg')
  local add_band, delete_band = add, delete
  if dark then
    add_band, delete_band = pure(add), pure(delete)
  end
  -- Text on a colored background needs more contrast than the colorscheme
  -- gives.
  local strongest = dark and 0xffffff or 0x000000
  local strong = blend(strongest, front, 0.7)

  local groups = {
    -- A whole line is new or old.
    RvAdd = { bg = blend(add_band, back, dark and 0.30 or 0.20), ctermbg = 22 },
    RvDelete = { bg = blend(delete_band, back, dark and 0.34 or 0.22), ctermbg = 52 },
    -- Only a part of the line changed: the line is faint and the part is
    -- strong.
    RvAddLine = { bg = blend(add_band, back, dark and 0.12 or 0.06) },
    RvDeleteLine = { bg = blend(delete_band, back, dark and 0.14 or 0.07) },
    RvAddText = { bg = blend(add_band, back, dark and 0.60 or 0.36), fg = strong, ctermbg = 28, bold = true },
    RvDeleteText = { bg = blend(delete_band, back, dark and 0.60 or 0.38), fg = strong, ctermbg = 88, bold = true },
    RvCodeComment = { fg = blend(front, color('Comment', 'fg') or front, 0.5) },
    RvSignAdd = { fg = add, ctermfg = 2 },
    RvSignChange = { fg = change, ctermfg = 4 },
    RvSignDelete = { fg = delete, ctermfg = 1 },
    RvComment = { link = 'DiagnosticInfo' },
    RvHint = { fg = blend(strongest, back, 0.7), ctermfg = 246 },
    RvHintKey = { fg = blend(strongest, color('Special', 'fg') or front, 0.5), ctermfg = 6, bold = true },
  }
  for name, group in pairs(groups) do
    group.default = true
    vim.api.nvim_set_hl(0, name, group)
  end
end

return M
