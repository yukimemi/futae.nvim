-- A tree in its window, shown in any number of tab pages: the one at the side or floating, and two
-- more as panes side by side.
local actions = require("futae.actions")
local names = require("futae.names")

local Tree = {}
Tree.__index = Tree

local ns = vim.api.nvim_create_namespace("futae")

local HELP = {
  open = "Open the file, or open and close the directory",
  enter = "Open; from an open directory go into it",
  close_dir = "Close the directory, or the one around the cursor",
  split = "Open in a split",
  vsplit = "Open in a vertical split",
  tab = "Open in a tab",
  root_up = "Show the directory above",
  root_here = "Make this directory the root",
  create = "Create a file, or a directory with a trailing /",
  rename = "Rename",
  edit_names = "Edit all names in place; :w renames",
  trash = "Move to the trash",
  copy = "Copy, to be pasted with p",
  cut = "Cut, to be pasted with p",
  copy_path = "Copy the full path to the clipboard",
  copy_name = "Copy the name to the clipboard",
  copy_directory = "Copy the path of the directory it is in to the clipboard",
  paste = "Paste next to the cursor, or into an open directory",
  mark = "Mark",
  clear = "Clear the marks",
  undo = "Undo the last file operation",
  cancel = "Cancel the running file operation",
  toggle_hidden = "Show or hide hidden files",
  refresh = "Read the directories again",
  system_open = "Open with the default program",
  switch_pane = "Go to the other pane",
  copy_to_other = "Copy to the other pane, to where p would put it there",
  move_to_other = "Move to the other pane, to where p would put it there",
  sync_other = "Show this directory in the other pane",
  close = "Close",
  help = "Show this list",
}

-- These keys are only there with two panes.
local PAIRED = { switch_pane = true, copy_to_other = true, move_to_other = true, sync_other = true }

-- What the trees have in common, so that files can be taken from one to another, and `u` in one
-- undoes what was done in another.
function Tree.share()
  return {
    trees = {},
    hidden = false,
    confirm_trash = true,
    -- Counts what was moved, so that a question answered later can tell.
    moves = 0,
  }
end

function Tree.new(opts, shared)
  local tree = setmetatable({
    opts = opts,
    shared = shared,
    rows = {},
    open = {},
    marks = {},
    hidden = shared.hidden,
    asked = 0,
  }, Tree)
  table.insert(shared.trees, tree)
  return tree
end

local function notify(message, level)
  vim.notify("futae: " .. message, level or vim.log.levels.ERROR)
end

function Tree:notify(message, level)
  notify(message, level)
end

-- Whether the names are edited in one of the trees.
local function is_editing(shared)
  return vim.iter(shared.trees):any(function(tree)
    return tree.names ~= nil
  end)
end

-- Reads all trees again. `tree` goes to `reveal`.
function Tree.refresh_all(shared, tree, reveal)
  for _, each in ipairs(shared.trees) do
    each:read(each == tree and reveal or nil)
  end
end

local move_all

local function start_client(opts, shared)
  return require("futae.client").start(opts, {
    finished = function(report)
      shared.progress = nil
      move_all(shared, report.moved)
      for _, message in ipairs(report.errors) do
        notify(message)
      end
    end,
    progress = function(progress)
      shared.progress = progress
      for _, tree in ipairs(shared.trees) do
        tree:draw_title()
      end
    end,
    exit = notify,
  }, function(hello)
    if not shared.greeted then
      shared.greeted = true
      shared.hidden = hello.hidden
      shared.confirm_trash = hello.confirm_trash
      if hello.hidden then
        for _, tree in ipairs(shared.trees) do
          tree.hidden = true
        end
        Tree.refresh_all(shared)
      end
    end
  end)
end

-- `done` makes it a file operation. The cursor of `into`, by default this tree, goes to what it
-- made. Returns whether it was sent.
function Tree:request(method, params, callback, done, into)
  local shared = self.shared
  -- One that was asked for before, as by a question still open, would move files away from the
  -- names being edited.
  if done and is_editing(shared) and method ~= "rename_all" then
    self:notify(("no %s while the names are edited"):format(method), vim.log.levels.WARN)
    return false
  end
  local client = shared.client
  if not client or client.dead then
    local err
    client, err = start_client(self.opts, shared)
    if not client then
      self:notify(err)
      return false
    end
    shared.client = client
  end
  client:request(method, params, callback, done and function(report)
    Tree.refresh_all(shared, into or self, report.focus)
    done(report)
  end)
  return true
