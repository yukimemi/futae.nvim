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

-- After `lines` were written: the names that were renamed count as written. Those that could not
-- be, and what was edited since, stay, to be written again. `moved` is nil if nothing had to move.
local function keep(tree, names, asked, lines, moved)
  if tree.names ~= names then
    return
  end
  if moved then
    local paths = tree:followed(
      vim.tbl_map(function(row)
        return row.path or false
      end, names.rows),
      moved
    )
    for ix, row in ipairs(names.rows) do
      names.rows[ix] = vim.tbl_extend("force", row, { path = paths[ix] or nil })
    end
  end
  for _, ix in ipairs(asked) do
    -- The name can hold a literal $NAME.
    local path = vim.fs.normalize(names.rows[ix].path, { expand_env = false })
    if not moved or vim.fs.basename(path) == lines[ix] then
      names.shown[ix] = lines[ix]
    end
  end
  local now = vim.api.nvim_buf_get_lines(names.buf, 0, -1, false)
  -- Lines deleted since are a change too.
  local modified = #now ~= #names.shown
  for ix, line in ipairs(now) do
    modified = modified or line ~= names.shown[ix]
  end
  vim.bo[names.buf].modified = modified
  decorate(tree, names)
end

-- The client the names were written to, unless it exited before they could be sent to it.
local function writing(names)
  local client = names.writing
  if client and client.dead and not client.ready then
    names.writing = nil
  end
  return names.writing
end

local function save(tree, names)
  local buf = names.buf
  if writing(names) then
    if not names.writing.dead then
      -- The same again would undo a swap.
      return tree:notify("still renaming; write again when it is done", vim.log.levels.WARN)
    end
    -- It exited without saying what it renamed, so the names are no longer known to be where they
    -- were: written again, a swap that was done would be undone.
    return tree:notify("futae exited while renaming, so these names can't be written; :e! goes back to the tree")
  end
  -- From an `:e!` while a client that exited was renaming.
  names.reloaded = nil
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  if #lines ~= #names.rows then
    local message = "nothing renamed: %d lines for %d files; keep one line per file"
    return tree:notify(message:format(#lines, #names.rows))
  end
  local renames, asked = {}, {}
  for ix, row in ipairs(names.rows) do
    if lines[ix] ~= names.shown[ix] then
      if not row.path then
        return tree:notify(("nothing renamed: %s is not valid Unicode"):format(names.shown[ix]))
      end
      renames[#renames + 1] = { from = row.path, name = lines[ix] }
      asked[#asked + 1] = ix
    end
  end
  local current = tree:current()
  local at = current and current.path

  -- `failed` is the error that renamed nothing. Names that could not be renamed futae has already
  -- reported; they leave the buffer modified, as do edits made after writing.
  local finished, failed, waiting = false, nil, true
  local function settle()
    if failed then
      tree:notify(failed)
    end
    -- `:e!` while they were written took the changes back, so it is back to the tree, which is
    -- read again then, unless the names were edited since.
    local reloaded = names.reloaded
    names.reloaded = nil
    local function done()
      if tree.names ~= names then
        return false
      end
      if reloaded then
        return vim.deep_equal(vim.api.nvim_buf_get_lines(buf, 0, -1, false), reloaded)
      end
      return not failed and not vim.bo[buf].modified
    end
    if not done() then
      if reloaded and tree.names == names then
        local message = "names edited after :e! while they were written show the old names; :e! takes them back"
        tree:notify(message, vim.log.levels.WARN)
      end
      return
    end
    if reloaded and not failed then
      for _, ix in ipairs(asked) do
        if names.shown[ix] ~= lines[ix] then
          -- A name that could not be renamed keeps its path, where something else can have been
          -- renamed to, so the rows of the tree can't be trusted until it is read again. It stays
          -- here, as it does without the :e!, with the names taken back.
          return fill(tree, names)
        end
      end
    end
    -- Not from within the autocommand that writes the buffer, which goes away.
    vim.schedule(function()
      if done() then
        leave(tree, at)
      end
    end)
  end
  if #renames == 0 then
    vim.bo[buf].modified = false
    return settle()
  end
  local function finish()
    finished = true
    names.writing = nil
    if not waiting then
      settle()
    end
  end
  local sent = tree:request("rename_all", { renames = renames }, function(err, result)
    if err then
      failed = err
      finish()
    elseif not result.queued then
      keep(tree, names, asked, lines, nil)
      finish()
    end
  end, function(report)
    at = at and tree:followed({ at }, report.moved)[1]
    keep(tree, names, asked, lines, report.moved)
    tree:refresh(at)
    finish()
  end)
  -- The client the renames went to.
  names.writing = sent and not finished and tree.client or nil
  -- Until it is known whether the names were renamed, so that `:wq` doesn't quit if they were not.
  vim.wait(5000, function()
    return finished or not tree.client or tree.client.dead
  end, 5)
  waiting = false
  if finished then
    settle()
  end
end

local function reload(tree, names)
  fill(tree, names)
  if writing(names) and not names.writing.dead then
    -- These are the names from before. Left here, they would be written as new ones once the
    -- renames are done, so it is back to the tree then. Not before: until futae has said what it
    -- moved, the rows of the tree are where things were.
    names.reloaded = vim.deepcopy(names.shown)
  elseif writing(names) then
    -- Not from within the autocommand that reads the buffer, which goes away.
    vim.schedule(function()
      if tree.names == names then
        leave(tree, nil)
      end
    end)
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
  -- What it moves would not be where the names say.
  if tree.client and not tree.client.dead and tree.client:busy() then
    return tree:notify("a file operation is still running; R when it is done", vim.log.levels.WARN)
  end
  -- Nor is what was moved, until the tree has been read again.
  if tree.unread then
    tree:refresh()
    return tree:notify("the tree is being read again; R when it is shown", vim.log.levels.WARN)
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
      -- Writing waits for the renames, and buffers that follow them must see their autocommands.
      nested = true,
      callback = function()
        callback(tree, names)
      end,
    })
  end
  on("BufWriteCmd", save)
  on("BufReadCmd", reload)
  on({ "TextChanged", "InsertLeave" }, decorate)
  on("BufWipeout", function()
    if tree.names == names then
      tree.names = nil
    end
  end)
  vim.keymap.set("n", "<Esc>", function()
    M.stop(tree)
  end, { buffer = buf, nowait = true, desc = "futae: back to the tree" })

  -- In all tab pages, as a tree beside it could not be read again.
  for _, shown in ipairs(vim.fn.win_findbuf(tree.buf)) do
    tree:put(shown, buf)
    vim.wo[shown][0].winbar = "%#Title#%<:w renames, <Esc> goes back"
  end
  vim.bo[buf].filetype = "futae-names"
  vim.api.nvim_win_set_cursor(win, { cursor[1], 0 })
end

return M
