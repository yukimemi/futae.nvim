-- Runs against a real futae: $FUTAE_BIN, or the one on PATH if it is new enough.
local bin = vim.env.FUTAE_BIN or "futae"
local ok, probe = pcall(function()
  return vim.system({ bin, "--serve" }, { stdin = '{"id":1,"method":"hello"}\n' }):wait(10000)
end)
local version = ok and probe.code == 0 and (probe.stdout or ""):match('"version":"([^"]+)"')
local available = version and vim.version.ge(version, "0.9.0")
-- One that was asked for by name has to be there; only a missing default is skipped.
assert(available or not vim.env.FUTAE_BIN, "FUTAE_BIN is set, but is not futae 0.9.0 or later")

local eq = MiniTest.expect.equality
local root, futae, messages, original_notify
local T = MiniTest.new_set({
  hooks = {
    pre_case = function()
      if not available then
        MiniTest.skip("needs futae 0.9.0 or later")
      end
      vim.cmd("silent! %bwipeout!")
      vim.cmd("silent! only!")
      -- The window left can be the tree's.
      vim.wo.winfixbuf = false
      vim.wo.winfixwidth = false
      -- Clears what a case set with :lcd.
      vim.cmd.cd(vim.fn.fnameescape(vim.fn.getcwd(-1, -1)))
      root = vim.fs.normalize(vim.uv.fs_realpath(vim.fn.tempname():match("^(.*)[/\\]")) .. "/tree-" .. vim.uv.hrtime())
      vim.fn.mkdir(root .. "/dir/資料", "p")
      for _, name in ipairs({ "a.txt", "b.txt", "dir/c.txt", "dir/資料/議事録.txt" }) do
        vim.fn.writefile({ name }, root .. "/" .. name)
      end
      messages = {}
      original_notify = vim.notify
      vim.notify = function(message)
        messages[#messages + 1] = message
      end
      vim.cmd.runtime("plugin/futae.lua")
      futae = require("futae")
      futae.setup({ bin = bin, icons = false })
    end,
    post_case = function()
      if futae then
        futae.stop()
      end
      vim.notify = original_notify or vim.notify
      if root then
        vim.fn.delete(root, "rf")
      end
    end,
  },
})

local function lines()
  return vim.api.nvim_buf_get_lines(0, 0, -1, false)
end

local function wait_for(expected)
  vim.wait(5000, function()
    return vim.deep_equal(lines(), expected) and not futae.busy()
  end, 10)
  eq(lines(), expected)
end

local function press(keys)
  vim.api.nvim_feedkeys(vim.keycode(keys), "mx", false)
end

local function answer(name, reply)
  local original = vim.ui[name]
  vim.ui[name] = function(...)
    vim.ui[name] = original
    local args = { ... }
    args[#args](reply)
  end
end

local function name_of(buf)
  return vim.fs.normalize(vim.api.nvim_buf_get_name(buf)):sub(#root + 2)
end

local CLOSED = { "▸ dir", "  a.txt", "  b.txt" }

T["opens, closes and shows where the current file is"] = function()
  vim.cmd.edit(root .. "/dir/資料/議事録.txt")
  futae.open({ dir = root })
  wait_for({ "▾ dir", "  ▾ 資料", "      議事録.txt", "    c.txt", "  a.txt", "  b.txt" })
  eq(vim.api.nvim_win_get_cursor(0)[1], 3)
  eq(vim.api.nvim_win_get_width(0), 32)
  press("h")
  wait_for({ "▾ dir", "  ▸ 資料", "    c.txt", "  a.txt", "  b.txt" })
  press("h")
  wait_for(CLOSED)
  -- What was open inside is not forgotten, except for what was closed itself.
  press("l")
  wait_for({ "▾ dir", "  ▸ 資料", "    c.txt", "  a.txt", "  b.txt" })
  futae.toggle()
  eq(#vim.api.nvim_tabpage_list_wins(0), 1)
  eq(messages, {})
end

T["copies paths and names to the clipboard"] = function()
  -- Not the real one.
  local clipboard
  local function copy(text)
    clipboard = table.concat(text, "\n")
  end
  local function paste()
    return { vim.split(clipboard or "", "\n"), "v" }
  end
  vim.g.clipboard = { name = "test", copy = { ["+"] = copy, ["*"] = copy }, paste = { ["+"] = paste, ["*"] = paste } }
  vim.g.loaded_clipboard_provider = nil
  vim.cmd.runtime("autoload/provider/clipboard.vim")
  local function path(name)
    local full = name == "" and root or root .. "/" .. name
    return vim.fn.has("win32") == 1 and (full:gsub("/", "\\")) or full
  end
  local function copied(keys)
    clipboard = nil
    press(keys)
    return clipboard
  end
  futae.open({ dir = root })
  wait_for(CLOSED)
  press("gg")
  press("l")
  wait_for({ "▾ dir", "  ▸ 資料", "    c.txt", "  a.txt", "  b.txt" })
  eq(copied("ggjyp"), path("dir/資料"))
  eq(vim.fn.getreg('"'), path("dir/資料"))
  eq(copied("yn"), "資料")
  eq(copied("yd"), path("dir"))
  -- A directory and what is in it, by a range and by marks.
  eq(copied("ggVjjyp"), table.concat({ path("dir"), path("dir/資料"), path("dir/c.txt") }, "\n"))
  eq(copied("ggVjjyn"), "dir\n資料\nc.txt")
  eq(copied("gg<Space><Space><Space>yd"), path("") .. "\n" .. path("dir"))
  eq(copied("Gyn"), "b.txt")
  -- Nothing to name in an empty directory, but it has a path.
  vim.fn.mkdir(root .. "/empty")
  futae.open({ dir = root .. "/empty" })
  wait_for({ "" })
  eq(copied("yd"), path("empty"))
  eq(copied("yp"), nil)
  futae.open({ dir = root .. "/dir/資料" })
  wait_for({ "  議事録.txt" })
  eq(copied("yd"), path("dir/資料"))
  vim.g.clipboard = nil
end

T["shows icons"] = function()
  futae.setup({ bin = bin, icons = true })
  futae.open({ dir = root })
  -- No icons for files, as nvim-web-devicons is not there.
  wait_for({ "▸ \u{f07b} dir", "  a.txt", "  b.txt" })
  press("l")
  wait_for({ "▾ \u{f07c} dir", "  ▸ \u{f07b} 資料", "    c.txt", "  a.txt", "  b.txt" })
end

T["leaves an ordinary window when it is the last one"] = function()
  futae.open({ dir = root })
  wait_for(CLOSED)
  vim.cmd("only!")
  press("q")
  eq(vim.bo.filetype, "")
  eq({ vim.wo.winfixbuf, vim.wo.winfixwidth }, { false, false })
end

T["opens files beside the tree"] = function()
  futae.open({ dir = root })
  wait_for(CLOSED)
  local tree = vim.api.nvim_get_current_win()
  press("j<CR>")
  eq(vim.fs.basename(vim.api.nvim_buf_get_name(0)), "a.txt")
  assert(vim.api.nvim_get_current_win() ~= tree)
  vim.api.nvim_set_current_win(tree)
  press("G<C-v>")
  eq(vim.fs.basename(vim.api.nvim_buf_get_name(0)), "b.txt")
  eq(#vim.api.nvim_tabpage_list_wins(0), 3)
  eq(vim.api.nvim_win_get_width(tree), 32)
  -- Without any other window there still has to be room for the file.
  vim.api.nvim_set_current_win(tree)
  vim.cmd("only!")
  press("gg<CR>")
  vim.wait(2000, function()
    return #lines() > 3
  end, 10)
  press("Gk<CR>")
  eq(vim.fs.basename(vim.api.nvim_buf_get_name(0)), "a.txt")
  eq(vim.api.nvim_win_get_width(tree), 32)
end

T["floats over the windows, and closes when a file is opened"] = function()
  vim.cmd.edit(root .. "/b.txt")
  local file = vim.api.nvim_get_current_win()
  local function relative()
    return vim.api.nvim_win_get_config(0).relative
  end
  for keys, count in pairs({ ["<CR>"] = 1, ["<C-v>"] = 2, ["<C-x>"] = 2, ["<C-t>"] = 1 }) do
    vim.cmd.FutaeFloat()
    futae.open({ dir = root, float = true })
    wait_for(CLOSED)
    eq({ relative(), #vim.api.nvim_tabpage_list_wins(0) }, { "editor", 2 })
    eq(vim.api.nvim_win_get_width(file), vim.o.columns)
    press("ggj" .. keys)
    eq(vim.fs.basename(vim.api.nvim_buf_get_name(0)), "a.txt")
    eq({ relative(), #vim.api.nvim_tabpage_list_wins(0) }, { "", count })
    vim.cmd("silent! tabonly!")
    vim.cmd("silent! only!")
    file = vim.api.nvim_get_current_win()
  end
  eq(messages, {})
end

-- Waits for the lines of both panes, the left one first.
local function pane_lines(expected)
  local function get()
    local found = {}
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      local config = vim.api.nvim_win_get_config(win)
      if config.relative ~= "" then
        local buf = vim.api.nvim_win_get_buf(win)
        found[#found + 1] = { config.col, vim.api.nvim_buf_get_lines(buf, 0, -1, false) }
      end
    end
    table.sort(found, function(one, other)
      return one[1] < other[1]
    end)
    return vim.tbl_map(function(pane)
      return pane[2]
    end, found)
  end
  vim.wait(5000, function()
    return vim.deep_equal(get(), expected) and not futae.busy()
  end, 10)
  -- Equal lines can still be read once more.
  vim.wait(100)
  eq(get(), expected)
end

local DIR = { "▸ 資料", "  c.txt" }

T["copies and moves to the other pane"] = function()
  vim.cmd.edit(vim.fn.fnameescape(root .. "/a.txt"))
  local buf = vim.api.nvim_get_current_buf()
  vim.cmd.FutaePanes({ args = { root, root .. "/dir" } })
  pane_lines({ CLOSED, DIR })
  -- On the file it came from. What is made is under the cursor of the other pane.
  eq(vim.api.nvim_win_get_cursor(0)[1], 2)
  press("gc")
  pane_lines({ CLOSED, { "▸ 資料", "  a.txt", "  c.txt" } })
  eq(vim.api.nvim_win_get_cursor(0)[1], 2)
  press("<Tab>")
  eq({ vim.api.nvim_get_current_line(), vim.fn.readfile(root .. "/dir/a.txt") }, { "  a.txt", { "a.txt" } })
  -- Into the directory the cursor is on if it is open.
  press("ggl")
  local open = { "▾ 資料", "    議事録.txt", "  a.txt", "  c.txt" }
  pane_lines({ CLOSED, open })
  press("gg<Tab>ggjVjgm")
  pane_lines({ { "▸ dir" }, { "▾ 資料", "    a.txt", "    b.txt", "    議事録.txt", "  a.txt", "  c.txt" } })
  eq(name_of(buf), "dir/資料/a.txt")
  -- Undone from the other pane.
  press("<Tab>u")
  pane_lines({ CLOSED, open })
  eq(name_of(buf), "a.txt")
  eq(messages, {})
end

T["asks about names taken in the other pane"] = function()
  vim.fn.writefile({ "other" }, root .. "/dir/b.txt")
  futae.open_panes({ left = root, right = root .. "/dir" })
  pane_lines({ CLOSED, { "▸ 資料", "  b.txt", "  c.txt" } })
  answer("select", { "keep_both" })
  press("Ggc")
  pane_lines({ CLOSED, { "▸ 資料", "  b (1).txt", "  b.txt", "  c.txt" } })
  press("<Tab>")
  eq(vim.api.nvim_get_current_line(), "  b (1).txt")
end

for _, keys in ipairs({ "gc", "gm" }) do
  T[keys .. " ignores a conflict answer after setup"] = function()
    vim.fn.writefile({ "other" }, root .. "/dir/b.txt")
    futae.open_panes({ left = root, right = root .. "/dir" })
    pane_lines({ CLOSED, { "▸ 資料", "  b.txt", "  c.txt" } })

    local original, reply = vim.ui.select, nil
    vim.ui.select = function(_, _, callback)
      reply = callback
    end
    press("G" .. keys)
    local prompted = vim.wait(5000, function()
      return reply ~= nil
    end, 10)
    vim.ui.select = original
    assert(prompted, "expected a transfer conflict")

    futae.setup({ bin = bin, icons = false, width = 20 })
    futae.open({ dir = root })
    wait_for(CLOSED)

    local client = require("futae.client")
    local start, restarted = client.start, nil
    client.start = function(...)
      local instance, err = start(...)
      restarted = instance
      return instance, err
    end
    local answered, err = pcall(reply, { "keep_both" })
    client.start = start
    if restarted then
      restarted:stop()
    end
    assert(answered, err)
    assert(not restarted, "the discarded tree started another futae process")
    eq(messages, {})
  end
end

T["what is cut in one pane is pasted in the other"] = function()
  futae.open_panes({ left = root, right = root .. "/dir" })
  pane_lines({ CLOSED, DIR })
  press("ggjdd<Tab>Gp")
  pane_lines({ { "▸ dir", "  b.txt" }, { "▸ 資料", "  a.txt", "  c.txt" } })
  -- Also in the tree at the side.
  press("yy")
  futae.open({ dir = root })
  wait_for({ "▸ dir", "  b.txt" })
  eq(#vim.api.nvim_tabpage_list_wins(0), 2)
  press("Gp")
  wait_for({ "▸ dir", "  a.txt", "  b.txt" })
  eq(messages, {})
end

T["panes open files in the window used last, and close"] = function()
  vim.cmd.edit(root .. "/b.txt")
  vim.cmd.split()
  local last = vim.api.nvim_get_current_win()
  vim.cmd.wincmd("j")
  vim.cmd.wincmd("k")
  for _, keys in ipairs({ "ggj<CR>", "<Tab><Tab>ggj<CR>" }) do
    vim.cmd.enew()
    futae.open_panes({ left = root, right = root .. "/dir" })
    pane_lines({ CLOSED, DIR })
    press(keys)
    eq({ name_of(0), vim.api.nvim_get_current_win() }, { "a.txt", last })
    eq(#vim.api.nvim_tabpage_list_wins(0), 2)
  end
  vim.cmd("silent! only!")
  eq(messages, {})
end

T["panes close together and come back as they were left"] = function()
  vim.cmd.split()
  local before = vim.api.nvim_get_current_win()
  vim.cmd.cd(vim.fn.fnameescape(root))
  vim.cmd.FutaePanes()
  pane_lines({ CLOSED, CLOSED })
  press("<Tab>ggl")
  local open = { "▾ dir", "  ▸ 資料", "    c.txt", "  a.txt", "  b.txt" }
  pane_lines({ CLOSED, open })
  press("go")
  press("Gq")
  eq({ vim.api.nvim_get_current_win(), #vim.api.nvim_tabpage_list_wins(0) }, { before, 2 })
  vim.cmd.FutaeResume()
  pane_lines({ CLOSED, open })
  eq(lines(), open)
  -- One that was closed by itself.
  vim.cmd.close()
  press("gc")
  eq(#messages, 1)
  press("<Tab>")
  pane_lines({ CLOSED, open })
  vim.cmd.FutaePanes()
  eq(#vim.api.nvim_tabpage_list_wins(0), 2)
  vim.cmd("silent! only!")
  vim.cmd.cd("-")
end

T["nothing happens in the other trees while names are edited in one"] = function()
  futae.open_panes({ left = root, right = root .. "/dir" })
  pane_lines({ CLOSED, DIR })
  local right = vim.iter(vim.api.nvim_tabpage_list_wins(0)):find(function(win)
    return vim.api.nvim_win_get_config(win).relative ~= "" and win ~= vim.api.nvim_get_current_win()
  end)
  local left = vim.api.nvim_get_current_win()
  press("R")
  vim.api.nvim_buf_set_lines(0, 1, 2, false, { "x.txt" })
  vim.api.nvim_set_current_win(right)
  for count, keys in ipairs({ "gm", "R", "u" }) do
    press("G" .. keys)
    eq(#messages, count)
  end
  -- They are not lost either.
  futae.open({ dir = root })
  eq({ #messages, #vim.api.nvim_tabpage_list_wins(0) }, { 4, 3 })
  vim.api.nvim_set_current_win(left)
  vim.cmd.write()
  pane_lines({ { "▸ dir", "  b.txt", "  x.txt" }, DIR })
  eq(#messages, 4)
end

T["the other pane can be used at once after names were written"] = function()
  vim.fn.mkdir(root .. "/other")
  for _, write in ipairs({ "write", "wq" }) do
    futae.open_panes({ left = root .. "/dir", right = root .. "/other" })
    pane_lines({ DIR, { "" } })
    press("R")
    vim.api.nvim_buf_set_lines(0, 1, 2, false, { "x.txt" })
    vim.cmd(write)
    vim.wait(300)
    if write == "write" then
      press("<Tab>")
    end
    answer("input", "new.txt")
    press("a")
    vim.wait(5000, function()
      return vim.uv.fs_stat(root .. "/other/new.txt") ~= nil and not futae.busy()
    end, 10)
    eq({ messages, vim.fn.readdir(root .. "/other") }, { {}, { "new.txt" } })
    vim.fn.delete(root .. "/other/new.txt")
    vim.fn.rename(root .. "/dir/x.txt", root .. "/dir/c.txt")
    futae.close()
  end
end

T["what was shown last comes back, also beside the tree"] = function()
  futae.open({ dir = root })
  wait_for(CLOSED)
  futae.open_panes({ left = root, right = root })
  pane_lines({ CLOSED, CLOSED })
  -- Closed before it shows the directory it was told to.
  press("gg.")
  vim.cmd.FutaeResume()
  eq(#vim.api.nvim_tabpage_list_wins(0), 2)
  vim.cmd.FutaeResume()
  pane_lines({ DIR, CLOSED })
  press("go")
  pane_lines({ DIR, DIR })
  futae.open({ dir = root })
  eq(#vim.api.nvim_tabpage_list_wins(0), 2)
  vim.cmd.FutaeResume()
  eq({ #vim.api.nvim_tabpage_list_wins(0), vim.bo.filetype }, { 1, "" })
end

T["setup closes what was shown with the options from before"] = function()
  futae.open({ dir = root })
  wait_for(CLOSED)
  vim.cmd("only!")
  futae.open_panes({ left = root, right = root .. "/dir" })
  pane_lines({ CLOSED, DIR })
  press("R")
  vim.api.nvim_buf_set_lines(0, 1, 2, false, { "x.txt" })
  futae.setup({ bin = bin, icons = false, width = 20 })
  eq({ #messages, lines()[2], #vim.api.nvim_tabpage_list_wins(0) }, { 1, "x.txt", 3 })
  vim.cmd("edit!")
  futae.setup({ bin = bin, icons = false, width = 20 })
  eq({ #vim.api.nvim_tabpage_list_wins(0), vim.bo.filetype, vim.wo.winfixbuf }, { 1, "", false })
  vim.cmd.vsplit()
  futae.open({ dir = root })
  wait_for(CLOSED)
  eq(vim.api.nvim_win_get_width(0), 20)
end

T["a floating tree opens files where there is no window for them"] = function()
  for keys, layout in pairs({ ["<CR>"] = "row", ["<C-x>"] = "col" }) do
    vim.bo.buftype = "nofile"
    local other = vim.api.nvim_get_current_win()
    futae.open({ dir = root, float = true })
    wait_for(CLOSED)
    press("ggj" .. keys)
    eq(vim.fs.basename(vim.api.nvim_buf_get_name(0)), "a.txt")
    assert(vim.api.nvim_get_current_win() ~= other)
    eq(#vim.api.nvim_tabpage_list_wins(0), 2)
    eq(vim.fn.winlayout()[1], layout)
    vim.cmd("only!")
    vim.cmd("enew!")
  end
end

T["a file that can't be opened leaves the floating tree"] = function()
  vim.cmd.edit(root .. "/a.txt")
  vim.cmd.split(root .. "/b.txt")
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { "changed" })
  futae.open({ dir = root, float = true })
  wait_for(CLOSED)
  local win = vim.api.nvim_get_current_win()
  press("ggj")
  local hidden = vim.o.hidden
  vim.o.hidden = false
  local opened, err = pcall(vim.fn.maparg("<CR>", "n", false, true).callback)
  vim.o.hidden = hidden
  eq(opened, false)
  assert(tostring(err):find("E37", 1, true), tostring(err))
  eq(vim.api.nvim_get_current_win(), win)
  eq(#vim.api.nvim_tabpage_list_wins(0), 3)
  -- The file in the last-used window only needs its window, and keeps its changes.
  press("G<CR>")
  eq(lines(), { "changed" })
  eq({ #vim.api.nvim_tabpage_list_wins(0), vim.bo.modified }, { 2, true })
end

T["a floating tree closes when WinEnter fails in the window already showing the file"] = function()
  vim.cmd.edit(root .. "/b.txt")
  local destination = vim.api.nvim_get_current_win()
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { "changed" })
  futae.open({ dir = root, float = true })
  wait_for(CLOSED)
  local tree = vim.api.nvim_get_current_win()
  vim.api.nvim_create_autocmd("WinEnter", {
    buffer = vim.api.nvim_win_get_buf(destination),
    once = true,
    callback = function()
      error("enter hook failed")
    end,
  })
  press("G")
  local opened, err = pcall(vim.fn.maparg("<CR>", "n", false, true).callback)
  eq(opened, false)
  assert(tostring(err):find("enter hook failed", 1, true), tostring(err))
  eq(vim.api.nvim_win_is_valid(tree), false)
  eq(vim.api.nvim_get_current_win(), destination)
  eq(lines(), { "changed" })
end

T["a floating tree closes when the file is shown despite an error and a focus change"] = function()
  vim.cmd.edit(root .. "/b.txt")
  local other = vim.api.nvim_get_current_win()
  vim.cmd.new()
  local destination = vim.api.nvim_get_current_win()
  futae.open({ dir = root, float = true })
  wait_for(CLOSED)
  local tree = vim.api.nvim_get_current_win()
  vim.api.nvim_create_autocmd("BufReadPost", {
    pattern = "a.txt",
    once = true,
    callback = function()
      vim.api.nvim_set_current_win(other)
      error("read hook failed")
    end,
  })
  press("ggj")
  local opened, err = pcall(vim.fn.maparg("<CR>", "n", false, true).callback)
  eq(opened, false)
  assert(tostring(err):find("read hook failed", 1, true), tostring(err))
  eq(vim.api.nvim_win_is_valid(tree), false)
  eq(vim.api.nvim_get_current_win(), other)
  eq(vim.fs.basename(vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(destination))), "a.txt")
end

T["a floating tree stays when a successful edit leaves another buffer on screen"] = function()
  vim.cmd.edit(root .. "/b.txt")
  local destination = vim.api.nvim_get_current_win()
  futae.open({ dir = root, float = true })
  wait_for(CLOSED)
  local tree = vim.api.nvim_get_current_win()
  vim.api.nvim_create_autocmd("BufEnter", {
    pattern = "a.txt",
    once = true,
    callback = function()
      vim.cmd("noautocmd enew")
    end,
  })
  press("ggj<CR>")
  eq(vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(destination)), "")
  eq(vim.api.nvim_get_current_win(), tree)
end

T["the tree is either at the side or floating"] = function()
  local function windows()
    return vim.tbl_map(function(win)
      return vim.api.nvim_win_get_config(win).relative
    end, vim.api.nvim_tabpage_list_wins(0))
  end
  futae.open({ dir = root })
  wait_for(CLOSED)
  vim.cmd.FutaeFloat()
  eq(windows(), { "", "editor" })
  vim.cmd.FutaeFloat()
  eq(windows(), { "" })
  -- As it was left.
  futae.resume()
  eq(windows(), { "", "editor" })
  futae.open({ dir = root })
  wait_for(CLOSED)
  eq(windows(), { "", "" })
  eq(vim.api.nvim_win_get_width(0), 32)
  -- Alone, it leaves an ordinary window behind.
  vim.cmd("only!")
  vim.cmd.FutaeFloat()
  eq(windows(), { "", "editor" })
  press("q")
  eq({ windows(), vim.bo.filetype, vim.wo.winfixbuf }, { { "" }, "", false })
  -- What was closed last, not what was shown last.
  futae.open({ dir = root })
  vim.cmd.tabnew()
  futae.open({ dir = root, float = true })
  vim.cmd.tabprevious()
  futae.close()
  futae.resume()
  eq(windows(), { "", "" })
  futae.close()
  vim.cmd("silent! tabonly!")
  eq(messages, {})
end

T["names are edited in a floating tree, which stays on the screen"] = function()
  futae.open({ dir = root, float = true })
  wait_for(CLOSED)
  local win = vim.api.nvim_get_current_win()
  press("Rjccz.txt<Esc>")
  local columns = vim.o.columns
  vim.o.columns = 40
  vim.api.nvim_exec_autocmds("VimResized", {})
  local config = vim.api.nvim_win_get_config(win)
  vim.o.columns = columns
  assert(config.col + config.width + 2 <= 40, vim.inspect(config))
  vim.cmd.write()
  wait_for({ "▸ dir", "  b.txt", "  z.txt" })
  eq(vim.api.nvim_get_current_win(), win)
  press("q")
end

T["opens the file shown, whatever the working directory of the window"] = function()
  vim.fn.writefile({ "other" }, root .. "/dir/a.txt")
  vim.cmd.lcd(vim.fn.fnameescape(root .. "/dir"))
  futae.open({ dir = root })
  wait_for(CLOSED)
  vim.cmd.lcd(vim.fn.fnameescape(root))
  press("j<CR>")
  eq(vim.fs.normalize(vim.api.nvim_buf_get_name(0)), root .. "/a.txt")
  eq(vim.api.nvim_buf_get_lines(0, 0, -1, false), { "a.txt" })
end

T["every tab page shows the root of the rows"] = function()
  futae.open({ dir = root })
  wait_for(CLOSED)
  local first = vim.api.nvim_get_current_win()
  vim.cmd.tabnew()
  futae.open({ dir = root .. "/dir" })
  wait_for({ "▸ 資料", "  c.txt" })
  eq(vim.wo[first].winbar, vim.wo.winbar)
  assert(vim.wo.winbar:find("/dir/?$"), vim.wo.winbar)
  vim.cmd("silent! tabonly!")
end

T["a directory that can't be read leaves the tree where it was"] = function()
  futae.open({ dir = root })
  wait_for(CLOSED)
  local title = vim.wo.winbar
  futae.open({ dir = root .. "/gone" })
  vim.wait(5000, function()
    return #messages > 0
  end, 10)
  eq(#messages, 1)
  eq(lines(), CLOSED)
  eq(vim.wo.winbar, title)
  -- What is done next is done where the rows are.
  answer("input", "new.txt")
  press("a")
  wait_for({ "▸ dir", "  a.txt", "  b.txt", "  new.txt" })
  assert(vim.uv.fs_stat(root .. "/new.txt"))
end

T["creates, renames and undoes"] = function()
  vim.cmd.edit(root .. "/a.txt")
  local buf = vim.api.nvim_get_current_buf()
  futae.open({ dir = root })
  wait_for(CLOSED)
  answer("input", "new.txt")
  press("a")
  wait_for({ "▸ dir", "  a.txt", "  b.txt", "  new.txt" })
  eq(vim.api.nvim_win_get_cursor(0)[1], 4)
  press("ggj")
  answer("input", "z 名前.txt")
  press("cw")
  wait_for({ "▸ dir", "  b.txt", "  new.txt", "  z 名前.txt" })
  -- The open buffer goes along, and can be written as if nothing had happened.
  vim.wait(2000, function()
    return vim.fs.basename(vim.api.nvim_buf_get_name(buf)) == "z 名前.txt"
  end, 10)
  vim.api.nvim_buf_call(buf, function()
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "changed" })
    vim.cmd.write()
  end)
  eq(vim.fn.readfile(root .. "/z 名前.txt"), { "changed" })
  eq(vim.uv.fs_stat(root .. "/a.txt"), nil)
  press("u")
  wait_for({ "▸ dir", "  a.txt", "  b.txt", "  new.txt" })
  eq(vim.fs.basename(vim.api.nvim_buf_get_name(buf)), "a.txt")
  eq(vim.api.nvim_buf_get_lines(buf, 0, -1, false), { "changed" })
  eq(messages, {})
end

T["renames onto a name that is open but not yet a file"] = function()
  -- The buffer that goes away comes after the one that is renamed.
  vim.cmd.edit(vim.fn.fnameescape(root .. "/a.txt"))
  local buf = vim.api.nvim_get_current_buf()
  vim.cmd.edit(vim.fn.fnameescape(root .. "/new.txt"))
  local taken = vim.api.nvim_get_current_buf()
  futae.open({ dir = root })
  wait_for(CLOSED)
  press("j")
  answer("input", "new.txt")
  press("cw")
  wait_for({ "▸ dir", "  b.txt", "  new.txt" })
  vim.wait(2000, function()
    return vim.fs.basename(vim.api.nvim_buf_get_name(buf)) == "new.txt"
  end, 10)
  eq(vim.fs.normalize(vim.api.nvim_buf_get_name(buf)), root .. "/new.txt")
  eq(vim.api.nvim_buf_is_valid(taken), false)
  vim.api.nvim_buf_call(buf, function()
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "changed" })
    vim.cmd.write()
  end)
  eq(vim.fn.readfile(root .. "/new.txt"), { "changed" })
  eq(vim.uv.fs_stat(root .. "/a.txt"), nil)
  eq(messages, {})
end

T["a rename keeps a buffer that was changed as it was left"] = function()
  vim.cmd.edit(vim.fn.fnameescape(root .. "/a.txt"))
  local buf = vim.api.nvim_get_current_buf()
  vim.cmd.edit(vim.fn.fnameescape(root .. "/new.txt"))
  local taken = vim.api.nvim_get_current_buf()
  local shown = vim.api.nvim_get_current_win()
  -- Would take it away as soon as it is left, before its changes could be seen.
  vim.bo[taken].bufhidden = "wipe"
  futae.open({ dir = root })
  wait_for(CLOSED)
  -- Set after the tree took the focus, so it only runs when the rename takes the window.
  vim.api.nvim_create_autocmd("BufLeave", {
    buffer = taken,
    once = true,
    callback = function()
      vim.api.nvim_buf_set_lines(taken, 0, -1, false, { "unsaved" })
    end,
  })
  press("j")
  answer("input", "new.txt")
  press("cw")
  wait_for({ "▸ dir", "  b.txt", "  new.txt" })
  vim.wait(2000, function()
    return #messages > 0
  end, 10)
  eq(#messages, 1)
  eq(vim.api.nvim_buf_get_lines(taken, 0, -1, false), { "unsaved" })
  eq(vim.api.nvim_win_get_buf(shown), taken)
  eq(vim.bo[taken].bufhidden, "wipe")
  eq(vim.fs.normalize(vim.api.nvim_buf_get_name(buf)), root .. "/a.txt")
end

T["renames onto a name that is open in other case"] = function()
  if not vim.o.fileignorecase then
    MiniTest.skip("names differing in case are different files here")
  end
  vim.cmd.edit(vim.fn.fnameescape(root .. "/a.txt"))
  local buf = vim.api.nvim_get_current_buf()
  vim.cmd.edit(vim.fn.fnameescape(root .. "/NEW.TXT"))
  local taken = vim.api.nvim_get_current_buf()
  futae.open({ dir = root })
  wait_for(CLOSED)
  press("ggj")
  answer("input", "new.txt")
  press("cw")
  wait_for({ "▸ dir", "  b.txt", "  new.txt" })
  vim.wait(2000, function()
    return vim.fs.basename(vim.api.nvim_buf_get_name(buf)) == "new.txt"
  end, 10)
  eq(vim.fs.normalize(vim.api.nvim_buf_get_name(buf)), root .. "/new.txt")
  eq(vim.api.nvim_buf_is_valid(taken), false)
  eq(messages, {})
end

T["renames to a name that looks like a variable"] = function()
  vim.env.FUTAE_TEST_VAR = "elsewhere"
  vim.cmd.edit(vim.fn.fnameescape(root .. "/a.txt"))
  local buf = vim.api.nvim_get_current_buf()
  futae.open({ dir = root })
  wait_for(CLOSED)
  press("ggj")
  answer("input", "$FUTAE_TEST_VAR")
  press("cw")
  wait_for({ "▸ dir", "  $FUTAE_TEST_VAR", "  b.txt" })
  vim.wait(2000, function()
    return vim.fs.basename(vim.api.nvim_buf_get_name(buf)) ~= "a.txt"
  end, 10)
  vim.env.FUTAE_TEST_VAR = nil
  eq((vim.api.nvim_buf_get_name(buf):gsub("\\", "/")), root .. "/$FUTAE_TEST_VAR")
  eq(messages, {})
end

local function edit(names)
  press("R")
  eq(vim.bo.filetype, "futae-names")
  vim.api.nvim_buf_set_lines(0, 0, -1, false, names)
end

T["edited names are renamed when written"] = function()
  local bufs = {}
  for _, name in ipairs({ "dir/c.txt", "a.txt", "b.txt" }) do
    vim.cmd.edit(vim.fn.fnameescape(root .. "/" .. name))
    bufs[name] = vim.api.nvim_get_current_buf()
  end
  futae.open({ dir = root })
  wait_for(CLOSED)
  press("ggl")
  local before = { "▾ dir", "  ▸ 資料", "    c.txt", "  a.txt", "  b.txt" }
  wait_for(before)
  press("jl")
  before = { "▾ dir", "  ▾ 資料", "      議事録.txt", "    c.txt", "  a.txt", "  b.txt" }
  wait_for(before)
  press("R")
  eq(lines(), { "dir", "資料", "議事録.txt", "c.txt", "a.txt", "b.txt" })
  press("<Esc>")
  wait_for(before)
  eq(vim.api.nvim_win_get_cursor(0)[1], 2)

  -- Two swap, and a directory changes together with what is in it.
  edit({ "親", "子", "議事録.txt", "d.txt", "b.txt", "a.txt" })
  press("4G")
  vim.cmd.write()
  wait_for({ "▾ 親", "  ▾ 子", "      議事録.txt", "    d.txt", "  a.txt", "  b.txt" })
  eq(vim.api.nvim_get_current_line(), "    d.txt")
  eq({ vim.bo.filetype, vim.wo.winfixbuf, vim.wo.number }, { "futae", true, false })
  eq(vim.fn.readfile(root .. "/a.txt"), { "b.txt" })
  eq(name_of(bufs["a.txt"]), "b.txt")
  eq(name_of(bufs["b.txt"]), "a.txt")
  eq(name_of(bufs["dir/c.txt"]), "親/d.txt")
  eq(vim.api.nvim_buf_get_lines(bufs["a.txt"], 0, -1, false), { "a.txt" })
  vim.api.nvim_buf_call(bufs["dir/c.txt"], function()
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "changed" })
    vim.cmd.write()
  end)
  eq(vim.fn.readfile(root .. "/親/d.txt"), { "changed" })

  press("u")
  wait_for(before)
  for name, buf in pairs(bufs) do
    eq(name_of(buf), name)
  end
  -- A directory that followed can still be closed.
  press("ggh")
  wait_for(CLOSED)
  eq(messages, {})
end

T["mistakes in edited names rename nothing and lose nothing"] = function()
  futae.open({ dir = root })
  wait_for(CLOSED)
  for ix, names in ipairs({
    { "dir", "a.txt" },
    { "dir", "x", "x" },
    { "dir", "a/b", "b.txt" },
    { "dir", "b.txt", "b.txt" },
  }) do
    edit(names)
    pcall(vim.cmd.write)
    eq(#messages, ix)
    assert(messages[ix]:find("nothing renamed", 1, true), messages[ix])
    eq({ lines(), vim.bo.modified }, { names, true })
    -- Neither leaving nor closing the tree throws them away.
    press("<Esc>")
    futae.toggle()
    eq({ lines(), vim.bo.modified }, { names, true })
    vim.cmd("edit!")
    eq({ lines(), vim.bo.modified }, { { "dir", "a.txt", "b.txt" }, false })
    messages = vim.list_slice(messages, 1, ix)
    press("<Esc>")
    wait_for(CLOSED)
  end
end

T["names that could not be renamed stay, to be written again"] = function()
  futae.open({ dir = root })
  wait_for(CLOSED)
  edit({ "dir", "x.txt", "y.txt" })
  vim.fn.delete(root .. "/b.txt")
  vim.cmd.write()
  vim.wait(5000, function()
    return #messages > 0 and not futae.busy()
  end, 10)
  eq(#messages, 1)
  eq({ vim.bo.filetype, lines(), vim.bo.modified }, { "futae-names", { "dir", "x.txt", "y.txt" }, true })
  eq(vim.uv.fs_stat(root .. "/x.txt") ~= nil, true)
  -- What was renamed is written; only what wasn't is renamed again.
  vim.fn.writefile({ "b.txt" }, root .. "/b.txt")
  vim.cmd.write()
  wait_for({ "▸ dir", "  x.txt", "  y.txt" })
  eq(vim.fn.readfile(root .. "/y.txt"), { "b.txt" })
  eq(#messages, 1)
end

T["names are written when a followed buffer can't be renamed"] = function()
  vim.cmd.edit(vim.fn.fnameescape(root .. "/a.txt"))
  local buf = vim.api.nvim_get_current_buf()
  vim.api.nvim_create_autocmd("BufFilePre", {
    buffer = buf,
    once = true,
    callback = function()
      error("refused")
    end,
  })
  futae.open({ dir = root })
  wait_for(CLOSED)
  edit({ "dir", "x.txt", "b.txt" })
  vim.cmd.write()
  wait_for({ "▸ dir", "  b.txt", "  x.txt" })
  eq(#messages, 1)
  eq(vim.uv.fs_stat(root .. "/x.txt") ~= nil, true)
end

T["edits made while names are written stay"] = function()
  futae.open({ dir = root })
  wait_for(CLOSED)
  edit({ "dir", "x.txt", "b.txt" })
  -- futae answers only after writing has stopped waiting for it.
  local original = vim.wait
  vim.wait = function()
    return false
  end
  vim.cmd.write()
  vim.wait = original
  vim.api.nvim_buf_set_lines(0, 1, 2, false, { "y.txt" })
  vim.wait(5000, function()
    return vim.uv.fs_stat(root .. "/x.txt") ~= nil and not futae.busy()
  end, 10)
  vim.wait(50)
  eq({ vim.bo.filetype, lines(), vim.bo.modified }, { "futae-names", { "dir", "y.txt", "b.txt" }, true })
  vim.cmd.write()
  wait_for({ "▸ dir", "  b.txt", "  y.txt" })
  eq(messages, {})
end

T["taking changes back while names are written goes back to the tree"] = function()
  local function write_and_reload(names)
    edit(names)
    -- Goes on before futae answers, as after waiting for long.
    local original = vim.wait
    vim.wait = function()
      return false
    end
    vim.cmd.write()
    vim.wait = original
    vim.cmd("edit!")
  end
  futae.open({ dir = root })
  wait_for(CLOSED)
  write_and_reload({ "dir", "b.txt", "x.txt" })
  wait_for({ "▸ dir", "  b.txt", "  x.txt" })
  eq({ vim.bo.filetype, vim.fn.readfile(root .. "/b.txt") }, { "futae", { "a.txt" } })
  eq(messages, {})
  -- The rows can be right before the tree is read for the last time.
  vim.wait(300)

  -- Also if something could not be renamed.
  vim.fn.delete(root .. "/b.txt")
  write_and_reload({ "dir", "y.txt", "z.txt" })
  wait_for({ "▸ dir", "  z.txt" })
  eq({ vim.bo.filetype, #messages }, { "futae", 1 })
end

T["files are left alone until the tree is read again after a rename"] = function()
  local start, client = require("futae.client").start, nil
  require("futae.client").start = function(...)
    client = start(...)
    return client
  end
  futae.open({ dir = root })
  wait_for(CLOSED)
  require("futae.client").start = start
  local inputs, input, pending = 0, vim.ui.input, nil
  vim.ui.input = function(_, callback)
    inputs = inputs + 1
    pending = callback
  end
  -- A question left open before, to be answered while the rows are from before.
  press("Gkcw")
  edit({ "dir", "b.txt", "a.txt" })
  -- Answers are held back, as if they took long.
  local held, request = {}, client.request
  client.request = function(self, method, params, callback, done)
    local function hold(answer)
      return answer
        and function(...)
          local args = { ... }
          held[#held + 1] = function()
            answer(unpack(args))
          end
        end
    end
    request(self, method, params, method == "tree" and hold(callback) or callback, hold(done))
  end
  local original = vim.wait
  vim.wait = function()
    return false
  end
  vim.cmd.write()
  vim.wait = original
  vim.cmd("edit!")
  vim.cmd("edit!")
  eq(vim.bo.modifiable, false)
  -- The rows are still those from before.
  vim.wait(5000, function()
    return vim.bo.filetype == "futae" and #held >= 3
  end, 10)
  eq(lines(), CLOSED)
  for _, key in ipairs({ "cw", "a", "yy", "R", "<CR>" }) do
    press("Gk" .. key)
  end
  pending("x.txt")
  eq({ inputs, #messages, vim.bo.filetype }, { 1, 6, "futae" })

  client.request = request
  while #held > 0 do
    table.remove(held, 1)()
  end
  vim.wait(300)
  -- Nor once the tree is read again, as the name was asked for a file that has moved.
  pending("x.txt")
  eq(#messages, 7)
  press("Gkcw")
  vim.ui.input = input
  eq({ inputs, vim.fn.readfile(root .. "/a.txt"), vim.fn.filereadable(root .. "/x.txt") }, { 2, { "b.txt" }, 0 })
end

T["lines deleted while names are written are not lost"] = function()
  futae.open({ dir = root })
  wait_for(CLOSED)
  edit({ "dir", "x.txt", "b.txt" })
  local original = vim.wait
  vim.wait = function()
    return false
  end
  vim.cmd.write()
  vim.wait = original
  vim.api.nvim_buf_set_lines(0, 2, 3, false, {})
  vim.wait(5000, function()
    return vim.uv.fs_stat(root .. "/x.txt") ~= nil and not futae.busy()
  end, 10)
  vim.wait(50)
  eq({ vim.bo.filetype, lines(), vim.bo.modified }, { "futae-names", { "dir", "x.txt" }, true })
end

T["a swap that futae did without saying so is not undone by writing again"] = function()
  local start, client = require("futae.client").start, nil
  require("futae.client").start = function(...)
    client = start(...)
    return client
  end
  futae.open({ dir = root })
  wait_for(CLOSED)
  require("futae.client").start = start
  press("Gkdd")
  edit({ "dir", "b.txt", "a.txt" })
  local original = vim.wait
  vim.wait = function()
    return false
  end
  -- It swaps them, but nothing it says about that arrives.
  local request = client.request
  client.request = function(self, method, params)
    request(self, method, params, function() end, function() end)
  end
  vim.cmd.write()
  vim.wait = original
  vim.wait(5000, function()
    local ok, text = pcall(vim.fn.readfile, root .. "/a.txt")
    return ok and text[1] == "b.txt" and vim.uv.fs_stat(root .. "/b.txt") ~= nil
  end, 10)
  futae.stop()
  vim.wait(5000, function()
    return client.dead
  end, 10)
  vim.api.nvim_buf_set_lines(0, 0, 1, false, { "later" })
  vim.cmd.write()
  eq({ lines(), vim.bo.modified }, { { "later", "b.txt", "a.txt" }, true })
  eq(#messages, 1)
  vim.cmd("edit!")
  wait_for(CLOSED)
  eq(vim.fn.readfile(root .. "/a.txt"), { "b.txt" })
  -- What was cut may be the other file now.
  press("ggp")
  vim.wait(300)
  press("ggp")
  eq(messages[#messages], "futae: nothing to paste")
  eq(vim.fn.readdir(root), { "a.txt", "b.txt", "dir" })
end

T["writing again while names are written doesn't swap them back"] = function()
  futae.open({ dir = root })
  wait_for(CLOSED)
  edit({ "dir", "b.txt", "a.txt" })
  local original = vim.wait
  vim.wait = function()
    return false
  end
  vim.cmd.write()
  vim.cmd.write()
  vim.wait = original
  wait_for(CLOSED)
  eq(#messages, 1)
  eq(vim.fn.readfile(root .. "/a.txt"), { "b.txt" })
end

T["written names keep a buffer that was changed as it was left"] = function()
  vim.cmd.edit(vim.fn.fnameescape(root .. "/a.txt"))
  local buf = vim.api.nvim_get_current_buf()
  vim.cmd.edit(vim.fn.fnameescape(root .. "/new.txt"))
  local taken = vim.api.nvim_get_current_buf()
  local shown = vim.api.nvim_get_current_win()
  vim.bo[taken].bufhidden = "wipe"
  futae.open({ dir = root })
  wait_for(CLOSED)
  vim.api.nvim_create_autocmd("BufLeave", {
    buffer = taken,
    once = true,
    callback = function()
      vim.api.nvim_buf_set_lines(taken, 0, -1, false, { "unsaved" })
    end,
  })
  edit({ "dir", "new.txt", "b.txt" })
  vim.cmd.write()
  wait_for({ "▸ dir", "  b.txt", "  new.txt" })
  eq(#messages, 1)
  eq(vim.api.nvim_buf_get_lines(taken, 0, -1, false), { "unsaved" })
  eq(vim.api.nvim_win_get_buf(shown), taken)
  eq(vim.fs.normalize(vim.api.nvim_buf_get_name(buf)), root .. "/a.txt")
end

T["names are not edited while a file operation runs"] = function()
  futae.open({ dir = root })
  wait_for(CLOSED)
  edit({ "dir", "a.txt", "x.txt" })
  vim.cmd.write()
  wait_for({ "▸ dir", "  a.txt", "  x.txt" })
  -- The names would still be those from before the undo.
  press("uR")
  eq({ vim.bo.filetype, #messages }, { "futae", 1 })
  wait_for(CLOSED)
  edit({ "dir", "x.txt", "b.txt" })
  vim.cmd.write()
  wait_for({ "▸ dir", "  b.txt", "  x.txt" })
  eq(vim.fn.readfile(root .. "/x.txt"), { "a.txt" })
end

T["a question answered while names are edited moves nothing"] = function()
  futae.open({ dir = root })
  wait_for(CLOSED)
  vim.fn.writefile({ "other" }, root .. "/dir/a.txt")
  press("ggjddggl")
  local open = { "▾ dir", "  ▸ 資料", "    a.txt", "    c.txt", "  a.txt", "  b.txt" }
  wait_for(open)
  local original, reply = vim.ui.select, nil
  vim.ui.select = function(_, _, callback)
    reply = callback
  end
  press("ggp")
  vim.wait(5000, function()
    return reply ~= nil
  end, 10)
  vim.ui.select = original
  press("R")
  eq(vim.bo.filetype, "futae-names")
  reply({ "replace" })
  eq(#messages, 1)
  press("<Esc>")
  wait_for(open)
  eq(vim.fn.readfile(root .. "/dir/a.txt"), { "other" })
end

T["names can be written after futae could not be started"] = function()
  futae.open({ dir = root })
  wait_for(CLOSED)
  edit({ "dir", "x.txt", "b.txt" })
  futae.stop()
  vim.wait(200)
  local client = require("futae.client")
  local start = client.start
  client.start = function()
    return nil, "could not start"
  end
  vim.cmd.write()
  client.start = start
  eq({ #messages, vim.bo.modified }, { 1, true })
  vim.cmd.write()
  wait_for({ "▸ dir", "  b.txt", "  x.txt" })
end

T["names can be written after futae exited before it could be asked"] = function()
  futae.open({ dir = root })
  wait_for(CLOSED)
  edit({ "dir", "x.txt", "b.txt" })
  futae.stop()
  vim.wait(200)
  local client = require("futae.client")
  local start = client.start
  client.start = function(opts, ...)
    -- Exits without answering hello.
    return start(vim.tbl_extend("force", opts, { bin = vim.v.progpath }), ...)
  end
  vim.cmd.write()
  client.start = start
  vim.wait(5000, function()
    return #messages > 0
  end, 10)
  eq({ #messages, vim.bo.modified }, { 1, true })
  vim.cmd.write()
  wait_for({ "▸ dir", "  b.txt", "  x.txt" })
end

T["names that are one buffer name rename their files"] = function()
  if vim.uv.fs_stat(root .. "/A.TXT") then
    MiniTest.skip("names differing in case are one file here")
  end
  local fileignorecase = vim.o.fileignorecase
  vim.o.fileignorecase = true
  local bufs = {}
  for _, name in ipairs({ "a.txt", "b.txt" }) do
    vim.cmd.edit(vim.fn.fnameescape(root .. "/" .. name))
    bufs[#bufs + 1] = vim.api.nvim_get_current_buf()
  end
  futae.open({ dir = root })
  wait_for(CLOSED)
  edit({ "dir", "x.txt", "X.txt" })
  vim.cmd.write()
  vim.wait(5000, function()
    return vim.bo.filetype == "futae" and not futae.busy()
  end, 10)
  vim.o.fileignorecase = fileignorecase
  eq({ vim.bo.filetype, #messages }, { "futae", 1 })
  eq({ vim.uv.fs_stat(root .. "/x.txt") ~= nil, vim.uv.fs_stat(root .. "/X.txt") ~= nil }, { true, true })
  -- One of them follows its file.
  local names = vim.tbl_map(function(buf)
    return vim.fs.basename(vim.api.nvim_buf_get_name(buf))
  end, bufs)
  eq(vim.tbl_contains({ "x.txt|b.txt", "a.txt|X.txt" }, table.concat(names, "|")), true)
end

T["names are not edited before the tree is read again"] = function()
  local start, client = require("futae.client").start, nil
  require("futae.client").start = function(...)
    client = start(...)
    return client
  end
  futae.open({ dir = root })
  wait_for(CLOSED)
  require("futae.client").start = start
  edit({ "dir", "b.txt", "a.txt" })
  vim.cmd.write()
  wait_for(CLOSED)
  -- The tree is read again only after the undo has finished.
  local request, held = client.request, {}
  client.request = function(self, method, params, callback, done)
    if method == "tree" then
      return request(self, method, params, function(err, result)
        held[#held + 1] = function()
          callback(err, result)
        end
      end, done)
    end
    request(self, method, params, callback, done)
  end
  press("u")
  vim.wait(5000, function()
    return #held > 0 and not futae.busy()
  end, 10)
  eq(vim.fn.readfile(root .. "/a.txt"), { "a.txt" })
  press("R")
  eq({ vim.bo.filetype, #messages }, { "futae", 1 })
  client.request = request
  -- That one read it again.
  vim.wait(5000, function()
    return #held == 2
  end, 10)
  for _, answer_tree in ipairs(held) do
    answer_tree()
  end
  edit({ "dir", "x.txt", "b.txt" })
  vim.cmd.write()
  wait_for({ "▸ dir", "  b.txt", "  x.txt" })
  eq(vim.fn.readfile(root .. "/x.txt"), { "a.txt" })
end

T["names that look like variables count as written"] = function()
  vim.env.FUTAE_TEST_VAR = "elsewhere"
  futae.open({ dir = root })
  wait_for(CLOSED)
  edit({ "dir", "$FUTAE_TEST_VAR", "b.txt" })
  vim.cmd.write()
  wait_for({ "▸ dir", "  $FUTAE_TEST_VAR", "  b.txt" })
  vim.env.FUTAE_TEST_VAR = nil
  eq(messages, {})
end

T["names are edited in the trees of all tab pages"] = function()
  futae.open({ dir = root })
  wait_for(CLOSED)
  vim.cmd.tabnew()
  futae.open({ dir = root })
  wait_for(CLOSED)
  edit({ "dir", "x.txt", "b.txt" })
  vim.cmd.tabprevious()
  eq(lines(), { "dir", "x.txt", "b.txt" })
  vim.cmd.write()
  wait_for({ "▸ dir", "  b.txt", "  x.txt" })
  vim.cmd.tabnext()
  eq({ vim.bo.filetype, lines() }, { "futae", { "▸ dir", "  b.txt", "  x.txt" } })
  vim.cmd("silent! tabonly!")
  eq(messages, {})
end

T["names can be written and closed at once"] = function()
  futae.open({ dir = root })
  wait_for(CLOSED)
  edit({ "dir", "a.txt", "z.txt" })
  vim.cmd("wq")
  vim.wait(5000, function()
    return vim.uv.fs_stat(root .. "/z.txt") ~= nil and not futae.busy()
  end, 10)
  eq(#vim.api.nvim_tabpage_list_wins(0), 1)
  futae.open({ dir = root })
  wait_for({ "▸ dir", "  a.txt", "  z.txt" })
  eq(messages, {})
end

T["open buffers follow moved files and back"] = function()
  vim.cmd.edit(vim.fn.fnameescape(root .. "/a.txt"))
  local buf = vim.api.nvim_get_current_buf()
  futae.open({ dir = root })
  wait_for(CLOSED)
  press("ggjddggl")
  wait_for({ "▾ dir", "  ▸ 資料", "    c.txt", "  a.txt", "  b.txt" })
  press("ggp")
  wait_for({ "▾ dir", "  ▸ 資料", "    a.txt", "    c.txt", "  b.txt" })
  eq(name_of(buf), "dir/a.txt")
  press("u")
  wait_for({ "▾ dir", "  ▸ 資料", "    c.txt", "  a.txt", "  b.txt" })
  eq(name_of(buf), "a.txt")
  eq(messages, {})
end

T["copies, cuts and asks about taken names"] = function()
  futae.open({ dir = root })
  wait_for(CLOSED)
  press("jyyggl")
  local open = { "▾ dir", "  ▸ 資料", "    c.txt", "  a.txt", "  b.txt" }
  wait_for(open)
  press("ggp")
  local copied = { "▾ dir", "  ▸ 資料", "    a.txt", "    c.txt", "  a.txt", "  b.txt" }
  wait_for(copied)
  answer("select", { "keep_both" })
  press("ggp")
  local both = { "▾ dir", "  ▸ 資料", "    a (1).txt", "    a.txt", "    c.txt", "  a.txt", "  b.txt" }
  wait_for(both)
  -- A range, from the root into the directory.
  press("6GVjdd")
  answer("select", { "skip" })
  press("ggp")
  wait_for({ "▾ dir", "  ▸ 資料", "    a (1).txt", "    a.txt", "    b.txt", "    c.txt", "  a.txt" })
  eq(vim.fn.readfile(root .. "/dir/b.txt"), { "b.txt" })
end

T["trashes only after asking, and brings it back"] = function()
  futae.open({ dir = root })
  wait_for(CLOSED)
  local confirm, asked, reply = vim.fn.confirm, 0, 2
  vim.fn.confirm = function()
    asked = asked + 1
    return reply
  end
  press("GD")
  vim.wait(200)
  assert(vim.uv.fs_stat(root .. "/b.txt"))
  reply = 1
  press("D")
  wait_for({ "▸ dir", "  a.txt" })
  vim.fn.confirm = confirm
  eq(asked, 2)
  if vim.fn.has("mac") == 0 then
    press("u")
    wait_for(CLOSED)
  end
end

T["mistakes are reported"] = function()
  futae.open({ dir = root })
  wait_for(CLOSED)
  answer("input", "a/b/c")
  press("a")
  vim.wait(2000, function()
    return #messages > 0
  end, 10)
  assert(messages[1]:find("not a valid name", 1, true), vim.inspect(messages))
end

return T
