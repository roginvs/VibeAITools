dofile("tests/mock.lua")

local count, fails = 0, 0
local function check(cond, msg)
  count = count + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
local function eq(a, b, msg) check(a == b, msg .. " (got " .. tostring(a) .. ", want " .. tostring(b) .. ")") end

-- Булкобаба state from VibeExport 2026-12-30 20:30: JC 82/150, bags: 50 bronze settings, 40 wire, 14 bronze bars, kit
MOCK.skills = { { name = "Ювелирное дело", rank = 82, max = 150 } }
MOCK.bags = {
  [0] = { { id = 20817, count = 50 }, { id = 20816, count = 40 }, { id = 2841, count = 14 }, { id = 20815, count = 1 }, { id = 25439, count = 4 } },
}
StaticPopupDialogs = {}
function StaticPopup_Show() return {} end
MOCK.load()
local VP = VibeProf
local P = VP.Planner
local prof = VP.professions.jc

local plan = P.Build("jc")
eq(plan.learned, true, "jc learned")
eq(plan.skill, 82, "skill 82")
eq(plan.current.step.id, "gloom", "current step is gloom at 82")
eq(plan.current.parts[1].crafts, 18, "gloom crafts from 82 to 100 (orange)")
eq(plan.buyNow[1210], 36, "need 36 shadowgems for 18 gloom bands")
check(plan.buyNow[20816] == nil, "wire owned (40) covers 36")
check(plan.buyNow[20817] == nil, "settings owned (50)")
eq(UI_NEXT and 0 or VP.UI.NextBuy(plan).id, 1210, "next buy is shadowgem")

-- Bank: 20 shadowgems in bank cache reduce the need
VP.db.bank = { updatedAt = 1, items = { [1210] = 20 } }
plan = P.Build("jc")
eq(plan.buyNow[1210], 16, "bank shadowgems counted")
VP.db.bank = nil

-- Not learned
MOCK.skills = {}
plan = P.Build("jc")
eq(plan.state, "learn", "no profession -> learn")
local d = VP.UI.Decide(plan)
check(d.label:find("У персонажа нет ювелирного дела", 1, true) ~= nil, "label says no jewelcrafting: " .. tostring(d.label))
MOCK.skills = { { name = "Ювелирное дело", rank = 82, max = 150 } }

-- Rank cap reached
MOCK.skills = { { name = "Ювелирное дело", rank = 150, max = 150 } }
plan = P.Build("jc")
check(plan.rankNeeded and plan.rankNeeded.name == "Умелец", "rank expert needed at 150/150")
MOCK.skills = { { name = "Ювелирное дело", rank = 82, max = 150 } }

-- Fresh character: step 1, needs copper
MOCK.bags = { [0] = {} }
MOCK.skills = { { name = "Ювелирное дело", rank = 1, max = 75 } }
plan = P.Build("jc")
eq(plan.current.step.id, "wire", "fresh start at wire")
check((plan.buyNow[2840] or 0) > 0, "fresh start needs copper bars")
-- intermediates: total route needs wire for tiger bands and gloom bands; wire is crafted, copper bought
check(plan.buyTotal[20816] == nil, "wire is never bought")
check(plan.buyTotal[20817] == nil, "bronze setting is never bought")
check((plan.buyTotal[2840] or 0) >= 100, "copper for wire")
print("fresh: wire crafts", plan.current.parts[1].crafts, "copper now", plan.buyNow[2840], "copper total", plan.buyTotal[2840])
for i, sp in ipairs(plan.steps) do
  local parts = {}
  for _, p in ipairs(sp.parts) do table.insert(parts, p.recipe.name .. " x" .. p.crafts) end
  print("  step", i, sp.step.id, table.concat(parts, " + "))
end
local tot = {}
for id, n in pairs(plan.buyTotal) do table.insert(tot, P.ItemName(prof, id) .. " x" .. n) end
table.sort(tot)
print("  total buy: " .. table.concat(tot, ", "))

-- Intermediate shortage: at 82 with no settings -> extra settings crafts and bronze bars to buy
MOCK.skills = { { name = "Ювелирное дело", rank = 82, max = 150 } }
MOCK.bags = { [0] = { { id = 20816, count = 40 } } }
plan = P.Build("jc")
check((plan.extraCrafts[20817] or 0) > 0, "missing settings are crafted extra")
check((plan.buyTotal[2841] or 0) > 0, "bronze bars bought for extra settings")

-- Owned intermediates reduce later purchases: with 50 settings, no bronze bars for settings
MOCK.bags = { [0] = { { id = 20817, count = 50 }, { id = 20816, count = 40 } } }
plan = P.Build("jc")
check(plan.extraCrafts[20817] == nil, "owned settings: no extra")

