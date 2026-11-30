local function augroup(name) return vim.api.nvim_create_augroup("core_" .. name, { clear = true }) end

vim.api.nvim_create_autocmd("TextYankPost", {
  group = augroup "yank_highlight",
  callback = function() vim.hl.hl_op { higroup = "IncSearch", timeout = 150 } end,
})

vim.api.nvim_create_autocmd("BufWritePre", {
  group = augroup "mkdir",
  callback = function(args)
    if args.match:match "^%w%w+://" then return end
    vim.fs.mkdir(vim.fs.dirname(vim.uv.fs_realpath(args.match) or args.match), { parents = true })
  end,
})

vim.api.nvim_create_autocmd("BufWritePre", {
  group = augroup "format_on_save",
  callback = function(args) require("core.format").on_write(args.buf) end,
})

vim.api.nvim_create_autocmd("FileType", {
  group = augroup "quickclose",
  pattern = { "help", "qf", "man", "checkhealth", "lspinfo" },
  callback = function(args)
    vim.bo[args.buf].buflisted = false
    vim.keymap.set("n", "q", "<Cmd>close<CR>", { buffer = args.buf, silent = true })
  end,
})

vim.api.nvim_create_autocmd("BufReadPost", {
  group = augroup "last_position",
  callback = function(args)
    local mark = vim.api.nvim_buf_get_mark(args.buf, '"')
    if mark[1] > 0 and mark[1] <= vim.api.nvim_buf_line_count(args.buf) then
      pcall(vim.api.nvim_win_set_cursor, 0, mark)
    end
  end,
})

vim.api.nvim_create_autocmd("VimResized", {
  group = augroup "equalize",
  callback = function() vim.cmd.wincmd "=" end,
})

local diagnostics_group = augroup "diagnostics"
vim.api.nvim_create_autocmd("CursorMovedI", {
  group = diagnostics_group,
  callback = function(args) require("core.diagnostics").on_insert_move(args.buf) end,
})
vim.api.nvim_create_autocmd("LspNotify", {
  group = diagnostics_group,
  callback = function(args)
    if args.data.method ~= "textDocument/didChange" then return end
    require("core.diagnostics").on_lsp_change(args.data.client_id, args.buf)
  end,
})
vim.api.nvim_create_autocmd("BufEnter", {
  group = diagnostics_group,
  callback = function(args) require("core.diagnostics").on_enter(args.buf) end,
})

local autosave_group = augroup "autosave"
vim.api.nvim_create_autocmd("QuitPre", {
  group = autosave_group,
  callback = function() require("core.autosave").on_quit() end,
})
-- An agent in a terminal writes the files you have open, and a buffer still
-- modified when it does gets the reload prompt instead of a silent 'autoread'.
vim.api.nvim_create_autocmd({ "BufLeave", "FocusLost", "TermEnter" }, {
  group = autosave_group,
  callback = function() vim.schedule(require("core.autosave").flush) end,
})
vim.api.nvim_create_autocmd("BufWipeout", {
  group = autosave_group,
  callback = function(args) require("core.autosave").forget(args.buf) end,
})

vim.api.nvim_create_autocmd("LspAttach", {
  group = augroup "inlay_hints",
  callback = function(args)
    local client = vim.lsp.get_client_by_id(args.data.client_id)
    if client and client:supports_method "textDocument/inlayHint" then
      vim.lsp.inlay_hint.enable(true, { bufnr = args.buf })
    end
  end,
})

vim.api.nvim_create_autocmd("FileType", {
  group = augroup "spell",
  callback = function(args) require("core.spell").attach(args.buf) end,
})

vim.api.nvim_create_autocmd("BufEnter", {
  group = augroup "workspace",
  callback = function(args) require("core.workspace").follow(args.buf) end,
})

local project_actions_group = augroup "project_actions"
vim.api.nvim_create_autocmd({ "BufReadPost", "BufNewFile" }, {
  group = project_actions_group,
  pattern = "*/.nvim/actions.json",
  callback = function(args) require("core.project_actions").attach(args.buf) end,
})
vim.api.nvim_create_autocmd("BufWritePost", {
  group = project_actions_group,
  pattern = "*/.nvim/actions.json",
  callback = function(args) require("core.project_actions").on_write(args.buf) end,
})

local codelens_group = augroup "codelens"

---@param bufnr integer
---@param row integer
---@return boolean
local function row_on_screen(bufnr, row)
  for _, win in ipairs(vim.fn.win_findbuf(bufnr)) do
    local info = vim.fn.getwininfo(win)[1]
    if row >= info.topline - 1 and row <= info.botline - 1 then return true end
  end
  return false
end

-- Only lenses on screen count: the rest are resolved when scrolled to, and a
-- toggle wipes every lens in the buffer, which flickered on each progress end.
---@param client_id integer
---@param bufnr integer
---@return table<lsp.CodeLens, true>
local function unresolved_lenses(client_id, bufnr)
  local lenses = {}
  for _, entry in ipairs(vim.lsp.codelens.get { bufnr = bufnr, client_id = client_id }) do
    if not entry.lens.command and row_on_screen(bufnr, entry.lens.range.start.line) then lenses[entry.lens] = true end
  end
  return lenses
end

local LENS_RETRY_DELAY = 1500

