local tail = require "core.log.tail"

local M = {}

local MAX_ENTRIES = 5000
local RENDER_MS = 100
local RESTART_MS = 2000
local NS = vim.api.nvim_create_namespace "core_log"
local LEVELS = { "error", "warn", "info" }
local LETTER = { error = "E", warn = "W", info = "I" }
local LABEL = { error = "Error:", warn = "Warning:", info = "Info:" }
local LEVEL_GROUP = { error = "CoreLogError", warn = "CoreLogWarn", info = "CoreLogInfo" }
local NO_TIME = "--:--:--"

---@class core.log.Location
---@field file string
---@field lnum integer
---@field col? integer

---@class core.log.Entry
---@field level "error"|"warn"|"info"
---@field message string
---@field tag? string
---@field body? string[]
---@field frames? table<integer, core.log.Location> body line index to the code it names
---@field location? core.log.Location
---@field time? string
---@field count? integer

---@class core.log.Parser
---@field push fun(line: string): core.log.Entry[]?
---@field flush? fun(): core.log.Entry[]?

---@class core.log.Filter
---@field text string
---@field levels table<string, boolean>
---@field located boolean
---@field case boolean match case in the text and the tags
---@field tags? string[] show only these tags; "" is the untagged entries

---@class core.log.Profile
---@field id string reopening the same id shows the console that is already open
---@field title string
---@field file? string
---@field cmd? string[]|fun(): string[] a function is asked again on every start
---@field restart? boolean start the command again when it exits, unless it failed straight away
---@field cwd? string
---@field backlog? integer bytes of an existing file to read on open
---@field parser? fun(): core.log.Parser
---@field filter? { located?: boolean } the defaults a fresh console starts with
---@field clear_on? string a User autocommand pattern that empties the console
---@field restore? { module: string, args: table } `require(module).profile(args)` rebuilds this profile

---@class core.log.Row
---@field entry core.log.Entry
---@field index? integer the body line, absent on the entry's own line
---@field location? core.log.Location
---@field tag? { from: integer, to: integer }

---@type table<integer, core.log.Console>
local by_buf = {}

function M.highlights()
  local links = {
    CoreLogTime = "Comment",
    CoreLogError = "DiagnosticError",
    CoreLogWarn = "DiagnosticWarn",
    CoreLogInfo = "DiagnosticInfo",
    CoreLogTag = "Special",
    CoreLogLocation = "Directory",
    CoreLogCount = "Number",
    CoreLogFrame = "Comment",
  }
  for group, link in pairs(links) do
    vim.api.nvim_set_hl(0, group, { link = link, default = true })
  end
end

---@param profile core.log.Profile
---@return core.log.Filter
function M.default_filter(profile)
  return {
    text = "",
    levels = { error = true, warn = true, info = true },
    located = profile.filter and profile.filter.located or false,
    case = false,
  }
end

---@param line string
---@return "error"|"warn"|"info"
local function guess_level(line)
  local lower = line:lower()
  if lower:find "%f[%a]error%f[%A]" or lower:find "%f[%a]fatal%f[%A]" or lower:find "exception" then return "error" end
  if lower:find "%f[%a]warn" then return "warn" end
  return "info"
end

---@param profile core.log.Profile
---@return core.log.Parser
local function line_parser(profile)
  local cwd = profile.cwd or vim.fn.getcwd()
  return {
    push = function(line)
      if line == "" then return end
      local entry = { level = guess_level(line), message = line }
      local path, lnum, col = line:match "([%w_%./%-]+%.%w+):(%d+):?(%d*)"
      if path then
        local full = vim.startswith(path, "/") and path or vim.fs.joinpath(cwd, path)
        if vim.uv.fs_stat(full) then entry.location = { file = full, lnum = tonumber(lnum), col = tonumber(col) } end
      end
      return { entry }
    end,
  }
end

---@param a? core.log.Location
---@param b? core.log.Location
local function same_location(a, b)
  if not a or not b then return a == b end
  return a.file == b.file and a.lnum == b.lnum
end

