dofile("tests/mock.lua")
local checks = 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then error("FAIL " .. msg, 2) end
end
MOCK.skills = { { name = "Ювелирное дело", rank = 450, max = 450 } }
MOCK.bags = { [0] = { slots = 20 } }
MOCK.load()
local VP = VibeProf
local E = VP.Earn
local prof = VP.professions.jc
local db = VP.InitDB()
local K = "WoW Circle 3.3.5a x1_Alliance"
db.recipes = { jc = {} }
db.workMode = "earn"
local byName = {}
for _, c in ipairs(VP.EarnCuts) do byName[c.name] = c end
local a = byName["Ясный багровый рубин"]
local b = byName["Насыщенное Око Зула"]
local c = byName["Рунический багровый рубин"]
local d = byName["Рельефный багровый рубин"]
E.AllCuts = function() return { a, b, c, d } end
VP.Sell.Deposit = function() return 0 end
local known = {}
E.Knows = function(_, spell) return known[spell] == true end
AUCTIONATOR_MEAN_PRICE_DATABASE = {}
AUCTIONATOR_PRICE_DATABASE = { [K] = {
  ["Багровый рубин"] = 1000000,
  [a.name] = 1300000,
  [b.name] = 900000,
  ["Око Зула"] = 400000,
  [c.name] = 800000,
  [d.name] = 0,
  ["Око дракона"] = 2000000,
} }
local prices = AUCTIONATOR_PRICE_DATABASE[K]
prices[d.name] = E.NetSale(d.item, E.SellUnit(prof, d.item) or 1)
prices[d.name] = nil
-- Exactly zero profit is injected separately below.
local plan = VP.Planner.Build("jc")
plan.skill = 450
plan.owned = { [a.gem] = 5 }
local function net(cut) return E.NetSale(cut.item, E.SellUnit(prof, cut.item)) end
local ap, ac = E.CraftProfit(prof, a, 5)
check(ap == net(a) - 1000000 and ac == 1000000, "owned raw gem is subtracted at market value")
check(E.CraftProfit(prof, a, 0) == ap, "owned and purchased raw gems give the same profit")

local ep = E.Plan(plan)
check(#ep.designs == 2, "loss-making design hidden: " .. #ep.designs)
check(ep.designs[1].cut == b and ep.designs[2].cut == a, "designs ranked by profit after raw cost")

local function tooltip(e)
  plan.earn = e
  return table.concat(E.TooltipLines(plan), "\n")
end
AUCTIONATOR_LAST_SCAN_TIME = time() - 2 * 86400
local text = tooltip(ep)
local n = math.ceil(a.tokens * 2000000 / ap)
check(text:find("окупится за ~" .. n .. " огранок", 1, true), "payback shown: " .. text)
check(text:find("4 Даларанских знака ювелира", 1, true), "design token cost shown")
check(not text:find("цены старые", 1, true), "recent prices not marked old")
AUCTIONATOR_LAST_SCAN_TIME = time() - 4 * 86400
prices["Око дракона"] = nil
text = tooltip(ep)
check(not text:find("окупится", 1, true), "unknown token value skips payback")
check(text:find("(цены старые: " .. (date or os.date)("%d.%m.%Y", AUCTIONATOR_LAST_SCAN_TIME) .. ")", 1, true), "old prices show date: " .. text)

known[a.spell] = true
ep = E.Plan(plan)
check(#ep.known == 1 and ep.known[1].profit == ap, "known cut list subtracts owned raw cost")
check(tooltip(ep):find("свой камень по цене АХ", 1, true), "known cut list shows raw cost")

known = {}
prices[c.name] = 1000000
local original = E.CraftProfit
E.CraftProfit = function(p, cut, ...)
  if cut == c then return 0, 1000000, { owned = true } end
  return original(p, cut, ...)
end
for _, row in ipairs(E.Plan(plan).designs) do check(row.cut ~= c, "zero profit design hidden") end
E.CraftProfit = original
prices["Багровый рубин"] = nil
check(E.CraftProfit(prof, a, 5) == nil, "unknown raw price is not treated as free")
print("OK " .. checks)
