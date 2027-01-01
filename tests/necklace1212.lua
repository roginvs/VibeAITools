-- VibeProf 0.12.12: repeatable necklace repair and verified emblem merchant costs.
dofile("tests/mock.lua")
local checks = 0
local function check(c, m) checks = checks + 1; if not c then print("FAIL: " .. tostring(m)) end end
local names = { "AuctionFrame", "MerchantFrame", "MailFrame", "TradeSkillFrame", "QuestFrame", "GossipFrame",
  "QuestFrameDetailPanel", "QuestFrameProgressPanel", "QuestFrameRewardPanel", "QuestFrameGreetingPanel" }
for _, name in ipairs(names) do _G[name] = MOCK.newRegion("Frame", name); _G[name]:Hide() end
MOCK.skills = { { name = "Ювелирное дело", rank = 450, max = 450 } }
MOCK.bags = { [0] = { slots = 16 } }
MOCK.itemNames = { [43299] = "Поврежденное ожерелье", [36923] = "Кальцедоний", [43298] = "Прелестное ожерелье из кальцедония" }
MOCK.load()
local VP = VibeProf
local UI, N, DL = VP.UI, VP.Necklace, VP.Daily
IsQuestFlaggedCompleted = function() return true end
local clock = 100
GetTime = function() return clock end
local npc = "Тимоти Джонс"
UnitName = function(u) if u == "npc" then return npc end return "Игрок" end
local title
GetTitleText = function() return title end
local quests = {}
GetNumQuestLogEntries = function() return #quests end
GetQuestLogTitle = function(i)
  local q = quests[i]
  if q then return q.title, 80, nil, nil, false, false, q.complete and 1 or nil, 1, q.id end
end
GetQuestLink = nil

local function set(list)
  MOCK.bags = { [0] = { slots = 16 } }
  for i, it in ipairs(list) do MOCK.bags[0][i] = { id = it[1], count = it[2] } end
  MOCK.fire("BAG_UPDATE")
  VP.Refresh()
end
local function need() return VP.Auction.RemainingNeed(VP.professions.jc, 36923) end
local function desc(d) return tostring(d and d.click) .. " " .. tostring(d and d.label) end

UI.Init()
VP.Modes.Set("earn")
local db = VP.InitDB()
DL.SetEnabled(false)
check(N.Enabled(), "necklace repair enabled by default")
set({})
check(N.Decide(VP.plan) == nil, "no necklace, no guidance")

AuctionFrame:Show()
MOCK.fire("AUCTION_HOUSE_SHOW")
quests = { { id = 13148, title = "Починка ожерелья" } }
set({})
check(DL.Need(36923) == 1, "active necklace quest needs one Chalcedony: " .. tostring(DL.Need(36923)))
check(need() == 1, "auction remaining need includes necklace: " .. tostring(need()))

set({ {43299, 3}, {36923, 1} })
check(DL.Need(36923) == 2, "three necklaces minus one owned gem: " .. tostring(DL.Need(36923)))
local d = VP.decision
check(d and d.necklace and d.buy and d.buy.id == 36923 and d.buy.count == 2, "AH guides purchase of two gems: " .. desc(d))

quests = {}
set({ {43299, 2} })
check(DL.Need(36923) == 2, "damaged necklaces in bags count without active quest")

DL.SetEnabled(true)
quests = { { id = 12959, title = VP.JCDaily.quests[12959].name }, { id = 13148, title = "Починка ожерелья" } }
set({ {43299, 2}, {36923, 1} })
check(DL.Need(36923) == 2, "daily and necklaces share inventory: " .. tostring(DL.Need(36923)))
quests = { { id = 13148, title = "Починка ожерелья" } }
DL.SetEnabled(false)

VP.plan.bank[36923] = 1
check(DL.Need(36923) == 0, "bank gem is not bought again")
VP.plan.bank[36923] = nil
db.mailPending = db.mailPending or {}
table.insert(db.mailPending, { id = 36923, count = 1, at = time() })
check(DL.Need(36923) == 0, "pending purchase is not repeated")
db.mailPending = {}

