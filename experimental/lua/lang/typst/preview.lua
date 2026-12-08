local lsp = require "lang.typst.lsp"
local project = require "lang.typst.project"

local M = {}

local api = vim.api

local PPI = 200
local DEBOUNCE_MS = 400

---@class typst.Preview
---@field buf integer
---@field win integer
---@field main string
---@field root string
---@field page integer
---@field total? integer
---@field src? string
---@field bytes? string
---@field rendered_page? integer
---@field failed? string
---@field busy? boolean
---@field again? boolean
---@field generation integer

---@type typst.Preview|nil
local state

local timer = assert(vim.uv.new_timer())
local group = api.nvim_create_augroup("lang_typst_preview", { clear = true })

---@return boolean
function M.is_open() return state ~= nil and api.nvim_win_is_valid(state.win) end

---@param message string
---@param level? integer
local function notify(message, level) vim.notify(message, level or vim.log.levels.WARN, { title = "Typst" }) end

---@return string
local function pages_dir()
  local dir = vim.fs.joinpath(project.cache(state.root), "pages")
  vim.fs.mkdir(dir, { parents = true })
  return dir
end

local function clear_pages(root)
  local dir = vim.fs.joinpath(project.cache(root), "pages")
  if not vim.uv.fs_stat(dir) then return end
  for name in vim.fs.dir(dir) do
    os.remove(vim.fs.joinpath(dir, name))
  end
end

