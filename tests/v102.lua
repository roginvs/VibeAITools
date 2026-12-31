-- Tests for VibeProf 0.10.2:
-- 1. Earn-mode AH search/buy at JC 375 (staleSearch & Refresh no longer stall).
-- 2. AH stuck-state self-heal (queued / waiting timeout).
-- 3. "Сначала выставить излишки" option (default ON) across modes.
-- 4. JC 375+ leveling: Grand Master trainer at 375/375, never grey at 375-450.
-- 5. "Ежедневки ювелира" options (only JC >= 375), skipped daily message, and prereq 13041 exact hint + AH buy.

dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL: " .. tostring(msg)) end
end

local now = 1000
GetTime = function() return now end

-- Setup: Булкобаба, JC 375/375 (needs Grand Master in leveling), knows Bright Bloodstone (53835).
MOCK.skills = { { name = "Ювелирное дело", rank = 375, max = 375 } }
MOCK.bags = { [0] = { slots = 16 } }
MOCK.itemNames = {
  [36917] = "Кровавый камень",
  [39906] = "Яркий кровавый камень",
  [36923] = "Кальцедоний",
  [40026] = "Царственный сумрачный кристалл",
  [21752] = "Простое опаловое кольцо",
  [20815] = "Набор ювелира",
}
MOCK.prices = { [21752] = 5000 }
MOCK.money = 27787772
MOCK.canQuery = true

-- Auctionator prices: raw Bloodstone 3g 69s, Bright Bloodstone 18g 66s, Simple Opal Ring 40g, Chalcedony 4g.
AUCTIONATOR_PRICE_DATABASE = {
  ["WoW Circle 3.3.5a x1_Alliance"] = {
    ["Кровавый камень"] = 36900,
    ["Яркий кровавый камень"] = 186600,
    ["Кальцедоний"] = 40000,
    ["Простое опаловое кольцо"] = 400000,
  },
}

MOCK.load()
local VP = VibeProf
local UI = VP.UI
local A = VP.Auction

-- 4. Verify JC 375/375 leveling: requires Grand Master at Timothy Jones before anything else.
local plan375 = VP.Planner.Build("jc")
check(plan375.rankNeeded and plan375.rankNeeded.name == "Великий мастер", "JC 375/375 needs Grand Master")
local d375 = UI.Decide(plan375)
check(d375 and d375.label and d375.label:find("Великий мастер", 1, true) ~= nil, "375/375 hint mentions Grand Master: " .. tostring(d375 and d375.label))
check(plan375.prof.trainerText:find("Тимоти Джонс", 1, true) ~= nil, "JC trainer is Timothy Jones in Dalaran")

-- At 375/450 and 420/450, chosen recipes are never grey.
MOCK.skills = { { name = "Ювелирное дело", rank = 375, max = 450 } }
local p375b = VP.Planner.Build("jc")
check(p375b.current and p375b.part and VP.Planner.ColourAt(p375b.part.recipe, 375) ~= "grey", "JC 375/450 recipe is not grey")
MOCK.skills = { { name = "Ювелирное дело", rank = 420, max = 450 } }
local p420 = VP.Planner.Build("jc")
check(p420.current and p420.part and VP.Planner.ColourAt(p420.part.recipe, 420) ~= "grey", "JC 420/450 recipe is not grey")

-- Back to 375/375 for the earn-mode stall repro.
MOCK.skills = { { name = "Ювелирное дело", rank = 375, max = 375 } }
local db = VP.InitDB()
db.recipes = { jc = { [53835] = true } } -- Яркий кровавый камень
IsQuestFlaggedCompleted = function() return true end

UI.Init()
UI.ShowWindow()
VP.Modes.Set("earn")

-- Open AH with a STALE browse list (Царственный сумрачный кристалл).
AuctionFrame = MOCK.newRegion("Frame", "AuctionFrame")
AuctionFrame:Show()
MOCK.auctions = {
  { id = 40026, name = "Царственный сумрачный кристалл", count = 1, buyout = 920000 },
}
MOCK.fire("AUCTION_HOUSE_SHOW")
VP.Refresh()

check(VP.decision and VP.decision.earn and VP.decision.click == "search" and VP.decision.buy and VP.decision.buy.id == 36917,
  "earn mode decides to search Кровавый камень: " .. tostring(VP.decision and VP.decision.click))

-- 1. Click LMB: must actually issue QueryAuctionItems for Кровавый камень (not blocked by staleSearch!).
MOCK.queries = {}
UI.Perform(VP.decision)
check(#MOCK.queries == 1 and MOCK.queries[1].name == "Кровавый камень",
  "earn mode click queries Кровавый камень: " .. tostring(MOCK.queries[1] and MOCK.queries[1].name))
check(A.waiting == true and A.itemID == 36917, "AH scan is waiting for Кровавый камень")

