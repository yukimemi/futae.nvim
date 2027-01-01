local M = {}

local defaults = {
  bin = "futae", -- executable on PATH, or an absolute path
  config = nil, -- futae config file to use instead of the default ones
  side = "left", -- or "right"
  width = 32,
  -- The floating window. Its size is a part of the screen.
  float = { width = 0.5, height = 0.8, border = "rounded" },
  -- The two panes, as if they were one window.
  panes = { width = 0.9, height = 0.8, border = "rounded" },
  icons = true, -- needs a Nerd Font; file icons come from nvim-web-devicons if installed
  follow = true, -- move to the current file when changing buffers
  -- false removes a key. A function gets the tree.
  keys = {
    ["<CR>"] = "open",
    ["<2-LeftMouse>"] = "open",
    ["l"] = "enter",
    ["h"] = "close_dir",
    ["<C-x>"] = "split",
    ["<C-v>"] = "vsplit",
    ["<C-t>"] = "tab",
    ["<BS>"] = "root_up",
    ["."] = "root_here",
    ["a"] = "create",
    ["cw"] = "rename",
    ["R"] = "edit_names",
    ["D"] = "trash",
    ["yy"] = "copy",
    ["dd"] = "cut",
    ["yp"] = "copy_path",
    ["yn"] = "copy_name",
    ["yd"] = "copy_directory",
    ["p"] = "paste",
    ["<Space>"] = "mark",
    ["<Esc>"] = "clear",
    ["u"] = "undo",
    ["<C-c>"] = "cancel",
    ["za"] = "toggle_hidden",
    ["<C-l>"] = "refresh",
    ["gx"] = "system_open",
    -- Only with two panes.
    ["<Tab>"] = "switch_pane",
    ["gc"] = "copy_to_other",
    ["gm"] = "move_to_other",
    ["go"] = "sync_other",
    ["q"] = "close",
    ["?"] = "help",
  },
}

local options = defaults
-- The one at the side or floating, the two panes, and what all of them have in common.
local tree, pair, shared
-- Whether the panes were shown last, and not the tree.
local resume_panes = false

local function share()
  shared = shared or require("futae.tree").share()
  return shared
end

local function get()
  tree = tree or require("futae.tree").new(options, share())
  return tree
end

local function get_pair()
  pair = pair or require("futae.panes").new(options, share())
  return pair
end

local function has_panes()
  return pair ~= nil and #pair.left:windows() > 0
end

-- The file in the current window, if it is one.
local function current_file()
  local name = vim.api.nvim_buf_get_name(0)
  if vim.bo.buftype == "" and name ~= "" and vim.uv.fs_stat(name) then
    return vim.fs.normalize(name)
  end
end

local function is_below(path, root)
  path, root = vim.fs.normalize(path), vim.fs.normalize(root):gsub("/$", "")
  return vim.startswith(path, root .. "/")
end

-- The directory to show, and the current file if it is in there.
local function start_at(dir)
  dir = dir and vim.fn.fnamemodify(vim.fs.normalize(dir), ":p") or vim.fn.getcwd()
  local file = current_file()
  return dir, file and is_below(file, dir) and file or nil
end

-- Closes trees that are shown, as they go by the options from before.
function M.setup(opts)
  if shared and not require("futae.tree").discard_all(shared) then
    return
  end
  options = vim.tbl_deep_extend("force", defaults, opts or {})
  M.stop()
  tree, pair, shared = nil, nil, nil
  resume_panes = false
end

-- Shows the tree of `opts.dir`, by default the working directory, and goes to the current file.
-- With `opts.float` it is in a floating window, which closes when a file is opened from it.
function M.open(opts)
  opts = opts or {}
  if has_panes() then
    pair.left:close()
    if has_panes() then
      return
    end
  end
  local dir, file = start_at(opts.dir)
  resume_panes = not get():show(dir, file, opts.float or false) and resume_panes
end

-- Shows two trees side by side, of `opts.left` and `opts.right`. By default the left one is that
-- of the working directory, and goes to the current file; the right one is as it was left.
function M.open_panes(opts)
  opts = opts or {}
  local win = tree and tree:window()
  if win and tree:is_float(win) then
    tree:close()
    if tree:window() then
      return
    end
  end
  local left, file = start_at(opts.left)
  local right = opts.right and start_at(opts.right) or nil
  resume_panes = require("futae.panes").show(get_pair(), left, right, file) or resume_panes
end

function M.toggle_panes()
  if has_panes() then
    M.close()
  else
    M.open_panes()
  end
end

-- Closes the panes, or else the tree.
function M.close()
  if has_panes() then
    pair.left:close()
  else
    get():close()
  end
end

-- With `opts.float` a tree at the side becomes a floating one.
function M.toggle(opts)
  local win = not has_panes() and get():window()
  if win and (not (opts and opts.float) or get():is_float(win)) then
    M.close()
  else
    M.open(opts)
  end
end

-- Shows what was shown last, the tree or the panes, as it was left, or closes it.
function M.resume()
  if has_panes() then
    M.close()
  elseif resume_panes then
    require("futae.panes").show(get_pair())
  elseif get():window() then
    M.close()
  else
    get():show()
  end
end

-- Whether a copy or another file operation is running.
function M.busy()
  return shared ~= nil and shared.client ~= nil and shared.client:busy()
end

function M.stop()
  if shared and shared.client then
    shared.client:stop()
  end
end

-- For autocommands.
function M._entered()
  if not tree or not options.follow or not tree:window() then
    return
  end
  local file = current_file()
  if file and tree.root and is_below(file, tree.root) then
    tree:refresh(file)
  end
end

function M._resized()
  for _, each in ipairs(shared and shared.trees or {}) do
    each:resize_floats()
  end
end

function M._changed()
  if has_panes() or tree and tree:window() then
    require("futae.tree").refresh_all(shared)
  end
end

return M