local function winbar()
  if not M.is_open() then return end
  local parts = { (" Page %d/%s"):format(state.page, state.total or "?"), vim.fn.fnamemodify(state.main, ":t") }
  if state.failed then parts[#parts + 1] = "%#DiagnosticWarn#does not compile, showing the last page that did%*" end
  vim.wo[state.win].winbar = table.concat(parts, "  ·  ")
end

local function draw()
  if not (M.is_open() and state.src) then return winbar() end
  Snacks.image.buf.attach(state.buf, { src = state.src })
  winbar()
end

---@param path string
---@return string|nil
local function read(path)
  local fd = io.open(path, "rb")
  if not fd then return nil end
  local data = fd:read "*a"
  fd:close()
  return data
end

-- snacks caches a decoded image by its path, so a page rendered again under the
-- same name would keep showing the old picture; a changed page gets a new name.
---@param path string
local function adopt(path)
  local data = read(path)
  if not data then return end
  if data == state.bytes and state.rendered_page == state.page then return end
  state.generation = state.generation + 1
  local copy = vim.fs.joinpath(pages_dir(), ("%d.png"):format(state.generation))
  local fd = assert(io.open(copy, "wb"))
  fd:write(data)
  fd:close()
  if state.src then os.remove(state.src) end
  state.src, state.bytes, state.rendered_page = copy, data, state.page
  draw()
end

---@return vim.lsp.Client|nil
local function client()
  for _, c in ipairs(vim.lsp.get_clients { name = "tinymist" }) do
    if c.root_dir == state.root then return c end
  end
end

local function export()
  if not M.is_open() then return end
  if state.busy then
    state.again = true
    return
  end
  local c = client()
  if not c then return notify "tinymist is not running for this project" end
  state.busy = true
  local page, main = state.page, state.main
  c:request("workspace/executeCommand", {
    command = "tinymist.exportPng",
    arguments = { state.main, { pages = { tostring(page) }, ppi = PPI } },
  }, function(err, result)
    if not state then return end
    state.busy = false
    if err then
      state.failed = err.message
      winbar()
    else
      state.failed = nil
      state.total = result.total_pages
      if state.page > state.total then
        state.page = math.max(1, state.total)
        state.again = true
      elseif result.items[1] and page == state.page and main == state.main then
        adopt(result.items[1].path)
      end
      winbar()
    end
    if state.again then
      state.again = false
      export()
    end
  end)
end

local function schedule()
  timer:stop()
  timer:start(DEBOUNCE_MS, 0, vim.schedule_wrap(export))
end

---@param page integer
local function go(page)
  if not state then return end
  local last = state.total or page
  page = math.min(math.max(page, 1), last)
  if page == state.page then return end
  state.page = page
  winbar()
  export()
end

local function close()
  timer:stop()
  api.nvim_clear_autocmds { group = group }
  if not state then return end
  local current = state
  state = nil
  if api.nvim_win_is_valid(current.win) and #api.nvim_list_wins() > 1 then api.nvim_win_close(current.win, true) end
  if api.nvim_buf_is_valid(current.buf) then api.nvim_buf_delete(current.buf, { force = true }) end
  clear_pages(current.root)
end

---@param buf integer
local function keys(buf)
  local function map(lhs, rhs, desc) vim.keymap.set("n", lhs, rhs, { buffer = buf, nowait = true, desc = desc }) end
  map("j", function() go(state.page + 1) end, "Next page")
  map("k", function() go(state.page - 1) end, "Previous page")
  map("<C-f>", function() go(state.page + 1) end, "Next page")
  map("<C-b>", function() go(state.page - 1) end, "Previous page")
  map("gg", function() go(1) end, "First page")
  map("G", function() go(state.total or 1) end, "Last page")
  map("q", close, "Close the preview")
end

---@param bufnr integer
---@return boolean
local function is_source(bufnr) return vim.bo[bufnr].buftype == "" and vim.bo[bufnr].filetype == "typst" end

---@param bufnr integer
local function follow(bufnr)
  local file = api.nvim_buf_get_name(bufnr)
  if file == "" or not state or not is_source(bufnr) then return end
  local main = project.document(file)
  if main == state.main then return schedule() end
  state.main, state.root, state.page, state.total, state.bytes = main, project.root(file), 1, nil, nil
  pcall(api.nvim_buf_set_name, state.buf, "typst-preview://" .. main)
  export()
end

local function watch()
  api.nvim_create_autocmd({ "TextChanged", "TextChangedI", "BufWritePost" }, {
    group = group,
    pattern = "*.typ",
    callback = function(event)
      if is_source(event.buf) then schedule() end
    end,
  })
  api.nvim_create_autocmd("BufEnter", {
    group = group,
    pattern = "*.typ",
    callback = function(event) follow(event.buf) end,
  })
  api.nvim_create_autocmd("WinClosed", {
    group = group,
    callback = function(event)
      if state and tonumber(event.match) == state.win then vim.schedule(close) end
    end,
  })
  -- snacks hides a placement once no window shows it and never shows it again.
  api.nvim_create_autocmd("BufWinEnter", {
    group = group,
    buffer = state.buf,
    callback = function() vim.schedule(draw) end,
  })
end

---@param win integer
local function dress(win)
  local wo = vim.wo[win]
  wo.number, wo.relativenumber, wo.signcolumn, wo.foldcolumn = false, false, "no", "0"
  wo.statuscolumn, wo.cursorline, wo.list, wo.spell, wo.wrap = "", false, false, false, false
  wo.winfixwidth = true
end

---@param bufnr integer
function M.open(bufnr)
  local file = api.nvim_buf_get_name(bufnr)
  if M.is_open() then return follow(bufnr) end
  if not lsp.client(bufnr) then return notify "tinymist is not attached to this buffer; :MasonInstall tinymist" end
  local main = project.document(file)
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  api.nvim_buf_set_name(buf, "typst-preview://" .. main)
  local width = math.min(math.floor(vim.o.lines * 1.4), math.floor(vim.o.columns / 2))
  local win = api.nvim_open_win(buf, false, { split = "right", win = -1, width = width })
  dress(win)
  state = { buf = buf, win = win, main = main, root = project.root(file), page = 1, generation = 0 }
  clear_pages(state.root)
  keys(buf)
  watch()
  winbar()
  export()
end

M.close = close

---@param bufnr integer
function M.toggle(bufnr)
  if M.is_open() then return close() end
  M.open(bufnr)
end

return M
