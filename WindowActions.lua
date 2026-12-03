NumpadShortcuts = NumpadShortcuts or { protected = {} }
NumpadShortcuts.protected = NumpadShortcuts.protected or {}

local function notify(text)
  hl.notification.create({ text = text, timeout = 2000 })
end

local function move(window, workspace)
  hl.dispatch(hl.dsp.window.move({ window = window, workspace = workspace, follow = false }))
end

-- Omarchy gives each monitor its own workspaces 1-10, held as a block of ids
-- (block * 10 + 1 to block * 10 + 10; see Omarchy's monitor-workspaces.lua).
-- Without that every monitor shares ids 1-10, so the base is 0.
-- Hyprland hands out a fresh monitor object on each query, so compare names.
local function same_monitor(left, right)
  return left ~= nil and right ~= nil and left.name == right.name
end

local function per_monitor()
  return o and o.workspaces and o.workspaces.workspace_id and true or false
end

local function base_of(monitor)
  if monitor and per_monitor() then
    return o.workspaces.workspace_id(monitor, 1) - 1
  end
  return 0
end

local function eligible(window, base)
  base = base or 0
  local workspace = window.workspace
  local id = workspace and workspace.id
  return workspace and not workspace.special and type(id) == "number" and id % 1 == 0 and id > base and id <= base + 10
end

local function prune_protection(windows)
  local live = {}
  for _, window in ipairs(windows) do live[window.address] = true end
  for address in pairs(NumpadShortcuts.protected) do
    if not live[address] then NumpadShortcuts.protected[address] = nil end
  end
end

-- Slide each group of windows down to the lowest blank workspace of the ten
-- starting after `base`. Returns how many windows moved.
local function consolidate(windows, base, blocked)
  local by_source = {}
  blocked = blocked or {}

  for _, window in ipairs(windows) do
    local source = window.workspace.id
    by_source[source] = by_source[source] or {}
    table.insert(by_source[source], window)
    if NumpadShortcuts.protected[window.address] then blocked[source] = true end
  end

  local moved = 0
  for source = base + 1, base + 10 do
    local group = {}
    for _, window in ipairs(by_source[source] or {}) do
      if not NumpadShortcuts.protected[window.address] then table.insert(group, window) end
    end

    if #group > 0 then
      local target
      for candidate = base + 1, source - 1 do
        if not blocked[candidate] then
          target = candidate
          break
        end
      end

      if target then
        blocked[target] = true
        for _, window in ipairs(group) do
          move(window, target)
          moved = moved + 1
        end
      else
        blocked[source] = true
      end
    end
  end

  return moved
end

local function report(moved)
  if moved == 0 then
    notify("Workspaces are already compact")
  else
    notify("Consolidated " .. moved .. " window(s)")
  end
end

function NumpadShortcuts.toggleProtection()
  local window = hl.get_active_window()
  if not window then
    notify("No focused window to protect")
    return
  end

  local address = window.address
  if NumpadShortcuts.protected[address] then
    NumpadShortcuts.protected[address] = nil
    notify("Window can move during consolidation")
  else
    NumpadShortcuts.protected[address] = true
    notify("Window protected from consolidation")
  end
end

function NumpadShortcuts.consolidateGlobal()
  local all_windows = hl.get_windows()
  prune_protection(all_windows)

  -- Without per-monitor workspaces, all monitors share one set of ten.
  if not per_monitor() then
    local windows = {}
    for _, window in ipairs(all_windows) do
      if eligible(window, 0) then table.insert(windows, window) end
    end
    report(consolidate(windows, 0))
    return
  end

  -- Each monitor tidies its own set, leaving alone any of its workspaces shown
  -- on another monitor and the windows on them, so no window changes screens.
  local workspaces = hl.get_workspaces()
  local moved = 0
  for _, monitor in ipairs(hl.get_monitors()) do
    if not monitor.is_mirror then
      local base = base_of(monitor)
      local blocked, windows = {}, {}
      for _, workspace in ipairs(workspaces) do
        if not same_monitor(workspace.monitor, monitor) then blocked[workspace.id] = true end
      end
      for _, window in ipairs(all_windows) do
        if same_monitor(window.monitor, monitor) and eligible(window, base) then table.insert(windows, window) end
      end
      moved = moved + consolidate(windows, base, blocked)
    end
  end
  report(moved)
end

function NumpadShortcuts.consolidateFocusedMonitor()
  local active_monitor = hl.get_active_monitor()
  if not active_monitor then
    notify("No active monitor to consolidate")
    return
  end

  local all_windows = hl.get_windows()
  prune_protection(all_windows)
  local base = base_of(active_monitor)
  local blocked, windows = {}, {}

  -- A workspace shown on another monitor is not this one's to fill.
  for _, workspace in ipairs(hl.get_workspaces()) do
    if not same_monitor(workspace.monitor, active_monitor) then blocked[workspace.id] = true end
  end

  for _, window in ipairs(all_windows) do
    if same_monitor(window.monitor, active_monitor) and eligible(window, base) then table.insert(windows, window) end
  end
  report(consolidate(windows, base, blocked))
end
