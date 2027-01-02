-- VibeAITools 0.13.16: NPC coordinates in hints and a map/minimap pin for the NPC the hint sends you to.
-- Coordinates: Questie NPC DB (Ashenvale Дальрия 3954 etc.), read from the installed Questie files.

local VP = _G.VibeProf
local N = {}
VP.NPCMap = N

-- name = substring matched in the hint (handles Russian case endings), zone, x, y, map = GetMapInfo() file, faction.
local NPCS = {
  { key = "Дальри", name = "Дальрия", zone = "Ясеневый лес", x = 35.1, y = 52.1, map = "Ashenvale" },
  { key = "Лукан Корделл", name = "Лукан Корделл", zone = "Штормград", x = 52.9, y = 74.5, map = "Stormwind", faction = "Alliance" },
  { key = "Таладан", name = "Таладан", zone = "Дарнас", x = 58.4, y = 13.1, map = "Darnassus", faction = "Alliance" },
  { key = "Налтанис", name = "Чаротворец Налтанис", zone = "Даларан", x = 39.1, y = 39.8, map = "Dalaran" },
  { key = "Митрин'дир", name = "Митрин'дир", zone = "Дарнас", x = 61.0, y = 17.7, map = "Darnassus" },
  { key = "Кий", name = "Кийя", zone = "Зимние Ключи", x = 61.2, y = 37.2, map = "Winterspring" },
  { key = "Лорелея", name = "Лорелея Песнь Зимы", zone = "Лунная поляна", x = 48.2, y = 40.1, map = "Moonglade" },
  { key = "Мадам Рубина", name = "Мадам Рубина", zone = "Шаттрат", x = 63.3, y = 71.0, map = "ShattrathCity" },
  { key = "Водесиин", name = "Водесиин", zone = "Полуостров Адского Пламени", x = 24.4, y = 38.8, map = "Hellfire" },
  { key = "Тимоти Джон", name = "Тимоти Джонс", zone = "Даларан", x = 40.7, y = 35.4, map = "Dalaran" },
  { key = "Тиффани Картье", name = "Тиффани Картье", zone = "Даларан", x = 40.8, y = 34.5, map = "Dalaran" },
  { key = "Аллен", name = "Нил Аллен", zone = "Болотина", x = 10.8, y = 56.8, map = "Wetlands" },
  { key = "Инессер", name = "Инессера", zone = "Шаттрат", x = 35.7, y = 19.5, map = "ShattrathCity" },
  { key = "Усури", name = "Усури Златоблям", zone = "Даларан", x = 38.3, y = 53.5, map = "Dalaran" },
  { key = "Ивренн", name = "Чародейка Ивренна", zone = "Даларан", x = 37.0, y = 54.9, map = "Dalaran", faction = "Alliance" },
  { key = "Ламбрисс", name = "Магистр Ламбрисса", zone = "Даларан", x = 65.6, y = 22.7, map = "Dalaran", faction = "Horde" },
  { key = "Катерин", name = "Катерина Ли", zone = "Даларан", x = 40.3, y = 66.1, map = "Dalaran", faction = "Alliance" },
  -- Кузнечное дело: установленный Questie Database/Wotlk/wotlkNpcDB.lua (NPC IDs ниже).
  { key = "Харгган", name = "Харгган", zone = "Внутренние земли", x = 13.42, y = 44.14, map = "Hinterlands", faction = "Alliance" }, -- 8161
  { key = "Аарон Холлман", name = "Аарон Холлман", zone = "Шаттрат", x = 64.06, y = 72.04, map = "ShattrathCity" }, -- 19662
  { key = "Доминик Стефано", name = "Доминик Стефано", zone = "Даларан", x = 35.62, y = 34.4, map = "Dalaran" }, -- 28726
  { key = "Алард", name = "Алард Шмид", zone = "Даларан", x = 45.3, y = 27.7, map = "Dalaran", faction = "Alliance" },
  { key = "Палья Амбосс", name = "Палья Амбосс", zone = "Даларан", x = 45.9, y = 28.8, map = "Dalaran", faction = "Alliance" },
  { key = "Терум Подземная Кузня", name = "Терум Подземная Кузня", zone = "Штормград", x = 63.7, y = 37.0, map = "Stormwind", faction = "Alliance" },
  { key = "Кайта Подземная Кузня", name = "Кайта Подземная Кузня", zone = "Штормград", x = 63.3, y = 37.7, map = "Stormwind", faction = "Alliance" },
}