-- Auction list arrives with Кровавый камень lots -> Refresh collects results and switches to buy!
MOCK.auctions = {
  { id = 36917, name = "Кровавый камень", count = 1, buyout = 35000 },
  { id = 36917, name = "Кровавый камень", count = 2, buyout = 72000 },
}
MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
VP.Refresh()
check(A.results and #A.results == 2, "earn mode collected AH results: " .. tostring(A.results and #A.results))
check(VP.decision and VP.decision.click == "buy" and VP.decision.buy and VP.decision.buy.id == 36917,
  "earn mode switched to buy after scan: " .. tostring(VP.decision and VP.decision.click))

-- 2. AH stuck-state self-heal: queued timeout resets state.
A.QueuePage(0)
check(A.queued == true, "query queued")
now = now + 20
check(A.CheckTimeout() == true and not A.queued, "queued query self-heals after timeout")

-- Waiting timeout after retries resets state.
A.waiting = true
A.queryAt = now
A.retries = 2
now = now + 10
check(A.CheckTimeout() == true and not A.waiting and not A.mode, "waiting query self-heals after retries")

-- 3. "Сначала выставить излишки" option (default ON) posts JC leftovers even in Earn mode!
check(VP.Sell.SellFirst() == true, "sellFirst default ON")
MOCK.bags = { [0] = { slots = 16, { id = 21752, count = 2 } } } -- Простое опаловое кольцо (JC leftover)
A.StopScan()
VP.Refresh()
check(VP.decision and (VP.decision.click == "sellscan" or VP.decision.click == "post") and VP.decision.sell and VP.decision.sell.id == 21752,
  "sellFirst ON: earn mode posts JC leftover before buying: " .. tostring(VP.decision and VP.decision.click))

-- Toggle sellFirst OFF via options button on Общие tab.
UI.SelectTab("general")
check(UI.window.sellFirstToggle and UI.window.sellFirstToggle:IsShown(), "sellFirstToggle visible on Общие")
UI.window.sellFirstToggle:GetScript("OnClick")(UI.window.sellFirstToggle)
check(VP.Sell.SellFirst() == false, "sellFirst toggled OFF")
VP.Modes.Set("earn")
VP.Refresh()
check(VP.decision and VP.decision.click == "search" and VP.decision.buy and VP.decision.buy.id == 36917,
  "sellFirst OFF: earn mode goes to buy directly: " .. tostring(VP.decision and VP.decision.click))
db.sellFirst = true

-- 5. "Ежедневки ювелира" options section: hidden at JC < 375, visible at JC >= 375.
MOCK.bags = { [0] = { slots = 16 } }
AuctionFrame:Hide()
MOCK.fire("AUCTION_HOUSE_CLOSED")
UI.SelectTab("jc")
MOCK.skills = { { name = "Ювелирное дело", rank = 374, max = 375 } }
VP.Refresh()
check(not UI.window.dailyToggle:IsShown(), "dailyToggle hidden at JC 374")
check(not UI.window.dailyChecks[12958]:IsShown(), "daily checkbox hidden at JC 374")

MOCK.skills = { { name = "Ювелирное дело", rank = 375, max = 450 } }
VP.Refresh()
check(UI.window.dailyToggle:IsShown(), "dailyToggle visible at JC 375")
for _, qid in ipairs({ 12958, 12959, 12960, 12961, 12962, 12963 }) do
  check(UI.window.dailyChecks[qid] and UI.window.dailyChecks[qid]:IsShown(), "daily checkbox visible for " .. qid)
end

-- Uncheck 12958 -> active quest 12958 says "пропущено по настройке".
UI.window.dailyChecks[12958]:GetScript("OnClick")(UI.window.dailyChecks[12958])
check(not VP.Daily.QuestEnabled(12958), "quest 12958 disabled by checkbox")
GetNumQuestLogEntries = function() return 1 end
GetQuestLogTitle = function() return "Заказ от торговой компании: амулет из кровавого нефрита", 80, nil, false, false, false, 0, nil, 12958 end
local ddSkip = VP.Daily.Decide(VP.plan)
check(ddSkip and ddSkip.dailySkipped and ddSkip.label:find("пропущено по настройке", 1, true) ~= nil,
  "skipped daily says пропущено по настройке: " .. tostring(ddSkip and ddSkip.label))

-- Master toggle OFF -> Decide returns nil.
UI.window.dailyToggle:GetScript("OnClick")(UI.window.dailyToggle)
check(not VP.Daily.Enabled(), "daily master toggle OFF")
check(VP.Daily.Decide(VP.plan) == nil, "no daily decision when master toggle OFF")
UI.window.dailyToggle:GetScript("OnClick")(UI.window.dailyToggle)

-- Prereq "Недостающий камень" (13041) not done: exact hint + AH buy of Кальцедоний x1!
GetNumQuestLogEntries = function() return 0 end
IsQuestFlaggedCompleted = function(id) return id ~= 13041 end
local ddPre = VP.Daily.Decide(VP.plan)
check(ddPre and ddPre.prereq and ddPre.label:find("Тимоти Джонс, Даларан, Торговая биржа магов, ювелирная лавка (40.6, 35.3)", 1, true) ~= nil
  and ddPre.label:find("Кальцедоний x1", 1, true) ~= nil,
  "prereq hint exact: " .. tostring(ddPre and ddPre.label))

-- At open AH, prereq returns search/buy for Кальцедоний (36923) and click queries AH!
AuctionFrame:Show()
MOCK.fire("AUCTION_HOUSE_SHOW")
local ddPreAH = VP.Daily.Decide(VP.plan)
check(ddPreAH and ddPreAH.click == "search" and ddPreAH.buy and ddPreAH.buy.id == 36923,
  "prereq at AH searches Кальцедоний: " .. tostring(ddPreAH and ddPreAH.click))
MOCK.queries = {}
UI.Perform(ddPreAH)
check(#MOCK.queries == 1 and MOCK.queries[1].name == "Кальцедоний",
  "prereq click at AH queries Кальцедоний: " .. tostring(MOCK.queries[1] and MOCK.queries[1].name))

print(string.format("%d checks, %d failures", checks, fails))
if fails > 0 then os.exit(1) end
