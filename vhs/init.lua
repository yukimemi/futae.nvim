-- Neovim as in the README demo. The status line names each step once it has really happened, and
-- demo.tape waits for that.
local api = vim.api
local repo = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
local project = vim.fn.expand("~/atlas")
vim.opt.rtp:prepend(repo)
vim.opt.rtp:append("/opt/nvim-web-devicons")
-- The tree does without it, so a recording without file icons would go unnoticed.
assert(pcall(require, "nvim-web-devicons"))
vim.o.termguicolors = true
vim.o.swapfile = false
vim.o.laststatus = 3
vim.o.showmode = false
vim.o.ruler = false
vim.o.number = true
vim.o.shortmess = "aoOtTIcF"
vim.cmd.colorscheme("habamax")
api.nvim_set_hl(0, "StatusLine", { fg = "#181825", bg = "#89b4fa", bold = true })

for path, lines in pairs({
  ["README.md"] = { "# Atlas", "", "A small example project.", "", "The file tree is one key away." },
  ["docs/議事録.md"] = { "# Meeting notes" },
  ["src/parser.lua"] = {
    "local M = {}",
    "",
    "function M.parse(line)",
    '  return line:match("^(%w+)%s*=%s*(.*)$")',
    "end",
    "",
    "return M",
  },
  ["src/parser_test.lua"] = { 'local parser = require("parser")', "", 'assert(parser.parse("a = 1") == "a")' },
}) do
  local full = project .. "/" .. path
  vim.fn.mkdir(vim.fs.dirname(full), "p")
  vim.fn.writefile(lines, full)
end
vim.cmd.cd(project)
vim.cmd.edit("README.md")
vim.cmd.runtime("plugin/futae.lua")

local function exists(path)
  return vim.uv.fs_stat(project .. "/" .. path) ~= nil
end

-- How many rows of the tree show `name`.
local function rows(name)
  for _, win in ipairs(api.nvim_list_wins()) do
    local buf = api.nvim_win_get_buf(win)
    if vim.bo[buf].filetype == "futae" then
      return #vim.tbl_filter(function(line)
        return vim.endswith(line, " " .. name)
      end, api.nvim_buf_get_lines(buf, 0, -1, false))
    end
  end
  return 0
end

local function shown(name)
  return vim.iter(api.nvim_list_wins()):any(function(win)
    return vim.fs.basename(api.nvim_buf_get_name(api.nvim_win_get_buf(win))) == name
  end)
end

local stages = {
  {
    ":FutaeToggle  the tree",
    function()
      return rows("README.md") == 1
    end,
  },
  {
    "l  open a directory",
    function()
      return rows("parser.lua") == 1
    end,
  },
  {
    "Enter  open a file",
    function()
      return shown("parser.lua")
    end,
  },
  {
    "cw  rename, and the buffer follows",
    function()
      return shown("reader.lua") and rows("reader.lua") == 1 and not exists("src/parser.lua")
    end,
  },
  {
    "u  undo the rename",
    function()
      return shown("parser.lua") and rows("parser.lua") == 1 and not exists("src/reader.lua")
    end,
  },
  {
    "Space yy  mark and copy",
    function()
      return rows("議事録.md") == 1
    end,
  },
  {
    "p  paste into the open directory",
    function()
      return exists("docs/parser.lua") and exists("docs/parser_test.lua") and rows("parser_test.lua") == 2
    end,
  },
  {
    "D  move to the trash",
    function()
      return not exists("README.md") and rows("README.md") == 0
    end,
  },
  {
    "u  undo",
    function()
      return exists("README.md") and rows("README.md") == 1
    end,
  },
}

local stage = 1
vim.o.statusline = " futae.nvim"
local function check()
  local name, done = unpack(stages[stage])
  if done() then
    vim.o.statusline = " " .. name
    vim.cmd.echo("''")
    vim.cmd.redrawstatus()
    stage = stage + 1
    if stage > #stages then
      vim.fn.writefile({ "demo complete" }, assert(vim.env.FUTAE_DEMO_MARKER))
      return
    end
  end
  vim.defer_fn(check, 50)
end
check()
