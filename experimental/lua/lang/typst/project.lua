local M = {}

---@class typst.Main
---@field path string
---@field source "stored"|"main.typ"

---@param file string
---@return string
function M.root(file)
  return vim.fs.root(file, ".git") or vim.fs.root(file, "main.typ") or vim.fs.dirname(file)
end

---@param root string
---@return string
local function store_path(root)
  local dir = vim.fs.joinpath(vim.fn.stdpath "state" --[[@as string]], "typst")
  vim.fs.mkdir(dir, { parents = true })
  return vim.fs.joinpath(dir, vim.fs.slug(root) .. ".json")
end

---@param root string
---@return string|nil
function M.stored(root)
  local fd = io.open(store_path(root))
  if not fd then return nil end
  local ok, data = pcall(vim.json.decode, fd:read "*a")
  fd:close()
  if ok and type(data) == "table" and type(data.main) == "string" then return data.main end
end

---@param root string
---@param main string|nil
function M.store(root, main)
  local path = store_path(root)
  if not main then return os.remove(path) end
  local fd = assert(io.open(path, "w"))
  fd:write(vim.json.encode { main = main })
  fd:close()
end

---@param file string
---@return typst.Main|nil
function M.main(file)
  local root = M.root(file)
  local stored = M.stored(root)
  if stored and vim.uv.fs_stat(stored) then return { path = stored, source = "stored" } end
  local found = vim.fs.find("main.typ", { upward = true, path = vim.fs.dirname(file), stop = vim.fs.dirname(root) })[1]
  if found then return { path = found, source = "main.typ" } end
end

---@param file string
---@return string
function M.document(file)
  local main = M.main(file)
  return main and main.path or file
end

---@param main string
---@return string
function M.pdf(main) return (main:gsub("%.typ$", "")) .. ".pdf" end

---@param root string
---@return string
function M.cache(root)
  return vim.fs.joinpath(vim.fn.stdpath "cache" --[[@as string]], "typst", vim.fs.slug(root))
end

local warned = {}

---@param file string
function M.warn_without_main(file)
  local root = M.root(file)
  if warned[root] or M.main(file) then return end
  warned[root] = true
  vim.notify(
    ("No main.typ in %s. Open the main file and run <Leader>r → Set this file as the project's main file."):format(
      vim.fn.fnamemodify(root, ":~")
    ),
    vim.log.levels.WARN,
    { title = "Typst" }
  )
end

return M
