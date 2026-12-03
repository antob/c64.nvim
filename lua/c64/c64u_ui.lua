-- Interactive C64 Ultimate features (file browser, PRG upload, machine control)
-- Built on vim.ui.select / vim.ui.input, so any picker UI that overrides them is used automatically.

local c64u = require("c64.c64u")

local M = {}

local IMAGE_TYPES = { "d64 (35 tracks)", "d64 (40 tracks)", "d71", "d81", "g64", "dnp" }

local MACHINE_COMMANDS = {
  { name = "Reset", command = "reset", description = "Reset the machine" },
  { name = "Reboot", command = "reboot", description = "Reboot with cartridge reinit" },
  { name = "Pause", command = "pause", description = "Pause via DMA" },
  { name = "Resume", command = "resume", description = "Resume from pause" },
  { name = "Power Off", command = "poweroff", description = "Power off (U64 only)" },
}

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO)
end

local function get_config()
  local ok, c64 = pcall(require, "c64")
  if not ok or not c64.config or not c64.config.c64u then
    notify("c64.nvim not properly configured. Please ensure c64u section is set up.", vim.log.levels.ERROR)
    return nil
  end
  return c64.config
end

-- Run a c64u command, notify the outcome. Returns true on success.
local function run(args, cfg, ok_msg, fail_msg)
  local _, err = c64u.exec(args, cfg.c64u)
  if err then
    notify(fail_msg .. ": " .. err, vim.log.levels.ERROR)
    return false
  end
  if ok_msg then
    notify(ok_msg)
  end
  return true
end

-- Join a remote directory and a name without producing double slashes
local function join(dir, name)
  if dir:sub(-1) == "/" then
    return dir .. name
  end
  return dir .. "/" .. name
end

local function list_directory(cfg, path)
  local opts = vim.tbl_extend("force", cfg.c64u, { json = true })
  local output, err = c64u.exec({ "fs", "ls", path }, opts)
  if err then
    notify(string.format("Failed to list directory %s: %s", path, err), vim.log.levels.ERROR)
    return {}
  end

  local ok, data = pcall(vim.json.decode, output)
  if not ok or type(data) ~= "table" then
    notify("Failed to parse directory listing", vim.log.levels.ERROR)
    return {}
  end

  -- c64u returns an array with capitalized field names (Name, Type, IsDir, Size)
  local entries = {}
  for _, item in ipairs(data) do
    local name = item.Name or item.name
    if name then
      table.insert(entries, {
        name = name,
        is_dir = item.IsDir or item.Type == "dir" or item.type == "dir",
        size = item.Size or item.size or 0,
        path = join(path, name),
      })
    end
  end
  return entries
end

local function select_drive(callback)
  vim.ui.select({ "a", "b" }, { prompt = "Select IEC drive:" }, function(choice)
    callback(choice)
  end)
end

-- Disk image type as understood by `c64u drives mount --type`, or nil if not a disk image
local function disk_image_type(name)
  local ext = name:lower():match("%.([dg]%d%d)$")
  if ext == "g64" then
    return "d64"
  elseif ext == "g71" then
    return "d71"
  end
  return ext
end

local function create_disk_image(cfg, path, back)
  vim.ui.select(IMAGE_TYPES, { prompt = "Select disk image type:" }, function(choice)
    if not choice then
      return back()
    end
    local image_type = choice:match("^(%w+)")

    vim.ui.input({ prompt = "Disk image filename (without extension): ", default = "disk" }, function(filename)
      if not filename or filename == "" then
        return back()
      end
      local full_path = join(path, filename .. "." .. image_type)
      local default_label = filename:sub(1, 16):upper()

      vim.ui.input({ prompt = "Disk name/label (max 16 chars): ", default = default_label }, function(disk_name)
        if not disk_name or disk_name == "" then
          disk_name = default_label
        end

        local args = { "files", "create-" .. image_type, full_path, "--name", disk_name }
        local function create()
          run(
            args,
            cfg,
            string.format("Created %s disk image: %s", image_type:upper(), full_path),
            "Failed to create disk image"
          )
          back()
        end

        if choice:match("40 tracks") then
          vim.list_extend(args, { "--tracks", "40" })
          create()
        elseif image_type == "dnp" then
          vim.ui.input({ prompt = "Number of tracks (1-255): ", default = "35" }, function(tracks)
            if not tracks or tracks == "" then
              return back()
            end
            vim.list_extend(args, { "--tracks", tracks })
            create()
          end)
        else
          create()
        end
      end)
    end)
  end)
end

local function mount_disk_image(cfg, entry, image_type, back)
  select_drive(function(drive)
    if not drive then
      return back()
    end
    vim.ui.select({ "readonly", "readwrite", "unlinked" }, { prompt = "Mount mode:" }, function(mode)
      if not mode then
        return back()
      end
      run(
        { "drives", "mount", drive, entry.path, "--mode", mode, "--type", image_type },
        cfg,
        string.format("Mounted %s to drive %s", entry.name, drive),
        "Failed to mount disk"
      )
      back()
    end)
  end)
end

local function unmount_drive(cfg, back)
  select_drive(function(drive)
    if drive then
      run({ "drives", "unmount", drive }, cfg, "Disk unmounted from drive " .. drive, "Failed to unmount disk")
    end
    back()
  end)
end

local function create_directory(cfg, path, back)
  vim.ui.input({ prompt = "Directory name: ", default = "NEWDIR" }, function(dirname)
    if dirname and dirname ~= "" then
      local dir_path = join(path, dirname)
      run({ "fs", "mkdir", dir_path }, cfg, "Created directory: " .. dir_path, "Failed to create directory")
    end
    back()
  end)
end

