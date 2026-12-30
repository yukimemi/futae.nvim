-- Renaming by editing the names in the tree. They are in a buffer of their own, which takes the
-- place of the tree until it is written, so that all keys are Neovim's.
local M = {}

local ns = vim.api.nvim_create_namespace("futae-names")

-- What is around the names is only drawn, so that it can't be edited. It belongs to the lines by
-- their position, as the names themselves do.
local function decorate(tree, names)
  vim.api.nvim_buf_clear_namespace(names.buf, ns, 0, -1)
  for ix, line in ipairs(vim.api.nvim_buf_get_lines(names.buf, 0, #names.rows, false)) do
    local row, old = names.rows[ix], names.shown[ix]
    local before, icon, group = tree:prefix(row)
    vim.api.nvim_buf_set_extmark(names.buf, ns, ix - 1, 0, {
      virt_text = { { before }, { icon, group } },
      virt_text_pos = "inline",
      right_gravity = false,
    })
    if line ~= old then
      vim.api.nvim_buf_set_extmark(names.buf, ns, ix - 1, 0, { virt_text = { { "← " .. old, "Comment" } } })
    elseif row.dir then
      vim.api.nvim_buf_set_extmark(names.buf, ns, ix - 1, 0, { end_col = #line, hl_group = "FutaeDirectory" })
    end
  end
end

local function fill(tree, names)
  local buf = names.buf
  -- Undo must not go back to the empty buffer.
  vim.bo[buf].undolevels = -1
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, names.shown)
  vim.bo[buf].undolevels = vim.go.undolevels
  vim.bo[buf].modified = false
  decorate(tree, names)
end

-- Shows the tree again, at `reveal`.
local function leave(tree, reveal)
  local buf = tree.names.buf
  tree.names = nil
  vim.bo[buf].modified = false
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    tree:put(win, tree.buf)
  end
  tree:draw_title()
  tree:refresh(reveal)
end

local function save(tree, names)
  local buf = names.buf
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  if #lines ~= #names.rows then
    local message = "nothing renamed: %d lines for %d files; keep one line per file"
    return tree:notify(message:format(#lines, #names.rows))
  end
  local renames = {}
  for ix, row in ipairs(names.rows) do
    if lines[ix] ~= names.shown[ix] then
      if not row.path then
        return tree:notify(("nothing renamed: %s is not valid Unicode"):format(names.shown[ix]))
      end
      renames[#renames + 1] = { from = row.path, name = lines[ix] }
    end
  end
  local current = tree:current()
  local at = current and current.path

  local answered, failed, waiting = false, nil, true
  local function settle()
    if failed then
      return tree:notify(failed)
    end
    if tree.names == names then
      vim.bo[buf].modified = false
      -- Not from within the autocommand that writes the buffer, which goes away.
      vim.schedule(function()
        if tree.names == names then
          leave(tree, at)
        end
      end)
    end
  end
  if #renames == 0 then
    return settle()
  end
  tree:request("rename_all", { renames = renames }, function(err)
    answered, failed = true, err
    if not waiting then
      settle()
    end
  end, function(report)
    at = at and tree:followed(at, report.moved)
    tree:refresh(at)
  end)
  -- Until it is known whether the names are fine, so that `:wq` doesn't quit if they are not.
  vim.wait(5000, function()
    return answered or not tree.client or tree.client.dead
  end, 5)
  waiting = false
  if answered then
    settle()
  end
end

-- Goes back to the tree. False if there are changes that would be lost.
function M.stop(tree)
  local names = tree.names
  if not names then
    return true
  end
  if vim.bo[names.buf].modified then
    tree:notify("the names are not written: :w renames, :e! takes the changes back", vim.log.levels.WARN)
    return false
  end
  local row = tree:current()
  leave(tree, row and row.path)
  return true
end

function M.start(tree)
  local win = tree:window()
  if tree.names or not win or #tree.rows == 0 then
    return
  end
  local cursor = vim.api.nvim_win_get_cursor(win)
  local buf = vim.api.nvim_create_buf(false, false)
  local names = { buf = buf, rows = tree.rows, shown = {} }
  for ix, row in ipairs(names.rows) do
    names.shown[ix] = row.name:gsub("\n", "?")
  end
  tree.names = names
  -- An answer still to come is for the tree.
  tree.asked = tree.asked + 1

  vim.bo[buf].buftype = "acwrite"
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].swapfile = false
  vim.api.nvim_buf_set_name(buf, "futae://names")
  fill(tree, names)
  local function on(event, callback)
    vim.api.nvim_create_autocmd(event, {
      buffer = buf,
      callback = function()
        callback(tree, names)
      end,
    })
  end
  on("BufWriteCmd", save)
  on("BufReadCmd", fill)
  on({ "TextChanged", "InsertLeave" }, decorate)
  on("BufWipeout", function()
    if tree.names == names then
      tree.names = nil
    end
  end)
  vim.keymap.set("n", "<Esc>", function()
    M.stop(tree)
  end, { buffer = buf, nowait = true, desc = "futae: back to the tree" })

  tree:put(win, buf)
  vim.wo[win][0].winbar = "%#Title#%<:w renames, <Esc> goes back"
  vim.bo[buf].filetype = "futae-names"
  vim.api.nvim_win_set_cursor(win, { cursor[1], 0 })
end

return M