---@param text string
---@param case boolean
---@return { word: string, negate: boolean }[]
local function terms(text, case)
  local out = {}
  for word in text:gmatch "%S+" do
    local negate = word:sub(1, 1) == "-" and #word > 1
    if negate then word = word:sub(2) end
    out[#out + 1] = { word = case and word or word:lower(), negate = negate }
  end
  return out
end

---@class core.log.Console
---@field profile core.log.Profile
---@field bufnr integer
---@field filter core.log.Filter
---@field entries core.log.Entry[]
---@field expanded table<core.log.Entry, boolean>
---@field rows core.log.Row[]
---@field shown integer
---@field parser core.log.Parser
---@field source? core.log.Source
---@field exited? string
---@field augroup integer
---@field render_queued boolean
---@field closed? boolean
---@field on_close fun()
local Console = {}
Console.__index = Console

---@param entry core.log.Entry
---@param time? string
function Console:add(entry, time)
  if not entry.tag then
    local tag, rest = entry.message:match "^%[([^%]]+)%]%s*(.*)$"
    if tag then
      entry.tag, entry.message = tag, rest
    end
  end
  entry.message = entry.message:gsub("[\r\n]", " ")
  entry.time = entry.time or time
  local last = self.entries[#self.entries]
  if
    last
    and last.level == entry.level
    and last.message == entry.message
    and last.tag == entry.tag
    and same_location(last.location, entry.location)
  then
    last.count = (last.count or 1) + 1
    last.time = entry.time or last.time
    return
  end
  self.entries[#self.entries + 1] = entry
end

---@param lines string[]
---@param backlog boolean
function Console:ingest(lines, backlog)
  local time = not backlog and os.date "%H:%M:%S" or nil
  for _, line in ipairs(lines) do
    for _, entry in ipairs(self.parser.push(line) or {}) do
      self:add(entry, time --[[@as string?]])
    end
  end
  for _, entry in ipairs(self.parser.flush and self.parser.flush() or {}) do
    self:add(entry, time --[[@as string?]])
  end
  self:queue_render()
end

function Console:queue_render()
  if self.render_queued then return end
  self.render_queued = true
  vim.defer_fn(function()
    self.render_queued = false
    self:render()
  end, RENDER_MS)
end

---@param tag? string
---@return string
function Console:tag_key(tag)
  tag = tag or ""
  return self.filter.case and tag or tag:lower()
end

---@return table<string, boolean>?
function Console:tag_set()
  local tags = self.filter.tags
  if not tags or #tags == 0 then return nil end
  local set = {}
  for _, tag in ipairs(tags) do
    set[self:tag_key(tag)] = true
  end
  return set
end

---@param entry core.log.Entry
---@param words { word: string, negate: boolean }[]
---@param tags? table<string, boolean>
---@return boolean
function Console:visible(entry, words, tags)
  if not self.filter.levels[entry.level] then return false end
  if self.filter.located and not entry.location then return false end
  if tags and not tags[self:tag_key(entry.tag)] then return false end
  if #words == 0 then return true end
  local text = entry.tag and ("[" .. entry.tag .. "] " .. entry.message) or entry.message
  if not self.filter.case then text = text:lower() end
  for _, term in ipairs(words) do
    local found = text:find(term.word, 1, true) ~= nil
    if found == term.negate then return false end
  end
  return true
end

---@param entry core.log.Entry
---@return string, { from: integer, to: integer }?
local function entry_line(entry)
  local head = ("%s %s "):format(entry.time or NO_TIME, LETTER[entry.level])
  if not entry.tag then return head .. entry.message, nil end
  local tag = "[" .. entry.tag .. "]"
  return head .. tag .. " " .. entry.message, { from = #head, to = #head + #tag }
end

---@param row? core.log.Row
---@return { entry: core.log.Entry, index?: integer }?
local function anchor_of(row)
  if not row then return nil end
  return { entry = row.entry, index = row.index }
end

---@param opts? { keep?: integer }
function Console:render(opts)
  if not vim.api.nvim_buf_is_valid(self.bufnr) then return end
  if #self.entries > MAX_ENTRIES then self.entries = vim.list_slice(self.entries, #self.entries - MAX_ENTRIES + 1) end

  local wins = vim.fn.win_findbuf(self.bufnr)
  local follow, anchors = {}, {}
  local line_count = vim.api.nvim_buf_line_count(self.bufnr)
  for _, win in ipairs(wins) do
    local row = vim.api.nvim_win_get_cursor(win)[1]
    if win ~= (opts and opts.keep) and row >= line_count then
      follow[win] = true
    else
      anchors[win] = anchor_of(self.rows[row])
    end
  end

  local words = terms(self.filter.text, self.filter.case)
  local tags = self:tag_set()
  local lines, rows = {}, {}
  self.shown = 0
  for _, entry in ipairs(self.entries) do
    if self:visible(entry, words, tags) then
      self.shown = self.shown + 1
      local text, tag = entry_line(entry)
      lines[#lines + 1] = text
      rows[#rows + 1] = { entry = entry, tag = tag }
      if self.expanded[entry] and entry.body then
        for index, body in ipairs(entry.body) do
          lines[#lines + 1] = "    " .. body
          rows[#rows + 1] = { entry = entry, index = index, location = entry.frames and entry.frames[index] }
        end
      end
    end
  end
  self.rows = rows

  vim.bo[self.bufnr].modifiable = true
  vim.api.nvim_buf_set_lines(self.bufnr, 0, -1, false, lines)
  vim.bo[self.bufnr].modifiable = false
  vim.bo[self.bufnr].modified = false

  for _, win in ipairs(wins) do
    local target = #lines
    local anchor = anchors[win]
    if not follow[win] and anchor then
      target = vim.api.nvim_win_get_cursor(win)[1]
      for i, row in ipairs(rows) do
        if row.entry == anchor.entry and (row.index == anchor.index or not row.index) then
          target = i
          if row.index == anchor.index then break end
        end
      end
    end
    pcall(vim.api.nvim_win_set_cursor, win, { math.max(1, math.min(target, #lines)), 0 })
  end
  vim.cmd "redrawstatus!"
end

---@return string
function Console:title()
  local parts = { self.profile.title }
  if self.filter.text ~= "" then parts[#parts + 1] = "/" .. self.filter.text end
  local tags = self.filter.tags or {}
  if #tags > 0 then
    local names = vim.tbl_map(function(tag) return tag == "" and "untagged" or tag end, vim.list_slice(tags, 1, 3))
    local more = #tags > 3 and (" +%d"):format(#tags - 3) or ""
    parts[#parts + 1] = (#tags == 1 and "tag " or "tags ") .. table.concat(names, ", ") .. more
  end
  if self.filter.case then parts[#parts + 1] = "Aa" end
  local levels = {}
  for _, level in ipairs(LEVELS) do
    levels[#levels + 1] = self.filter.levels[level] and LETTER[level] or "·"
  end
  parts[#parts + 1] = table.concat(levels, " ")
  if self.filter.located then parts[#parts + 1] = "source only" end
  parts[#parts + 1] = ("%d of %d"):format(self.shown or 0, #self.entries)
  if self.exited then parts[#parts + 1] = self.exited end
  parts[#parts + 1] = "? keys"
  return table.concat(parts, "  ·  ")
end

---@param location core.log.Location
---@return string
function Console:location_text(location)
  local root = self.profile.cwd or vim.fn.getcwd()
  local path = vim.fs.relpath(root, location.file) or location.file
  return location.col and ("%s:%d:%d"):format(path, location.lnum, location.col)
    or ("%s:%d"):format(path, location.lnum)
end

---@param entry core.log.Entry
---@return string[]
function Console:copy_lines(entry)
  local head = {}
  if entry.time then head[#head + 1] = entry.time end
  if guess_level(entry.message) ~= entry.level then head[#head + 1] = LABEL[entry.level] end
  if entry.tag then head[#head + 1] = "[" .. entry.tag .. "]" end
  head[#head + 1] = entry.message
  if entry.count then head[#head + 1] = ("(×%d)"):format(entry.count) end

  local lines = { table.concat(head, " ") }
  if entry.location then lines[#lines + 1] = "  at " .. self:location_text(entry.location) end
  for _, body in ipairs(entry.body or {}) do
    lines[#lines + 1] = "    " .. body
  end
  return lines
end

---@param first integer
---@param last integer
---@return string[]
function Console:copy_rows(first, last)
  local lines, seen = {}, {}
  for i = first, last do
    local row = self.rows[i]
    if row and not seen[row.entry] then
      seen[row.entry] = true
      vim.list_extend(lines, self:copy_lines(row.entry))
    end
  end
  return lines
end

function Console:rewrite_yank()
  local event = vim.v.event
  if event.operator ~= "y" or event.regtype ~= "V" then return end
  local first = vim.api.nvim_buf_get_mark(self.bufnr, "[")[1]
  local lines = self:copy_rows(first, first + #event.regcontents - 1)
  if #lines == 0 then return end
  local registers = event.regname ~= "" and { event.regname } or { '"', "0" }
  if event.regname == "" and vim.o.clipboard:find "unnamedplus" then registers[#registers + 1] = "+" end
  if event.regname == "" and vim.o.clipboard:find "unnamed%f[^%w]" then registers[#registers + 1] = "*" end
  for _, register in ipairs(registers) do
    vim.fn.setreg(register, lines, "V")
  end
end

---@return core.log.Row?
function Console:row_under_cursor()
  local win = vim.fn.bufwinid(self.bufnr)
  if win == -1 then return nil end
  if vim.api.nvim_get_current_buf() == self.bufnr then win = vim.api.nvim_get_current_win() end
  return self.rows[vim.api.nvim_win_get_cursor(win)[1]]
end

function Console:jump()
  local row = self:row_under_cursor()
  if not row then return end
  local location = row.location or row.entry.location
  if not location then
    vim.notify("This entry names no file in the project", vim.log.levels.INFO, { title = self.profile.title })
    return
  end
  require("core.open").file(location.file, { line = location.lnum, col = math.max(0, (location.col or 1) - 1) })
end

function Console:toggle_body()
  local row = self:row_under_cursor()
  if not row or not row.entry.body or #row.entry.body == 0 then return end
  self.expanded[row.entry] = not self.expanded[row.entry] or nil
  self:render { keep = vim.api.nvim_get_current_win() }
end

---@param level string
function Console:toggle_level(level)
  self.filter.levels[level] = not self.filter.levels[level]
  self:render()
end

function Console:toggle_located()
  self.filter.located = not self.filter.located
  self:render()
end

function Console:toggle_case()
  self.filter.case = not self.filter.case
  self:render()
end

function Console:only_tag()
  local row = self:row_under_cursor()
  if not row then return end
  local tag = row.entry.tag
  if not tag then
    vim.notify("This entry has no tag", vim.log.levels.INFO, { title = self.profile.title })
    return
  end
  local tags = self.filter.tags or {}
  local same = #tags == 1 and self:tag_key(tags[1]) == self:tag_key(tag)
  self.filter.tags = not same and { tag } or nil
  self:render()
end

---@return { tag: string, count: integer }[]
function Console:seen_tags()
  local by_key, list = {}, {}
  for _, entry in ipairs(self.entries) do
    if self:visible(entry, {}) then
      local key = self:tag_key(entry.tag)
      local seen = by_key[key]
      if not seen then
        seen = { tag = entry.tag or "", count = 0 }
        by_key[key] = seen
        list[#list + 1] = seen
      end
      seen.count = seen.count + (entry.count or 1)
    end
  end
  table.sort(list, function(a, b) return a.count > b.count end)
  return list
end

function Console:pick_tags()
  local seen = self:seen_tags()
  if #seen == 0 then
    vim.notify("Nothing logged yet", vim.log.levels.INFO, { title = self.profile.title })
    return
  end
  local chosen = self:tag_set() or {}
  local marked = {}
  for i, item in ipairs(seen) do
    marked[i] = chosen[self:tag_key(item.tag)] == true
  end

  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  local function draw()
    local lines = {}
    for i, item in ipairs(seen) do
      local name = item.tag == "" and "(untagged)" or item.tag
      lines[i] = ("%s %s  ×%d"):format(marked[i] and "[x]" or "[ ]", name, item.count)
    end
    vim.bo[buf].modifiable = true
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modifiable = false
  end
  draw()

  local footer = " <Tab> mark  <CR> apply  q cancel "
  local width = vim.fn.strdisplaywidth(footer) + 2
  for _, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
    width = math.max(width, vim.fn.strdisplaywidth(line) + 2)
  end
  local height = math.min(#seen, math.floor(vim.o.lines * 0.6))
  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor",
    row = math.floor((vim.o.lines - height) / 2),
    col = math.floor((vim.o.columns - width) / 2),
    width = width,
    height = height,
    style = "minimal",
    border = "rounded",
    title = " Show tags ",
    footer = footer,
    footer_pos = "center",
  })
  vim.wo[win].cursorline = true

  local function close()
    if vim.api.nvim_win_is_valid(win) then vim.api.nvim_win_close(win, true) end
  end
  local function map(lhs, fn) vim.keymap.set("n", lhs, fn, { buffer = buf, nowait = true }) end
  map("<Tab>", function()
    local row = vim.api.nvim_win_get_cursor(win)[1]
    marked[row] = not marked[row]
    draw()
    vim.api.nvim_win_set_cursor(win, { math.min(row + 1, #seen), 0 })
  end)
  map("<CR>", function()
    local tags = {}
    for i, item in ipairs(seen) do
      if marked[i] then tags[#tags + 1] = item.tag end
    end
    close()
    self.filter.tags = #tags > 0 and tags or nil
    self:render()
  end)
  map("q", close)
  map("<Esc>", close)
end

function Console:clear()
  self.entries, self.expanded = {}, {}
  self:render()
end

function Console:edit_filter()
  local win = vim.api.nvim_get_current_win()
  local input = vim.api.nvim_create_buf(false, true)
  vim.bo[input].bufhidden = "wipe"
  vim.b[input].minipairs_disable = true
  vim.api.nvim_buf_set_lines(input, 0, -1, false, { self.filter.text })
  local float = vim.api.nvim_open_win(input, true, {
    relative = "win",
    win = win,
    row = 0,
    col = 0,
    width = vim.api.nvim_win_get_width(win),
    height = 1,
    style = "minimal",
    border = "none",
  })
  vim.wo[float].winhighlight = "Normal:StatusLine"
  vim.wo[float].number = true
  vim.wo[float].statuscolumn = " / "

  local group = vim.api.nvim_create_augroup("core_log_filter", { clear = true })
  vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, {
    group = group,
    buffer = input,
    callback = function()
      self.filter.text = vim.api.nvim_buf_get_lines(input, 0, 1, false)[1] or ""
      self:render()
    end,
  })
  vim.api.nvim_create_autocmd({ "InsertLeave", "WinLeave" }, {
    group = group,
    buffer = input,
    once = true,
    callback = function()
      vim.schedule(function()
        if vim.api.nvim_win_is_valid(float) then vim.api.nvim_win_close(float, true) end
        if vim.api.nvim_win_is_valid(win) then vim.api.nvim_set_current_win(win) end
      end)
    end,
  })
  vim.keymap.set("i", "<CR>", "<Esc>", { buffer = input, desc = "Done" })
  vim.cmd "startinsert!"
end

local HELP = {
  "<CR> / double-click   go to the code",
  "o                     show or hide the stack",
  "f                     filter: words must all appear, -word excludes",
  "t                     only this entry's tag; again to show every tag",
  "T                     choose several tags: <Tab> marks, <CR> applies",
  "-c                    match case in the filter and the tags",
  "-e  -w  -i            show or hide errors, warnings, info",
  "-s                    only entries that name a file in the project",
  "yy / Y / V…y          copy whole entries, with location and stack",
  "c                     clear",
  "s                     switch to another source, or start one",
  "G                     follow new entries again",
  "h / q                 hide the console / stop this source",
}

function Console:bind()
  local function map(lhs, fn, desc) vim.keymap.set("n", lhs, fn, { buffer = self.bufnr, nowait = true, desc = desc }) end
  map("<CR>", function() self:jump() end, "Go to the code")
  map("<2-LeftMouse>", function() self:jump() end, "Go to the code")
  map("o", function() self:toggle_body() end, "Show or hide the stack")
  map("f", function() self:edit_filter() end, "Filter the log")
  map("c", function() self:clear() end, "Clear the log")
  map("s", function() require("core.log").pick() end, "Switch the log source")
  map("t", function() self:only_tag() end, "Only this entry's tag")
  map("T", function() self:pick_tags() end, "Choose the tags to show")
  map("-c", function() self:toggle_case() end, "Match case")
  map("-e", function() self:toggle_level "error" end, "Show or hide errors")
  map("-w", function() self:toggle_level "warn" end, "Show or hide warnings")
  map("-i", function() self:toggle_level "info" end, "Show or hide info")
  map("-s", function() self:toggle_located() end, "Only entries that name a file in the project")
  map(
    "?",
    function() vim.notify(table.concat(HELP, "\n"), vim.log.levels.INFO, { title = self.profile.title }) end,
    "Keys"
  )
end

---@param started integer
---@param err? string
function Console:after_exit(started, err)
  local lived = vim.uv.now() - started
  if not self.profile.restart or err or lived < RESTART_MS then return end
  self.exited = self.exited .. ", restarting"
  vim.defer_fn(function()
    if not self.closed and not self.source then self:start() end
  end, RESTART_MS)
end

function Console:start()
  local on_lines = function(lines, backlog) self:ingest(lines, backlog) end
  local profile = self.profile
  self.exited = nil
  if profile.file then
    self.source = tail.file(profile.file, { backlog = profile.backlog, on_lines = on_lines })
  elseif profile.cmd then
    local argv = type(profile.cmd) == "function" and profile.cmd() or profile.cmd --[[@as string[] ]]
    local started = vim.uv.now()
    self.source = tail.cmd(argv, {
      cwd = profile.cwd,
      on_lines = on_lines,
      on_exit = function(code, err)
        if self.closed then return end
        self.source = nil
        self.exited = err or ("exited %d"):format(code)
        self:after_exit(started, err)
        self:render()
      end,
    })
  end
end

function Console:close()
  if self.closed then return end
  self.closed = true
  if self.source then self.source.stop() end
  self.source = nil
  pcall(vim.api.nvim_del_augroup_by_id, self.augroup)
  by_buf[self.bufnr] = nil
  self.on_close()
  if vim.api.nvim_buf_is_valid(self.bufnr) then pcall(vim.api.nvim_buf_delete, self.bufnr, { force = true }) end
end

---@param buf integer
---@param row integer
local function decorate(buf, row)
  local console = by_buf[buf]
  local entry_row = console and console.rows[row + 1]
  if not entry_row then return end
  local entry = entry_row.entry
  local function mark(col, opts)
    opts.ephemeral = true
    pcall(vim.api.nvim_buf_set_extmark, buf, NS, row, col, opts)
  end

  if entry_row.index then
    mark(0, { end_row = row + 1, end_col = 0, hl_group = entry_row.location and "CoreLogLocation" or "CoreLogFrame" })
    return
  end

  mark(0, { end_col = #NO_TIME, hl_group = "CoreLogTime" })
  mark(#NO_TIME + 1, { end_col = #NO_TIME + 2, hl_group = LEVEL_GROUP[entry.level] })
  if entry_row.tag then mark(entry_row.tag.from, { end_col = entry_row.tag.to, hl_group = "CoreLogTag" }) end
  if entry.level ~= "info" then
    local from = entry_row.tag and entry_row.tag.to + 1 or #NO_TIME + 3
    mark(from, { end_row = row + 1, end_col = 0, hl_group = LEVEL_GROUP[entry.level] })
  end

  local virt = {}
  if entry.count then virt[#virt + 1] = { ("  ×%d"):format(entry.count), "CoreLogCount" } end
  if entry.location then
    virt[#virt + 1] =
      { ("  %s:%d"):format(vim.fs.basename(entry.location.file), entry.location.lnum), "CoreLogLocation" }
  end
  if entry.body and #entry.body > 0 and not console.expanded[entry] then
    virt[#virt + 1] = { "  …", "CoreLogFrame" }
  end
  if #virt > 0 then mark(0, { virt_text = virt, virt_text_pos = "eol" }) end
end

vim.api.nvim_set_decoration_provider(NS, {
  on_win = function(_, _, buf) return by_buf[buf] ~= nil end,
  on_line = function(_, _, buf, row) decorate(buf, row) end,
})

---@param profile core.log.Profile
---@param opts { filter?: core.log.Filter, on_close: fun() }
---@return core.log.Console
function M.new(profile, opts)
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.bo[bufnr].bufhidden = "hide"
  vim.bo[bufnr].modifiable = false
  vim.bo[bufnr].filetype = "core_log"
  vim.b[bufnr].core_log = true

  local self = setmetatable({
    profile = profile,
    bufnr = bufnr,
    filter = vim.tbl_deep_extend("force", M.default_filter(profile), opts.filter or {}),
    entries = {},
    expanded = {},
    rows = {},
    shown = 0,
    parser = (profile.parser or function() return line_parser(profile) end)(),
    augroup = vim.api.nvim_create_augroup("core_log_" .. bufnr, { clear = true }),
    render_queued = false,
    on_close = opts.on_close,
  }, Console)
  by_buf[bufnr] = self

  if profile.clear_on then
    vim.api.nvim_create_autocmd("User", {
      group = self.augroup,
      pattern = profile.clear_on,
      callback = function() self:clear() end,
    })
  end
  vim.api.nvim_create_autocmd("TextYankPost", {
    group = self.augroup,
    buffer = bufnr,
    callback = function() self:rewrite_yank() end,
  })
  vim.api.nvim_create_autocmd("BufWipeout", {
    group = self.augroup,
    buffer = bufnr,
    once = true,
    callback = function()
      vim.schedule(function() self:close() end)
    end,
  })

  self:bind()
  self:start()
  return self
end

return M
