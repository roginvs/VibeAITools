-- VibeExport - FileExport
-- Keeps the latest full Markdown export of every character in the account-wide
-- SavedVariables table VibeAIToolsExports. WoW 3.3.5a writes this table to
-- WTF/Account/<ACCOUNT>/SavedVariables/VibeExport.lua only on logout, exit or /reload.
--
-- Since 0.5.0 the export is built in advance, while the game state is valid, and kept
-- as an in-memory snapshot. On logout / leaving world only that snapshot is written:
-- at that moment the unit and item APIs can already return zeros and nil, which used
-- to overwrite the previous good export with an empty one (stats 0, all slots empty).

local VE = _G.VibeExport
local FE = {}
VE.FileExport = FE

local known = {}

local function nonEmpty(v)
  return type(v) == "string" and v ~= ""
end

local function identity()
  local name = VE.Safe(UnitName, "player")
  local realm = VE.Safe(GetRealmName)
  local class, classToken = VE.Safe(UnitClass, "player")
  local level = VE.Safe(UnitLevel, "player")
  if nonEmpty(name) and name ~= _G.UNKNOWNOBJECT then known.name = name end
  if nonEmpty(realm) then known.realm = realm end
  if nonEmpty(class) then known.class = class end
  if nonEmpty(classToken) then known.classToken = classToken end
  if type(level) == "number" and level > 0 then known.level = level end
  return known
end

-- Refresh caches that are only readable while their windows are open.
function FE.RefreshCaches()
  if VE.Bank and VE.Bank.IsReadable and VE.Bank.IsReadable() then
    pcall(VE.Bank.Snapshot)
  end
  if VE.Recipes and VE.Recipes.IsOpen and VE.Recipes.IsOpen() and not VE.Recipes.IsForeign() then
    pcall(VE.Recipes.Snapshot)
  end
end

-- Validation ------------------------------------------------------------------

local EQUIP_SLOTS = 19

-- True when the live game state looks usable for an export.
-- During logout / loading the client can report level 0, max health 0, zero stats
-- and no equipped item links.
function FE.IsStateValid()
  local level = tonumber(VE.Safe(UnitLevel, "player")) or 0
  if level <= 0 then return false, "player level unavailable" end
  local health = tonumber(VE.Safe(UnitHealthMax, "player")) or 0
  if health <= 0 then return false, "player health unavailable" end
  local equipped = false
  for slot = 1, EQUIP_SLOTS do
    if VE.Safe(GetInventoryItemLink, "player", slot) then
      equipped = true
      break
    end
  end
  if equipped then return true end
  for i = 1, 5 do
    local base, effective = VE.Safe(UnitStat, "player", i)
    if (tonumber(effective) or tonumber(base) or 0) > 0 then return true end
  end
  return false, "no equipped items and no stats"
end

-- True when a generated export text does not look like the empty logout export.
function FE.IsTextValid(text)
  if not nonEmpty(text) then return false, "empty export" end
  if text:find("\n%- Level: 0\n") or text:find("\n%- Health: 0\n") then
    return false, "export has zero level or health"
  end
  local gear = text:match("\n## 3%. Equipped Gear\n(.-)\n## ")
  if gear then
    local slots, empty = 0, 0
    for line in (gear .. "\n"):gmatch("(.-)\n") do
      if line:match("^%- %*%*") then
        slots = slots + 1
        if line:match(": empty%s*$") then empty = empty + 1 end
      end
    end
    if slots > 0 and empty == slots and text:find("\n%- Strength: 0\n") then
      return false, "export has no equipped gear and zero stats"
    end
  end
  return true
end

-- Snapshot --------------------------------------------------------------------

FE.SNAPSHOT_INTERVAL = 3   -- seconds; rebuild at most once per this interval
FE.ENTER_WORLD_DELAY = 3   -- seconds after PLAYER_ENTERING_WORLD before the first build

FE.snapshot = nil          -- { text=, errors=, builtAt=, builtAtText= }
local dirty = true
local lastAttempt = -1e9
local notBefore = 0

local function clock()
  return (GetTime and GetTime()) or 0
end

