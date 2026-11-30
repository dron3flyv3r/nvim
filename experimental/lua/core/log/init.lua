local M = {}

---@type table<string, core.log.Console>
local consoles = {}

---@param profile core.log.Profile
---@param opts? { filter?: core.log.Filter, hidden?: boolean }
---@return core.log.Console
function M.open(profile, opts)
  opts = opts or {}
  local existing = consoles[profile.id]
  if existing and vim.api.nvim_buf_is_valid(existing.bufnr) then
    if not opts.hidden then existing:show(true) end
    return existing
  end

  local console = require("core.log.console").new(profile, {
    filter = opts.filter,
    on_close = function()
      if consoles[profile.id] and consoles[profile.id].closed then consoles[profile.id] = nil end
    end,
  })
  consoles[profile.id] = console
  if opts.hidden then
    require("core.pane").add(console.occupant)
  else
    console:show(true)
  end
  return console
end

---@return table[]|nil
local function snapshot()
  local saved = {}
  for _, console in pairs(consoles) do
    if console.profile.restore and not console.closed then
      saved[#saved + 1] = { restore = console.profile.restore, filter = console.filter, visible = console:in_strip() }
    end
  end
  return #saved > 0 and saved or nil
end

---@param data table[]
local function restore(data)
  local return_to = vim.api.nvim_get_current_win()
  for _, item in ipairs(data) do
    local spec = type(item) == "table" and item.restore
    local ok, module = pcall(require, type(spec) == "table" and spec.module or "")
    local profile = ok and type(module) == "table" and type(module.profile) == "function" and module.profile(spec.args)
    if profile then
      local console = M.open(profile, { filter = type(item.filter) == "table" and item.filter or nil, hidden = true })
      if item.visible then console:show(false) end
    end
  end
  if vim.api.nvim_win_is_valid(return_to) then vim.api.nvim_set_current_win(return_to) end
end

function M.setup()
  require("core.log.console").highlights()
  require("core.session").register("log", { save = snapshot, restore = restore })
end

return M
