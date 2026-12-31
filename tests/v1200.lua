-- VibeProf 0.12.0: checkboxes, emblem controls, professions in earn mode, scrolls, cooking.
dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
local function has(s, sub) return type(s) == "string" and s:find(sub, 1, true) ~= nil end

MOCK.skills = {}
MOCK.bags = { [0] = { slots = 16 } }
MOCK.load()
local VP = VibeProf
local UI = VP.UI
local db = VP.InitDB()
UI.ShowWindow()
local f = UI.window

local function click(w) local fn = w:GetScript("OnClick"); fn(w) end

-- Checkboxes exist and mirror db.
UI.SelectTab("general")
check(f.sellFirstToggle and f.sellFirstToggle.isCheck, "sellFirst is a checkbox")
check(f.sellPriceMode and f.sellPriceMode.isCheck, "sell price mode is a checkbox")
check(f.sellToggle and f.sellToggle.isCheck, "sell AH is a checkbox")
check(f.bagToggle and f.bagToggle.isCheck, "bag sorting is a checkbox")
check(f.bagEvictToggle and f.bagEvictToggle.isCheck, "evict is a checkbox")
check(f.sellKeepToggle and f.sellKeepToggle.isCheck, "keep is a checkbox")
local before = VP.Sell.SellFirst()
click(f.sellFirstToggle)
check(VP.Sell.SellFirst() == not before, "sellFirst checkbox toggles db")
check(f.sellFirstToggle:GetChecked() == VP.Sell.SellFirst(), "sellFirst checkbox shows db")
local pm = VP.Auction.SellPriceMode()
click(f.sellPriceMode)
check(VP.Auction.SellPriceMode() ~= pm, "price mode checkbox toggles db")

UI.SelectTab("earn")
check(f.emblemToggle.isCheck, "emblems is a checkbox")
check(not f.emblemMinus:IsShown(), "emblem reserve hidden while emblems off")
if not VP.Emblem.Enabled() then click(f.emblemToggle) end
check(VP.Emblem.Enabled(), "emblem checkbox enables emblems")
UI.LayoutOptions(f)
check(f.emblemMinus:IsShown() and f.emblemReserveLabel:IsShown(), "emblem reserve shown while emblems on")
click(f.emblemToggle)
UI.LayoutOptions(f)
check(not VP.Emblem.Enabled() and not f.emblemMinus:IsShown() and not f.emblemReserveLabel:IsShown(), "emblem reserve hidden again")

-- No professions: earn does not mention cuts or designs.
db.tab = "earn"; db.workMode = "earn"
VP.Refresh()
local label = tostring(VP.decision and VP.decision.label)
check(not has(label, "огран") and not has(label, "эскиз"), "no-profession earn has no JC text: " .. label)
local lines = table.concat(VP.Earn.TooltipLines(VP.plan), "\n")
check(not has(lines, "эскиз") and not has(lines, "Прибыльных огранок"), "no-profession tooltip has no JC text: " .. lines)

db.tab = "jc"; db.workMode = "level"
VP.Refresh()
check(has(VP.decision.label, "У персонажа нет ювелирного дела"), "JC tab says no jewelcrafting: " .. tostring(VP.decision.label))
db.tab = "ench"
VP.Refresh()
check(has(VP.decision.label, "У персонажа нет наложения чар"), "ench tab says no enchanting: " .. tostring(VP.decision.label))

-- Enchanting scrolls: known recipe, profitable.
MOCK.skills = { { name = "Наложение чар", rank = 450, max = 450 } }
db.scrollKnown = { [7418] = true }
db.tab = "earn"; db.workMode = "earn"
AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = {
  ["Свиток чар для наручей - здоровье"] = 500000,
  ["Странная пыль"] = 100,
  ["Материал для свитка брони"] = 100,
} }
check(VP.ScrollEarn.HasEnchanting(), "enchanting detected")
check(VP.ScrollEarn.Enabled(), "scroll earning default on with enchanting")
local best = VP.ScrollEarn.Best()
check(best and best.spell == 7418, "profitable scroll planned: " .. tostring(best and best.scroll.name) .. " profit " .. tostring(best and best.profit))
VP.ScrollEarn.SetEnabled(false)
check(VP.ScrollEarn.Decide(VP.plan) == nil, "scroll checkbox off disables scroll earning")
VP.ScrollEarn.SetEnabled(true)
VP.Refresh()
check(VP.decision and has(VP.decision.label, "Свиток чар для наручей - здоровье"), "earn decision offers scroll step: " .. tostring(VP.decision and VP.decision.label))

-- Cooking only when the character has cooking.
check(not VP.Cook.HasCooking(), "no cooking")
check(not VP.Cook.Enabled(), "cooking earning off without cooking")
MOCK.skills = { { name = "Кулинария", rank = 300, max = 300 } }
check(VP.Cook.HasCooking() and VP.Cook.Enabled(), "cooking detected, default on")

print(string.format("v1200: %d checks, %d failed", checks, fails))
if fails > 0 then os.exit(1) end
print(VP.ScrollEarn.Knows(7418), VP.Prices.ByName("Свиток чар для наручей - здоровье"), VP.Safe(GetItemInfo, 38679))
local ev = VP.ScrollEarn.Evaluate(7418)
print(ev and ev.profit)