end

-- Whether the rows are where things are, or will be again in a moment. Between a rename and the
-- tree being read again, the path of a row can be that of another file. `since` is `moves` when
-- the paths in hand were taken, as by a question asked then.
function Tree:is_current(since)
  local shared = self.shared
  if shared.discarded then
    return false
  end
  if is_editing(shared) then
    self:notify("nothing done, as the names are edited", vim.log.levels.WARN)
    return false
  end
  local client = shared.renaming and shared.renaming.writing
  if client and not client.dead then
    self:notify("still renaming; try again when it is done", vim.log.levels.WARN)
    return false
  end
  if client then
    -- It exited without saying what it renamed, so what was marked or cut can be another file now.
    shared.renaming = nil
    shared.moves = shared.moves + 1
    shared.register = nil
    for _, tree in ipairs(shared.trees) do
      tree.unread = tree.asked + 1
      tree.marks = {}
    end
  end
  if self.unread then
    self:refresh()
    self:notify("the tree is being read again; try again when it is shown", vim.log.levels.WARN)
    return false
  end
  if since and since ~= shared.moves then
    self:notify("files were moved meanwhile; nothing done", vim.log.levels.WARN)
    return false
  end
  return true
end

-- Runs a file operation. `done` is called when it has finished, with how it went.
function Tree:operate(method, params, done)
  self:request(method, params, function(err, result)
    if err then
      self:notify(err)
    elseif not result.queued and method == "undo" then
      self:notify("nothing to undo", vim.log.levels.INFO)
    end
  end, done or function() end)
end

