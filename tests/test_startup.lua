local T = MiniTest.new_set()

T["a missing futae is reported once it is needed"] = function()
  local original, messages = vim.notify, {}
  vim.notify = function(message)
    messages[#messages + 1] = message
  end
  vim.cmd.runtime("plugin/futae.lua")
  MiniTest.expect.equality(package.loaded.futae, nil)
  require("futae").setup({ bin = vim.fn.tempname() })
  MiniTest.expect.equality(messages, {})
  vim.cmd.FutaeToggle()
  vim.notify = original
  MiniTest.expect.equality(#messages, 1)
  assert(messages[1]:find("could not start", 1, true), messages[1])
  vim.cmd.FutaeToggle()
  MiniTest.expect.equality(#vim.api.nvim_tabpage_list_wins(0), 1)
end

return T
