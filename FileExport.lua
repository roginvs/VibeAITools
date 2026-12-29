-- VibeExport - FileExport
-- Keeps the latest full Markdown export of every character in the account-wide
-- SavedVariables table VibeExportExports. WoW 3.3.5a writes this table to
-- WTF/Account/<ACCOUNT>/SavedVariables/VibeExport.lua only on logout, exit or /reload.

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
  if type(level) == "number" then known.level = level end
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

-- Store already generated text. Returns success, and either the stored text or an error.
function FE.Store(text, errors, reason)
  if not nonEmpty(text) then return false, "empty export" end
  local id = identity()
  if not nonEmpty(id.name) or not nonEmpty(id.realm) then
    return false, "character name or realm unavailable"
  end
  if type(VibeExportExports) ~= "table" then
    VibeExportExports = {}
  end
  if type(VibeExportExports[id.realm]) ~= "table" then
    VibeExportExports[id.realm] = {}
  end

  local previous = VibeExportExports[id.realm][id.name]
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
  local startPos, endPos = saved:find("\n%- Exported: [^\n]*")
  if startPos then
    saved = saved:sub(1, endPos) .. "\n" .. savedLine .. saved:sub(endPos + 1)
  else
    local _, titleEnd = saved:find("^[^\n]*\n")
    titleEnd = titleEnd or 0
    saved = saved:sub(1, titleEnd) .. savedLine .. "\n" .. saved:sub(titleEnd + 1)
  end

  VibeExportExports[id.realm][id.name] = {
    text = saved,
    exportedAt = now,
    exportedAtText = nowText,
    saveReason = reason,
    class = id.class,
    classToken = id.classToken,
    level = id.level,
    addonVersion = VE.version,
    errors = (#errorList > 0) and errorList or nil,
  }
  return true, saved
end

-- Generate and store the full export. Never throws.
function FE.Save(reason)
  local ok, stored, result = pcall(function()
    identity()
    local text, errors = VE.Formatter.Generate()
    return FE.Store(text, errors, reason)
  end)
  if not ok then return false, stored end
  return stored, result
end

VE.On("PLAYER_LOGIN", function()
  if type(VibeExportExports) ~= "table" then
    VibeExportExports = {}
  end
  pcall(identity)
end)

VE.On("PLAYER_ENTERING_WORLD", function()
  pcall(identity)
end)

VE.On("PLAYER_LEAVING_WORLD", function()
  VE.FileExport.Save("leaving world")
end)

VE.On("PLAYER_LOGOUT", function()
  local ok, err = VE.FileExport.Save("logout/reload")
  if not ok then
    VE.Print("Could not save export to file: " .. tostring(err))
  end
end)

for _, ev in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_LEAVING_WORLD", "PLAYER_LOGOUT" }) do
  pcall(VE.eventFrame.RegisterEvent, VE.eventFrame, ev)
end
