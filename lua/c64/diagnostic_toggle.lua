-- Diagnostic display mode toggling, scoped to kickass_ls diagnostics

local M = {}

local diagnostics = require("c64.diagnostics")

-- nil until the user picks a mode, so the user's own settings apply by default
local current_mode = nil

local function set_mode(mode, virtual_text, virtual_lines)
  current_mode = mode
  diagnostics.set_overrides({
    virtual_text = virtual_text,
    virtual_lines = virtual_lines,
    signs = diagnostics.get("signs", true),
  })
end

-- Toggle to virtual text mode
function M.enable_virtual_text()
  set_mode("virtual_text", diagnostics.get("virtual_text", diagnostics.defaults.virtual_text), false)
  vim.notify("Diagnostics: Virtual text enabled", vim.log.levels.INFO)
end

-- Toggle to virtual lines mode
function M.enable_virtual_lines()
  set_mode("virtual_lines", false, diagnostics.get("virtual_lines", true))
  vim.notify("Diagnostics: Virtual lines enabled", vim.log.levels.INFO)
end

-- Toggle to signs only mode
function M.enable_signs_only()
  set_mode("signs_only", false, false)
  vim.notify("Diagnostics: Signs only (use <leader>d for details)", vim.log.levels.INFO)
end

-- Cycle through modes
function M.cycle_modes()
  local mode = M.get_current_mode()
  if mode == "virtual_text" then
    M.enable_virtual_lines()
  elseif mode == "virtual_lines" then
    M.enable_signs_only()
  else
    M.enable_virtual_text()
  end
end

-- Get current mode
function M.get_current_mode()
  return current_mode or "virtual_text"
end

return M
