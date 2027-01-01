-- Two trees side by side in floating windows, to take files from one to the other.
local Tree = require("futae.tree")

local M = {}

function M.new(opts, shared)
  local left, right = Tree.new(opts, shared), Tree.new(opts, shared)
  local pair = { left = left, right = right, active = left }
  left.pair, right.pair = pair, pair
  left.other, right.other = right, left
  return pair
end

-- Without `left` both are as they were left. `reveal` is for the left one. Returns whether they are
-- shown.
function M.show(pair, left, right, reveal)
  if #pair.left:windows() == 0 then
    local win = vim.api.nvim_get_current_win()
    -- To go back to, and to open files in.
    pair.back = win
    pair.from = Tree.file_window({ win, vim.fn.win_getid(vim.fn.winnr("#")) })
  end
  local active = left and pair.left or pair.active
  for _, tree in ipairs({ active.other, active }) do
    local is_left = tree == pair.left
    if not tree:show(is_left and left or not is_left and right or nil, is_left and reveal or nil) then
      return false
    end
  end
  return true
end

return M
