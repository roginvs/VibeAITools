-- VibeAITools 0.13.15: enchanter-crafted wands (green, non-disenchantable) are not DE candidates
-- and go to the vendor in leveling mode; the game's "cannot be disenchanted" error blacklists the item.
dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(c, m) checks = checks + 1; if not c then fails = fails + 1; print("FAIL " .. m) end end

local items = {
  [11288] = { name = "Большой магический жезл", q = 2, ilvl = 23, req = 13, loc = "INVTYPE_RANGEDRIGHT", class = "Оружие", price = 500 },
  [11287] = { name = "Малый магический жезл", q = 2, ilvl = 15, req = 5, loc = "INVTYPE_RANGEDRIGHT", class = "Оружие", price = 200 },
  [6218] = { name = "Рунический медный жезл", q = 1, ilvl = 5, req = 0, loc = "", class = "Хозяйственные товары", price = 10 },
  [6338] = { name = "Серебряный жезл", q = 1, ilvl = 10, req = 0, loc = "", class = "Хозяйственные товары", price = 10 },
  [990101] = { name = "Зеленые перчатки", q = 2, ilvl = 22, req = 12, loc = "INVTYPE_HAND", class = "Доспехи", price = 100 },
  [990102] = { name = "Белый посох", q = 1, ilvl = 20, req = 10, loc = "INVTYPE_2HWEAPON", class = "Оружие", price = 100 },
  [990103] = { name = "Странная зеленая вещь", q = 2, ilvl = 22, req = 12, loc = "INVTYPE_FEET", class = "Доспехи", price = 100 },
}
local function link(id) return "|cff1eff00|Hitem:" .. id .. ":0:0:0:0:0:0:0|h[x]|h|r" end
function GetItemInfo(x)
  local id = type(x) == "string" and tonumber(x:match("item:(%d+)")) or x
  local it = items[id]
  if not it then return MOCK.itemNames[id] end
  return it.name, link(id), it.q, it.ilvl, it.req, it.class, "", 1, it.loc, "tex", it.price
end
function GetInventoryItemLink() return nil end
function UnitLevel() return 80 end
local clock = 5000
function GetTime() return clock end

MOCK.skills = { { name = "Наложение чар", rank = 90, max = 150 } }
MOCK.bags = { [0] = { slots = 16 } }
MOCK.load()
local VP = VibeProf
local EN = VP.Enchant
VP.Modes.Set("ench")
local d = VP.InitDB()
d.workMode = "ench"; d.tab = "ench"
d.enchDEConfirmed = true

local function set(...)
  MOCK.bags[0] = { slots = 16 }
  for i = 1, select("#", ...) do MOCK.bags[0][i] = { id = select(i, ...), count = 1 } end
end
local function cands()
  local out = {}
  for _, c in ipairs(EN.DisenchantCandidates(EN.Build())) do out[c.id] = c end
  return out
end

set(11288, 11287, 6218, 6338, 990101, 990102)
local c = cands()
check(c[990101] ~= nil, "ordinary green gear is still a DE candidate")
check(not c[11288], "Большой магический жезл 11288 is not a DE candidate")
check(not c[11287], "Малый магический жезл 11287 is not a DE candidate")
check(not c[6218] and not c[6338], "enchanting rods are not DE candidates")
check(not c[990102], "white item is not a DE candidate")

local dec = EN.Decide(EN.Build())
check(dec.click == "enchde" and dec.cand and dec.cand.id == 990101, "decision disenchants the green gloves: " .. tostring(dec.click) .. " " .. tostring(dec.cand and dec.cand.id))

-- Unknown non-disenchantable item: game error blacklists it and the next candidate is chosen.
set(990103, 990101)
dec = EN.Decide(EN.Build())
check(dec.cand and dec.cand.id == 990103, "first candidate is 990103: " .. tostring(dec.cand and dec.cand.id))
EN.Macro(dec)
MOCK.fire("UI_ERROR_MESSAGE", "Этот предмет нельзя распылить")
local fired = true
check(fired, "UI_ERROR_MESSAGE delivered")
check(d.deBlocked and d.deBlocked[990103], "refused item is blacklisted")
c = cands()
check(not c[990103] and c[990101], "blacklisted item skipped, next candidate remains")

-- Vendor list in leveling: wands and blacklisted items, never rods.
local ench = VP.professions.ench
local prods = VP.Sell.Products(ench)
check(prods[11288] and prods[11287], "crafted wands are leveling vendor products")
check(prods[990103], "blacklisted DE item is a vendor product")
check(not prods[6218] and not prods[6338], "rods are never vendor products")
set(11288, 6218, 990103)
local plan = EN.Build()
local list = VP.Sell.VendorList(plan)
local seen = {}
for _, e in ipairs(list) do seen[e.id] = true end
check(seen[11288], "vendor list contains Большой магический жезл")
check(seen[990103], "vendor list contains blacklisted item")
check(not seen[6218], "vendor list has no rod")

-- Macro follows the candidate if bags were sorted.
set(990101)
dec = EN.Decide(EN.Build())
MOCK.bags[0][1] = { id = 11288, count = 1 }
MOCK.bags[0][4] = { id = 990101, count = 1 }
local macro = EN.Macro(dec)
check(type(macro) == "string" and macro:find("/use 0 4", 1, true) ~= nil, "macro targets the moved candidate, not the wand: " .. tostring(macro))

print(string.format("de1315: %d checks, %d failed", checks, fails))
if fails > 0 then os.exit(1) end
