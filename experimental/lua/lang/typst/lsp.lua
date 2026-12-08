local project = require "lang.typst.project"

local M = {}

---@param bufnr integer
---@return vim.lsp.Client|nil
function M.client(bufnr) return vim.lsp.get_clients({ bufnr = bufnr, name = "tinymist" })[1] end

---@param bufnr integer
function M.pin(bufnr)
  local client = M.client(bufnr)
  local file = vim.api.nvim_buf_get_name(bufnr)
  if not client or file == "" then return end
  client:request(
    "workspace/executeCommand",
    { command = "tinymist.pinMain", arguments = { project.document(file) } },
    function() end,
    bufnr
  )
end

---@param _ lsp.InitializeParams
---@param config vim.lsp.ClientConfig
local function export_to_cache(_, config)
  -- PNG export needs a page template in the one output path the server has; the
  -- PDF is the CLI's, so this path only ever receives the preview's pages.
  config.settings.outputPath = vim.fs.joinpath(project.cache(config.root_dir --[[@as string]]), "raw", "$name-{p}")
end

---@return table<string, vim.lsp.Config>|nil
function M.config()
  if vim.fn.executable "tinymist" == 0 then return nil end
  return {
    tinymist = {
      cmd = { "tinymist" },
      root_dir = function(bufnr, on_dir)
        local file = vim.api.nvim_buf_get_name(bufnr)
        if file ~= "" then on_dir(project.root(file)) end
      end,
      before_init = export_to_cache,
      on_attach = function(_, bufnr) M.pin(bufnr) end,
      settings = { formatterMode = "typstyle" },
    },
  }
end

return M