-- `into` is the tree `dest` is shown in, by default this one.
function Tree:transfer(mode, paths, dest, into, conflict)
  local shared = self.shared
  local moves = shared.moves
  local params = { mode = mode, sources = paths, dest = dest, conflict = conflict }
  self:request("transfer", params, function(err, result)
    if err then
      return self:notify(err)
    end
    if result.taken then
      local what = #result.taken == 1 and (result.taken[1] .. " already exists")
        or (#result.taken .. " names are already taken")
      local answers = {
        { "skip", "Skip" },
        { "replace", "Replace; the old one goes to the trash" },
        { "keep_both", "Keep both" },
      }
      vim.ui.select(answers, {
        prompt = what,
        format_item = function(answer)
          return answer[2]
        end,
      }, function(answer)
        -- The answer can come after a rename moved something else to `dest`.
        if answer and self:is_current(moves) then
          self:transfer(mode, paths, dest, into, answer[1])
        end
      end)
    end
  end, function(report)
    -- What was moved is no longer where the register says.
    if mode == "move" and report.done > 0 and shared.register and shared.register.paths == paths then
      shared.register = nil
      Tree.draw_all(shared)
    end
  end, into)
end

-- Where `p` puts files: next to the cursor, or into the directory it is on if that is open.
function Tree:destination()
  local row = self:current()
  if row then
    return row.open and row.path or vim.fs.dirname(row.path)
  end
  return self.root
end

-- The window in the current tab page, also while the names are edited in it.
function Tree:window()
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local buf = vim.api.nvim_win_get_buf(win)
    if buf == self.buf or (self.names and buf == self.names.buf) then
      return win
    end
  end
end

-- The one of `window`, and that of the other pane if there is one.
function Tree:windows()
  local wins = { self:window() }
  wins[#wins + 1] = self.other and self.other:window()
  return wins
end

function Tree:is_float(win)
  return vim.api.nvim_win_get_config(win).relative ~= ""
end

-- In the middle of the screen, or one half of that for a pane.
function Tree:float_config()
  local opts = self.pair and self.opts.panes or self.opts.float
  local lines = vim.o.lines - vim.o.cmdheight
  local width = math.floor(vim.o.columns * opts.width)
  local height = math.max(math.floor(lines * opts.height) - 2, 1)
  local col = math.max(math.floor((vim.o.columns - width) / 2), 0)
  if self.pair then
    local left = math.floor(width / 2)
    if self == self.pair.left then
      width = left
    else
      col, width = col + left, width - left
    end
  end
  return {
    relative = "editor",
    -- The border is around it.
    width = math.max(width - 2, 1),
    height = height,
    row = math.max(math.floor((lines - height) / 2) - 1, 0),
    col = col,
    border = opts.border,
    -- Below the ones that ask for a name.
    zindex = 40,
  }
end

function Tree:resize_floats()
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    local buf = vim.api.nvim_win_get_buf(win)
    if (buf == self.buf or (self.names and buf == self.names.buf)) and self:is_float(win) then
      vim.api.nvim_win_set_config(win, self:float_config())
    end
  end
end

-- Options of a window belong to the buffer in it as well, so each buffer needs them.
function Tree:dress(win)
  for name, value in pairs({
    winfixwidth = true,
    winfixbuf = true,
    number = false,
    relativenumber = false,
    signcolumn = "no",
    foldcolumn = "0",
    statuscolumn = "",
    cursorline = true,
    colorcolumn = "",
    wrap = false,
    list = false,
    spell = false,
  }) do
    vim.wo[win][0][name] = value
  end
  if self.pair then
    -- Tells which pane the keys go to.
    vim.wo[win][0].winhighlight = "WinBar:Title,WinBarNC:Comment"
  end
end

function Tree:put(win, buf)
  vim.wo[win][0].winfixbuf = false
  vim.api.nvim_win_set_buf(win, buf)
  self:dress(win)
end

-- The keys of this tree, with what they do.
function Tree:keys()
  local keys = {}
  for lhs, name in pairs(self.opts.keys) do
    if name and (self.pair or not PAIRED[name]) then
      keys[lhs] = name
    end
  end
  return keys
end

local VISUAL = {
  trash = true,
  copy = true,
  cut = true,
  copy_path = true,
  copy_name = true,
  copy_directory = true,
  copy_to_other = true,
  move_to_other = true,
}

function Tree:_create_buffer()
  local buf = vim.api.nvim_create_buf(false, true)
  self.buf = buf
  vim.bo[buf].bufhidden = "hide"
  vim.bo[buf].modifiable = false
  vim.bo[buf].filetype = "futae"
  for lhs, name in pairs(self:keys()) do
    local action = type(name) == "function" and name or actions[name]
    vim.keymap.set(VISUAL[name] and { "n", "x" } or "n", lhs, function()
      action(self)
    end, { buffer = buf, nowait = true, silent = true, desc = "futae: " .. (HELP[name] or "custom") })
  end
end

-- `float` is where to show it: in a floating window, at the side, or if nil as the last time.
-- Returns whether it is shown.
function Tree:show(root, reveal, float)
  -- No tree is read while the names are edited in one.
  for _, tree in ipairs(self.shared.trees) do
    if not names.stop(tree) then
      return false
    end
  end
  if float == nil then
    float = self.pair ~= nil or self.float or false
  end
  if not self.buf or not vim.api.nvim_buf_is_valid(self.buf) then
    self:_create_buffer()
  end
  local win = self:window()
  if win and self:is_float(win) ~= float then
    self:close()
    win = nil
  end
  self.float = float
  if not win then
    win = vim.api.nvim_open_win(self.buf, true, float and self:float_config() or {
      split = self.opts.side,
      win = -1,
      width = self.opts.width,
    })
    self:dress(win)
  else
    vim.api.nvim_set_current_win(win)
  end
  self:draw_title()
  self:refresh(reveal, root or self.wanted_root or self.root or vim.fn.getcwd())
  return true
end

-- Closes all trees for good. False if that would lose names that are not written.
function Tree.discard_all(shared)
  for _, tree in ipairs(shared.trees) do
    if not names.stop(tree) then
      return false
    end
  end
  shared.discarded = true
  for _, tree in ipairs(shared.trees) do
    if tree.buf and vim.api.nvim_buf_is_valid(tree.buf) then
      for _, win in ipairs(vim.fn.win_findbuf(tree.buf)) do
        -- The last window stays, with something else in it.
        vim.wo[win][0].winfixbuf = false
        vim.wo[win][0].winfixwidth = false
      end
      vim.api.nvim_buf_delete(tree.buf, { force = true })
    end
  end
  return true
end

-- Closes both panes.
function Tree:close_pair()
  local pair, wins = self.pair, self:windows()
  if #wins == 0 or not names.stop(self) or not names.stop(self.other) then
    return
  end
  local current = vim.api.nvim_get_current_win()
  if vim.tbl_contains(wins, current) then
    pair.active = current == pair.left:window() and pair.left or pair.right
    -- Neovim would go to the window before, which is the other pane.
    if vim.tbl_contains(vim.api.nvim_tabpage_list_wins(0), pair.back) then
      vim.api.nvim_set_current_win(pair.back)
    end
  end
  for _, win in ipairs(wins) do
    vim.api.nvim_win_close(win, false)
  end
end

function Tree:close()
  if self.pair then
    return self:close_pair()
  end
  local win = self:window()
  if not win or not names.stop(self) then
    return
  end
  -- Another tab page can have it the other way.
  self.float = self:is_float(win)
  if #vim.api.nvim_tabpage_list_wins(0) == 1 then
    -- The last window can't be closed, so it shows something else.
    vim.wo[win][0].winfixbuf = false
    -- Unlike the other options this one stays with the window.
    vim.wo[win][0].winfixwidth = false
    vim.cmd.enew()
  else
    vim.api.nvim_win_close(win, false)
  end
end

function Tree:set_root(root, reveal)
  self:refresh(reveal, root)
end

function Tree:set_open(row, open)
  self.open[row.path] = open or nil
  self:refresh()
end

-- Whether one of the directories is in the other.
local function overlap(one, other)
  one = vim.fs.normalize(one, { expand_env = false }):gsub("/$", "") .. "/"
  other = vim.fs.normalize(other, { expand_env = false }):gsub("/$", "") .. "/"
  return vim.startswith(one, other) or vim.startswith(other, one)
end

-- Reads the directories again, of `root` if given. The cursor stays on its file, or goes to
-- `reveal`. Other trees with the same directories are read too: futae refuses to change a directory
-- that was replaced since it was last read, so none may be left with what was there before.
function Tree:refresh(reveal, root)
  self:read(reveal, root)
  local dir = self.wanted_root or self.root
  for _, tree in ipairs(self.shared.trees) do
    local other = tree.wanted_root or tree.root
    if tree ~= self and dir and other and overlap(dir, other) then
      if tree.buf and #vim.fn.win_findbuf(tree.buf) > 0 then
        tree:read()
      else
        -- It is read when it is shown.
        tree.unread = tree.asked + 1
      end
    end
  end
end

-- `refresh` of this tree alone. `self.root` changes only with the rows that go with it, so that
-- nothing acts on rows of one directory as if they were in another.
function Tree:read(reveal, root)
  -- The names being edited belong to the rows as they are. The trees are read again afterwards.
  if is_editing(self.shared) or not (root or self.wanted_root or self.root) then
    return
  end
  if not self.buf or not vim.api.nvim_buf_is_valid(self.buf) then
    return
  end
  self.asked = self.asked + 1
  local asked = self.asked
  -- An answer that is overtaken by the next one must not take its destination with it.
  self.reveal = reveal or self.reveal
  self.wanted_root = root or self.wanted_root
  self:request("tree", {
    root = self.wanted_root or self.root,
    open = vim.tbl_keys(self.open),
    reveal = self.reveal,
    hidden = self.hidden,
  }, function(err, result)
    if asked ~= self.asked then
      return
    end
    self.reveal = nil
    self.wanted_root = nil
    if err then
      return self:notify(err)
    end
    if self.unread and asked >= self.unread then
      self.unread = nil
    end
    local row = self:current()
    self.root = result.root
    self.rows = result.rows
    local line = result.cursor and result.cursor + 1
    for ix, new in ipairs(self.rows) do
      if new.open then
        self.open[new.path] = true
      end
      if not line and row and new.path == row.path then
        line = ix
      end
    end
    self:draw()
    if line then
      self:goto_line(line)
    end
  end)
end

local function icon_of(row, devicons)
  if row.dir then
    return row.open and "\u{f07c} " or "\u{f07b} ", "Directory"
  end
  if devicons then
    local icon, group = devicons.get_icon(row.name, nil, { default = true })
    return icon .. " ", group
  end
  return "", nil
end

-- What is before the name: the indent, the icon and its highlight group.
function Tree:prefix(row)
  local arrow = row.dir and (row.open and "▾ " or "▸ ") or "  "
  local before = ("  "):rep(row.depth) .. arrow
  if self.opts.icons then
    return before, icon_of(row, self.devicons)
  end
  return before, "", nil
end

-- In every tab page, since the rows and so the root are the same in all of them.
function Tree:draw_title()
  if not self.buf or not vim.api.nvim_buf_is_valid(self.buf) then
    return
  end
  local title = self.root and vim.fn.fnamemodify(self.root, ":~") or ""
  local progress = self.shared.progress
  if progress then
    local total = math.max(progress.total, 1)
    title = ("%d%% %s"):format(math.floor(progress.done * 100 / total), progress.current)
  end
  local winbar = (self.pair and "%<" or "%#Title#%<") .. title:gsub("%%", "%%%%")
  for _, win in ipairs(vim.fn.win_findbuf(self.buf)) do
    vim.wo[win][0].winbar = winbar
  end
end

function Tree.draw_all(shared)
  for _, tree in ipairs(shared.trees) do
    tree:draw()
  end
end

function Tree:draw()
  local buf = self.buf
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  local cut = {}
  local register = self.shared.register
  if register and register.mode == "move" then
    for _, path in ipairs(register.paths) do
      cut[path] = true
    end
  end
  -- Once, as looking for what is not installed takes long.
  local found, devicons = pcall(require, "nvim-web-devicons")
  self.devicons = found and devicons or nil
  local text, marks = {}, {}
  for ix, row in ipairs(self.rows) do
    local before, icon, group = self:prefix(row)
    -- A name can contain a line break outside of Windows.
    local name = row.name:gsub("\n", "?")
    text[ix] = before .. icon .. name
    local line, from = ix - 1, #before + #icon
    if group then
      marks[#marks + 1] = { line, #before, { end_col = from, hl_group = group } }
    end
    local highlight = cut[row.path] and "FutaeCut" or row.dir and "FutaeDirectory" or nil
    if highlight then
      marks[#marks + 1] = { line, from, { end_col = #text[ix], hl_group = highlight } }
    end
    if self.marks[row.path] then
      marks[#marks + 1] = { line, 0, { line_hl_group = "FutaeMarked" } }
    end
    if row.error then
      marks[#marks + 1] = { line, 0, { virt_text = { { row.error, "DiagnosticError" } } } }
    end
  end
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, text)
  vim.bo[buf].modifiable = false
  vim.bo[buf].modified = false
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  for _, mark in ipairs(marks) do
    vim.api.nvim_buf_set_extmark(buf, ns, mark[1], mark[2], mark[3])
  end
  self:draw_title()
end

-- The row under the cursor and its line.
function Tree:current()
  local win = self:window()
  if win then
    local line = vim.api.nvim_win_get_cursor(win)[1]
    return self.rows[line], line
  end
end

function Tree:goto_line(line)
  local win = self:window()
  if win and #self.rows > 0 then
    vim.api.nvim_win_set_cursor(win, { math.min(math.max(line, 1), #self.rows), 0 })
  end
end

function Tree:move(lines)
  local _, line = self:current()
  if line then
    self:goto_line(line + lines)
  end
end

-- The line of the directory the one at `line` is in.
function Tree:parent(line)
  local depth = self.rows[line].depth
  for ix = line - 1, 1, -1 do
    if self.rows[ix].depth < depth then
      return ix
    end
  end
end

function Tree:clear_marks()
  self.marks = {}
end

-- The paths in the visual range, the marked ones, or the one under the cursor.
function Tree:selected()
  local paths = {}
  if vim.fn.mode():find("^[vV\22]") then
    local from, to = vim.fn.line("v"), vim.fn.line(".")
    for ix = math.min(from, to), math.max(from, to) do
      paths[#paths + 1] = self.rows[ix] and self.rows[ix].path
    end
    vim.api.nvim_feedkeys(vim.keycode("<Esc>"), "nx", false)
  else
    for _, row in ipairs(self.rows) do
      if self.marks[row.path] then
        paths[#paths + 1] = row.path
      end
    end
    if #paths == 0 then
      local row = self:current()
      paths[1] = row and row.path
    end
  end
  return paths
end

-- What an operation acts on. What is below another one goes with it.
function Tree:targets()
  local paths = self:selected()
  return vim.tbl_filter(function(path)
    for _, other in ipairs(paths) do
      if other ~= path and vim.startswith(path, other .. path:sub(#other + 1, #other + 1)) then
        local separator = path:sub(#other + 1, #other + 1)
        if separator == "/" or separator == "\\" then
          return false
        end
      end
    end
    return true
  end, paths)
end

-- File names can hold a literal $NAME, which must not become the value of the variable.
local function normalize(path)
  return vim.fs.normalize(path, { expand_env = false })
end

-- Neovim matches buffer names ignoring case where 'fileignorecase' is set, as on Windows.
local function key(name)
  name = normalize(name)
  return vim.o.fileignorecase and vim.fn.tolower(name) or name
end

-- The window used last that files can be opened in. `candidates` are tried before any other.
function Tree.file_window(candidates)
  local wins = vim.api.nvim_tabpage_list_wins(0)
  local function usable(win)
    return vim.tbl_contains(wins, win)
      and vim.api.nvim_win_get_config(win).relative == ""
      and vim.bo[vim.api.nvim_win_get_buf(win)].buftype == ""
      and not vim.wo[win].winfixbuf
  end
  return vim.iter(candidates):find(usable) or vim.iter(wins):find(usable)
end

-- Opens a file in the window used last, but never in the tree or one like a terminal. A floating
-- tree would cover it, so that is closed.
function Tree:edit(path, command)
  local tree_win, wins = self:window(), self:windows()
  local target
  if command ~= "tabedit" then
    -- Between two panes the window before is the other one.
    target = Tree.file_window({ vim.fn.win_getid(vim.fn.winnr("#")), self.pair and self.pair.from })
  end
  if not self:is_float(tree_win) then
    return self:open_file(path, command, target, tree_win)
  end
  local selected = key(path)
  local function shows_file(win)
    return vim.api.nvim_win_get_config(win).relative == ""
      and key(vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(win))) == selected
  end

  -- An unrelated window that already showed the file does not make this open succeed.
  local already_shown = {}
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if shows_file(win) then
      already_shown[win] = true
    end
  end

  local ok, reused = pcall(self.open_file, self, path, command, target)
  -- WinEnter can throw before the open can report that it reused the destination.
  local edit_target = command == "edit" and target
  local shown = false
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if (win == edit_target or win == reused or not already_shown[win]) and shows_file(win) then
      shown = true
      break
    end
  end
  if shown then
    if self.pair then
      self.pair.active = self
    end
    self.float = true
    for _, win in ipairs(wins) do
      vim.api.nvim_win_close(win, false)
    end
  else
    vim.api.nvim_set_current_win(tree_win)
  end
  if not ok then
    error(reused, 0)
  end
end

-- `beside` is the tree at the side, if it is there.
function Tree:open_file(path, command, target, beside)
  -- Absolute, since the window it opens in can have another working directory.
  local name = vim.fn.fnameescape(path)
  if command == "tabedit" then
    vim.cmd.tabedit(name)
    return
  end
  if target then
    vim.api.nvim_set_current_win(target)
    -- One that is there already would be read again, which fails if it was changed.
    if command == "edit" and key(vim.api.nvim_buf_get_name(0)) == key(path) then
      return vim.api.nvim_get_current_win()
    end
    vim.cmd({ cmd = command, args = { name } })
  else
    local split = self.opts.side == "left" and "right" or "left"
    if command == "split" and not beside then
      split = "below"
    end
    local buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_open_win(buf, true, { split = split, win = beside or -1 })
    vim.cmd({ cmd = "edit", args = { name } })
    if beside then
      vim.api.nvim_win_set_width(beside, self.opts.width)
    end
  end
end

local function below(path, dir)
  path, dir = normalize(path), normalize(dir)
  return path == dir or vim.startswith(path, dir .. "/"), path:sub(#dir + 1)
end

local function each_file_buffer(paths, callback)
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    -- A callback can delete a buffer that comes later.
    local name = vim.api.nvim_buf_is_valid(buf) and vim.api.nvim_buf_get_name(buf) or ""
    if name ~= "" and vim.bo[buf].buftype == "" then
      for _, path in ipairs(paths) do
        local inside, rest = below(name, path)
        if inside and vim.api.nvim_buf_is_valid(buf) then
          callback(buf, rest)
        end
      end
    end
  end
end

-- `path` after `moved`, pairs of old and new paths in the order things were moved.
local function follow(path, moved)
  for _, move in ipairs(moved) do
    if path == move.from or path:sub(1, #move.inside) == move.inside then
      path = move.to .. path:sub(#move.from + 1)
    end
  end
  return path
end

local function normalized(moved)
  return vim.tbl_map(function(move)
    local from = normalize(move[1])
    return { from = from, inside = from .. "/", to = normalize(move[2]) }
  end, moved)
end

-- As `follow`, but spelled as futae does.
local function follow_native(path, moved)
  local old = normalize(path)
  local new = follow(old, moved)
  if new == old then
    return path
  end
  return vim.fn.has("win32") == 1 and new:gsub("/", "\\") or new
end

-- Where `paths` are after the moves of a report. What isn't a path stays.
function Tree:followed(paths, moved)
  moved = normalized(moved)
  return vim.tbl_map(function(path)
    return path and follow_native(path, moved)
  end, paths)
end

local function set_buffer_name(buf, name)
  local old = vim.api.nvim_buf_get_name(buf)
  vim.api.nvim_buf_set_name(buf, name)
  -- Neovim leaves an empty buffer with the old name behind.
  local left = vim.fn.bufnr("^" .. vim.fn.escape(old, "\\^$*.[]~") .. "$")
  if left > 0 and left ~= buf then
    pcall(vim.api.nvim_buf_delete, left, {})
  end
end

-- A buffer can already have the new name, as one opened before the file was there. `buf` takes its
-- place, unless that would lose changes. Those in `moving` get out of the way themselves.
local function make_room(buf, name, moving)
  local taken = vim.iter(vim.api.nvim_list_bufs()):find(function(other)
    return not moving[other] and key(vim.api.nvim_buf_get_name(other)) == key(name)
  end)
  if not taken then
    return true
  end
  if vim.bo[taken].modified then
    return false
  end
  local wins = vim.fn.win_findbuf(taken)
  -- Leaving it runs BufLeave, which can still change it; 'bufhidden' must not take it away
  -- before that is seen.
  local bufhidden = vim.bo[taken].bufhidden
  vim.bo[taken].bufhidden = "hide"
  for _, win in ipairs(wins) do
    pcall(vim.api.nvim_win_set_buf, win, buf)
  end
  if vim.api.nvim_buf_is_valid(taken) then
    if vim.bo[taken].modified then
      for _, win in ipairs(wins) do
        pcall(vim.api.nvim_win_set_buf, win, taken)
      end
      vim.bo[taken].bufhidden = bufhidden
      return false
    end
    vim.api.nvim_buf_delete(taken, { force = true })
  end
  return true
end

local function move_buffers(moved)
  -- The new names, by buffer.
  local moving = {}
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    local name = vim.api.nvim_buf_get_name(buf)
    if name ~= "" and vim.bo[buf].buftype == "" then
      local old = normalize(name)
      local new = follow(old, moved)
      moving[buf] = new ~= old and new or nil
    end
  end
  -- Names that are different files can be the same buffer name, as with 'fileignorecase'. Only one
  -- buffer can have it.
  local claimed = {}
  for buf, new in pairs(moving) do
    local other = claimed[key(new)]
    if other then
      moving[buf] = nil
      local message = "%s and %s are one buffer name here, so the buffer of %s keeps its old name"
      notify(message:format(moving[other], new, vim.api.nvim_buf_get_name(buf)), vim.log.levels.WARN)
    else
      claimed[key(new)] = buf
    end
  end
  -- One that stays can be in the way of others.
  local again = true
  while again do
    again = false
    for buf, new in pairs(moving) do
      if not make_room(buf, new, moving) then
        moving[buf] = nil
        again = true
        local message = "%s is open with unsaved changes, so the buffer of %s keeps its old name"
        notify(message:format(new, vim.api.nvim_buf_get_name(buf)), vim.log.levels.WARN)
      end
    end
  end
  -- Swapped names go through temporary ones, as their files did.
  local wanted = {}
  for buf, new in pairs(moving) do
    wanted[key(new)] = buf
  end
  for buf in pairs(moving) do
    local name = vim.api.nvim_buf_get_name(buf)
    if (wanted[key(name)] or buf) ~= buf then
      set_buffer_name(buf, ("%s.futae-%d-%d"):format(name, buf, vim.uv.hrtime()))
    end
  end
  for buf, new in pairs(moving) do
    set_buffer_name(buf, new)
  end
  for buf in pairs(moving) do
    -- Without this, writing it would complain that the file already exists. Unsaved changes are
    -- kept, so there `:w!` is needed.
    if vim.api.nvim_buf_is_loaded(buf) and not vim.bo[buf].modified then
      vim.api.nvim_buf_call(buf, function()
        vim.cmd("silent! edit")
      end)
    end
  end
end

-- Lets the trees and open buffers follow what was moved or renamed.
function move_all(shared, moved)
  if #moved == 0 then
    return
  end
  moved = normalized(moved)
  shared.moves = shared.moves + 1
  local function follow_all(paths)
    local new = {}
    for path, value in pairs(paths) do
      new[follow_native(path, moved)] = value
    end
    return new
  end
  for _, tree in ipairs(shared.trees) do
    tree.open = follow_all(tree.open)
    tree.marks = follow_all(tree.marks)
    tree.root = tree.root and follow_native(tree.root, moved)
    -- The rows are where things were until the tree is read after this.
    tree.unread = tree.unread or tree.asked + 1
  end
  if shared.register then
    -- In place, as `transfer` recognizes the register by its table.
    for ix, path in ipairs(shared.register.paths) do
      shared.register.paths[ix] = follow_native(path, moved)
    end
  end
  -- Their autocommands can fail; what was moved still has to be read again and reported.
  local ok, err = pcall(move_buffers, moved)
  if not ok then
    notify("open buffers could not all follow what was moved: " .. tostring(err))
  end
end

-- Closes the buffers of files that are gone, unless they have unsaved changes.
function Tree:forget_buffers(paths)
  each_file_buffer(paths, function(buf)
    local name = vim.api.nvim_buf_get_name(buf)
    if not vim.bo[buf].modified and not vim.uv.fs_stat(name) then
      -- Keeps the window, which the buffer would take with it.
      for _, win in ipairs(vim.fn.win_findbuf(buf)) do
        vim.api.nvim_win_call(win, function()
          vim.cmd("silent! bprevious")
          if vim.api.nvim_win_get_buf(win) == buf then
            vim.cmd.enew()
          end
        end)
      end
      pcall(vim.api.nvim_buf_delete, buf, {})
    end
  end)
end

function Tree:help()
  local keys = {}
  for lhs, name in pairs(self:keys()) do
    keys[#keys + 1] = ("  %-8s %s"):format(lhs, HELP[name] or "custom")
  end
  table.sort(keys)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, keys)
  vim.bo[buf].modifiable = false
  vim.bo[buf].bufhidden = "wipe"
  local width = 70
  vim.api.nvim_open_win(buf, true, {
    relative = "editor",
    width = math.min(width, vim.o.columns - 4),
    height = math.min(#keys, vim.o.lines - 6),
    row = 2,
    col = math.max(math.floor((vim.o.columns - width) / 2), 0),
    style = "minimal",
    border = "rounded",
    title = " futae ",
  })
  for _, lhs in ipairs({ "q", "<Esc>", "?" }) do
    vim.keymap.set("n", lhs, "<cmd>close<cr>", { buffer = buf, nowait = true })
  end
end

return Tree
