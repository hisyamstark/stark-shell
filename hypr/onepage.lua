-- Up to 4 windows share a screen in a grid; a 5th goes to an empty workspace.
-- Two columns, each shared top/bottom. A window alone in its column gets the full
-- height; drag one onto a quadrant and the rest resize around it.
local flying = {} -- address -> true while animating to another screen
local slots = {} -- address -> { ws, col (1 left, 2 right), row, away }

local function column(list, col)
  local out = {}
  for _, s in ipairs(list) do if s.col == col then out[#out + 1] = s end end
  table.sort(out, function(x, y) return x.row < y.row end)
  for i, s in ipairs(out) do s.row = i end
  return out
end

-- Dropped window: put it where the cursor is, swapping if that column is full.
local function drop(list, s, a)
  local c = hl.get_cursor_pos()
  local col = c.x < a.x + a.w / 2 and 1 or 2
  local row = c.y < a.y + a.h / 2 and 1 or 2
  local others = {}
  for _, o in ipairs(list) do if o ~= s then others[#others + 1] = o end end
  local there = column(others, col)
  if #there >= 2 then
    there[row].col, there[row].row = s.col, s.row - 0.5
  end
  s.col, s.row = col, row == 1 and 0.5 or 2.5
end

local function tiled(id, skip)
  local n = 0
  for _, o in ipairs(hl.get_windows()) do
    if o.address ~= skip and not o.floating and o.workspace and o.workspace.id == id then n = n + 1 end
  end
  return n
end

-- No workspace numbers to aim at without a bar: a window dropped at the top opens a new screen.
local function number_at(x)
  return nil
end

-- Dropped on the top bar: onto a workspace number joins that screen if it has
-- room; anywhere else opens a new screen. 
local function to_screen(window, from)
  local c = hl.get_cursor_pos()
  local target = number_at(c.x)
  if target == from then return end
  if not target or tiled(target) >= 4 then
    if tiled(from, window.address) == 0 then return end -- already alone
    target = "empty"
  end
  -- Fly: shrink up toward the bar, travel to the screen, grow into its slot.
  local address, w, h = window.address, 560, 350
  flying[address] = true
  hl.dispatch(hl.dsp.window.float({ window = window }))
  hl.dispatch(hl.dsp.window.resize({ x = w, y = h, relative = false, window = window }))
  hl.dispatch(hl.dsp.window.move({ x = math.max(0, math.floor(c.x - w / 2)), y = 56, relative = false, window = window }))
  hl.timer(function()
    hl.dispatch(hl.dsp.window.move({ workspace = target, window = window }))
    hl.dispatch(hl.dsp.window.float({ window = window }))
    flying[address] = nil
  end, { timeout = 300, type = "oneshot" })
end

-- A dragged window floats until dropped. Pushed up into the bar it shrinks
-- ("lifted"); held there about half a second, the screen slides over with it.
local lifted -- { address, w, h, target, ticks }

local function held(window)
  local c, address = hl.get_cursor_pos(), window.address
  if not lifted or lifted.address ~= address then
    local at, size = window.at, window.size
    -- Only a window actually being carried into the bar, not a parked float.
    if c.y >= 50 or at.y >= 70 or c.x < at.x or c.x > at.x + size.x then return end
    lifted = { address = address, w = size.x, h = size.y, ticks = 0 }
    hl.dispatch(hl.dsp.window.resize({ x = 560, y = 350, relative = false, window = window }))
  elseif c.y >= 50 then
    hl.dispatch(hl.dsp.window.resize({ x = lifted.w, y = lifted.h, relative = false, window = window }))
    lifted = nil
    return
  end
  -- Sliding to another screen can blow it back up to full size.
  if window.size.x > 600 then
    hl.dispatch(hl.dsp.window.resize({ x = 560, y = 350, relative = false, window = window }))
  end
  local from = window.workspace.id
  local target = number_at(c.x) or "empty"
  if target ~= lifted.target then lifted.target, lifted.ticks = target, 0 end
  lifted.ticks = lifted.ticks + 1
  if lifted.ticks ~= 9 or target == from then return end
  if target == "empty" then
    if tiled(from, address) == 0 then return end
  elseif tiled(target) >= 4 then return end
  hl.dispatch(hl.dsp.window.move({ workspace = target, window = window }))
  hl.dispatch(hl.dsp.cursor.move({ x = c.x, y = c.y })) -- the switch warps the pointer
  hl.dispatch(hl.dsp.window.resize({ x = 560, y = 350, relative = false, window = window })) -- the move can reset the size
end

hl.timer(function()
  local carrying = false
  for _, w in ipairs(hl.get_windows()) do
    local s = slots[w.address]
    if s and w.floating and not flying[w.address] then
      s.away = true
      held(w)
      carrying = carrying or (lifted ~= nil and lifted.address == w.address)
    end
  end
  if not carrying then lifted = nil end
end, { timeout = 60, type = "repeat" })

hl.layout.register("grid4", {
  recalculate = function(ctx)
    local a, list, here, dropped = ctx.area, {}, {}, {}
    if #ctx.targets == 0 then return end
    local ws = ctx.targets[1].window.workspace.id
    for _, t in ipairs(ctx.targets) do here[t.window.address] = t end
    for address, s in pairs(slots) do
      if s.ws == ws and not here[address] then s.away = true end
    end
    local new = {}
    for _, t in ipairs(ctx.targets) do
      local s = slots[t.window.address]
      if s and s.ws == ws then
        list[#list + 1] = s
        if s.away then dropped[#dropped + 1] = s end
      else
        new[#new + 1] = t.window.address
      end
    end
    for _, address in ipairs(new) do
      local col = #column(list, 2) < #column(list, 1) and 2 or 1
      local s = { ws = ws, col = col, row = 9 }
      slots[address] = s
      list[#list + 1] = s
    end
    for _, s in ipairs(dropped) do
      s.away = false
      drop(list, s, a)
      if hl.get_cursor_pos().y < 50 then
        for address, t in pairs(here) do
          if slots[address] == s then
            local window = t.window
            -- Deferred: moving a window from inside recalculate re-enters it.
            hl.timer(function() to_screen(window, ws) end, { timeout = 20, type = "oneshot" })
          end
        end
      end
    end
    local cols = { column(list, 1), column(list, 2) }
    for address, t in pairs(here) do
      local s = slots[address]
      local both = #cols[1] > 0 and #cols[2] > 0
      local w = both and a.w / 2 or a.w
      local h = a.h / #cols[s.col]
      t:place({ x = a.x + (both and (s.col - 1) * w or 0), y = a.y + (s.row - 1) * h, w = w, h = h })
    end
  end,
})
hl.on("window.close", function(w) slots[w.address] = nil end)
hl.config({ general = { layout = "lua:grid4" } })

hl.on("window.open", function(w)
  if w.floating or not w.workspace or w.workspace.special then return end
  local others = 0
  for _, o in ipairs(hl.get_windows()) do
    if o.address ~= w.address and not o.floating and o.workspace and o.workspace.id == w.workspace.id then
      others = others + 1
    end
  end
  if others >= 4 then hl.dispatch(hl.dsp.window.move({ workspace = "empty", window = w })) end
end)

-- Apps that open maximized would cover the grid.
hl.window_rule({ match = { class = ".*" }, suppress_event = "maximize" })

-- A screen left empty for 10 minutes: go back to an occupied one, which drops it.
-- (Hyprland already removes empty screens you are not looking at.)
local empty_id, empty_ticks = nil, 0
hl.timer(function()
  local active = hl.get_active_workspace()
  if not active or not active.id then empty_id = nil return end
  local back, first = nil, nil
  for _, w in ipairs(hl.get_windows()) do
    local id = w.workspace and w.workspace.id
    if id == active.id then empty_id = nil return end
    if id and id >= 1 then
      if id < active.id and (not back or id > back) then back = id end
      if not first or id < first then first = id end
    end
  end
  if empty_id ~= active.id then empty_id, empty_ticks = active.id, 0 return end
  empty_ticks = empty_ticks + 1
  if empty_ticks >= 20 and (back or first) then
    hl.dispatch(hl.dsp.focus({ workspace = back or first }))
    empty_id = nil
  end
end, { timeout = 30000, type = "repeat" })

-- Keep screens numbered 1, 2, 3...: close any gap, keeping each screen's layout.
hl.timer(function()
  local active, focused = hl.get_active_workspace(), hl.get_active_window()
  if not active or not active.id or active.id < 1 or lifted or next(flying) then return end
  -- A held window floats and has focus: never renumber under a drag.
  if focused and focused.floating and slots[focused.address] then return end
  local windows, used, ids = hl.get_windows(), { [active.id] = true }, {}
  for _, w in ipairs(windows) do
    local id = w.workspace and w.workspace.id
    if id and id >= 1 then used[id] = true end
  end
  for id in pairs(used) do ids[#ids + 1] = id end
  table.sort(ids)
  local here = active.id
  for new, old in ipairs(ids) do
    if new ~= old then
      for _, w in ipairs(windows) do
        if w.workspace and w.workspace.id == old then
          if slots[w.address] then slots[w.address].ws = new end
          hl.dispatch(hl.dsp.window.move({ workspace = new, window = w, follow = false }))
        end
      end
      if old == active.id then here = new end
    end
  end
  if here ~= active.id then
    local c = hl.get_cursor_pos()
    hl.dispatch(hl.dsp.focus({ workspace = here }))
    hl.dispatch(hl.dsp.cursor.move({ x = c.x, y = c.y }))
  end
end, { timeout = 1000, type = "repeat" })