function N.Enabled()
  return VP.InitDB().npcMapPin ~= false
end

local function faction()
  local f = VP.Safe(UnitFactionGroup, "player")
  return f
end

-- First NPC named in the text; when several are named ("A или B"), prefer the player's faction.
function N.Find(text)
  if type(text) ~= "string" then return nil end
  local best, bestPos
  local fac = faction()
  for _, n in ipairs(NPCS) do
    local pos = text:find(n.alt or n.key, 1, true)
    if pos and (not n.faction or not fac or n.faction == fac) then
      if not bestPos or pos < bestPos then best, bestPos = n, pos end
    end
  end
  return best
end

local function fmt(n)
  return string.format("%s %.1f, %.1f", n.zone, n.x, n.y)
end
N.Format = fmt

local target, arrived
N.target = nil

function N.Target() return target end

function N.Clear()
  target = nil
  N.target = nil
  if N.worldPin then N.worldPin:Hide() end
  if N.RemoveMiniPin then N.RemoveMiniPin() end
  if N.miniPin then N.miniPin:Hide() end
  if N.frame then N.frame:Hide() end
end

-- Append coordinates to a hint that names an NPC, and set/clear the pin.
function N.Apply(text)
  if type(text) ~= "string" or not N.Enabled() then
    if target then N.Clear() end
    arrived = nil
    return text
  end
  local n = N.Find(text)
  if not n then
    if target then N.Clear() end
    arrived = nil
    return text
  end
  if arrived == n then
    -- Arrived: keep the text, no pin until the hint changes.
    if target then N.Clear() end
  elseif target ~= n then
    arrived = nil
    N.SetTarget(n)
  end
  local coords = fmt(n)
  if text:find(coords, 1, true) or text:find(n.zone .. " " .. string.format("%.1f", n.x), 1, true) then return text end
  -- Already has coordinates for this NPC (e.g. "(40.6, 35.3)"): do not repeat.
  local after = text:sub((text:find(n.alt or n.key, 1, true) or 1))
  if after:sub(1, 120):find("%(%d+%.?%d*, %d+%.?%d*%)") or after:sub(1, 80):find("%d+%.%d+, %d+%.%d+") then return text end
  return text .. " [" .. n.name .. ": " .. coords .. "]"
end

-- Pins -----------------------------------------------------------------------

local function ensurePins()
  if not N.worldPin and WorldMapButton and WorldMapButton.CreateTexture then
    local p = WorldMapButton:CreateTexture(nil, "OVERLAY")
    p:SetSize(16, 16)
    p:SetTexture("Interface\\Minimap\\Tracking\\None")
    p:SetVertexColor(1, 0.3, 0.9)
    p:Hide()
    N.worldPin = p
  end
end

local function playerZoneMap()
  -- GetMapInfo returns the map file of the currently shown world map; for the player zone use
  -- the zone text instead.
  return VP.Safe(GetRealZoneText)
end

local function updateWorldPin()
  local p = N.worldPin
  if not p then return end
  if not target or not WorldMapFrame or not WorldMapFrame:IsShown() then p:Hide(); return end
  local map = VP.Safe(GetMapInfo)
  if map ~= target.map then p:Hide(); return end
  local w, h = WorldMapButton:GetWidth(), WorldMapButton:GetHeight()
  p:ClearAllPoints()
  p:SetPoint("CENTER", WorldMapButton, "TOPLEFT", target.x / 100 * w, -target.y / 100 * h)
  p:Show()
end

