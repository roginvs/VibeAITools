-- VibeExport - Action bars
-- In 3.3.5 each talent spec has its own action bars, stored on the server.
-- The client API can read only the active spec. This module remembers each
-- spec after it has been active, then the export writes both remembered specs.

local VE = _G.VibeExport
local AB = {}
VE.ActionBars = AB

local Safe = VE.Safe

-- Default Blizzard bars. Slot ranges from ActionButton.lua, Interface 30300.
local BARS = {
  { key = "main", label = "Основная панель", prefix = "ACTIONBUTTON", first = 1, last = 12 },
  { key = "main2", label = "Основная панель, страница 2", prefix = nil, first = 13, last = 24 },
  { key = "right", label = "Правая панель", prefix = "MULTIACTIONBAR3BUTTON", first = 25, last = 36 },
  { key = "right2", label = "Вторая правая панель", prefix = "MULTIACTIONBAR4BUTTON", first = 37, last = 48 },
  { key = "bottomright", label = "Нижняя правая панель", prefix = "MULTIACTIONBAR2BUTTON", first = 49, last = 60 },
  { key = "bottomleft", label = "Нижняя левая панель", prefix = "MULTIACTIONBAR1BUTTON", first = 61, last = 72 },
}

local function db()
  local store = VE.InitDB()
  if type(store.actionBars) ~= "table" then store.actionBars = {} end
  return store.actionBars
end

local function specName(group)
  if VE.Collectors and VE.Collectors.SpecSummary then
    local summary = VE.Collectors.SpecSummary(group)
    if summary and summary.primaryName then
      return summary.primaryName .. " " .. tostring(summary.split or "")
    end
  end
  return nil
end

local function keysFor(command)
  if not command or not GetBindingKey then return {} end
  local keys = {}
  local a, b = Safe(GetBindingKey, command)
  if type(a) == "string" and a ~= "" then table.insert(keys, a) end
  if type(b) == "string" and b ~= "" then table.insert(keys, b) end
  return keys
end

local function actionName(slot, actionType, id)
  if actionType == "spell" then
    local name = Safe(GetSpellInfo, id)
    return name or ("spell " .. tostring(id))
  end
  if actionType == "item" then
    local name = Safe(GetItemInfo, id)
    return name or ("item " .. tostring(id))
  end
  if actionType == "macro" then
    local text = Safe(GetActionText, slot)
    if type(text) == "string" and text ~= "" then return text end
    local name = Safe(GetMacroInfo, id)
    return name or ("macro " .. tostring(id))
  end
  if actionType == "equipmentset" then
    return tostring(id or Safe(GetActionText, slot) or "equipmentset")
  end
  if actionType == "companion" then
    local name = Safe(GetSpellInfo, id)
    return name or ("companion " .. tostring(id))
  end
  local text = Safe(GetActionText, slot)
  if type(text) == "string" and text ~= "" then return text end
  return tostring(actionType or "?")
end

local function readSlot(slot, prefix, button)
  local actionType, id, subType = Safe(GetActionInfo, slot)
  if not actionType and HasAction and not Safe(HasAction, slot) then
    return nil
  end
  if not actionType then return nil end
  local command = prefix and (prefix .. tostring(button)) or nil
  return {
    slot = slot,
    button = button,
    command = command,
    keys = keysFor(command),
    actionType = actionType,
    id = id,
    subType = subType,
    name = actionName(slot, actionType, id),
  }
end

local function readRange(bar)
  local slots = {}
  local filled = 0
  for slot = bar.first, bar.last do
    local button = slot - bar.first + 1
    local info = readSlot(slot, bar.prefix, button)
    if info then
      filled = filled + 1
      table.insert(slots, info)
    end
  end
  return slots, filled
end

-- Bonus bar replaces the main bar for some classes. Paladin usually has offset 0.
local function readBonus()
  local offset = tonumber(Safe(GetBonusBarOffset)) or 0
  if offset <= 0 then return nil, 0 end
  local first = 72 + (offset - 1) * 12 + 1
  -- page = 6 + offset, slot = button + (page - 1) * 12 = button + (5 + offset) * 12
  first = 1 + (5 + offset) * 12
  local bar = {
    key = "bonus",
    label = "Дополнительная панель",
    prefix = "BONUSACTIONBUTTON",
    first = first,
    last = first + 11,
  }
  local slots, filled = readRange(bar)
  return { key = bar.key, label = bar.label, offset = offset, slots = slots }, filled
end

function AB.Capture()
  if type(GetActionInfo) ~= "function" then return false end
  local level = tonumber(Safe(UnitLevel, "player")) or 0
  if level <= 0 then return false end
  local group = tonumber(Safe(GetActiveTalentGroup)) or 1
  local bars = {}
  local filled = 0
  for _, bar in ipairs(BARS) do
    local slots, n = readRange(bar)
    filled = filled + n
    table.insert(bars, { key = bar.key, label = bar.label, slots = slots })
  end
  local bonus, bonusFilled = readBonus()
  if bonus then
    filled = filled + bonusFilled
    table.insert(bars, bonus)
  end
  -- An empty read during loading must not erase a good earlier snapshot.
  if filled == 0 then return false end
  local store = db()
  store[group] = {
    group = group,
    spec = specName(group),
    page = Safe(GetActionBarPage),
    capturedAt = time and time() or nil,
    bars = bars,
  }
  return true
end

function AB.Collect()
  AB.Capture()
  local groups = 1
  local active = 1
  if VE.Collectors and VE.Collectors.TalentGroups then
    groups, active = VE.Collectors.TalentGroups()
  end
  local store = db()
  local specs = {}
  for g = 1, groups do
    local saved = store[g]
    if type(saved) == "table" then
      specs[g] = saved
    else
      specs[g] = { group = g, missing = true, spec = specName(g) }
    end
  end
  return { groups = groups, active = active, specs = specs }
end

local pending
local waiter = CreateFrame("Frame", "VibeExportActionBarFrame")
waiter:Hide()
waiter:SetScript("OnUpdate", function(self)
  if not pending then
    self:Hide()
    return
  end
  if GetTime and GetTime() < pending then return end
  pending = nil
  self:Hide()
  pcall(AB.Capture)
  if VE.FileExport and VE.FileExport.MarkDirty then
    VE.FileExport.MarkDirty()
  end
  if VE.FileExport and VE.FileExport.ScheduleSnapshot then
    VE.FileExport.ScheduleSnapshot(0)
  end
end)

local function later(delay)
  local now = (GetTime and GetTime()) or 0
  pending = now + (delay or 1)
  waiter:Show()
end

VE.On("PLAYER_ENTERING_WORLD", function()
  later(2)
end)
VE.On("ACTIVE_TALENT_GROUP_CHANGED", function()
  later(1)
end)
VE.On("ACTIONBAR_SLOT_CHANGED", function()
  later(0.4)
end)
VE.On("UPDATE_BINDINGS", function()
  later(0.2)
end)
VE.On("ACTIONBAR_PAGE_CHANGED", function()
  later(0.2)
end)

for _, ev in ipairs({
  "PLAYER_ENTERING_WORLD", "ACTIVE_TALENT_GROUP_CHANGED",
  "ACTIONBAR_SLOT_CHANGED", "UPDATE_BINDINGS", "ACTIONBAR_PAGE_CHANGED",
}) do
  pcall(VE.eventFrame.RegisterEvent, VE.eventFrame, ev)
end