-- Automatic rebuilds are deferred until combat ends, e.g. when the player
-- temporarily unequips a weapon during a boss fight.
function FE.InCombat()
  if InCombatLockdown and InCombatLockdown() then return true end
  if UnitAffectingCombat and UnitAffectingCombat("player") then return true end
  return false
end

-- Build the in-memory snapshot if the game state is valid. Never throws.
-- Returns true when a new valid snapshot was stored.
function FE.BuildSnapshot(userInitiated)
  if not userInitiated and FE.InCombat() then
    dirty = true
    return false, "in combat"
  end
  lastAttempt = clock()
  local okState = FE.IsStateValid()
  if not okState then return false, "game state not valid" end
  local ok, text, errors = pcall(function()
    identity()
    return VE.Formatter.Generate()
  end)
  if not ok then return false, text end
  local okText, why = FE.IsTextValid(text)
  if not okText then return false, why end
  -- The state may have become invalid while generating; check again.
  if not FE.IsStateValid() then return false, "game state not valid" end
  FE.snapshot = {
    text = text,
    errors = errors,
    builtAt = time(),
    builtAtText = VE.Timestamp(time()),
  }
  -- After a manual rebuild in combat, refresh again once combat ends.
  dirty = FE.InCombat()
  return true
end

function FE.MarkDirty()
  dirty = true
end

local ticker = CreateFrame("Frame", "VibeExportSnapshotFrame")
ticker:Hide()
ticker:SetScript("OnUpdate", function(self)
  if FE.InCombat() then
    -- Stop the timer; PLAYER_REGEN_ENABLED restarts it if needed.
    self:Hide()
    return
  end
  local now = clock()
  if now < notBefore then return end
  if not dirty and FE.snapshot then
    self:Hide()
    return
  end
  if now - lastAttempt < FE.SNAPSHOT_INTERVAL then return end
  FE.BuildSnapshot()
  if FE.snapshot and not dirty then self:Hide() end
end)

local function schedule(delay)
  if delay and delay > 0 then
    notBefore = math.max(notBefore, clock() + delay)
  end
  if FE.InCombat() then
    ticker:Hide()
    return
  end
  ticker:Show()
end
FE.ScheduleSnapshot = schedule

-- Store -----------------------------------------------------------------------