local UI_MAP = {
  Ashenvale = 1440, Stormwind = 1453, Darnassus = 1457, Dalaran = 125,
  Winterspring = 1452, Moonglade = 1450, ShattrathCity = 1955, Hellfire = 1944, Wetlands = 1437,
}
local miniHBD, miniPins, miniTarget

local function lib(name)
  if type(LibStub) ~= "function" and type(LibStub) ~= "table" then return nil end
  local ok, l = pcall(LibStub, name, true)
  if ok and type(l) == "table" then return l end
end

local function libraries()
  local q = _G.QuestieCompat
  if type(q) == "table" and type(rawget(q, "HBD")) == "table" and type(rawget(q, "HBDPins")) == "table" then
    return q.HBD, q.HBDPins
  end
  local h = lib("HereBeDragons-2.0")
  local hp = lib("HereBeDragons-Pins-2.0")
  if h and hp then return h, hp end
  return nil, nil
end

local function removeMiniPin()
  if miniPins and N.miniPin then pcall(miniPins.RemoveMinimapIcon, miniPins, N, N.miniPin) end
  miniPins, miniHBD, miniTarget = nil, nil, nil
  if N.miniPin then N.miniPin:Hide() end
end

N.RemoveMiniPin = removeMiniPin

local function ensureMiniPin()
  if N.miniPin or not Minimap then return N.miniPin end
  local f = CreateFrame("Frame", "VibeAIToolsNPCMinimapPin", Minimap)
  f:SetSize(12, 12)
  f:EnableMouse(false)
  local t = f:CreateTexture(nil, "OVERLAY")
  t:SetAllPoints(f)
  t:SetTexture("Interface\\Minimap\\Tracking\\None")
  t:SetVertexColor(1, 0.3, 0.9)
  f:Hide()
  N.miniPin = f
  return f
end

local function updateMiniPin()
  if not target then return end
  local hbd, pins = libraries()
  local uiMap = UI_MAP[target.map]
  if hbd and pins and uiMap then
    local tx, ty, ti = hbd:GetWorldCoordinatesFromZone(target.x / 100, target.y / 100, uiMap)
    local px, py, pi = hbd:GetPlayerWorldPosition()
    if tx and ty and px and py and ti == pi then
      local dx, dy = tx - px, ty - py
      if math.sqrt(dx * dx + dy * dy) <= 5 then
        arrived = target
        N.Clear()
        return
      end
    end
    if miniTarget ~= target or miniPins ~= pins then
      removeMiniPin()
      local p = ensureMiniPin()
      if p and tx and ty and type(ti) == "number" then
        -- The library positions the fixed world point relative to the player,
        -- accounting for zoom, indoor/outdoor and minimap rotation.
        pins:AddMinimapIconMap(N, p, uiMap, target.x / 100, target.y / 100, false, true)
        miniPins, miniHBD, miniTarget = pins, hbd, target
      end
    end
    return
  end
  if miniPins then removeMiniPin() end
  if N.miniPin then N.miniPin:Hide() end
end
N.UpdateMiniPin = updateMiniPin
N.UpdateWorldPin = updateWorldPin

function N.SetTarget(n)
  target = n
  N.target = n
  ensurePins()
  if not N.frame then
    local f = CreateFrame("Frame", "VibeAIToolsNPCPin")
    local acc = 0
    f:SetScript("OnUpdate", function(self, elapsed)
      acc = acc + (elapsed or 0)
      if acc < 0.2 then return end
      acc = 0
      if not target then self:Hide(); return end
      local t0 = VP.Debug and VP.Debug.NowMs and VP.Debug.NowMs() or nil
      pcall(updateMiniPin)
      pcall(updateWorldPin)
      if t0 and VP.Debug and VP.Debug.NoteSlow then VP.Debug.NoteSlow("NPCPin.OnUpdate", VP.Debug.NowMs() - t0) end
    end)
    if WorldMapFrame and WorldMapFrame.HookScript then
      WorldMapFrame:HookScript("OnShow", function() pcall(updateWorldPin) end)
    end
    N.frame = f
  end
  N.frame:Show()
  pcall(updateMiniPin)
  pcall(updateWorldPin)
end
