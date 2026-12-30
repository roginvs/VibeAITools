-- Run from the repository root: lua5.1 tests/snapshot.lua
-- Checks that an invalid logout state never overwrites a good saved export.
dofile("tests/mock.lua")
function GetAddOnMetadata() return "0.5.0" end

local clock = 100
function GetTime() return clock end

local broken = false
local baseLevel, baseHealth, baseStat = UnitLevel, UnitHealthMax, UnitStat
local baseInv = GetInventoryItemLink
function UnitLevel(...) if broken then return 0 end return baseLevel(...) end
function UnitHealthMax(...) if broken then return 0 end return baseHealth(...) end
function UnitStat(...) if broken then return 0, 0, 0, 0 end return baseStat(...) end
function GetInventoryItemLink(...) if broken then return nil end return baseInv(...) end

for _, file in ipairs({ "Core.lua", "BankCache.lua", "RecipeCache.lua", "Collectors.lua", "Formatter.lua", "FileExport.lua" }) do
  assert(loadfile(file))()
end
local VE = VibeExport
local FE = VE.FileExport

local count, fails = 0, 0
local function check(cond, msg)
  count = count + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end

local function fire(event, ...)
  local f = VibeExportEventFrame
  f._scripts.OnEvent(f, event, ...)
end
local function tick(dt)
  clock = clock + dt
  local f = VibeExportSnapshotFrame
  if f._shown and f._scripts.OnUpdate then f._scripts.OnUpdate(f, dt) end
end
local function stored()
  local r = VibeExportExports and VibeExportExports["TestRealm"]
  return r and r["Тестик"]
end

fire("ADDON_LOADED", "VibeExport")
fire("PLAYER_LOGIN")
fire("PLAYER_ENTERING_WORLD")
check(FE.snapshot == nil, "no snapshot immediately on entering world")
tick(1)
check(FE.snapshot == nil, "no snapshot before the entering-world delay")
tick(3)
check(FE.snapshot ~= nil, "snapshot built after entering world")
check(FE.snapshot and FE.snapshot.text:find("Шлем доблести", 1, true) ~= nil, "snapshot contains gear")

-- Gear change marks dirty; rebuild is throttled.
local before = FE.snapshot
fire("PLAYER_EQUIPMENT_CHANGED", 1)
tick(0.5)
check(FE.snapshot == before, "rebuild throttled within interval")
tick(3)
check(FE.snapshot ~= before, "snapshot rebuilt after throttle interval")

-- Logout with broken APIs keeps the good snapshot.
local good = FE.snapshot.text
broken = true
check(not FE.IsStateValid(), "broken state detected invalid")
fire("PLAYER_LEAVING_WORLD")
fire("PLAYER_LOGOUT")
local s = stored()
check(s ~= nil, "export stored on logout")
check(s and s.text:find("Шлем доблести", 1, true) ~= nil, "logout kept gear from snapshot")
check(s and not s.text:find("\n%- Health: 0\n"), "logout export has non-zero health")
check(s and s.text:find("reason: logout/reload", 1, true) ~= nil, "saved line reason logout/reload")
check(s and s.saveReason == "logout/reload", "saveReason logout/reload")
local _, n = s.text:gsub("Saved to file:", "")
check(n == 1, "exactly one Saved to file line")
local exported = s.text:match("%- Exported: ([^\n]*)")
check(exported ~= nil, "Exported line present")

-- Manual save while broken does not overwrite.
local prevText = s.text
local ok = FE.Save("manual")
check(ok, "manual save while state invalid rewrites the last good snapshot")
check(stored().text:find("Шлем доблести", 1, true) ~= nil, "manual save while invalid kept snapshot gear")
prevText = stored().text

-- Direct Store of an invalid text is refused.
local badText = VE.Formatter.Generate()
check(badText:find("\n%- Health: 0\n") ~= nil, "generated text while broken is the empty export")
local ok2 = FE.Store(badText, {}, "logout/reload")
check(not ok2, "Store refuses invalid text")
check(stored().text == prevText, "stored export unchanged after invalid Store")
FE.snapshot = nil
local ok3 = FE.Save("manual")
check(not ok3, "manual save refused while invalid and no snapshot")
check(stored().text == prevText, "stored export unchanged after refused manual save")

-- Fresh session with no snapshot and broken state: previous export kept.
FE.snapshot = nil
fire("PLAYER_LOGOUT")
check(stored().text == prevText, "logout without snapshot keeps previous export")

-- Recover: state valid again, snapshot rebuilt, logout writes it.
broken = false
fire("PLAYER_ENTERING_WORLD")
tick(4)
check(FE.snapshot ~= nil, "snapshot rebuilt after re-entering world")
fire("PLAYER_LOGOUT")
check(stored().text:find("Шлем доблести", 1, true) ~= nil, "logout after recovery stores gear")

print(count .. " checks, " .. fails .. " failures")
os.exit(fails == 0 and 0 or 1)
