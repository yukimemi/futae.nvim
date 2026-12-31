local M = {}

local defaults = {
  bin = "futae", -- executable on PATH, or an absolute path
  config = nil, -- futae config file to use instead of the default ones
  side = "left", -- or "right"
  width = 32,
  -- The floating window. Its size is a part of the screen.
  float = { width = 0.5, height = 0.8, border = "rounded" },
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
    ["p"] = "paste",
    ["<Space>"] = "mark",
    ["<Esc>"] = "clear",
    ["u"] = "undo",
    ["<C-c>"] = "cancel",
    ["za"] = "toggle_hidden",
    ["<C-l>"] = "refresh",
    ["gx"] = "system_open",
    ["q"] = "close",
    ["?"] = "help",
  },
}

local tree
local options = defaults

local function get()
  if not tree then
    tree = require("futae.tree").new(options)
  end
  return tree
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

function M.setup(opts)
  options = vim.tbl_deep_extend("force", defaults, opts or {})
  if tree then
    M.stop()
    tree = nil
  end
end

-- Shows the tree of `opts.dir`, by default the working directory, and goes to the current file.
-- With `opts.float` it is in a floating window, which closes when a file is opened from it.
function M.open(opts)
  opts = opts or {}
  local dir = opts.dir and vim.fn.fnamemodify(vim.fs.normalize(opts.dir), ":p") or vim.fn.getcwd()
  local file = current_file()
  get():show(dir, file and is_below(file, dir) and file or nil, opts.float or false)
end

function M.close()
  get():close()
end

-- With `opts.float` a tree at the side becomes a floating one.
function M.toggle(opts)
  local win = get():window()
  if win and (not (opts and opts.float) or get():is_float(win)) then
    M.close()
  else
    M.open(opts)
  end
end

-- Shows the tree as it was left, or closes it.
function M.resume()
  if get():window() then
    M.close()
  else
    get():show()
  end
end

-- Whether a copy or another file operation is running.
function M.busy()
  return tree ~= nil and tree.client ~= nil and tree.client:busy()
end

function M.stop()
  if tree and tree.client then
    tree.client:stop()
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
  if tree then
    tree:resize_floats()
  end
end

function M._changed()
  if tree and tree:window() then
    tree:refresh()
  end
end

return M
