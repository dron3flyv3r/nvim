local M = {}

function M.check()
  vim.health.start "Typst"
  local tinymist = vim.fn.exepath "tinymist"
  if tinymist ~= "" then
    vim.health.ok("tinymist: " .. tinymist)
  else
    vim.health.error("tinymist is not on PATH", { "Run :MasonInstall tinymist and restart." })
  end

  if vim.fn.executable "xdg-open" == 1 then
    vim.health.ok "xdg-open opens the compiled PDF"
  else
    vim.health.warn "xdg-open is not on PATH: Open → Compile and open the PDF is unavailable"
  end

  local ok, image = pcall(function() return Snacks.image end)
  if not ok or not image then return vim.health.warn "snacks.image is not available: the live preview cannot draw" end
  if image.supports_terminal() then
    vim.health.ok "the terminal can draw the live preview"
  else
    vim.health.warn "this terminal has no kitty graphics protocol: the live preview shows a note instead of the page"
  end
end

return M
