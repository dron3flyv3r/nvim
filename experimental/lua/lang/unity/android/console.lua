local device = require "lang.unity.android.device"

local M = {}

local BACKLOG_SECONDS = 15 * 60
local LINE = "^(%d%d%-%d%d) (%d%d:%d%d:%d%d)%.(%d+)%s+(%d+)%s+(%d+)%s+(%a)%s+(.-)%s*:%s?(.*)$"
local FRAME = "^[%w_%.:`<>%+/%$%[%],|]+ ?%b()"
local LEVEL = { E = "error", F = "error", A = "error", W = "warn" }
local FOREIGN = { "^UnityEngine%.", "^System%.", "^Mono%.", "^Unity%." }

---@type table<string, table<string, string>>
local scripts_by_root = {}

---@param root string
---@return table<string, string> class name to path
local function scripts(root)
  if scripts_by_root[root] then return scripts_by_root[root] end
  local index = {}
  local ok, result = pcall(
    function() return vim.system({ "git", "ls-files", "--", "*.cs" }, { cwd = root }):wait(5000) end
  )
  if ok and result.code == 0 then
    for path in result.stdout:gmatch "[^\n]+" do
      index[vim.fs.basename(path):gsub("%.cs$", "")] = root .. "/" .. path
    end
  end
  scripts_by_root[root] = index
  return index
end

---@param text string
---@return boolean
local function is_frame(text) return text:find "^%s*at " ~= nil or text:find(FRAME) ~= nil end

---@param text string
---@return string?, string? class, member
local function split_frame(text)
  local head = text:gsub("^%s*at%s+", ""):match "^([^%s%(]+)"
  if not head then return nil end
  for _, pattern in ipairs(FOREIGN) do
    if head:find(pattern) then return nil end
  end
  local class, member = head:match "^(.*):([^:]+)$"
  if not class then
    class, member = head:match "^(.*)%.([^%.]+)$"
  end
  if not class then return nil end
  member = class:match "<([%w_]+)>" or member:gsub("^[gs]et_", ""):gsub("^<([%w_]+)>.*$", "%1")
  class = class:gsub("[/+].*$", ""):match "([^%.]+)$"
  return class and class:gsub("`%d+$", ""), member
end

local NOT_A_TYPE =
  { ["return"] = true, new = true, await = true, yield = true, throw = true, ["else"] = true, case = true }

---@param line string
---@param member string
---@return boolean
local function declares(line, member)
  local before = line:match("([%w_>%]%?]+)%s+" .. member .. "%f[^%w_]%s*[%(<{=]")
  return before ~= nil and not NOT_A_TYPE[before]
end

---@param path string
---@param member string
---@return integer
local function line_of(path, member)
  local ok, lines = pcall(vim.fn.readfile, path)
  if not ok then return 1 end
  local loose
  for i, line in ipairs(lines) do
    if declares(line, member) then return i end
    loose = loose or (line:find("%f[%w_]" .. member .. "%f[^%w_]") and i)
  end
  return loose or 1
end

---@param root string
---@return fun(text: string): core.log.Location?
local function locator(root)
  local found = {}
  return function(text)
    local class, member = split_frame(text)
    if not class then return nil end
    local key = class .. ":" .. member
    if found[key] == nil then
      local path = scripts(root)[class]
      found[key] = path and { file = path, lnum = line_of(path, member) } or false
    end
    return found[key] or nil
  end
end

---@param root string
---@param on_stamp fun(stamp: string)
---@return core.log.Parser
local function parser(root, on_stamp)
  local locate = locator(root)
  local current ---@type { key: string, closed: boolean, entry: core.log.Entry }?

  ---@param text string
  local function extend(text)
    local entry = current.entry
    entry.body = entry.body or {}
    entry.frames = entry.frames or {}
    entry.body[#entry.body + 1] = text
    local location = locate(text)
    entry.frames[#entry.body] = location
    entry.location = entry.location or location
  end

  return {
    push = function(line)
      local date, time, ms, _, tid, priority, tag, text = line:match(LINE)
      if not date then return nil end
      on_stamp(("%s %s.%s"):format(date, time, ms))
      local key = table.concat({ date, time, ms, tid, priority, tag }, " ")
      -- Unity writes one log as several logcat lines with the same stamp, and its stack ends with an empty one.
      if current and current.key == key and not current.closed then
        if text == "" then
          current.closed = true
          return nil
        end
        if is_frame(text) or current.entry.body then
          extend(text)
          return nil
        end
      end
      if text == "" then return nil end
      local entry = {
        level = LEVEL[priority] or "info",
        message = text,
        tag = tag ~= "Unity" and tag or nil,
        time = time,
      }
      current = { key = key, closed = false, entry = entry }
      return { entry }
    end,
  }
end

---@param serial string
---@param app_id string
---@return string?
function M.uid(serial, app_id)
  local ok, output = device.run_on(serial, { "shell", "pm", "list", "packages", "-U", app_id })
  if not ok then return nil end
  for line in output:gmatch "[^\n]+" do
    local name, uid = line:match "^package:(%S+) uid:(%d+)"
    if name == app_id then return uid end
  end
end

---@param args { root: string, serial: string, app_id: string, uid: string, model?: string }
---@return core.log.Profile?
function M.profile(args)
  if type(args) ~= "table" or type(args.root) ~= "string" or vim.fn.isdirectory(args.root) == 0 then return nil end
  local adb = device.adb()
  if not adb then return nil end
  local stamp
  return {
    id = ("android:%s:%s"):format(args.serial, args.app_id),
    title = "Device log  " .. (args.model and args.model:gsub("_", " ") or args.serial),
    cmd = function()
      local since = stamp or os.date("%m-%d %H:%M:%S.000", os.time() - BACKLOG_SECONDS)
      return {
        adb,
        "-s",
        args.serial,
        "wait-for-device",
        "logcat",
        "-v",
        "threadtime",
        "--uid=" .. args.uid,
        "-T",
        since --[[@as string]],
        "Unity:V",
        "*:W",
      }
    end,
    restart = true,
    parser = function()
      return parser(args.root, function(seen) stamp = seen end)
    end,
    filter = { located = false },
    restore = { module = "lang.unity.android.console", args = args },
  }
end

---@param root string
---@return core.log.Profile[]
function M.sources(root)
  if not device.adb() then return {} end
  local app_id = require("lang.unity.android.player").app_id(root)
  if not app_id then return {} end
  local profiles = {}
  for _, found in ipairs(device.usable()) do
    local uid = M.uid(found.serial, app_id)
    if uid then
      profiles[#profiles + 1] =
        M.profile { root = root, serial = found.serial, app_id = app_id, uid = uid, model = found.model }
    end
  end
  return profiles
end

---@param root string
---@param serial string
---@param app_id string
---@param model? string
---@return string? error
function M.open(root, serial, app_id, model)
  local uid = M.uid(serial, app_id)
  if not uid then return ("%s is not installed on the device"):format(app_id) end
  local profile = M.profile { root = root, serial = serial, app_id = app_id, uid = uid, model = model }
  if not profile then return "adb is not available" end
  require("core.log").open(profile, { enter = false })
end

return M
