local actions = require "core.actions"
local map = vim.keymap.set
local M = {}

map("n", "<Leader>r", actions.pick, { desc = "Actions available here" })
map("n", "<Leader>R", actions.repeat_last, { desc = "Repeat the last action" })
map("n", "<Leader>fw", function() require("core.workspace").pick() end, { desc = "Workspace folders" })

local motions = {
  ["æ"] = { "[", "`[` prefix (Danish)", true },
  ["ø"] = { "]", "`]` prefix (Danish)", true },
  ["Æ"] = { "{", "Previous paragraph", false },
  ["Ø"] = { "}", "Next paragraph", false },
  ["å"] = { "$", "End of line", false },
  ["Å"] = { "^", "First non-blank character", false },
}
for lhs, spec in pairs(motions) do
  local rhs, desc, recursive = spec[1], spec[2], spec[3]
  map({ "n", "x", "o" }, lhs, rhs, { desc = desc, remap = recursive })
end

map("n", "<Leader>w", "<Cmd>write<CR>", { desc = "Write" })

-- <C-l> is taken for window navigation below, and it was the default way to
-- clear multicursors (|mcursor-clear|). Clearing the namespace is the
-- documented equivalent.
map("n", "<Esc>", function()
  vim.cmd.nohlsearch()
  vim.api.nvim_buf_clear_namespace(0, vim.api.nvim_create_namespace "nvim.multicursor", 0, -1)
end, { desc = "Clear search highlight and multicursors" })

map("n", "grn", function() require("core.rename").start() end, { desc = "Rename with a live preview" })

map("n", "<Leader>uv", function() require("core.diagnostics").toggle_all() end, { desc = "Inline diagnostics scope" })
map("n", "<Leader>ue", function() require("core.diagnostics").toggle_errors_only() end, { desc = "Errors only" })

map("i", "<M-]>", function() vim.lsp.inline_completion.select { count = 1 } end, { desc = "Next inline suggestion" })
map(
  "i",
  "<M-[>",
  function() vim.lsp.inline_completion.select { count = -1 } end,
  { desc = "Previous inline suggestion" }
)

map("n", "<Leader>q", function() require("core.macros").pick() end, { desc = "Macros" })

map("n", "<Leader>oo", function() require("core.remote").pick() end, { desc = "Servers" })
map("n", "<Leader>op", function() require("core.remote").pick_open() end, { desc = "Open a project on a server" })
map("n", "<Leader>of", function() require("core.remote.files").pick() end, { desc = "Open a remote file over scp" })
map("n", "<Leader>oa", function() require("core.remote.hosts").pick_add() end, { desc = "Add a server" })
map(
  "n",
  "<Leader>oi",
  function() require("core.remote.install").pick() end,
  { desc = "Install the config on a server" }
)
map("n", "<Leader>od", function() require("core.remote").pick_disconnect() end, { desc = "Disconnect from a server" })

map({ "n", "x" }, "<Leader>sf", function() require("core.replace").open "file" end, { desc = "Replace in file" })
map({ "n", "x" }, "<Leader>sp", function() require("core.replace").open "project" end, { desc = "Replace in project" })

local ESCAPE_WINDOW_NS = 200 * 1e6
local typed_keys, escape_armed_at, escape_armed_count = 0, nil, 0
vim.on_key(function(_, typed)
  if typed ~= "" then typed_keys = typed_keys + 1 end
end, vim.api.nvim_create_namespace "core_escape")

---@param key string
local function escape_or(key)
  return function()
    local now = vim.uv.hrtime()
    if escape_armed_at and typed_keys == escape_armed_count + 1 and now - escape_armed_at < ESCAPE_WINDOW_NS then
      escape_armed_at = nil
      -- Not <Esc>: the <Leader>r menu binds insert-mode <Esc> to cancel, and jj there should reach the list.
      return "<BS><C-\\><C-n>"
    end
    escape_armed_at, escape_armed_count = now, typed_keys
    return key
  end
end
for _, key in ipairs { "j", "k" } do
  map({ "i", "c", "t" }, key, escape_or(key), { expr = true, desc = "Type " .. key .. ", or leave the mode after j/k" })
end

map("t", "<Esc><Esc>", "<C-\\><C-n>", { desc = "Leave terminal mode" })
map("n", "<Leader>t", function() require("core.terminal").toggle() end, { desc = "Toggle terminal" })
map("n", "<Leader>T", function() require("core.terminal").new() end, { desc = "New terminal" })
map("n", "<Leader>l", function() require("core.log").toggle() end, { desc = "Toggle the log console" })
map("n", "<Leader>uT", function() require("core.tui_panel").toggle() end, { desc = "Toggle TUI panel" })

for key, direction in pairs { h = "h", j = "j", k = "k", l = "l" } do
  map("n", "<C-" .. key .. ">", "<C-w>" .. direction, { desc = "Window " .. direction })
  map("t", "<C-" .. key .. ">", "<C-\\><C-n><C-w>" .. direction, { desc = "Window " .. direction })
end

-- <Cmd> rather than <C-w>+ and friends: it works unchanged from terminal mode,
-- where <C-w> is input to the process, and it reaches a winfixheight pane.
for key, cmd in pairs {
  Up = "resize +2",
  Down = "resize -2",
  Left = "vertical resize -2",
  Right = "vertical resize +2",
} do
  map({ "n", "t" }, "<C-" .. key .. ">", "<Cmd>" .. cmd .. "<CR>", { desc = "Resize window " .. key:lower() })
end

local TERMINAL_KEYS = {
  "<Esc>",
  "<C-h>",
  "<C-j>",
  "<C-k>",
  "<C-l>",
  "<C-Up>",
  "<C-Down>",
  "<C-Left>",
  "<C-Right>",
  "j",
  "k",
  "[",
  "]",
}

---@param buf integer
---@param leave fun()
---@param forward_escape? boolean
function M.forward_terminal(buf, leave, forward_escape)
  for _, key in ipairs(TERMINAL_KEYS) do
    -- A lone Escape must reach the program without waiting for the global double tap.
    map("t", key, key, { buffer = buf, nowait = true, desc = "Send " .. key .. " to the terminal" })
  end
  if forward_escape then
    -- Send the native terminal escapes directly so an inner terminal can use them.
    for key, bytes in pairs { n = "\028\014", o = "\028\015" } do
      map("t", "<C-\\><C-" .. key .. ">", function()
        vim.api.nvim_chan_send(vim.b[buf].terminal_job_id, bytes)
      end, { buffer = buf, desc = "Send terminal escape to the program" })
    end
  end
  map("t", "<C-q>", leave, { buffer = buf, desc = "Return to the outer editor" })
end

map("x", "<", "<gv", { desc = "Outdent and keep selection" })
map("x", ">", ">gv", { desc = "Indent and keep selection" })

map("n", "<A-j>", "<Cmd>execute 'move .+' . v:count1<CR>==", { desc = "Move line down" })
map("n", "<A-k>", "<Cmd>execute 'move .-' . (v:count1 + 1)<CR>==", { desc = "Move line up" })
map("x", "<A-j>", ":<C-u>execute \"'<,'>move '>+\" . v:count1<CR>gv=gv", { desc = "Move selection down" })
map("x", "<A-k>", ":<C-u>execute \"'<,'>move '<-\" . (v:count1 + 1)<CR>gv=gv", { desc = "Move selection up" })

return M