-- Pick one of { label, fn } and run it
local function menu(prompt, options)
  vim.ui.select(options, {
    prompt = prompt,
    format_item = function(o)
      return o.label
    end,
  }, function(choice)
    if choice then
      choice.fn()
    end
  end)
end

local browse

local function file_menu(cfg, path, entry)
  local function back()
    browse(cfg, path)
  end

  local options = {}
  local image_type = disk_image_type(entry.name)
  if image_type then
    table.insert(options, {
      label = "Mount disk image",
      fn = function()
        mount_disk_image(cfg, entry, image_type, back)
      end,
    })
  end
  table.insert(options, {
    label = "File info",
    fn = function()
      notify(string.format("File: %s\nSize: %d bytes\nPath: %s", entry.name, entry.size, entry.path))
      back()
    end,
  })
  table.insert(options, { label = "Back", fn = back })

  menu(entry.name, options)
end

local function actions_menu(cfg, path)
  local function back()
    browse(cfg, path)
  end

  menu("C64U actions: " .. path, {
    {
      label = "Create directory",
      fn = function()
        create_directory(cfg, path, back)
      end,
    },
    {
      label = "Create disk image",
      fn = function()
        create_disk_image(cfg, path, back)
      end,
    },
    {
      label = "Unmount drive",
      fn = function()
        unmount_drive(cfg, back)
      end,
    },
    { label = "Back", fn = back },
  })
end

browse = function(cfg, path)
  -- Defer so the previous select/input has fully closed before the next one opens
  vim.schedule(function()
    local items = {}
    if path ~= "/" then
      table.insert(items, { kind = "dir", label = "..", path = path:match("(.*/)[^/]+/?$") or "/" })
    end
    for _, entry in ipairs(list_directory(cfg, path)) do
      table.insert(items, {
        kind = entry.is_dir and "dir" or "file",
        label = entry.is_dir and (entry.name .. "/") or entry.name,
        path = entry.path,
        entry = entry,
      })
    end
    table.insert(items, { kind = "actions", label = "[Actions]" })

    vim.ui.select(items, {
      prompt = "C64U File Browser: " .. path,
      format_item = function(item)
        return item.label
      end,
    }, function(choice)
      if not choice then
        return
      end
      if choice.kind == "dir" then
        browse(cfg, choice.path)
      elseif choice.kind == "file" then
        file_menu(cfg, path, choice.entry)
      else
        actions_menu(cfg, path)
      end
    end)
  end)
end

-- File browser for the C64 Ultimate filesystem
function M.drives()
  local cfg = get_config()
  if not cfg then
    return
  end

  if vim.fn.executable("c64u") ~= 1 then
    notify("c64u CLI not found in PATH. Please install c64u to use this feature.", vim.log.levels.ERROR)
    return
  end

  local host = cfg.c64u.host
  if not host or host == "" then
    notify(
      "C64 Ultimate host not configured. Set c64u.host in your c64.nvim setup, e.g.\n"
        .. '  c64u = { enabled = true, host = "c64u.local", port = 80 }',
      vim.log.levels.ERROR
    )
    return
  end

  browse(cfg, "/")
end

-- Pick a .prg file below the current directory and upload it
function M.upload_prg()
  local cfg = get_config()
  if not cfg then
    return
  end

  local cwd = vim.fn.getcwd()
  local ignored = { [".git"] = true, node_modules = true }
  local files = {}
  for name, type in
    vim.fs.dir(cwd, {
      depth = 10,
      skip = function(dir)
        return not ignored[vim.fs.basename(dir)]
      end,
    })
  do
    if type == "file" and name:lower():match("%.prg$") then
      table.insert(files, name)
    end
  end
  table.sort(files)

  if #files == 0 then
    notify("No .prg files found under " .. cwd, vim.log.levels.WARN)
    return
  end

  vim.ui.select(files, { prompt = "Select PRG to Upload:" }, function(file)
    if not file then
      return
    end
    local prg_file = vim.fs.joinpath(cwd, file)

    vim.ui.select({ "Upload and run", "Upload only" }, { prompt = "Action:" }, function(action)
      if not action then
        return
      end
      local runner = action == "Upload and run" and "run-prg-upload" or "load-prg-upload"
      run(
        { "runners", runner, prg_file },
        cfg,
        "PRG uploaded: " .. vim.fn.fnamemodify(prg_file, ":t"),
        "Failed to upload PRG"
      )
    end)
  end)
end

-- Assemble the current file, then upload and run the resulting PRG
function M.assemble_and_upload()
  local cfg = get_config()
  if not cfg then
    return
  end

  local assembler = require("c64.assembler")
  local prg_file = assembler.output_dir() .. "/" .. vim.fn.expand("%:t:r") .. ".prg"

  -- assemble() is synchronous
  assembler.assemble(cfg)

  if vim.fn.filereadable(prg_file) ~= 1 then
    notify("Assembly failed - no PRG file created", vim.log.levels.ERROR)
    return
  end

  run({ "runners", "run-prg-upload", prg_file }, cfg, "Program running on C64 Ultimate!", "Failed to upload PRG")
end

-- Machine control menu. Reopens after each command so several can be run in a row; <Esc> leaves.
function M.machine()
  local cfg = get_config()
  if not cfg then
    return
  end

  vim.ui.select(MACHINE_COMMANDS, {
    prompt = "C64 Ultimate Machine Control:",
    format_item = function(cmd)
      return string.format("%-12s %s", cmd.name, cmd.description)
    end,
  }, function(cmd)
    if not cmd then
      return
    end
    run({ "machine", cmd.command }, cfg, cmd.name .. " executed successfully", "Error")
    vim.schedule(M.machine)
  end)
end

return M
