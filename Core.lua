-- VibeExport - Core
-- Shared namespace, safe helpers, saved variables, slash commands and event dispatch.
-- Target: World of Warcraft 3.3.5a (Interface 30300), Lua 5.1.

local ADDON_NAME = "VibeExport"
local VE = {}
_G.VibeExport = VE

VE.name = ADDON_NAME
VE.version = GetAddOnMetadata and GetAddOnMetadata(ADDON_NAME, "Version") or "0.5.2"
VE.modules = {}

local PREFIX = "|cff7fd4ffVibeExport|r: "

function VE.Print(msg)
  if DEFAULT_CHAT_FRAME then
    DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. tostring(msg))
  end
end

-- Call any function safely. Returns nil if the function does not exist or errors.
function VE.Safe(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d, e, f, g, h, i, j, k, l = pcall(fn, ...)
  if not ok then return nil end
  return a, b, c, d, e, f, g, h, i, j, k, l
end

-- Run a collector safely; on error return a fallback and remember the error.
VE.errors = {}
function VE.Try(label, fn, fallback, ...)
  local ok, res = pcall(fn, ...)
  if ok then return res end
  table.insert(VE.errors, tostring(label) .. ": " .. tostring(res))
  return fallback
end

function VE.Num(v, default)
  v = tonumber(v)
  if v == nil then return default or 0 end
  return v
end

function VE.Round(v, decimals)
  v = tonumber(v) or 0
  local m = 10 ^ (decimals or 0)
  if v >= 0 then
    return math.floor(v * m + 0.5) / m
  end
  return math.ceil(v * m - 0.5) / m
end

function VE.Fmt(v, decimals)
  decimals = decimals or 0
  local r = VE.Round(v, decimals)
  if decimals == 0 then
    return string.format("%d", r)
  end
  return string.format("%." .. decimals .. "f", r)
end

-- Strip WoW UI escape sequences (|cAARRGGBB, |r, |H...|h, |T...|t) from text.
function VE.StripEscapes(s)
  if type(s) ~= "string" then return s end
  s = s:gsub("|c%x%x%x%x%x%x%x%x", "")
  s = s:gsub("|r", "")
  s = s:gsub("|H.-|h(.-)|h", "%1")
  s = s:gsub("|T.-|t", "")
  s = s:gsub("|4(.-):(.-);", "%1")
  return s
end

-- Remove the game's socketing instruction from exported item details.
function VE.RemoveSocketHint(text)
  if type(text) ~= "string" then return text end
  local changed = false
  local result = text:gsub("<[^<>]*>", function(hint)
    local lower = hint:lower()
    if lower:find("shift", 1, true) and (hint:find("инкруст", 1, true) or lower:find("socket", 1, true)) then
      changed = true
      return ""
    end
    return hint
  end)
  if not changed then return text end

  -- Collapse separators left behind if several tooltip parts shared one line.
  local parts = {}
  for part in (result .. ";"):gmatch("(.-);") do
    part = part:gsub("^%s+", ""):gsub("%s+$", "")
    if part ~= "" then table.insert(parts, part) end
  end
  return table.concat(parts, "; ")
end

-- Parse an item link or item string.
-- 3.3.5 format: |cff9d9d9d|Hitem:itemId:enchantId:gem1:gem2:gem3:gem4:suffixId:uniqueId|h[Name]|h|r
-- gem1..gem4 are gem *enchantment* IDs, not gem item IDs.
function VE.ParseItemLink(link)
  if type(link) ~= "string" then return nil end
  local itemId, enchantId, g1, g2, g3, g4, suffixId, uniqueId =
    link:match("item:(%-?%d+):(%-?%d*):(%-?%d*):(%-?%d*):(%-?%d*):(%-?%d*):(%-?%d*):(%-?%d*)")
  if not itemId then
    itemId = link:match("item:(%d+)")
  end
  if not itemId then return nil end
  local info = {
    itemID = tonumber(itemId),
    enchantID = tonumber(enchantId) or 0,
    gemEnchants = { tonumber(g1) or 0, tonumber(g2) or 0, tonumber(g3) or 0, tonumber(g4) or 0 },
    suffixID = tonumber(suffixId) or 0,
    uniqueID = tonumber(uniqueId) or 0,
    name = link:match("%[(.-)%]"),
    link = link,
  }
  return info
end

function VE.ItemIDFromLink(link)
  local p = VE.ParseItemLink(link)
  return p and p.itemID or nil
end

-- Item info wrapper. Returns a table or nil.
function VE.GetItemInfoSafe(linkOrId)
  if not linkOrId then return nil end
  local name, link, quality, ilvl, reqLevel, itemType, subType, stackCount, equipLoc, texture, sellPrice =
    VE.Safe(GetItemInfo, linkOrId)
  if not name then
    local p = type(linkOrId) == "string" and VE.ParseItemLink(linkOrId) or nil
    return {
      name = p and p.name or nil,
      link = type(linkOrId) == "string" and linkOrId or nil,
    }
  end
  return {
    name = name, link = link, quality = quality, ilvl = ilvl, reqLevel = reqLevel,
    itemType = itemType, subType = subType, stackCount = stackCount, equipLoc = equipLoc,
    texture = texture, sellPrice = sellPrice,
  }
end

VE.QUALITY_NAMES = {
  [0] = "Poor", [1] = "Common", [2] = "Uncommon", [3] = "Rare",
  [4] = "Epic", [5] = "Legendary", [6] = "Artifact", [7] = "Heirloom",
}

function VE.QualityName(q)
  if q == nil then return nil end
  return VE.QUALITY_NAMES[q] or ("Quality " .. tostring(q))
end

function VE.FormatMoney(copper)
  copper = math.floor(tonumber(copper) or 0)
  local g = math.floor(copper / 10000)
  local s = math.floor((copper % 10000) / 100)
  local c = copper % 100
  return string.format("%dg %ds %dc", g, s, c)
end

function VE.FormatDuration(seconds)
  seconds = math.floor(tonumber(seconds) or 0)
  if seconds <= 0 then return "0m" end
  local d = math.floor(seconds / 86400)
  local h = math.floor((seconds % 86400) / 3600)
  local m = math.floor((seconds % 3600) / 60)
  local parts = {}
  if d > 0 then table.insert(parts, d .. "d") end
  if h > 0 then table.insert(parts, h .. "h") end
  if m > 0 or #parts == 0 then table.insert(parts, m .. "m") end
  return table.concat(parts, " ")
end

function VE.Timestamp(t)
  return date("%Y-%m-%d %H:%M:%S", t)
end

-- Saved variables -----------------------------------------------------------

local defaults = {
  button = nil, -- { point=, relPoint=, x=, y= }
  window = nil, -- { point=, relPoint=, x=, y= }
  bank = nil,   -- bank cache, see BankCache.lua
}

function VE.InitDB()
  if type(VibeExportDB) ~= "table" then
    VibeExportDB = {}
  end
  for k, v in pairs(defaults) do
    if VibeExportDB[k] == nil and v ~= nil then
      VibeExportDB[k] = v
    end
  end
  VE.db = VibeExportDB
  return VE.db
end

-- Event dispatch ------------------------------------------------------------

local handlers = {}

function VE.On(event, fn)
  handlers[event] = handlers[event] or {}
  table.insert(handlers[event], fn)
end

local eventFrame = CreateFrame("Frame", "VibeExportEventFrame")
eventFrame:SetScript("OnEvent", function(self, event, ...)
  local list = handlers[event]
  if not list then return end
  for _, fn in ipairs(list) do
    local ok, err = pcall(fn, event, ...)
    if not ok then
      VE.Print("|cffff4040Error in " .. tostring(event) .. ":|r " .. tostring(err))
    end
  end
end)

function VE.RegisterEvents()
  for event in pairs(handlers) do
    pcall(eventFrame.RegisterEvent, eventFrame, event)
  end
end

VE.eventFrame = eventFrame

VE.On("ADDON_LOADED", function(_, name)
  if name ~= ADDON_NAME then return end
  VE.InitDB()
end)

VE.On("PLAYER_LOGIN", function()
  VE.InitDB()
  if VE.UI and VE.UI.Init then
    VE.UI.Init()
  end
  if VE.Bank and VE.Bank.Init then
    VE.Bank.Init()
  end
  if RequestRaidInfo then
    pcall(RequestRaidInfo)
  end
end)

eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_LOGIN")

-- Slash commands ------------------------------------------------------------

SLASH_VIBEEXPORT1 = "/vibeexport"

SlashCmdList["VIBEEXPORT"] = function(msg)
  msg = (msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  if msg == "reset" then
    if VE.UI and VE.UI.ResetButton then VE.UI.ResetButton() end
  elseif msg == "help" then
    VE.Print("/vibeexport - open export window; /vibeexport reset - reset button position; /vibeexport bank - bank cache status; /vibeexport recipes - cached profession recipes; /vibeexport save - save full export for writing to file (written to disk on logout or /reload)")
  elseif msg == "bank" then
    local db = VE.InitDB()
    if db.bank and db.bank.updatedAt then
      VE.Print("Bank cache last updated: " .. VE.Timestamp(db.bank.updatedAt))
    else
      VE.Print("Bank has not been cached yet. Open the bank once.")
    end
  elseif msg == "save" then
    local ok, result = false, "file export unavailable"
    if VE.FileExport then ok, result = VE.FileExport.Save("manual") end
    if ok then
      VE.Print("Full export prepared for WTF/Account/<ACCOUNT>/SavedVariables/VibeExport.lua. WoW writes the file to disk on logout to character select, game exit, or /reload.")
    else
      VE.Print("Could not save export to file: " .. tostring(result))
    end
  elseif msg == "recipes" then
    local db = VE.InitDB()
    local names = {}
    if type(db.recipes) == "table" then
      for name, prof in pairs(db.recipes) do
        if type(prof) == "table" then table.insert(names, name) end
      end
    end
    table.sort(names)
    if #names == 0 then
      VE.Print("No profession recipes cached yet. Open each profession window once.")
    else
      VE.Print("Cached profession recipes:")
      for _, name in ipairs(names) do
        local prof = db.recipes[name]
        local line = "  " .. tostring(name) .. ": " .. tostring(prof.recipes and #prof.recipes or 0) .. " recipes"
        if prof.updatedAt then line = line .. ", cached " .. VE.Timestamp(prof.updatedAt) end
        if prof.filtered then line = line .. " (filters active: " .. tostring(prof.filtered) .. ")" end
        VE.Print(line)
      end
    end
  else
    if VE.UI and VE.UI.Toggle then VE.UI.Toggle() end
  end
end
