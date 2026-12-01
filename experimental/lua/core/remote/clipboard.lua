local M = {}

M.ENV = "NVIM_REMOTE_EDITOR"

local PASTE_TIMEOUT_MS = 2000

---@param selection string
---@param payload string
---@return string
local function osc52(selection, payload) return ("\027]52;%s;%s\027\\"):format(selection, payload) end

---@param reg string
---@return string
local function selection_of(reg) return reg == "*" and "p" or "c" end

---@param selection string
---@return string
local function register_of(selection) return selection:find "[ps]" and "*" or "+" end

---@type table<string, { lines: string[], regtype: string }>
local held = {}

---@param reg string
---@return fun(lines: string[], regtype: string)
local function copy(reg)
  return function(lines, regtype)
    held[reg] = { lines = lines, regtype = regtype }
    if #vim.api.nvim_list_uis() == 0 or not vim.api.nvim_ui_send then return end
    vim.api.nvim_ui_send(osc52(selection_of(reg), vim.base64.encode(table.concat(lines, "\n"))))
  end
end

---@param reg string
---@return string[]
---@return string
local function from_held(reg)
  local entry = held[reg]
  if not entry then return {}, "v" end
  return entry.lines, entry.regtype
end

---@param reg string
---@return string?
local function ask_the_client(reg)
  if #vim.api.nvim_list_uis() == 0 or not (vim.tty and vim.tty.request) then return nil end
  local answer
  local id = vim.tty.request(osc52(selection_of(reg), "?"), { timeout = 0 }, function(response)
    local encoded = response:match "^\027%]52;%w*;([A-Za-z0-9+/=]*)"
    if not encoded then return false end
    answer = vim.base64.decode(encoded)
    return true
  end)
  if not vim.wait(PASTE_TIMEOUT_MS, function() return answer ~= nil end) then pcall(vim.api.nvim_del_autocmd, id) end
  return answer
end

---@param reg string
---@return fun(): table
local function paste(reg)
  return function()
    local text = ask_the_client(reg)
    if not text then return { from_held(reg) } end
    local lines = vim.split(text, "\n", { plain = true })
    local mine = held[reg]
    if mine and vim.deep_equal(mine.lines, lines) then return { mine.lines, mine.regtype } end
    if #lines > 1 and lines[#lines] == "" then
      table.remove(lines)
      return { lines, "V" }
    end
    return { lines, "v" }
  end
end

-- A headless editor has no display, so without this every yank stays on the
-- server. The client's terminal buffer on the other end decodes the escape.
local function serve()
  vim.env[M.ENV] = nil
  vim.g.clipboard = {
    name = "remote-ui",
    copy = { ["+"] = copy "+", ["*"] = copy "*" },
    paste = { ["+"] = paste "+", ["*"] = paste "*" },
    cache_enabled = 0,
  }
end

---@param ev { buf: integer, data: { sequence: string, terminator: string } }
local function answer_request(ev)
  local selection, payload = ev.data.sequence:match "^\027%]52;(%w*);(.*)$"
  if not selection then return end
  local reg = register_of(selection)
  if payload ~= "?" then
    local ok, text = pcall(vim.base64.decode, payload)
    if not ok then return end
    local lines = vim.split(text, "\n", { plain = true })
    local linewise = #lines > 1 and lines[#lines] == ""
    if linewise then table.remove(lines) end
    vim.fn.setreg(reg, lines, linewise and "V" or "v")
    return
  end
  -- Reading the clipboard is answered only for a remote editor's client: any
  -- other program in a terminal has no business reading it.
  if vim.b[ev.buf].core_remote == nil then return end
  local channel = vim.bo[ev.buf].channel
  if channel == 0 then return end
  local text = vim.fn.getreg(reg)
  if vim.fn.getregtype(reg) == "V" and text:sub(-1) ~= "\n" then text = text .. "\n" end
  vim.api.nvim_chan_send(channel, ("\027]52;%s;%s%s"):format(selection, vim.base64.encode(text), ev.data.terminator))
end

function M.setup()
  if vim.env[M.ENV] == "1" then serve() end
  vim.api.nvim_create_autocmd("TermRequest", {
    group = vim.api.nvim_create_augroup("core_remote_clipboard", { clear = true }),
    desc = "Carry OSC 52 between a terminal's programs and the clipboard",
    callback = answer_request,
  })
end

return M
