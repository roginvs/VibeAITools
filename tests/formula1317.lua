-- VibeAITools 0.13.17: buy missing enchanting formulas from the open merchant, then learn them.
dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(c, m) checks = checks + 1; if not c then fails = fails + 1; print("FAIL " .. m) end end

local clock = 1000
function GetTime() return clock end
MOCK.skills = { { name = "Наложение чар", rank = 110, max = 150 } }
MOCK.bags = { [0] = { slots = 16, { id = 6339, count = 1 } } }
MOCK.money = 100000
MOCK.load()
local VP = VibeProf
local EN = VP.Enchant
VP.Modes.Set("ench")
VP.InitDB().enchDEOff = true

MerchantFrame = MOCK.newRegion("frame", "MerchantFrame")
MerchantFrame:Hide()
local stock = { { id = 11039, price = 500 }, { id = 11101, price = 700 }, { id = 16217, price = 200000 },
  { id = 16221, price = 100 }, { id = 16243, price = 100 }, { id = 22563, price = 100 }, { id = 25848, price = 100 } }
function GetMerchantNumItems() return #stock end
function GetMerchantItemLink(i) local x = stock[i]; return x and ("|Hitem:" .. x.id .. ":0:0:0:0:0:0:0|h[x]|h") end
function GetMerchantItemInfo(i) local x = stock[i]; if x then return "f" .. x.id, "tex", x.price, 1, -1, 1, 1, nil end end
local bought = {}
function BuyMerchantItem(i, count)
  local x = stock[i]
  bought[#bought + 1] = x.id
  MOCK.money = MOCK.money - x.price * (count or 1)
  local b = MOCK.bags[0]
  b[#b + 1] = { id = x.id, count = 1 }
end
local logs = {}
local add = VP.Debug.Add
VP.Debug.Add = function(msg, ...) logs[#logs + 1] = msg; return add(msg, ...) end

local function plan()
  local p = EN.Build()
  p.bank[16221] = 1
  p.mail[16243] = 1
  p.transit[22563] = 1
  return p
end
VP.InitDB().recipes = VP.InitDB().recipes or {}
VP.InitDB().recipes.ench = VP.InitDB().recipes.ench or {}
VP.InitDB().recipes.ench[32665] = true -- 25848 already known

local d = EN.Decide(plan())
check(not d.label:find("иди к торговцу Дальрия", 1, true), "missing formula falls back: " .. tostring(d.label))
EN.Formulas.recordAH(11039, true)
d = EN.Decide(plan())
check(d.label:find("иди к торговцу Дальрия", 1, true) ~= nil, "vendor hint: " .. tostring(d.label))
check(d.label:find("Ясеневый лес 35.1, 52.1", 1, true) ~= nil, "vendor hint coordinates: " .. tostring(d.label))

VP.InitDB().enchFormulaPrices = { [11039] = 500 }
local byName = VP.Prices.ByName
VP.Prices.ByName = function(name) if name == EN.Name(11039) then return 100 end return byName(name) end
d = EN.Decide(plan())
check(not d.label:find("иди к торговцу Дальрия", 1, true), "cheaper AH keeps AH hint: " .. tostring(d.label))
VP.Prices.ByName = byName

MerchantFrame:Show()
d = EN.Decide(plan())
check(d.click == "enchformulabuy" and d.formula == 11039, "first formula: " .. tostring(d.click) .. " " .. tostring(d.formula))
EN.Perform(d)
EN.Perform(d) -- repeated click must not buy twice
check(#bought == 1, "one purchase only, got " .. #bought)

d = EN.Decide(plan())
check(d.click == "enchformulabuy" and d.formula == 11101, "second formula: " .. tostring(d.click) .. " " .. tostring(d.formula))
EN.Perform(d)
check(#bought == 2 and bought[2] == 11101, "second formula bought")

d = EN.Decide(plan())
check(d.click == "enchformula" and d.formula == 11039, "next click learns bought formula: " .. tostring(d.click) .. " " .. tostring(d.label))
EN.Perform(d)
check(EN.Knows(13419), "formula learned")
d = EN.Decide(plan())
check(d.click ~= "enchformulabuy", "no more purchases (unaffordable, owned, known skipped): " .. tostring(d.click))

local found = 0
for _, l in ipairs(logs) do if type(l) == "string" and l:find("формула куплена:", 1, true) then found = found + 1 end end
check(found == 2, "purchases logged: " .. found)

print(string.format("formula1317: %d checks, %d failed", checks, fails))
if fails > 0 then os.exit(1) end
