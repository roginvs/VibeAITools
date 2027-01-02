dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
local function eq(a, b, msg) check(a == b, msg .. " (got " .. tostring(a) .. ", want " .. tostring(b) .. ")") end

for _, name in ipairs({ "AuctionFrame", "MerchantFrame", "MailFrame", "TradeSkillFrame" }) do
  _G[name] = MOCK.newRegion("frame", name)
  _G[name]:Hide()
end
MOCK.skills = { { name = "Ювелирное дело", rank = 450, max = 450 } }
MOCK.bags = { [0] = { slots = 20 } }
MOCK.load()
local VP = VibeProf
local E = VP.Earn
local prof = VP.professions.jc
local db = VP.InitDB()
local K = "WoW Circle 3.3.5a x1_Alliance"

eq(E.On(), false, "default mode is leveling")
eq(E.Batch(), 10, "default batch is 10 per cut"); eq(E.MaxStock(), 30, "default max stock is 30 per cut")
db.earnBatch = 3; db.earnMax = 3

-- Prices: Око Зула 121з.., cuts.
AUCTIONATOR_PRICE_DATABASE = { [K] = {
  ["Око Зула"] = 1210000, ["Насыщенное Око Зула"] = 2300000, ["Неизменное Око Зула"] = 2200000,
  ["Алый рубин"] = 464500, ["Изящный алый рубин"] = 830000,
  ["Абсолютная пыль"] = 49600, ["Осколок грез"] = 169000,
} }
AUCTIONATOR_MEAN_PRICE_DATABASE = { [K] = {
  ["Око Зула"] = { 1210000, 1249999, 1357500, 1485000, 1700000 },
  ["Насыщенное Око Зула"] = { 2300000 },
} }

local cut
for _, c in ipairs(VP.EarnCuts) do if c.name == "Насыщенное Око Зула" then cut = c end end
check(cut ~= nil, "cut data has Насыщенное Око Зула")
eq(cut.gem, 36934, "Насыщенное Око Зула is cut from Око Зула")
eq(cut.req, 450, "required skill 450")
eq(cut.design, 46899, "design id")
eq(cut.tokens, 4, "epic design costs 4 tokens")

-- Sell unit: 95% of conservative reference (min of median 2300000 and current 2300000).
eq(E.SellUnit(prof, cut.item), math.floor(2300000 * 0.95), "sell unit is 95% of reference")
-- Buy price of gem: max(median 1357500, current 1210000) = 1357500.
eq(E.BuyPrice(prof, 36934), 1357500, "buy price is the higher of median and current")
local profit, cost, info = E.CraftProfit(prof, cut, 0)
local expectNet = math.floor(2300000 * 0.95) * 0.95
eq(math.floor(profit), math.floor(expectNet - 1357500), "profit = sell*0.95 - deposit - gem cost")
check(E.Profitable(profit, cost), "profitable cut passes margin")
check(not E.Profitable(40000, 100000), "profit below 5g rejected")
check(not E.Profitable(60000, 1000000), "margin below 10% rejected")

-- Mode switch and plan.
db.recipes = { jc = { [cut.spell] = true } }
db.workMode = "earn"
check(E.On(), "earn mode on")
local plan = VP.Planner.Build("jc")
plan.skill = 450
local ep = E.Plan(plan)
eq(#ep.planned, 1, "one planned cut")
eq(ep.planned[1].cut.name, "Насыщенное Око Зула", "planned cut name")
eq(ep.planned[1].qty, 3, "planned quantity limited to 3")
VP.plan = VP.Planner.Build("jc"); VP.plan.skill = 450
eq(E.Need(prof, 36934), 3, "need 3 Око Зула")

-- Already posted own auctions reduce the quantity.
E.posted = { [cut.item] = 2 }
ep = E.Plan(plan)
eq(ep.planned[1].qty, 1, "posted auctions reduce planned quantity")
E.posted = { [cut.item] = 3 }
ep = E.Plan(plan)
eq(ep.planned[1].buyQty, 0, "capped item stays visible in rotation without new purchases")
E.posted = {}

-- Designs: unknown profitable cuts are suggested.
db.recipes.jc = {}
ep = E.Plan(plan)
local found = false
for _, r in ipairs(ep.designs) do if r.cut.spell == cut.spell then found = true end end
check(found, "unknown profitable cut is in design suggestions")
check(E.DesignWhere(cut):find("4", 1, true) ~= nil, "design source mentions token cost")

-- Skill too low: known cut is not planned.
db.recipes.jc = { [cut.spell] = true }
plan.skill = 335
ep = E.Plan(plan)
eq(#ep.planned, 0, "cut above current skill is not planned")
plan.skill = 450

-- Decision: not at AH -> go to auctioneer to buy gems.
db.workMode = "earn"
VP.Refresh()
local d = VP.decision
check(d and d.earn, "earn decision")
check(d and tostring(d.label):find("Око Зула", 1, true) ~= nil, "decision mentions Око Зула: " .. tostring(d and d.label))
local text = VP.UI.Instruction(d, VP.plan)
check(text:find("^Главное: ") ~= nil, "instruction starts with Главное: " .. tostring(text))
local lines = VP.Tooltip.BuildStable(d, VP.plan, 480)
local joined = table.concat(lines, "\n")
check(joined:find("Режим: зарабатывание", 1, true) ~= nil, "tooltip shows earn mode")
check(joined:find("Насыщенное Око Зула", 1, true) ~= nil, "tooltip lists planned cut")

-- Enchanting materials are sellable only in earn mode.
MOCK.bags = { [0] = { slots = 20, { id = 34054, count = 20 }, { id = 34052, count = 5 } } }
local stacks = E.EnchantingStacks()
eq(#stacks, 2, "two enchanting stacks in bags")
check(E.IsEarnSale(34054), "Абсолютная пыль is an earn sale")
local ah = E.SaleStacks(VP.Planner.Build("jc"), {})
eq(#ah, 2, "earn sale stacks include enchanting materials")
db.workMode = "level"
check(not E.IsEarnSale(34054), "leveling mode: enchanting materials are not earn sales")
VP.Refresh()
check(not (VP.decision and VP.decision.earn), "leveling mode decision is not earn")

-- Options button exists and toggles the mode, saving immediately.
VP.UI.CreateWindow()
local w = VP.UI.window
VP.UI.CreateOptions(w)
check(w.tabs and w.tabs.jc and w.tabs.earn and w.tabs.ench, "options has three tabs")
local function tabPlain(id)
  return (tostring(w.tabs[id]:GetText()):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end
eq(tabPlain("jc"), "Ювелирка", "tab title jc")
eq(tabPlain("earn"), "Зарабатывание", "tab title earn")
eq(tabPlain("ench"), "Наложение чар", "tab title ench")
db.workMode = "level"; db.tab = nil
w.tabs.earn:GetScript("OnClick")(w.tabs.earn)
eq(db.workMode, "earn", "earn tab switches to earn")
eq(VP.Modes.Current(), "earn", "current mode earn")
VP.UI.LayoutOptions(w)
VP.UI.RefreshSections()
w.tabs.jc:GetScript("OnClick")(w.tabs.jc)
eq(db.workMode, "level", "jc tab switches back to leveling")
eq(VP.Modes.Current(), "jc", "current mode jc")

print(checks .. " checks, " .. fails .. " failures")
