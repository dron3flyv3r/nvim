local project = require "lang.unity.project"

local M = {}

local BACKLOG = 256 * 1024
local FOOTER = "^%(Filename: (.-) Line: (%-?%d+)%)$"
local AT = "%(at (.+):(%d+)%)$"
local FRAME = "^[%w_%.:`<>%+/%$%[%],|]+ ?%b()"
local COMPILE = "^(.+%.cs)%((%d+),(%d+)%):%s+(%a+)%s+(.*)$"
local PLUMBING = {
  "^UnityEngine%.StackTraceUtility:",
  "^UnityEngine%.DebugLogHandler:",
  "^UnityEngine%.Logger:",
  "^UnityEngine%.Debug:",
}
local CHATTER = {
  "^%s",
  "^%- ",
  "^Refreshing native plugins",
  "^Preloading %d+ native plugins",
  "^Mono: ",
  "^Domain Reload",
  "^Reloading assemblies",
  "^Begin MonoManager",
  "^Native extension",
  "^%[Licensing",
  "^%[Package Manager",
  "^%[ScriptCompilation",
  "^Asset Pipeline",
  "^Start importing",
  "^Refresh completed",
  "^Unloading ",
  "^UnloadTime",
  "^Total: ",
  "^Registering precompiled",
  "^Registered in",
  "^Loaded scene",
  "^Created GICache",
  "^TrimDiskCacheJob",
  "^Compiling shader",
  "^Import ",
  "^Initializing Unity",
}
local SEVERITY = {
  LogError = "error",
  LogErrorFormat = "error",
  LogException = "error",
  LogAssertion = "error",
  LogAssertionFormat = "error",
  LogWarning = "warn",
  LogWarningFormat = "warn",
}

---@param line string
---@return boolean
local function is_frame(line) return line:find(AT) ~= nil or line:find(FRAME) ~= nil end

---@param line string
---@return boolean
local function is_plumbing(line)
  for _, pattern in ipairs(PLUMBING) do
    if line:find(pattern) then return true end
  end
  return false
end

---@param line string
---@return boolean
local function is_chatter(line)
  for _, pattern in ipairs(CHATTER) do
    if line:find(pattern) then return true end
  end
  return false
end

---@param message string
---@param lines string[]
---@return "error"|"warn"|"info"
local function level_of(message, lines)
  for _, line in ipairs(lines) do
    local call = line:match "^UnityEngine%.Debug:(Log%a*)"
    if call then return SEVERITY[call] or "info" end
  end
  if message:find "^[%w_%.]*Exception[:%s]" or message:find "^[%w_%.]*Exception$" then return "error" end
  if message:find "^Assertion failed" then return "error" end
  return "info"
end

---@param root string
---@return core.log.Parser
local function parser(root)
  local known = {}
  local pending, awaiting_footer = {}, false

  ---@return core.log.Location?
  local function locate(path, lnum)
    lnum = tonumber(lnum)
    path = path:gsub("^%./", "")
    if path == "" or not lnum or lnum < 1 then return nil end
    local full = vim.startswith(path, "/") and path or (root .. "/" .. path)
    if not known[full] then
      if not vim.uv.fs_stat(full) then return nil end
      known[full] = true
    end
    return { file = full, lnum = lnum }
  end

  ---@param lines string[]
  ---@param footer? string[]
  ---@return core.log.Entry
  local function entry(lines, footer)
    local stack, body, frames = {}, {}, {}
    local in_stack = false
    for i = 2, #lines do
      in_stack = in_stack or is_frame(lines[i])
      if in_stack then stack[#stack + 1] = lines[i] end
      if not (in_stack and is_plumbing(lines[i])) then
        body[#body + 1] = lines[i]
        local path, lnum = lines[i]:match(AT)
        frames[#body] = path and locate(path, lnum) or nil
      end
    end
    local location = footer and locate(footer[1], footer[2])
    for i = 1, #body do
      if location then break end
      location = frames[i]
    end
    return { level = level_of(lines[1], stack), message = lines[1], body = body, frames = frames, location = location }
  end

  ---@return core.log.Entry[]
  local function noise()
    local out = {}
    for _, line in ipairs(pending) do
      out[#out + 1] = { level = "info", message = line }
    end
    pending, awaiting_footer = {}, false
    return out
  end

  ---@param footer? string[]
  ---@return core.log.Entry[]?
  local function take(footer)
    local lines = pending
    pending, awaiting_footer = {}, false
    local out = {}
    -- Unity's own output runs straight into the next message with no blank line between.
    while #lines > 1 and is_chatter(lines[1]) and not is_frame(lines[2]) do
      out[#out + 1] = { level = "info", message = table.remove(lines, 1) }
    end
    if #lines > 0 then out[#out + 1] = entry(lines, footer) end
    return out
  end

  ---@return boolean
  local function has_stack()
    for i = 2, #pending do
      if is_frame(pending[i]) then return true end
    end
    return false
  end

  ---@param line string
  ---@return core.log.Entry?
  local function compile_error(line)
    local path, lnum, col, severity, message = line:match(COMPILE)
    if severity ~= "error" and severity ~= "warning" then return nil end
    local location = locate(path, lnum)
    if location then location.col = tonumber(col) end
    return { level = severity == "error" and "error" or "warn", message = message, location = location }
  end

  return {
    push = function(line)
      local path, lnum = line:match(FOOTER)
      if path then return take { path, lnum } end
      if line == "" then
        if #pending == 0 then return nil end
        if has_stack() then
          awaiting_footer = true
          return nil
        end
        return noise()
      end
      if awaiting_footer then
        local out = take()
        pending = { line }
        return out
      end
      local compiled = compile_error(line)
      if compiled then
        local out = noise()
        out[#out + 1] = compiled
        return out
      end
      pending[#pending + 1] = line
    end,
    -- Unity writes a message and its stack in one go, so lines left without a stack at the end of a read are its own chatter.
    flush = function()
      if awaiting_footer or #pending == 0 or has_stack() then return nil end
      return noise()
    end,
  }
end

---@param args { root: string }
---@return core.log.Profile?
function M.profile(args)
  local root = type(args) == "table" and args.root
  if type(root) ~= "string" or vim.fn.isdirectory(root) == 0 then return nil end
  if require("lang.unity.bridge").installed(root) then require("lang.unity.state").start(root) end
  return {
    id = "unity:" .. root,
    title = "Unity log  " .. vim.fs.basename(root),
    file = project.log_file(),
    backlog = BACKLOG,
    parser = function() return parser(root) end,
    filter = { located = true },
    clear_on = "UnityPlayModeEnter",
    restore = { module = "lang.unity.console", args = { root = root } },
  }
end

---@param ctx core.Context
---@return core.log.Profile[]
function M.sources(ctx)
  local root = project.root(ctx.bufnr) or project.root(ctx.cwd)
  if not root then return {} end
  local profiles = {}
  if vim.fn.filereadable(project.log_file()) == 1 then profiles[#profiles + 1] = M.profile { root = root } end
  return vim.list_extend(profiles, require("lang.unity.android.console").sources(root))
end

return M