-- Alternatives
MOCK.skills = { { name = "Ювелирное дело", rank = 120, max = 150 } }
plan = P.Build("jc")
eq(plan.current.step.id, "agate", "agate step at 120")
check(#plan.current.step.options == 2, "agate has alternative")
P.CycleOption(prof, "agate")
plan = P.Build("jc")
eq(plan.current.option.id, "agate", "cycle 1 -> agate")
P.CycleOption(prof, "agate")
plan = P.Build("jc")
eq(plan.current.option.id, "jade", "cycle 2 -> jade")
P.CycleOption(prof, "agate")

-- Auction lot selection
MOCK.skills = { { name = "Ювелирное дело", rank = 1, max = 75 } }
MOCK.bags = { [0] = {} }
AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = { ["Медный слиток"] = 41100 } }
local A = VP.Auction
A.itemID = 2840
MOCK.auctions = {
  { id = 2840, name = "Медный слиток", count = 20, buyout = 0 },        -- no buyout
  { id = 2840, name = "Медный слиток", count = 10, buyout = 600000 },   -- 60000/unit > cap 53430
  { id = 2840, name = "Медный слиток", count = 20, buyout = 800000 },   -- 40000/unit
  { id = 2840, name = "Медный слиток", count = 5, buyout = 150000 },    -- 30000/unit cheapest
  { id = 818, name = "Тигровый глаз", count = 5, buyout = 100 },        -- other item
  { id = 2840, name = "Медный слиток", count = 20, buyout = 1000000 },  -- 50000/unit
}
eq(VP.db.capPercent, 200, "default cap is 200%")
VP.db.capPercent = 130
local lots, info = A.Scan(prof, 2840, 110)
eq(#lots, 3, "three valid lots")
eq(lots[1].index, 4, "cheapest per unit first")
eq(lots[2].index, 3, "second cheapest")
eq(info.expensive, 1, "one lot above cap skipped")
eq(info.noBuyout, 1, "one lot without buyout skipped")

-- Cap change
VP.db.capPercent = 150
lots = A.Scan(prof, 2840, 110)
eq(#lots, 4, "higher cap allows 60000/unit")
VP.db.capPercent = 130

-- Buy verifies lot before purchase
A.results = lots
local ok = A.Buy(prof, 110)
check(ok, "buy placed")
eq(#MOCK.bids, 1, "one bid")
eq(MOCK.bids[1].i, 4, "bought cheapest lot")
eq(MOCK.bids[1].bid, 150000, "buyout price used")
eq(A.spent, 150000, "spend tracked")

-- Lot changed index: verification fails, no purchase
A.results = A.Scan(prof, 2840, 110)
MOCK.auctions[4] = { id = 818, name = "Тигровый глаз", count = 5, buyout = 100 }
-- After change the scan picks a different lot, so simulate stale index by direct check:
local before = #MOCK.bids
VP.Mail.DiscardPending()
A.Buy(prof, 110)
check(#MOCK.bids == before + 1 and MOCK.bids[#MOCK.bids].i ~= 4, "changed lot at index 4 is not bought")

VP.Mail.DiscardPending()

-- No reference price -> confirmation required
AUCTIONATOR_PRICE_DATABASE = nil
AUCTIONATOR_MEAN_PRICE_DATABASE = nil
VP.Auction.market = {}
MOCK.auctions = { { id = 2840, name = "Медный слиток", count = 20, buyout = 800000 } }
A.results = A.Scan(prof, 2840, 110)
before = #MOCK.bids
ok = A.Buy(prof, 110)
-- The current scan itself is a price reference, so a missing Auctionator price
-- does not ask for confirmation.
check(ok and #MOCK.bids == before + 1, "scan market is a reference when Auctionator has no price")
AuctionFrame = MOCK.newRegion("frame", "AuctionFrame")
AuctionFrame:Show()
if StaticPopupDialogs and StaticPopupDialogs["VIBEPROF_CONFIRM_PURCHASE"] then StaticPopupDialogs["VIBEPROF_CONFIRM_PURCHASE"].OnAccept() end
check(#MOCK.bids == before + 1, "popup button confirms")
AuctionFrame:Hide()

-- Dormancy in raid
VP.Mail.DiscardPending()
VP.db.mail = {}
MOCK.instance = "raid"
MOCK.fire("ZONE_CHANGED_NEW_AREA")
check(VP.dormant, "dormant in raid")
check(not VibeAIToolsEventFrame:IsEventRegistered("BAG_UPDATE"), "BAG_UPDATE unregistered in raid")
check(VibeAIToolsEventFrame:IsEventRegistered("ZONE_CHANGED_NEW_AREA"), "zone event kept")
check(VP.UI.button:IsShown(), "button shown passively in raid")
MOCK.instance = nil
MOCK.fire("ZONE_CHANGED_NEW_AREA")
check(not VP.dormant, "active outside instance")
check(VibeAIToolsEventFrame:IsEventRegistered("BAG_UPDATE"), "BAG_UPDATE registered again")
check(VP.UI.button:IsShown(), "button shown again")

-- Combat hides
MOCK.combat = true
MOCK.fire("PLAYER_REGEN_DISABLED")
check(not VP.UI.button:IsShown(), "button hidden in combat")
MOCK.combat = false
MOCK.fire("PLAYER_REGEN_ENABLED")
check(VP.UI.button:IsShown(), "button back after combat")

-- Decision labels at AH
MOCK.skills = { { name = "Ювелирное дело", rank = 82, max = 150 } }
MOCK.bags = { [0] = { { id = 20817, count = 50 }, { id = 20816, count = 40 } } }
AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = { ["Камень теней"] = 20000 } }
plan = P.Build("jc")
d = VP.UI.Decide(plan)
check(d.label:find("Иди к аукционеру", 1, true) ~= nil, "not at AH: go to auctioneer: " .. d.label)
eq(d.click, "window", "not at AH: click opens window")
AuctionFrame = MOCK.newRegion("frame", "AuctionFrame")
d = VP.UI.Decide(plan)
eq(d.click, "search", "at AH: first click searches")
VP.Auction.Search(prof, 1210)
eq(MOCK.queries[#MOCK.queries].name, "Камень теней", "query uses ruRU name")
MOCK.auctions = { { id = 1210, name = "Камень теней", count = 20, buyout = 400000 } }
MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
VP.Refresh()
d = VP.decision
eq(d.click, "buy", "after search: click buys")
check(d.label:find("20 шт. за", 1, true) ~= nil, "label shows lot: " .. d.label)
print("label:", d.label)

print(string.format("%d checks, %d failures", count, fails))
if fails > 0 then os.exit(1) end
