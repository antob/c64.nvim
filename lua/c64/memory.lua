-- C64 memory map and hardware register browser (data from kickass_ls c64memory.json)

local M = {}

local function load_json()
  local configured = require("c64").config.c64memory_path
  local json_path = vim.fn.expand(configured or "~/.config/kickass_ls/c64memory.json")

  if vim.fn.filereadable(json_path) ~= 1 then
    vim.notify("c64memory.json not found at: " .. json_path, vim.log.levels.WARN)
    return nil
  end

  local lines = vim.fn.readfile(json_path)
  local ok, data = pcall(vim.json.decode, table.concat(lines, "\n"))
  if not ok then
    vim.notify("Failed to parse c64memory.json: " .. tostring(data), vim.log.levels.ERROR)
    return nil
  end

  return data
end

-- Sorted list of regions, optionally restricted to a region type (e.g. "register")
local function load_entries(region_type)
  local data = load_json()
  if not data or not data.memoryMap or not data.memoryMap.regions then
    vim.notify("Failed to load C64 memory data", vim.log.levels.ERROR)
    return nil
  end

  local entries = {}
  for address_hex, region in pairs(data.memoryMap.regions) do
    local addr = tonumber(address_hex)
    if addr and (not region_type or region.type == region_type) then
      table.insert(entries, {
        addr = addr,
        address = string.format("$%04X", addr),
        name = region.name or "",
        category = region.category or "",
        description = region.description or "",
        access = region.access or "",
        tips = region.tips or {},
        examples = region.examples or {},
        bitFields = region.bitFields or {},
      })
    end
  end

  table.sort(entries, function(a, b)
    return a.addr < b.addr
  end)
  return entries
end

local function detail_lines(e)
  local lines = {
    e.name,
    string.rep("=", 80),
    "",
    "Address:     " .. e.address,
    "Category:    " .. e.category,
    "Access:      " .. e.access,
    "",
    "Description:",
    "  " .. e.description,
  }

  if next(e.bitFields) then
    vim.list_extend(lines, { "", "Bit Fields:" })
    local bits = vim.tbl_keys(e.bitFields)
    table.sort(bits)
    for _, bit in ipairs(bits) do
      table.insert(lines, "  " .. bit .. ": " .. e.bitFields[bit])
    end
  end

  if #e.examples > 0 then
    vim.list_extend(lines, { "", "Examples:" })
    for _, example in ipairs(e.examples) do
      table.insert(lines, "  " .. example)
    end
  end

  if #e.tips > 0 then
    vim.list_extend(lines, { "", "Tips:" })
    for _, tip in ipairs(e.tips) do
      table.insert(lines, "  • " .. tip)
    end
  end

  return lines
end

local function pick(region_type, prompt)
  local entries = load_entries(region_type)
  if not entries then
    return
  end
  if #entries == 0 then
    vim.notify("No entries found", vim.log.levels.WARN)
    return
  end

  vim.ui.select(entries, {
    prompt = prompt,
    format_item = function(e)
      return string.format("%-6s %-12s [%s] %s", e.address, e.category, e.access, e.name)
    end,
  }, function(choice)
    if choice then
      require("c64.ui").float(detail_lines(choice), { title = choice.address })
    end
  end)
end

function M.memory_map()
  pick(nil, "C64 Memory Map:")
end

function M.registers()
  pick("register", "C64 Hardware Registers:")
end

return M
