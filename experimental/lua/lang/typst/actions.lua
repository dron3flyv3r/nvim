local lsp = require "lang.typst.lsp"
local preview = require "lang.typst.preview"
local project = require "lang.typst.project"

local ERRORFORMAT = [[%Eerror: %m,%Wwarning: %m,%Z%\s%#┌─ %f:%l:%c,%-G%.%#]]

---@param ctx core.Context
---@param path string
---@return string
local function relative(ctx, path)
  local root = project.root(ctx.file)
  return vim.fs.relpath(root, path) or vim.fn.fnamemodify(path, ":~")
end

---@return boolean|string
local function have_tinymist()
  if vim.fn.executable "tinymist" == 1 then return true end
  return "tinymist is not on PATH; :MasonInstall tinymist and restart"
end

---@param ctx core.Context
---@param on_success? fun(pdf: string)
local function compile(ctx, on_success)
  require("core.autosave").flush()
  local main = project.document(ctx.file)
  local root = project.root(ctx.file)
  local pdf = project.pdf(main)
  require("core.task").run {
    name = "typst compile " .. relative(ctx, main),
    cmd = { "tinymist", "compile", "--root", root, main, pdf },
    cwd = root,
    errorformat = ERRORFORMAT,
    on_exit = function(task)
      if on_success and task.status == "success" then on_success(pdf) end
    end,
  }
end

---@param pdf string
local function open_pdf(pdf)
  -- A pty job gets SIGHUP when Neovim exits, which would take the viewer with it.
  local handle, err = vim.uv.spawn("xdg-open", { args = { pdf }, detached = true })
  if not handle then
    return vim.notify("Could not open the PDF: " .. tostring(err), vim.log.levels.ERROR, { title = "Typst" })
  end
  handle:unref()
end

---@param ctx core.Context
---@return core.Action[]
local function main_actions(ctx)
  local root = project.root(ctx.file)
  local main = project.main(ctx.file)
  return {
    {
      id = "set_main",
      label = "Set this file as the project's main file",
      category = "Maintenance",
      repeatable = false,
      available = function()
        local current = project.main(ctx.file)
        if current and current.path == ctx.file then return "This file is already the main file" end
        return true
      end,
      run = function()
        project.store(root, ctx.file)
        lsp.pin(ctx.bufnr)
        if preview.is_open() then preview.open(ctx.bufnr) end
        vim.notify("Main file: " .. relative(ctx, ctx.file), vim.log.levels.INFO, { title = "Typst" })
      end,
    },
    {
      id = "forget_main",
      label = "Forget the stored main file",
      detail = main and main.source == "stored" and relative(ctx, main.path) or nil,
      category = "Maintenance",
      repeatable = false,
      available = function()
        if project.stored(root) then return true end
        return "No main file is stored for this project"
      end,
      run = function()
        project.store(root, nil)
        lsp.pin(ctx.bufnr)
      end,
    },
  }
end

---@type core.ActionProvider
return {
  id = "typst",
  name = "Typst",
  priority = 60,

  detect = function(ctx)
    if ctx.filetype ~= "typst" or ctx.file == "" then return false end
    local main = project.main(ctx.file)
    if not main then return "no main file, compiling this file on its own" end
    return ("main: %s (%s)"):format(relative(ctx, main.path), main.source)
  end,

  actions = function(ctx)
    local actions = {
      {
        id = "compile",
        label = "Compile the document to PDF",
        category = "Build",
        available = have_tinymist,
        run = function() compile(ctx) end,
      },
      {
        id = "open_pdf",
        label = "Compile and open the PDF",
        category = "Open",
        available = function()
          if vim.fn.executable "xdg-open" == 0 then return "xdg-open is not on PATH" end
          return have_tinymist()
        end,
        run = function() compile(ctx, open_pdf) end,
      },
      {
        id = "preview",
        label = preview.is_open() and "Hide the live preview" or "Show the live preview",
        category = "Inspect",
        available = function()
          if lsp.client(ctx.bufnr) then return true end
          return "tinymist is not attached to this buffer"
        end,
        run = function() preview.toggle(ctx.bufnr) end,
      },
    }
    return vim.list_extend(actions, main_actions(ctx))
  end,

  status = function(ctx)
    local main = project.main(ctx.file)
    return {
      "root: " .. project.root(ctx.file),
      "main: " .. (main and ("%s (%s)"):format(main.path, main.source) or "none"),
      "tinymist: " .. (vim.fn.exepath "tinymist" ~= "" and vim.fn.exepath "tinymist" or "not found"),
    }
  end,
}
