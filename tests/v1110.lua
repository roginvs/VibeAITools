-- VibeProf 0.11.1: own-gear enchant click must arm REPLACE_ENCHANT before the secure click.
local hooks = {}
function hooksecurefunc(name, fn)
  hooks[name] = hooks[name] or {}
  table.insert(hooks[name], fn)
end
local replaced = 0
function ReplaceEnchant() replaced = replaced + 1 end
function StaticPopup_Hide() end

dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
local function has(s, sub) return type(s) == "string" and s:find(sub, 1, true) ~= nil end
local clock = 7000
function GetTime() return clock end

MOCK.skills = { { name = "Наложение чар", rank = 14, max = 75 } }
MOCK.bags = { [0] = { slots = 16, { id = 6218, count = 1 }, { id = 10940, count = 12 } } }
MOCK.load()
local VP = VibeProf
local EN, UI = VP.Enchant, VP.UI
local db = VP.InitDB()
db.workMode = "ench"
db.tab = "ench"

local eq = {}
function GetInventoryItemLink(unit, slot)
  local it = eq[slot]
  if not it then return nil end
  return "|cff1eff00|Hitem:" .. it.id .. ":" .. (it.ench or 0) .. ":0:0:0:0:0:0:80|h[" .. it.name .. "]|h|r"
end
local baseGetItemInfo = GetItemInfo
function GetItemInfo(x)
  for _, it in pairs(eq) do
    if type(x) == "string" and x:find("item:" .. it.id .. ":", 1, true) then
      return it.name, x, 2, 20, 1, it.class or "Доспехи", it.sub or "Ткань", 1, it.equipLoc, "tex", 0
    end
  end
  return baseGetItemInfo(x)
end
local spellNames = { [7418] = "Чары для наручей - здоровье I" }
function GetSpellInfo(id) return spellNames[id] end

local function decide()
  local plan = EN.Build()
  return EN.Decide(plan), plan
end

local function showReplace()
  for _, fn in ipairs(hooks["StaticPopup_Show"] or {}) do fn("REPLACE_ENCHANT") end
end

check(hooks["StaticPopup_Show"] ~= nil, "REPLACE_ENCHANT hook installed")

-- Булкодевка: wrists already have enchant 924 (отражение I, spell 7428, known), route is 7418.
eq = { [9] = { id = 37113, ench = 41, name = "Демонические тканые поручи", equipLoc = "INVTYPE_WRIST" } }
local d = decide()
check(d and d.click == "enchown", "known existing enchant -> enchown: " .. tostring(d and d.click) .. " / " .. tostring(d and d.label))
check(d and d.replace == true, "existing enchant needs replace confirmation")
local macro, tBag, tSlot; if d then macro, tBag, tSlot = EN.Macro(d) end
check(macro and has(macro, "DoCast(7418)") and tBag == nil and tSlot == 9, "macro casts 7418 via TradeSkill and targets slot 9: " .. tostring(macro))
check(macro and #macro <= 255, "macro fits 255 chars")

-- Arming the secure button happens before the click, so the flag must be set there.
EN.autoReplace = nil
UI.CreateButton()
UI.UpdateSecure(d, VP.plan)
check(EN.autoReplace ~= nil, "UpdateSecure arms auto-confirm before the click")

-- The secure click shows REPLACE_ENCHANT before PostClick/Perform.
replaced = 0
showReplace()
check(replaced == 1, "replace popup shown by the secure click is confirmed automatically: " .. replaced)

-- Empty wrists: no replace flag.
eq[9].ench = 0
d = decide()
check(d and d.click == "enchown" and d.replace == false, "empty wrists -> enchown without replace")
UI.UpdateSecure(d, VP.plan)
check(EN.autoReplace == nil, "empty wrists do not arm replace confirmation")
replaced = 0
showReplace()
check(replaced == 0, "unrelated replace popup is not confirmed")

-- Leaving the own-gear action clears the flag.
eq[9].ench = 41
d = decide()
UI.UpdateSecure(d, VP.plan)
check(EN.autoReplace ~= nil, "re-armed for existing enchant")
UI.UpdateSecure({ click = "window", label = "x" }, VP.plan)
check(EN.autoReplace == nil, "switching away clears auto-confirm")

print(string.format("v1110: %d checks, %d failed", checks, fails))
if fails > 0 then os.exit(1) end
