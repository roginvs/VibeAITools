-- VibeAITools 0.13.12: leveling prefers an available orange recipe over a yellow route step,
-- and the enchanting tooltip does not crash on multi-return GetTrainerServiceCost.
dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end

MOCK.skills = { { name = "Наложение чар", rank = 88, max = 150 } }
MOCK.bags = { [0] = { slots = 16, { id = 6218, count = 1 }, { id = 10940, count = 40 } } }
MOCK.money = 50000000
MOCK.load()
local VP = VibeProf
local EN = VP.Enchant
local db = VP.InitDB()
db.workMode = "ench"
db.tab = "ench"
db.enchOwnGear = true
db.enchBuyGreensOff = true

local eq = { [9] = { id = 37113, ench = 41, name = "Зачумленные наручи", equipLoc = "INVTYPE_WRIST" } }
function GetInventoryItemLink(unit, slot)
  local it = eq[slot]
  if not it then return nil end
  return "|cff1eff00|Hitem:" .. it.id .. ":" .. (it.ench or 0) .. ":0:0:0:0:0:0:80|h[" .. it.name .. "]|h|r"
end
local baseGetItemInfo = GetItemInfo
function GetItemInfo(x)
  for _, it in pairs(eq) do
    if type(x) == "string" and x:find("item:" .. it.id .. ":", 1, true) then
      return it.name, x, 2, 20, 1, "Доспехи", "Ткань", 1, it.equipLoc, "tex", 0
    end
  end
  return baseGetItemInfo(x)
end
function GetItemCount(id)
  if id == 10940 then return 40 end
  if id == 6218 then return 1 end
  return 0
end

-- Export snapshot of the owl at skill 88: several orange recipes known.
VibeAIToolsExportDB = { recipes = { ["Наложение чар"] = { rank = 88, maxRank = 150, recipes = {
  { spellID = 7771, difficulty = "optimal" },
  { spellID = 7748, difficulty = "optimal" },
  { spellID = 7457, difficulty = "optimal" },
  { spellID = 7454, difficulty = "optimal" },
  { spellID = 7426, difficulty = "optimal" },
  { spellID = 7428, difficulty = "medium" },
  { spellID = 7418, difficulty = "medium" },
  { spellID = 14807, difficulty = "optimal" },
} } } }
db.scrollKnown = { [7428] = true, [7418] = true, [7420] = true, [7457] = true, [7426] = true, [7454] = true, [7748] = true }
db.recipes = { ench = { [7457] = true, [14807] = true } }

VP.Refresh()
local p, d = VP.plan, VP.decision
check(p.spell == 7457, "skill 88: orange 7457 preferred over yellow 7418, got " .. tostring(p.spell))
check(d.spell == 7457, "decision uses orange recipe, got " .. tostring(d.spell) .. " click=" .. tostring(d.click) .. " " .. tostring(d.label))
check(d.click == "enchown", "orange bracer enchant goes on own bracers, got " .. tostring(d.click))

-- No known orange: yellow route step stays.
VibeAIToolsExportDB = nil
db.enchColours = nil
db.scrollKnown = { [7418] = true }
db.recipes = { ench = {} }
VP.Refresh()
p, d = VP.plan, VP.decision
check(p.spell == 7418, "without orange recipe the yellow route step stays, got " .. tostring(p.spell))

-- Orange known but its mats cannot be obtained (no gold, price known): keep yellow.
VibeAIToolsExportDB = { recipes = { ["Наложение чар"] = { rank = 88, recipes = { { spellID = 7457, difficulty = "optimal" } } } } }
db.enchColours = nil
db.recipes = { ench = { [7457] = true } }
MOCK.bags[0] = { slots = 16, { id = 6218, count = 1 } }
function GetItemCount(id) if id == 6218 then return 1 end return 0 end
MOCK.money = 0
local oldRef = VP.Auction.Reference
VP.Auction.Reference = function() return 1000 end
VP.Refresh()
p = VP.plan
-- print("dbg bags", p.bags[10940], "bank", p.bank[10940], "money", GetMoney and GetMoney(), "ref", VP.Auction.Reference(p.prof,10940), "price", VP.Prices and VP.Prices.ByID and VP.Prices.ByID(p.prof,10940))
check(p.spell == 7418, "orange without affordable mats is not chosen, got " .. tostring(p.spell))
VP.Auction.Reference = oldRef
MOCK.money = 50000000

-- Tooltip: trainer cost returning a second value must not raise "base out of range".
ClassTrainerFrame = MOCK.newRegion("frame", "ClassTrainerFrame")
ClassTrainerFrame:Show()
function GetNumTrainerServices() return 1 end
function GetTrainerServiceInfo(i) return "Наложение чар", "available" end
function GetTrainerServiceCost(i) return 100, 0 end
local plan = EN.Build()
plan.enchTip = nil
local ok, err = pcall(EN.CacheTooltip, plan, {})
check(ok, "CacheTooltip with multi-return trainer cost: " .. tostring(err))

if fails == 0 then print("OK ench_orange1312: " .. checks .. " checks") else print("FAILED " .. fails) os.exit(1) end
