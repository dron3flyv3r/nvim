local M = {}

local NAME = "log"

---@type table<string, core.log.Console>
local sources = {}
---@type string[]
local order = {}
---@type core.log.Console?
local current

---@return integer?
local function window()
  for _, win in ipairs(require("core.pane").wins()) do
    if vim.b[vim.api.nvim_win_get_buf(win)].core_log then return win end
  end
end

---@param console core.log.Console
---@param enter boolean
local function show(console, enter)
  current = console
  require("core.pane").show({
    name = NAME,
    bufnr = console.bufnr,
    own_window = true,
    close = function() console:close() end,
    title = function() return console:title() end,
  }, { enter = enter, win = window() })
end

---@param id string
local function touch(id)
  for i, other in ipairs(order) do
    if other == id then table.remove(order, i) end
  end
  order[#order + 1] = id
end

---@param id string
local function forget(id)
  local console = sources[id]
  sources[id] = nil
  for i, other in ipairs(order) do
    if other == id then table.remove(order, i) end
  end
  if current ~= console then return end
  current = order[#order] and sources[order[#order]] or nil
  if not window() then return end
  if current then
    show(current, false)
  else
    require("core.pane").release(NAME)
  end
end

---@param profile core.log.Profile
---@param opts? { filter?: core.log.Filter, hidden?: boolean, enter?: boolean }
---@return core.log.Console
function M.open(profile, opts)
  opts = opts or {}
  local console = sources[profile.id]
  if console and vim.api.nvim_buf_is_valid(console.bufnr) then
    if not console.source then console:start() end
  else
    console = require("core.log.console").new(profile, {
      filter = opts.filter,
      on_close = function() forget(profile.id) end,
    })
    sources[profile.id] = console
  end
  touch(profile.id)
  if opts.hidden then
    current = current or console
  else
    show(console, opts.enter ~= false)
  end
  return console
end

---@return integer
local function context_buffer()
  for _, win in ipairs { vim.api.nvim_get_current_win(), vim.fn.win_getid(vim.fn.winnr "#") } do
    local buf = win ~= 0 and vim.api.nvim_win_get_buf(win)
    if buf and vim.bo[buf].buftype == "" then return buf end
  end
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local buf = vim.api.nvim_win_get_buf(win)
    if vim.bo[buf].buftype == "" then return buf end
  end
  return vim.api.nvim_get_current_buf()
end

---@class core.log.Choice
---@field console? core.log.Console
---@field profile core.log.Profile

---@return core.log.Choice[]
local function choices()
  local list = {}
  for i = #order, 1, -1 do
    local console = sources[order[i]]
    list[#list + 1] = { console = console, profile = console.profile }
  end
  local ctx = require("core.actions").resolve(context_buffer())
  for _, profile in ipairs(require("core.lang").log_sources(ctx)) do
    if not sources[profile.id] then list[#list + 1] = { profile = profile } end
  end
  return list
end

---@param choice core.log.Choice
---@return string
local function describe(choice)
  local console = choice.console
  if not console then return "  " .. choice.profile.title .. "  (start)" end
  local state = console.exited and ("  " .. console.exited) or ""
  return ("%s %s  ·  %d entries%s"):format(
    console == current and "●" or " ",
    choice.profile.title,
    #console.entries,
    state
  )
end

function M.pick()
  local list = choices()
  if #list == 0 then
    vim.notify("No log source here", vim.log.levels.INFO, { title = "Log" })
    return
  end
  if #list == 1 and not current then
    M.open(list[1].profile)
    return
  end
  vim.ui.select(list, { prompt = "Log source", format_item = describe }, function(choice)
    if not choice then return end
    if choice.console then
      touch(choice.profile.id)
      show(choice.console, true)
    else
      M.open(choice.profile)
    end
  end)
end

function M.toggle()
  local win = window()
  if win then
    if #vim.api.nvim_tabpage_list_wins(0) > 1 then vim.api.nvim_win_close(win, false) end
    return
  end
  if current and vim.api.nvim_buf_is_valid(current.bufnr) then return show(current, true) end
  M.pick()
end

---@return table|nil
local function snapshot()
  local saved, at = {}, nil
  for _, id in ipairs(order) do
    local console = sources[id]
    if console.profile.restore then
      saved[#saved + 1] = { restore = console.profile.restore, filter = console.filter }
      if console == current then at = #saved end
    end
  end
  if #saved == 0 then return nil end
  return { sources = saved, current = at, visible = window() ~= nil }
end

---@param item table
---@return core.log.Profile?
local function rebuild(item)
  local spec = type(item) == "table" and item.restore
  local ok, module = pcall(require, type(spec) == "table" and spec.module or "")
  if not ok or type(module) ~= "table" or type(module.profile) ~= "function" then return nil end
  return module.profile(spec.args)
end

---@param data table
local function restore(data)
  local items = data.sources or data
  local chosen
  for i, item in ipairs(items) do
    local profile = rebuild(item)
    if profile then
      local filter = type(item.filter) == "table" and item.filter or nil
      local console = M.open(profile, { filter = filter, hidden = true })
      if i == data.current or (data.current == nil and item.visible) then chosen = console end
    end
  end
  current = chosen or current
  if current and (data.visible or (data.sources == nil and chosen)) then
    local return_to = vim.api.nvim_get_current_win()
    show(current, false)
    if vim.api.nvim_win_is_valid(return_to) then vim.api.nvim_set_current_win(return_to) end
  end
end

function M.setup()
  require("core.log.console").highlights()
  require("core.session").register("log", { save = snapshot, restore = restore })
end

return M
