-- VibeProf 0.11.5: do not offer an enchant cast unless every reagent is in the bags now.
dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
local function has(s, sub) return type(s) == "string" and s:find(sub, 1, true) ~= nil end

MOCK.skills = { { name = "Наложение чар", rank = 14, max = 75 } }
MOCK.bags = { [0] = { slots = 16, { id = 6218, count = 1 } } }
MOCK.load()
local VP = VibeProf
local db = VP.InitDB()
db.workMode = "ench"
db.tab = "ench"

local eq = { [9] = { id = 37113, ench = 0, name = "Демонические тканые поручи", equipLoc = "INVTYPE_WRIST" } }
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

local bagCount = {}
function GetItemCount(id) return bagCount[id] or 0 end

-- Dust only in mail: must say pick up mail, not cast.
bagCount = {}
db.mail = { [10940] = 4 }
VP.Refresh()
local d = VP.decision
check(d and d.click ~= "enchown" and d.click ~= "enchenchant", "mail-only dust is not a cast: " .. tostring(d and d.click) .. " / " .. tostring(d and d.label))
check(d and has(d.label, "почт"), "mail-only dust says pick up mail: " .. tostring(d and d.label))

-- Dust nowhere: buy it, not cast.
db.mail = {}
VP.Refresh()
d = VP.decision
check(d and d.click ~= "enchown" and d.click ~= "enchenchant", "missing dust is not a cast: " .. tostring(d and d.click))
check(d and has(d.label, "Странная пыль"), "missing dust names the dust to buy: " .. tostring(d and d.label))

-- Dust in bags: own-gear cast is allowed.
bagCount[10940] = 3
MOCK.bags[0][2] = { id = 10940, count = 3 }
VP.Refresh()
d = VP.decision
check(d and (d.click == "enchown" or has(d.label, "Чарю")), "dust in bags allows the cast: " .. tostring(d and d.click) .. " / " .. tostring(d and d.label))

-- Game error about missing reagents replans.
bagCount[10940] = 0
MOCK.bags[0][2] = false
MOCK.fire("UI_ERROR_MESSAGE", "Не хватает реагентов")
VP.Refresh()
d = VP.decision
check(d and d.click ~= "enchown" and d.click ~= "enchenchant", "after reagent error the cast is not offered: " .. tostring(d and d.click) .. " / " .. tostring(d and d.label))

print(string.format("v1150: %d checks, %d failed", checks, fails))
if fails > 0 then os.exit(1) end
