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
  local dir = tree:destination()
  local shown = vim.fn.fnamemodify(dir, ":t")
  local moves = tree.shared.moves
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
  local moves = tree.shared.moves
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
  if tree.shared.confirm_trash and vim.fn.confirm(question, "&Yes\n&No", 2) ~= 1 then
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
      tree.shared.register = { mode = mode, paths = paths }
      tree:clear_marks()
      -- What was cut before can be in another one.
      tree.draw_all(tree.shared)
    end
  end
end

M.copy = pick_up("copy")
M.cut = pick_up("move")

-- Puts what fnamemodify() makes of each path on the clipboard, one per line.
local function copy_text(modifier)
  return function(tree)
    local paths = tree:selected()
    local path_modifier = modifier
    if #paths == 0 and modifier == ":h" then
      -- An empty directory has a path too.
      paths, path_modifier = { tree.root }, ""
    end
    local lines, seen = {}, {}
    for _, path in ipairs(paths) do
      local line = vim.fn.fnamemodify(path, path_modifier)
      if vim.fn.has("win32") == 1 then
        line = line:gsub("/", "\\")
      end
      if modifier ~= ":h" or not seen[line] then
        seen[line] = true
        lines[#lines + 1] = line
      end
    end
    if #lines == 0 then
      return
    end
    local text = table.concat(lines, "\n")
    vim.fn.setreg('"', text)
    vim.fn.setreg("+", text)
    tree:clear_marks()
    tree:draw()
    tree:notify("copied " .. (#lines == 1 and text or #lines .. " lines"), vim.log.levels.INFO)
  end
end

M.copy_path = copy_text("")
M.copy_name = copy_text(":t")
M.copy_directory = copy_text(":h")

function M.paste(tree)
  local register = tree.shared.register
  if not register then
    return tree:notify("nothing to paste", vim.log.levels.INFO)
  end
  tree:transfer(register.mode, register.paths, tree:destination())
end

-- Goes to the other pane, which can have been closed by itself.
function M.switch_pane(tree)
  tree.pair.active = tree.other
  local win = tree.other:window()
  if win then
    vim.api.nvim_set_current_win(win)
  else
    tree.other:show()
  end
end

-- Calls `act` with the other pane and where the cursor of that one is.
local function with_other(tree, act)
  local other = tree.other
  if not other:window() or not other.root then
    return tree:notify("the other pane shows no directory", vim.log.levels.WARN)
  end
  if other:is_current() then
    act(other, other:destination())
  end
end

local function to_other(mode)
  return function(tree)
    with_other(tree, function(other, dest)
      local paths = tree:targets()
      if #paths > 0 then
        tree:clear_marks()
        tree:draw()
        tree:transfer(mode, paths, dest, other)
      end
    end)
  end
end

M.copy_to_other = to_other("copy")
M.move_to_other = to_other("move")

function M.sync_other(tree)
  if tree.root then
    tree.other:set_root(tree.root)
  end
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
  "copy_path",
  "copy_name",
  "copy_directory",
  "paste",
  "copy_to_other",
  "move_to_other",
  "sync_other",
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
