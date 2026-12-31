-- Talks to `futae --serve`: one JSON object per line in both directions.
local M = {}
local Client = {}
Client.__index = Client

local PROTOCOL = 1
local OLDEST = "0.9.0"

-- Splits chunks, which can end anywhere, into lines.
local function lines(emit)
  local rest = ""
  return function(chunk)
    rest = rest .. chunk
    local from = 1
    while true do
      local to = rest:find("\n", from, true)
      if not to then
        break
      end
      emit(rest:sub(from, to - 1))
      from = to + 1
    end
    rest = rest:sub(from)
  end
end

function Client:_receive(line)
  local ok, message = pcall(vim.json.decode, line, { luanil = { object = true, array = true } })
  if not ok or type(message) ~= "table" then
    self:_fail("unexpected output: " .. line)
    return self:_close()
  end
  if message.event == "finished" then
    local done = self.jobs[message.request]
    self.jobs[message.request or 0] = nil
    self.on_finished(message)
    if done then
      done(message)
    end
  elseif message.event == "progress" then
    self.on_progress(message)
  elseif message.id then
    local callback = self.replies[message.id]
    self.replies[message.id] = nil
    if callback then
      callback(message.error, message.result)
    end
  end
end

function Client:_fail(message)
  if self.dead then
    return
  end
  self.dead = true
  if not self.stopping then
    self.on_exit(message)
  end
end

-- `callback(error, result)` gets the reply. For a file operation, `done(report)` is called once
-- it has finished.
function Client:request(method, params, callback, done)
  if self.dead then
    return
  end
  -- Nothing goes to a futae that has not said it speaks this protocol.
  if not self.ready and method ~= "hello" then
    self.waiting[#self.waiting + 1] = { method, params, callback, done }
    return
  end
  self.id = self.id + 1
  local id = self.id
  -- It is running from when it is asked for, as its reply can still say it was queued.
  self.jobs[id] = done
  self.replies[id] = function(err, result)
    if err or not result.queued then
      self.jobs[id] = nil
    end
    callback(err, result)
  end
  local message = vim.tbl_extend("error", params, { id = id, method = method })
  self.process:write(vim.json.encode(message) .. "\n")
end

function Client:busy()
  return next(self.jobs) ~= nil or vim.iter(self.waiting):any(function(request)
    return request[4] ~= nil
  end)
end

-- Ends the input, which makes futae cancel what is running and clean up after it.
function Client:_close()
  if not self.closed and not self.process:is_closing() then
    self.closed = true
    self.process:write(nil)
  end
end

function Client:stop()
  self.stopping = true
  self:_close()
  self.process:wait(2000)
end

-- `opts.bin` and `opts.config` say what to run. `on.finished(report)`, `on.progress(progress)` and
-- `on.exit(message)` hear about what nobody asked for.
function M.start(opts, on, ready)
  local self = setmetatable({
    id = 0,
    replies = {},
    jobs = {},
    waiting = {},
    on_finished = on.finished,
    on_progress = on.progress,
    on_exit = on.exit,
  }, Client)
  local command = { opts.bin, "--serve" }
  if opts.config then
    vim.list_extend(command, { "--config", vim.fs.normalize(opts.config) })
  end
  local feed = lines(function(line)
    vim.schedule(function()
      self:_receive(line)
    end)
  end)
  local stderr = ""
  local ok, process = pcall(vim.system, command, {
    stdin = true,
    stdout = function(_, chunk)
      if chunk then
        feed(chunk)
      end
    end,
    stderr = function(_, chunk)
      stderr = (stderr .. (chunk or "")):sub(-2000)
    end,
  }, function(result)
    vim.schedule(function()
      local reason = stderr ~= "" and vim.trim(stderr) or ("exited with code " .. result.code)
      self:_fail(reason)
    end)
  end)
  if not ok then
    return nil, ("could not start %s; futae %s or later has to be installed"):format(opts.bin, OLDEST)
  end
  self.process = process
  self:request("hello", {}, function(err, hello)
    if not err and vim.version.lt(hello.version, OLDEST) then
      err = ("futae %s or later is needed, but this is %s; futae --self-update"):format(OLDEST, hello.version)
    end
    if err or hello.protocol ~= PROTOCOL then
      self:_fail(err or "this version of futae doesn't go with this version of futae.nvim")
      return self:_close()
    end
    self.ready = true
    ready(hello)
    local waiting = self.waiting
    self.waiting = {}
    for _, request in ipairs(waiting) do
      self:request(unpack(request, 1, 4))
    end
  end)
  return self
end

return M
