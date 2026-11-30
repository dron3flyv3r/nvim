local M = {}

local CHUNK = 1024 * 1024
local POLL_MS = 1000

---@class core.log.Source
---@field stop fun()

---@param lines string[]
---@return string[]
local function strip_cr(lines)
  for i, line in ipairs(lines) do
    lines[i] = line:gsub("\r$", "")
  end
  return lines
end

---@param path string
---@param opts { backlog?: integer, on_lines: fun(lines: string[], backlog: boolean) }
---@return core.log.Source
function M.file(path, opts)
  local name = vim.fs.basename(path)
  local fd, inode, offset, partial = nil, nil, 0, ""
  local aligning, backlog_until = false, 0
  local stopped, scheduled = false, false
  local watcher, timer

  local function close_fd()
    if fd then vim.uv.fs_close(fd) end
    fd = nil
  end

  ---@param backlog integer
  ---@return boolean
  local function open(backlog)
    close_fd()
    local stat = vim.uv.fs_stat(path)
    if not stat then return false end
    fd = vim.uv.fs_open(path, "r", 0)
    if not fd then return false end
    inode, partial = stat.ino, ""
    offset = math.max(0, stat.size - backlog)
    aligning = offset > 0
    backlog_until = stat.size
    return true
  end

  ---@param size integer
  ---@return boolean more
  local function read_until(size)
    local data = vim.uv.fs_read(fd, math.min(size - offset, CHUNK), offset)
    if not data or data == "" then return false end
    local from_backlog = offset < backlog_until
    offset = offset + #data
    local lines = vim.split(partial .. data, "\n", { plain = true })
    partial = table.remove(lines)
    strip_cr(lines)
    -- A backlog read starts mid-entry; the first blank line is the first boundary a parser can trust.
    if aligning then
      local blank
      for i, line in ipairs(lines) do
        if line == "" then
          blank = i
          break
        end
      end
      if not blank then return offset < size end
      lines, aligning = vim.list_slice(lines, blank + 1), false
    end
    if #lines > 0 then opts.on_lines(lines, from_backlog) end
    return offset < size
  end

  -- Unity renames its log aside when it starts again; what the old editor wrote
  -- last before a freeze was killed is exactly what must not be lost.
  local function drain()
    if not fd then return end
    local stat = vim.uv.fs_fstat(fd)
    local more = stat ~= nil and offset < stat.size
    while more do
      more = read_until(stat.size)
    end
    if partial ~= "" then opts.on_lines(strip_cr { partial }, false) end
    partial = ""
  end

  local schedule

  local function read()
    scheduled = false
    if stopped then return end
    local stat = vim.uv.fs_stat(path)
    if not stat then return end
    if not fd or stat.ino ~= inode or stat.size < offset then
      drain()
      if not open(math.huge) then return end
    end
    if offset < stat.size and read_until(stat.size) then schedule() end
  end

  function schedule()
    if scheduled or stopped then return end
    scheduled = true
    vim.schedule(read)
  end

  open(opts.backlog or 0)

  watcher = vim.uv.new_fs_event()
  if watcher then
    local ok = watcher:start(vim.fs.dirname(path), {}, function(_, changed)
      if changed == nil or changed == name then schedule() end
    end)
    if not ok then watcher = nil end
  end
  timer = assert(vim.uv.new_timer())
  timer:start(POLL_MS, POLL_MS, schedule)
  schedule()

  return {
    stop = function()
      stopped = true
      for _, handle in ipairs { watcher, timer } do
        if handle and not handle:is_closing() then
          handle:stop()
          handle:close()
        end
      end
      close_fd()
    end,
  }
end

---@param argv string[]
---@param opts { cwd?: string, on_lines: fun(lines: string[], backlog: boolean), on_exit: fun(code: integer, err?: string) }
---@return core.log.Source
function M.cmd(argv, opts)
  local partials = { stdout = "", stderr = "" }

  ---@param stream "stdout"|"stderr"
  local function feed(stream)
    return function(_, data)
      if not data then return end
      local lines = vim.split(partials[stream] .. data, "\n", { plain = true })
      partials[stream] = table.remove(lines)
      if #lines > 0 then vim.schedule(function() opts.on_lines(strip_cr(lines), false) end) end
    end
  end

  local ok, proc = pcall(
    vim.system,
    argv,
    { cwd = opts.cwd, text = true, stdout = feed "stdout", stderr = feed "stderr" },
    function(result) vim.schedule(function() opts.on_exit(result.code) end) end
  )
  if not ok then
    vim.schedule(function() opts.on_exit(-1, tostring(proc)) end)
    return { stop = function() end }
  end
  return { stop = function() pcall(proc.kill, proc, 15) end }
end

return M