-- An edit replaces every lens with a fresh unresolved one, so "unresolved now"
-- was true on nearly every check while typing and Sonar's per-edit progress end
-- wiped roslyn's lenses each time; only the same lens still unresolved is stuck.
---@param client_id integer
local function retry_stuck_lenses(client_id)
  local client = vim.lsp.get_client_by_id(client_id)
  if not client then return end
  local before = {}
  for bufnr in pairs(client.attached_buffers) do
    if vim.api.nvim_buf_is_loaded(bufnr) then before[bufnr] = unresolved_lenses(client_id, bufnr) end
  end
  vim.defer_fn(function()
    if not require("core.codelens").is_enabled() then return end
    for bufnr, lenses in pairs(before) do
      if vim.api.nvim_buf_is_loaded(bufnr) then
        for lens in pairs(unresolved_lenses(client_id, bufnr)) do
          if lenses[lens] then
            vim.lsp.codelens.enable(false, { bufnr = bufnr })
            vim.lsp.codelens.enable(true, { bufnr = bufnr })
            break
          end
        end
      end
    end
  end, LENS_RETRY_DELAY)
end

-- A `codeLens/resolve` answered -32801 ContentModified while the server is still
-- loading is logged and dropped, and the row is already marked current, so nothing
-- re-requests it: the lens stays blank until an edit bumps the document version.
-- Toggling is the supported way to force a fresh request; the delay lets a resolve
-- still in flight land first, so only a lens that is genuinely stuck is retried.
vim.api.nvim_create_autocmd("LspProgress", {
  group = codelens_group,
  pattern = "end",
  callback = function(args) retry_stuck_lenses(args.data.client_id) end,
})

local statusline_group = augroup "statusline"

vim.api.nvim_create_autocmd("LspProgress", {
  group = statusline_group,
  callback = function(args)
    require("core.statusline").on_lsp_progress(args)
    vim.cmd.redrawstatus()
  end,
})

vim.api.nvim_create_autocmd({ "DiagnosticChanged", "LspAttach" }, {
  group = statusline_group,
  callback = function() vim.cmd.redrawstatus() end,
})

vim.api.nvim_create_autocmd("LspDetach", {
  group = statusline_group,
  callback = function(args)
    require("core.statusline").clear_lsp_progress(args.data.client_id)
    vim.cmd.redrawstatus()
  end,
})

vim.api.nvim_create_autocmd("ColorScheme", {
  group = statusline_group,
  callback = function() require("core.statusline").refresh_highlights() end,
})

vim.api.nvim_create_autocmd("ColorScheme", {
  group = augroup "log",
  callback = function() require("core.log.console").highlights() end,
})

local winbar_group = augroup "winbar"

vim.api.nvim_create_autocmd({ "BufWinEnter", "WinEnter", "WinNew" }, {
  group = winbar_group,
  callback = function() require("core.winbar").update(vim.api.nvim_get_current_win()) end,
})

vim.api.nvim_create_autocmd({ "FileType", "BufFilePost", "TermOpen" }, {
  group = winbar_group,
  callback = function(args) require("core.winbar").update_buffer(args.buf) end,
})

vim.api.nvim_create_autocmd("DiffUpdated", {
  group = winbar_group,
  callback = function() require("core.winbar").update_tab() end,
})

vim.api.nvim_create_autocmd({ "LspAttach", "LspDetach" }, {
  group = winbar_group,
  callback = function(args)
    vim.schedule(function()
      if vim.api.nvim_buf_is_valid(args.buf) then require("core.winbar").request(args.buf) end
    end)
  end,
})

vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI", "InsertLeave" }, {
  group = winbar_group,
  callback = function(args) require("core.winbar").changed(args.buf) end,
})

vim.api.nvim_create_autocmd("LspProgress", {
  group = winbar_group,
  pattern = "end",
  callback = function(args) require("core.winbar").retry_empty(args.data.client_id) end,
})

vim.api.nvim_create_autocmd("BufWipeout", {
  group = winbar_group,
  callback = function(args) require("core.winbar").forget(args.buf) end,
})

vim.api.nvim_create_autocmd("CmdlineLeave", {
  group = augroup "rename",
  callback = function() require("core.rename").leave() end,
})

local session_group = augroup "session"

vim.api.nvim_create_autocmd("StdinReadPre", {
  group = session_group,
  callback = function() require("core.session").mark_stdin() end,
})

vim.api.nvim_create_autocmd("VimEnter", {
  group = session_group,
  nested = true,
  callback = function() require("core.session").restore_on_start() end,
})

vim.api.nvim_create_autocmd("VimLeavePre", {
  group = session_group,
  callback = function() require("core.session").save { quiet = true } end,
})

local macros_group = augroup "macros"

-- reg_recording() still answers while RecordingLeave runs, so the redraw that
-- clears the indicator has to come after the event rather than inside it.
vim.api.nvim_create_autocmd({ "RecordingEnter", "RecordingLeave" }, {
  group = macros_group,
  callback = function(args)
    if args.event == "RecordingLeave" then require("core.macros").remember(vim.v.event.regname) end
    vim.schedule(function() vim.cmd.redrawstatus() end)
  end,
})

vim.api.nvim_create_autocmd("WinNew", {
  group = augroup "pane",
  callback = function() require("core.pane").on_new_window() end,
})

local terminal_group = augroup "terminal"
vim.api.nvim_create_autocmd("TermClose", {
  group = terminal_group,
  callback = function(args)
    if vim.b[args.buf].core_terminal then require("core.terminal").on_close(args.buf) end
  end,
})
vim.api.nvim_create_autocmd("TermRequest", {
  group = terminal_group,
  callback = function(args)
    if vim.b[args.buf].core_terminal then require("core.terminal").on_request(args.buf, args.data.sequence) end
  end,
})
vim.api.nvim_create_autocmd("BufEnter", {
  group = terminal_group,
  callback = function(args)
    if vim.b[args.buf].core_terminal then require("core.terminal").on_enter(args.buf) end
  end,
})
vim.api.nvim_create_autocmd("WinEnter", {
  group = terminal_group,
  callback = function()
    if vim.b.core_tui_panel and vim.bo.buftype == "terminal" then vim.cmd.startinsert() end
  end,
})
