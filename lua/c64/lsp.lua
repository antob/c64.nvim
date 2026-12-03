-- LSP configuration for kickass_ls
-- Uses native Neovim LSP (vim.lsp.start)

local M = {}

local warned_missing = {}

-- On_attach function for kickass_ls specific setup
local function on_attach(client, bufnr)
  -- Set omnifunc for completion (works with nvim-cmp or manual completion)
  vim.bo[bufnr].omnifunc = 'v:lua.vim.lsp.omnifunc'
  require("c64.diagnostics").attach(client)
end

-- Find root directory for the LSP
local function find_root_dir(bufnr)
  local root_patterns = { '.git', '.kickass', 'kickass.cfg' }
  local root = vim.fs.root(bufnr, root_patterns)
  return root or vim.fn.getcwd()
end

local function start(config, bufnr)
  local binary = config.kickass_ls_binary
  if vim.fn.executable(binary) ~= 1 then
    if not warned_missing[binary] then
      warned_missing[binary] = true
      vim.notify(string.format("kickass_ls binary '%s' not found in PATH", binary), vim.log.levels.WARN)
    end
    return
  end

  local client_id = vim.lsp.start({
    name = 'kickass_ls',
    cmd = vim.list_extend({ binary }, config.kickass_ls_args or {}),
    root_dir = find_root_dir(bufnr),
    settings = config.lsp.settings,
    on_attach = on_attach,
    flags = {
      debounce_text_changes = 150,
    },
  }, { bufnr = bufnr })

  if not client_id then
    vim.notify("Failed to start kickass_ls", vim.log.levels.ERROR)
  end
end

function M.setup(config)
  vim.api.nvim_create_autocmd('FileType', {
    group = vim.api.nvim_create_augroup("c64_lsp", { clear = true }),
    pattern = 'kickass',
    callback = function(args)
      start(config, args.buf)
    end,
  })

  -- setup() may run after the first kickass buffer already exists (lazy loading on FileType)
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].filetype == "kickass" then
      start(config, buf)
    end
  end
end

return M
