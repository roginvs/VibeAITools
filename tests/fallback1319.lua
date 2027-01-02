-- VibeAITools 0.13.19: unavailable formulas fall back to orange, then yellow recipes.
dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(c, m) checks = checks + 1; if not c then fails = fails + 1; print("FAIL " .. m) end end

local now = 1798600000
function time() return now end
MOCK.skills = { { name = "Наложение чар", rank = 110, max = 150 } }
MOCK.bags = { [0] = { slots = 16, { id = 6339, count = 1 }, { id = 4470, count = 20 }, { id = 10939, count = 20 } } }
MOCK.money = 1000000
function GetItemCount(id)
  local count = 0
  for _, b in ipairs({ MOCK.bags[0] }) do
    for _, x in ipairs(b) do if x.id == id then count = count + (x.count or 1) end end
  end
  return count
end
MOCK.load()
local VP = VibeProf
local EN = VP.Enchant
VP.Modes.Set("ench")
local db = VP.InitDB()
db.enchDEOff = true
db.enchOwnGear = true
db.recipes = db.recipes or {}
db.recipes.ench = { [14807] = true, [7457] = true }

MerchantFrame = MOCK.newRegion("frame", "MerchantFrame")
MerchantFrame:Hide()
local stock = { { id = 11039, price = 500, available = 0 } }
function GetMerchantNumItems() return #stock end
function GetMerchantItemLink(i) local x = stock[i]; return x and ("|Hitem:" .. x.id .. ":0:0:0:0:0:0:0|h[x]|h") end
function GetMerchantItemInfo(i) local x = stock[i]; if x then return "f" .. x.id, "tex", x.price, 1, x.available, 1, 1, nil end end
local baseUnitName = UnitName
function UnitName(unit) if unit == "npc" then return "Дальрия" end if baseUnitName then return baseUnitName(unit) end end

local function current()
  local p = EN.Build()
  return p, EN.Decide(p)
end

-- Works away from the vendor, without a previous visit.
local p, d = current()
check(p.spell == 14807 and p.formulaFallback ~= nil, "110: yellow Greater Magic Wand, got " .. tostring(p.spell) .. " " .. tostring(d.label))
check(not tostring(d.label):find("купи у Дальрии", 1, true), "does not require visiting vendor: " .. tostring(d.label))

VP.Auction.unavailable = VP.Auction.unavailable or {}
VP.Auction.unavailable[11039] = { reason = "empty" }
EN.Formulas.recordAH(11039, false)
MerchantFrame:Show()
MOCK.fire("MERCHANT_SHOW")
p, d = current()
local saved = VibeAIToolsDB.enchFormulaSoldOut and VibeAIToolsDB.enchFormulaSoldOut[11039]
check(saved and saved.id == 11039 and saved.npc == "Дальрия" and saved.at == now, "sold-out formula saved per character")
check(p.spell == 14807, "sold-out vendor uses fallback: " .. tostring(p.spell))
local tip = EN.CacheTooltip(p, d)
check(tip.formulaNote == "формула 11039 распродана — докупи позже у Дальрии, если появится", "tooltip note: " .. tostring(tip.formulaNote))

-- /reload: session state disappears, SavedVariables remain.
MerchantFrame:Hide()
MOCK.fire("MERCHANT_SHOW")
VP.Auction.unavailable = {}
p, d = current()
check(p.spell == 14807 and EN.Formulas.sold(11039) ~= nil, "fallback and sold-out state survive reload")
now = now + 3601
p, d = current()
check(EN.Formulas.sold(11039) == nil, "sold-out state expires after 60 minutes")
check(p.spell == 14807, "expired sold-out state still does not block")
tip = EN.CacheTooltip(p, d)
check(tostring(tip.formulaNote):find("по желанию", 1, true) ~= nil, "expired state only adds optional note: " .. tostring(tip.formulaNote))

-- Orange known recipe from the trade window wins over yellow.
db.enchColours = { [7779] = { c = "orange", s = 110 } }
db.recipes.ench[7779] = true
p = current()
check(p.spell == 7779, "orange live colour preferred, got " .. tostring(p.spell))
VP.Auction.unavailable[10940] = { reason = "empty" }
p = current()
check(p.spell == 14807, "orange recipe without available materials skipped, got " .. tostring(p.spell))
VP.Auction.unavailable[10940] = nil
db.enchColours = nil
db.recipes.ench[7779] = nil

-- Next trainer recipe once learnable and orange.
MOCK.skills[1].rank = 130
MOCK.skills[1].max = 225
p, d = current()
check(p.spell == 13501, "130: learn orange trainer recipe, got " .. tostring(p.spell) .. " " .. tostring(d.label))
check(tostring(d.label):find("иди к Налтанису (Даларан) и открой его окно — я выучу", 1, true) ~= nil, "trainer hint: " .. tostring(d.label))
check(tostring(d.label):find("39.1, 39.8", 1, true) ~= nil, "trainer coordinates: " .. tostring(d.label))

MOCK.skills[1].rank = 110
-- Last AH scan found the formula: keep the auction path.
EN.Formulas.recordAH(11039, true)
p = current()
check(p.spell == 13419, "AH availability keeps original formula step, got " .. tostring(p.spell))
EN.Formulas.recordAH(11039, false)

-- Formula owned in bank or mail.
p = EN.Build()
local prof = EN.Prof()
check(p.spell == 14807, "unavailable AH uses fallback")
local oldBank = db.bank
local oldInbox = VP.Mail.InboxCounts
for _, place in ipairs({ "bank", "mail" }) do
  db.bank = place == "bank" and { updatedAt = now, items = { [11039] = 1 } } or nil
  VP.Mail.InboxCounts = function() return place == "mail" and { [11039] = 1 } or {} end
  p = EN.Build()
  check(p.spell == 13419, "formula in " .. place .. " keeps original step, got " .. tostring(p.spell))
end
db.bank, VP.Mail.InboxCounts = oldBank, oldInbox

-- Vendor has stock again: buy the formula.
stock[1].available = 1
MerchantFrame:Show()
MOCK.fire("MERCHANT_SHOW")
p, d = current()
check(p.spell == 13419 and d.click == "enchformulabuy" and d.formula == 11039, "restocked vendor sells formula: " .. tostring(d.label))
check(EN.Formulas.saved(11039) == nil, "restock clears saved sold-out state")

-- Learned formula returns to the route.
MerchantFrame:Hide()
db.recipes.ench[13419] = true
p = current()
check(p.spell == 13419 and not p.formulaFallback, "known formula recipe uses normal route")

print(string.format("fallback1319: %d checks, %d failed", checks, fails))
if fails > 0 then os.exit(1) end
