-- Diagnostics configuration for kickass_ls, scoped to the kickass_ls namespaces

local M = {}

M.signs = {
  [vim.diagnostic.severity.ERROR] = "󰅚", -- nf-mdi-alert-circle
  [vim.diagnostic.severity.WARN] = "󰀪", -- nf-mdi-alert
  [vim.diagnostic.severity.HINT] = "󰌶", -- nf-mdi-lightbulb
  [vim.diagnostic.severity.INFO] = "󰋽", -- nf-mdi-information
}

-- Applied only when the `diagnostics` config option is enabled
M.defaults = {
  virtual_lines = false,
  signs = { text = M.signs },
  virtual_text = {
    prefix = "●",
    spacing = 2,
  },
  float = {
    focusable = false,
    style = "minimal",
    border = "rounded",
    source = true,
    header = "",
    prefix = "",
  },
  update_in_insert = false,
  severity_sort = true,
}

-- Resolved opt-in options, nil when the plugin leaves diagnostics to the user
local opts = nil
-- Display mode overrides set by the diagnostic_toggle keymaps
local overrides = {}

function M.setup(config)
  local d = config.diagnostics
  if d == true then
    opts = vim.deepcopy(M.defaults)
  elseif type(d) == "table" then
    opts = vim.tbl_deep_extend("force", vim.deepcopy(M.defaults), d)
  else
    opts = nil
  end
end

-- Returns the opt-in value for key, else the user's global value, else fallback
function M.get(key, fallback)
  if opts and opts[key] then
    return opts[key]
  end
  local global = vim.diagnostic.config()[key]
  if global then
    return global
  end
  return fallback
end

local function namespaces(client)
  local provider = client.server_capabilities and client.server_capabilities.diagnosticProvider
  local pull_id = type(provider) == "table" and provider.identifier or nil
  return {
    vim.lsp.diagnostic.get_namespace(client.id),
    vim.lsp.diagnostic.get_namespace(client.id, true, pull_id),
  }
end

local function apply(client)
  local o = vim.tbl_extend("force", opts or {}, overrides)
  if next(o) == nil then
    return
  end
  for _, ns in ipairs(namespaces(client)) do
    vim.diagnostic.config(o, ns)
  end
end

-- Called from the kickass_ls on_attach
function M.attach(client)
  apply(client)
end

-- Sets display mode overrides on all running kickass_ls clients and future ones
function M.set_overrides(o)
  overrides = o
  for _, client in ipairs(vim.lsp.get_clients({ name = "kickass_ls" })) do
    apply(client)
  end
end

return M
