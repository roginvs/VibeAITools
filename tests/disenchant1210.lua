-- VibeProf 0.12.10: unnecessary green, blue and epic gear is offered for disenchanting.
dofile("tests/mock.lua")
local checks = 0
local function check(c, m) checks = checks + 1; if not c then print("FAIL " .. m) end end

local items = {}
local function item(id, quality, ilvl, req, loc, class)
  items[id] = { name = "Вещь" .. id, q = quality, ilvl = ilvl, req = req or 0, loc = loc or "INVTYPE_CHEST", class = class or "Доспехи" }
end
item(990001, 2, 160, 70)
item(990002, 3, 170, 70)
item(990003, 4, 150, 70)
item(990004, 4, 180, 80)
item(990005, 3, 185, 80)
item(990006, 3, 190, 80)
item(990007, 4, 220, 70)
item(990008, 3, 170, 70)
item(990009, 3, 170, 70)
item(990010, 3, 170, 70)
item(990011, 3, 170, 70)
item(990012, 4, 264, 70)
item(990013, 4, 245, 80)
item(990014, 3, 170, 70, "", "Расходуемые")
item(990015, 3, 170, 70)

local function link(id) return "|cffffffff|Hitem:" .. id .. ":0:0:0:0:0:0:0|h[x]|h|r" end
function GetItemInfo(x)
  local id = type(x) == "string" and tonumber(x:match("item:(%d+)")) or x
  local it = items[id]
  if not it then return MOCK.itemNames[id] end
  return it.name, link(id), it.q, it.ilvl, it.req, it.class, "", 1, it.loc, "tex", 0
end
local equipped = {}
function GetInventoryItemLink(_, slot) return equipped[slot] and link(equipped[slot]) end
function UnitLevel() return 80 end
Outfitter = { ItemIsInOutfit = function(_, l) return l and l:find("item:990009:", 1, true) ~= nil end }

MOCK.skills = { { name = "Наложение чар", rank = 360, max = 375 } }
MOCK.bags = { [0] = { { id = 6218, count = 1 } } }
MOCK.load()
local VP = VibeProf
local EN = VP.Enchant
VP.Modes.Set("ench")
VP.SellRules.TooltipLines = function(bag, slot)
  local it = MOCK.bags[bag] and MOCK.bags[bag][slot]
  if it and it.id == 990011 then return { "Вещь990011", "Предмет для задания" } end
  return { "Вещь" }
end
local function set(...)
  MOCK.bags[0] = { { id = 6218, count = 1 } }
  for i = 1, select("#", ...) do
    local id = select(i, ...)
    MOCK.bags[0][#MOCK.bags[0] + 1] = { id = id, count = 1 }
  end
end
local function candidates()
  local out = {}
  for _, c in ipairs(EN.DisenchantCandidates(EN.Build())) do out[c.id] = c end
  return out
end
local d = VP.InitDB()
d.sellKeep = { [990010] = true }
equipped = { [5] = 990006, [15] = 990008 }
-- 990005 is level 80 and worse than equipped 990006.
set(990001, 990002, 990003, 990004, 990005, 990007, 990008, 990009, 990010, 990011)
local c = candidates()
check(c[990001] and c[990002] and c[990003], "unnecessary green, blue and epic gear")
check(not c[990004], "epic requiring level 80 is protected")
check(c[990005] ~= nil, "level 80 blue no better than equipped item")
check(not c[990007], "skill too high for item")
check(not c[990008], "equipped item protected")
check(not c[990009], "Outfitter item protected")
check(not c[990010], "do-not-sell item protected")
check(not c[990011], "quest item protected")
set(990006, 990012, 990013, 990014)
c = candidates()
check(not c[990006], "duplicate equipped item protected")
check(not c[990014], "consumable ignored")
items[990006].req = 80
set(990015)
c = candidates()
check(c[990015] ~= nil, "single blue candidate")
items[990015].req = 80
items[990015].ilvl = 200
check(not candidates()[990015], "level 80 upgrade preserved")
items[990015].req = 70
items[990015].ilvl = 170

set(990002)
local dec = EN.Decide(EN.Build())
check(dec.click == "enchdeconfirm", "first disenchant asks confirmation: " .. tostring(dec.click) .. " " .. tostring(dec.label))
check(tostring(dec.label):find("я распылю Вещь990002 x1: уровень 70, тебе не нужна", 1, true) ~= nil, "hint names item and reason")
EN.Perform(dec)
dec = EN.Decide(EN.Build())
check(dec.click == "enchde", "confirmed disenchant")
local macro = EN.Macro(dec)
check(type(macro) == "string" and macro:find("\n/use 0 2", 1, true) ~= nil, "secure disenchant macro unchanged")

local UI = VP.UI
UI.Init(); UI.ShowWindow(); UI.SelectTab("ench"); VP.Refresh()
local f = UI.window
check(f.deBlueToggle and f.deBlueToggle:GetChecked(), "blue checkbox defaults on")
check(f.deEpicToggle and f.deEpicToggle:GetChecked(), "epic checkbox defaults on")
set(990001, 990002, 990003)
f.deBlueToggle:GetScript("OnClick")(f.deBlueToggle)
f.deEpicToggle:GetScript("OnClick")(f.deEpicToggle)
c = candidates()
check(c[990001] and not c[990002] and not c[990003], "checkboxes disable blue and epic disenchanting")
print(checks .. " checks")