set({ {43299, 2}, {36923, 2} })
check(DL.Need(36923) == 0, "owned bag gems satisfy necklace")
local filtered = VP.SellRules.Filter({ { id = 36923, bag = 0, slot = 2, count = 2, sell = 2 } }, true)
check(#filtered == 0, "reserved Chalcedony is not sold")
check(VP.Auction.NecklaceSaleBlock(36923, 2) ~= nil, "reserved Chalcedony cannot be posted")
check(VP.Auction.NecklaceSaleBlock(43299, 1) ~= nil, "damaged necklace cannot be posted")

AuctionFrame:Hide()
MOCK.fire("AUCTION_HOUSE_CLOSED")
quests = {}
set({ {43299, 2}, {36923, 2} })
d = N.Decide(VP.plan)
check(d and d.click == "dailycombine" and DL.Macro(d) == "/use 0 1", "use damaged necklace to start quest: " .. desc(d))

QuestFrame:Show(); QuestFrameDetailPanel:Show()
title = "Починка ожерелья"
local accepted, rewarded = 0, 0
AcceptQuest = function() accepted = accepted + 1 end
GetQuestReward = function() rewarded = rewarded + 1 end
d = N.Decide(VP.plan)
check(d and d.click == "dailyaccept", "accept necklace quest: " .. desc(d))
if d then DL.Perform(d); DL.Perform(d) end
check(accepted == 1, "accept once")
QuestFrame:Hide(); QuestFrameDetailPanel:Hide()

quests = { { id = 13148, title = "Починка ожерелья" } }
set({ {43299, 2}, {36923, 2} })
d = VP.decision
check(d and d.necklace and d.click == "dailycombine" and d.combine.id == 43299, "left click repairs necklace: " .. desc(d))

quests = { { id = 13148, title = "Починка ожерелья", complete = true } }
set({ {43299, 1}, {36923, 0}, {43298, 1} })
-- Remaining damaged necklace still needs its own gem.
check(DL.Need(36923) == 1, "additional damaged necklace needs another gem")
set({ {43298, 1} })
check(DL.Need(36923) == 0, "repaired necklace needs no gem")
d = N.Decide(VP.plan)
check(d and d.dailyTurnIn and d.click == "window" and d.label:find("Тимоти Джонс", 1, true) and d.label:find("40.6, 35.3", 1, true),
  "turn-in location: " .. desc(d))

QuestFrame:Show(); QuestFrameRewardPanel:Show()
title = "Другое задание"
d = N.Decide(VP.plan)
check(d and d.click == "window", "do not turn in another open quest")
title = "Починка ожерелья"
db.jcDailyDone = nil
d = N.Decide(VP.plan)
check(d and d.click == "dailyturnin", "turn in necklace at Timothy: " .. desc(d))
if d then DL.Perform(d); DL.Perform(d) end
check(rewarded == 1, "turn in once")
check(db.jcDailyDone == nil, "necklace turn-in does not mark daily done")
QuestFrame:Hide(); QuestFrameRewardPanel:Hide()

quests = {}
set({ {43299, 1} })
UI.ShowWindow(); UI.SelectTab("jc"); UI.RefreshOptions()
local f = UI.window
check(f.necklaceToggle and f.necklaceToggle:IsShown(), "necklace checkbox visible at JC 450")
if f.necklaceToggle then
  f.necklaceToggle:Click()
  check(not N.Enabled() and DL.Need(36923) == 0 and N.Decide(VP.plan) == nil, "checkbox disables necklace repair")
  f.necklaceToggle:Click()
  check(N.Enabled(), "checkbox re-enables necklace repair")
end
MOCK.skills[1].rank = 374
VP.Refresh(); UI.RefreshOptions()
check(f.necklaceToggle and not f.necklaceToggle:IsShown(), "necklace checkbox hidden below 375")
check(DL.Need(36923) == 0 and N.Decide(VP.plan) == nil, "no necklace actions below 375")
MOCK.skills[1].rank = 450
VP.Refresh()

-- Emblem vendor costs.
local EM = VP.Emblem
VP.Modes.Set("earn")
EM.SetEnabled(true)
local emblems = { [40752] = 40, [47241] = 102 }
GetItemCount = function(id) return emblems[id] or 0 end
VP.Earn.NetSale = function() return 100000 end
MerchantFrame:Show(); MOCK.fire("MERCHANT_SHOW")
local gem = VP.EmblemGems[1]
local stock = {}
local bought = {}
GetMerchantNumItems = function() return #stock end
GetMerchantItemLink = function(i) local x = stock[i]; return x and ("|Hitem:" .. x.id .. "|h[x]|h") end
GetMerchantItemInfo = function(i)
  local x = stock[i]
  if x then return "x", "tex", x.price or 0, 1, -1, true, true, #(x.costs or {}) > 0 end
end
GetMerchantItemCostInfo = function(i) return stock[i] and #(stock[i].costs or {}) or 0 end
GetMerchantItemCostItem = function(i, c)
  local x = stock[i] and stock[i].costs[c]
  if x then return "tex", x[2], x[1] and ("|Hitem:" .. x[1] .. "|h[x]|h") or nil, x[3] end
end
BuyMerchantItem = function(i) bought[#bought + 1] = i end
local plan = { prof = VP.professions.jc }

GetMerchantItemCostItem = function(i, c)
  local x = stock[i] and stock[i].costs[c]
  if not x then return nil end
  if x.currency then return "tex", x.amount, nil, x.currency end
  return "tex", x[2], "|Hitem:" .. x[1] .. "|h[x]|h", nil
end
stock = { { id = gem.id, costs = { { currency = "Очки чести", amount = 1000 } } } }
check(EM.GemHere(plan.prof) == nil, "honor gem is not suggested")
d = EM.Decide(plan)
check(d and d.click == "window" and d.label:find("Чародейка Ивренна", 1, true) and d.label:find("Серебряный Анклав", 1, true),
  "wrong vendor hint names correct emblem vendor: " .. desc(d))
local h = EM.Hint(plan)
check(h and h.label:find("Этот торговец", 1, true), "wrong vendor hint is shown in earn mode")
check(EM.Optional(plan) == nil, "no optional honor purchase")

stock = { { id = gem.id, costs = { { 40752, gem.cost } } } }
d = EM.Decide(plan)
check(d and d.click == "emblemgem" and d.emblem.index == 1, "heroism gem is suggested: " .. desc(d))
VP.IsActive = function() return true end
if d then EM.Perform(d) end
check(#bought == 1, "heroism purchase succeeds")

-- The same decision must be rechecked immediately before buying.
local blocked = {
  { id = gem.id, costs = { { currency = "Очки чести", amount = 1000 } } },
  { id = gem.id, costs = { { currency = "Очки арены", amount = 1000 } } },
  { id = gem.id, price = 50000, costs = {} },
  { id = gem.id, price = 50000, costs = { { 40752, gem.cost } } },
  { id = gem.id, costs = { { 45624, gem.cost } } },
  { id = gem.id, costs = { { 40752, gem.cost }, { currency = "Очки чести", amount = 10 } } },
}
for i, entry in ipairs(blocked) do
  stock = { entry }
  check(EM.GemHere(plan.prof) == nil, "blocked merchant offer " .. i)
  if d then EM.Perform(d) end
  check(#bought == 1, "stale decision does not buy blocked offer " .. i)
  local forged = { click = "emblemgem", emblem = { index = 1, gem = gem } }
  EM.Perform(forged)
  check(#bought == 1, "direct decision does not buy blocked offer " .. i)
end

stock = { { id = gem.id, costs = { { 40752, 50 } } } }
check(EM.GemHere(plan.prof) == nil, "insufficient heroism emblems")
if d then EM.Perform(d) end
EM.Perform({ click = "emblemgem", emblem = { index = 1, gem = gem } })
check(#bought == 1, "insufficient emblems prevent purchase")

stock = {
  { id = gem.id, costs = { { currency = "Очки чести", amount = 1000 } } },
  { id = gem.id, costs = { { 40752, gem.cost } } },
}
local g = EM.GemHere(plan.prof)
check(g and g.index == 2, "choose the heroism offer among duplicate items")

stock = { { id = 45624, costs = { { currency = "Очки чести", amount = 10 } } } }
check(EM.ExchangeHere() == nil, "honor-priced emblem is not an exchange")
stock = { { id = 45624, costs = { { 47241, 1 } } } }
local ex = EM.Decide(plan)
check(ex and ex.click == "emblemexchange", "valid emblem exchange: " .. desc(ex))
stock = { { id = 45624, price = 100, costs = {} } }
if ex then EM.Perform(ex) end
check(#bought == 1, "exchange rechecks currency before buying")
stock = { { id = 45624, costs = { { 47241, 3 } } } }
check(EM.ExchangeHere() == nil, "exchange preserves triumph reserve")
stock = { { id = 45624, costs = { { 47241, 1 } } } }
if ex then EM.Perform(ex) end
check(#bought == 2, "valid exchange succeeds")

print(checks .. " checks necklace1212")
