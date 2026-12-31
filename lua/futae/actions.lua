-- What the keys in the tree do. Each gets the tree.
local M = {}

local function open(command)
  return function(tree)
    local row = tree:current()
    if not row then
      return
    end
    if row.dir then
      tree:set_open(row, not row.open)
    else
      tree:edit(row.path, command)
    end
  end
end

M.open = open("edit")
M.split = open("split")
M.vsplit = open("vsplit")
M.tab = open("tabedit")

-- Like `open`, but on an open directory it goes to the first entry instead of closing it.
function M.enter(tree)
  local row = tree:current()
  if row and row.open then
    tree:move(1)
  else
    M.open(tree)
  end
end

-- Closes the directory, or the one the cursor is in.
function M.close_dir(tree)
  local row, line = tree:current()
  if not row then
    return
  end
  if not row.open then
    line = tree:parent(line)
    if not line then
      return
    end
    row = tree.rows[line]
    tree:goto_line(line)
  end
  tree:set_open(row, false)
end

function M.root_up(tree)
  local root = tree.root
  tree:set_root(vim.fs.dirname(root), root)
end

function M.root_here(tree)
  local row = tree:current()
  if row and row.dir then
    tree:set_root(row.path)
  end
end

function M.create(tree)
  local row = tree:current()
  local dir = tree.root
  if row then
    dir = row.open and row.path or vim.fs.dirname(row.path)
  end
  local shown = vim.fn.fnamemodify(dir, ":t")
  local moves = tree.moves
  vim.ui.input({ prompt = ("Create in %s (end with / for a directory): "):format(shown) }, function(name)
    -- The answer can come after a rename moved something else to `dir`.
    if name and name ~= "" and tree:is_current(moves) then
      tree:operate("create", { dir = dir, name = name })
    end
  end)
end

function M.rename(tree)
  local row = tree:current()
  if not row then
    return
  end
  local moves = tree.moves
  vim.ui.input({ prompt = "Rename to: ", default = row.name }, function(name)
    -- The answer can come after a rename moved something else to `row.path`.
    if name and name ~= "" and name ~= row.name and tree:is_current(moves) then
      tree:operate("rename", { from = row.path, name = name })
    end
  end)
end

function M.edit_names(tree)
  require("futae.names").start(tree)
end

function M.trash(tree)
  local paths = tree:targets()
  if #paths == 0 then
    return
  end
  local what = #paths == 1 and vim.fs.basename(paths[1]) or (#paths .. " items")
  local question = ("Move %s to the trash?"):format(what)
  if tree.confirm_trash and vim.fn.confirm(question, "&Yes\n&No", 2) ~= 1 then
    return
  end
  tree:clear_marks()
  tree:operate("trash", { paths = paths }, function()
    tree:forget_buffers(paths)
  end)
end

local function pick_up(mode)
  return function(tree)
    local paths = tree:targets()
    if #paths > 0 then
      tree.register = { mode = mode, paths = paths }
      tree:clear_marks()
      tree:draw()
    end
  end
end

M.copy = pick_up("copy")
M.cut = pick_up("move")

function M.paste(tree)
  local register = tree.register
  if not register then
    return tree:notify("nothing to paste", vim.log.levels.INFO)
  end
  local row = tree:current()
  local dest = tree.root
  if row then
    dest = row.open and row.path or vim.fs.dirname(row.path)
  end
  tree:transfer(register.mode, register.paths, dest)
end

function M.mark(tree)
  local row = tree:current()
  if row then
    tree.marks[row.path] = not tree.marks[row.path] or nil
    tree:draw()
    tree:move(1)
  end
end

function M.clear(tree)
  tree:clear_marks()
  tree:draw()
end

function M.undo(tree)
  tree:operate("undo", {})
end

function M.cancel(tree)
  tree:request("cancel", {}, function() end)
end

function M.toggle_hidden(tree)
  tree.hidden = not tree.hidden
  tree:refresh()
end

function M.refresh(tree)
  tree:refresh()
end

function M.system_open(tree)
  local row = tree:current()
  if row then
    vim.ui.open(row.path)
  end
end

function M.close(tree)
  tree:close()
end

function M.help(tree)
  tree:help()
end

-- What these do to a file goes by the row it is on.
for _, name in ipairs({
  "open",
  "split",
  "vsplit",
  "tab",
  "root_here",
  "create",
  "rename",
  "trash",
  "copy",
  "cut",
  "paste",
  "mark",
  "system_open",
}) do
  local action = M[name]
  M[name] = function(tree)
    if tree:is_current() then
      action(tree)
    end
  end
end

return M