-- Store already generated text. Returns success, and either the stored text or an error.
function FE.Store(text, errors, reason)
  if not nonEmpty(text) then return false, "empty export" end
  local validText, invalidWhy = FE.IsTextValid(text)
  if not validText then
    return false, tostring(invalidWhy) .. "; kept previous saved export"
  end
  local id = identity()
  if not nonEmpty(id.name) or not nonEmpty(id.realm) then
    return false, "character name or realm unavailable"
  end
  if type(VibeAIToolsExports) ~= "table" then
    VibeAIToolsExports = {}
  end
  if type(VibeAIToolsExports[id.realm]) ~= "table" then
    VibeAIToolsExports[id.realm] = {}
  end

  local previous = VibeAIToolsExports[id.realm][id.name]
  local errorList = {}
  if type(errors) == "table" then
    for _, e in ipairs(errors) do
      table.insert(errorList, tostring(e))
    end
  end
  -- Do not replace a complete earlier export with a partial one.
  if #errorList > 0 and type(previous) == "table" and nonEmpty(previous.text) then
    local previousErrors = type(previous.errors) == "table" and #previous.errors or 0
    if previousErrors <= #errorList then
      return false, "partial export; kept previous saved export"
    end
  end

  local now = time()
  local nowText = VE.Timestamp(now)
  reason = reason or "manual"
  local savedLine = "- Saved to file: " .. nowText .. " (reason: " .. reason .. ")"
  local saved = text:gsub("%z", "")
  -- Drop a "Saved to file" line if the text was already stored once.
  saved = saved:gsub("\n%- Saved to file: [^\n]*", "")
  local startPos, endPos = saved:find("\n%- Exported: [^\n]*")
  if startPos then
    saved = saved:sub(1, endPos) .. "\n" .. savedLine .. saved:sub(endPos + 1)
  else
    local _, titleEnd = saved:find("^[^\n]*\n")
    titleEnd = titleEnd or 0
    saved = saved:sub(1, titleEnd) .. savedLine .. "\n" .. saved:sub(titleEnd + 1)
  end

  VibeAIToolsExports[id.realm][id.name] = {
    text = saved,
    exportedAt = now,
    exportedAtText = nowText,
    snapshotAt = FE.snapshot and FE.snapshot.text == text and FE.snapshot.builtAt or nil,
    saveReason = reason,
    class = id.class,
    classToken = id.classToken,
    level = id.level,
    addonVersion = VE.version,
    errors = (#errorList > 0) and errorList or nil,
  }
  return true, saved
end

-- Build a fresh snapshot (only if the state is valid) and store the latest valid
-- snapshot. Used by the window, Refresh and /vibeexport save. Never throws.
function FE.Save(reason)
  local ok, stored, result = pcall(function()
    identity()
    FE.BuildSnapshot(true)
    if not FE.snapshot then
      return false, "no valid export available; kept previous saved export"
    end
    return FE.Store(FE.snapshot.text, FE.snapshot.errors, reason)
  end)
  if not ok then return false, stored end
  return stored, result
end

-- Logout / leaving world: write the last valid snapshot, never re-collect.
-- If no snapshot exists yet, try once, which still refuses an invalid state.
function FE.SaveSnapshot(reason)
  local ok, stored, result = pcall(function()
    identity()
    if not FE.snapshot then FE.BuildSnapshot() end
    if not FE.snapshot then
      return false, "no valid export snapshot; kept previous saved export"
    end
    return FE.Store(FE.snapshot.text, FE.snapshot.errors, reason)
  end)
  if not ok then return false, stored end
  return stored, result
end

-- Events ----------------------------------------------------------------------

VE.On("PLAYER_LOGIN", function()
  if type(VibeAIToolsExports) ~= "table" then
    VibeAIToolsExports = {}
  end
  pcall(identity)
end)

VE.On("PLAYER_ENTERING_WORLD", function()
  pcall(identity)
  dirty = true
  schedule(FE.ENTER_WORLD_DELAY)
end)

local function onDirty()
  dirty = true
  schedule(0)
end

VE.On("PLAYER_EQUIPMENT_CHANGED", onDirty)
VE.On("BAG_UPDATE", onDirty)
VE.On("UNIT_INVENTORY_CHANGED", function(_, unit)
  if unit == nil or unit == "player" then onDirty() end
end)
VE.On("PLAYER_TALENT_UPDATE", onDirty)
VE.On("ACTIVE_TALENT_GROUP_CHANGED", onDirty)
VE.On("GLYPH_UPDATED", onDirty)
VE.On("BANKFRAME_CLOSED", onDirty)
VE.On("TRADE_SKILL_CLOSE", onDirty)

VE.On("PLAYER_REGEN_ENABLED", function()
  if dirty or not FE.snapshot then
    schedule(0)
  end
end)

VE.On("PLAYER_LEAVING_WORLD", function()
  VE.FileExport.SaveSnapshot("leaving world")
end)

VE.On("PLAYER_LOGOUT", function()
  local ok, err = VE.FileExport.SaveSnapshot("logout/reload")
  if not ok then
    VE.Print("Could not save export to file: " .. tostring(err))
  end
end)

for _, ev in ipairs({
  "PLAYER_ENTERING_WORLD", "PLAYER_LEAVING_WORLD", "PLAYER_LOGOUT",
  "PLAYER_REGEN_ENABLED",
  "PLAYER_EQUIPMENT_CHANGED", "BAG_UPDATE", "UNIT_INVENTORY_CHANGED",
  "PLAYER_TALENT_UPDATE", "ACTIVE_TALENT_GROUP_CHANGED", "GLYPH_UPDATED",
  "ACTIONBAR_SLOT_CHANGED", "UPDATE_BINDINGS", "ACTIONBAR_PAGE_CHANGED",
  "BANKFRAME_CLOSED", "TRADE_SKILL_CLOSE",
}) do
  pcall(VE.eventFrame.RegisterEvent, VE.eventFrame, ev)
end
