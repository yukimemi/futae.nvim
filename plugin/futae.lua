if vim.g.loaded_futae then
  return
end
vim.g.loaded_futae = true

vim.api.nvim_create_user_command("Futae", function(command)
  local dir = command.args ~= "" and command.args or nil
  require("futae").open({ dir = dir })
end, { nargs = "?", complete = "dir", desc = "Show the file tree" })

vim.api.nvim_create_user_command("FutaeToggle", function()
  require("futae").toggle()
end, { desc = "Show the file tree of the working directory, or close it" })

vim.api.nvim_create_user_command("FutaeFloat", function()
  require("futae").toggle({ float = true })
end, { desc = "Show the file tree of the working directory in a floating window, or close it" })

vim.api.nvim_create_user_command("FutaePanes", function(command)
  local left, right = unpack(command.fargs)
  if left then
    require("futae").open_panes({ left = left, right = right })
  else
    require("futae").toggle_panes()
  end
end, { nargs = "*", complete = "dir", desc = "Show two file trees side by side, or close them" })

vim.api.nvim_create_user_command("FutaeResume", function()
  require("futae").resume()
end, { desc = "Show the file tree or the panes as they were left, or close them" })

local function highlights()
  for name, link in pairs({
    FutaeDirectory = "Directory",
    FutaeMarked = "Visual",
    FutaeCut = "Comment",
  }) do
    vim.api.nvim_set_hl(0, name, { link = link, default = true })
  end
end
highlights()

local group = vim.api.nvim_create_augroup("Futae", { clear = true })
local function on(events, callback)
  vim.api.nvim_create_autocmd(events, {
    group = group,
    callback = function()
      -- Doesn't load the plugin before it is used.
      if package.loaded.futae then
        callback(package.loaded.futae)
      end
    end,
  })
end

vim.api.nvim_create_autocmd("ColorScheme", { group = group, callback = highlights })
on("BufEnter", function(futae)
  futae._entered()
end)
on({ "BufWritePost", "FocusGained" }, function(futae)
  futae._changed()
end)
on("VimResized", function(futae)
  futae._resized()
end)
on("VimLeavePre", function(futae)
  futae.stop()
end)
