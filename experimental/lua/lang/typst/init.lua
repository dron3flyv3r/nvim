local lsp = require "lang.typst.lsp"
local project = require "lang.typst.project"

vim.api.nvim_create_autocmd("BufEnter", {
  group = vim.api.nvim_create_augroup("lang_typst_main", { clear = true }),
  pattern = "*.typ",
  callback = function(event)
    if vim.bo[event.buf].filetype ~= "typst" or vim.bo[event.buf].buftype ~= "" then return end
    project.warn_without_main(vim.api.nvim_buf_get_name(event.buf))
    lsp.pin(event.buf)
  end,
})

---@type lang.Module
return {
  ft = { "typst" },

  -- Absent when tinymist is not installed: `vim.lsp.enable` on a missing `cmd`
  -- warns at every matching FileType from then on.
  lsp = lsp.config(),

  actions = require "lang.typst.actions",
}
