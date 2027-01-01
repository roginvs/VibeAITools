-- VibeAITools 0.13.6: AH scan lag fixes + crafted earn cuts posted before buying raw gems.
dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end

local ZUL_RAW = 36934   -- Око Зула
local ZUL_CUT = 40166   -- Насыщенное Око Зула (+10 def, +15 sta; spell 66429)
local ZUL_SPELL = 66429
local DRAGON_CUT = 42142 -- Рельефное око дракона (soulbound; spell 56049)
local DRAGON_SPELL = 56049
local BOUGHT_CUT = 40118 -- Ясный багровый рубин (+20 exp; recipe NOT known)

MOCK.skills = { { name = "Ювелирное дело", rank = 450, max = 450 } }
MOCK.money = 20000000 -- 2000g
MOCK.bags = { [0] = { slots = 16,
  { id = ZUL_CUT, count = 2 },
  { id = DRAGON_CUT, count = 1 },
  { id = BOUGHT_CUT, count = 1 },
} }
MOCK.known = { [ZUL_SPELL] = true, [DRAGON_SPELL] = true }

local K = "WoW Circle 3.3.5a x1_Alliance"
AUCTIONATOR_PRICE_DATABASE = { [K] = {
  ["Око Зула"] = 1200000,
  ["Насыщенное Око Зула"] = 2200000,
} }

MOCK.load()
local VP = VibeProf
local SR, S, E, A = VP.SellRules, VP.Sell, VP.Earn, VP.Auction
local db = VP.InitDB()
db.workMode = "earn"
db.tab = "earn"
db.sellAH = true
db.sellFirst = true
db.earnBatch = 10; db.earnMax = 10

local names = {
  [ZUL_RAW] = "Око Зула",
  [ZUL_CUT] = "Насыщенное Око Зула",
  [DRAGON_CUT] = "Рельефное око дракона",
  [BOUGHT_CUT] = "Ясный багровый рубин",
}
function GetItemInfo(id)
  if type(id) == "string" then id = tonumber(id:match("item:(%d+)")) end
  return names[id] or MOCK.itemNames[id], nil, 4, 80, 0, "Самоцветы", "Зеленый", 1, "", "tex", 90000
end

local tips = {
  [ZUL_CUT] = { "Насыщенное Око Зула", "+10 к рейтингу защиты и +15 к выносливости", "Для зеленого гнезда." },
  [DRAGON_CUT] = { "Рельефное око дракона", "Персональный предмет", "+34 к силе", "Для красного гнезда." },
  [BOUGHT_CUT] = { "Ясный багровый рубин", "+20 к мастерству", "Для красного гнезда." },
}
SR.TooltipLines = function(bag, slot)
  local it = MOCK.bags[bag] and MOCK.bags[bag][slot]
  return it and tips[it.id] or nil
end

-- Prot/Fury Warrior with Насыщенное Око Зула ALSO socketed in gear!
function UnitClass() return "Воин", "WARRIOR" end
function GetNumTalentGroups() return 2 end
function GetTalentTabInfo(tab, inspect, isInspect, group)
  local pts = { [1] = { 5, 3, 63 }, [2] = { 10, 61, 0 } }
  return "tab", "icon", pts[group] and pts[group][tab] or 0
end
function GetInventoryItemLink(unit, slot)
  if slot == 1 then return "|cff0070dd|Hitem:50000:0:0:0:0:0:0:0|h[Helm]|h|r" end
  return nil
end
local getItemGemCalls = 0
function GetItemGem(link, idx)
  getItemGemCalls = getItemGemCalls + 1
  if idx == 1 then return "Насыщенное Око Зула", "|cffa335ee|Hitem:" .. ZUL_CUT .. ":0:0:0:0:0:0:0|h[Насыщенное Око Зула]|h|r" end
  return nil
end

-- 1. Crafted earn cut (known recipe) MUST be sellable even for Prot/Fury Warrior and even if socketed.
--    Dragon's Eye (soulbound) and unknown bought gem useful for Warrior MUST NOT be sold.
local plan = VP.Planner.Build("jc")
local ah = S.AllAHStacks(plan)
local byId = {}
for _, st in ipairs(ah) do byId[st.id] = st end
check(byId[ZUL_CUT] ~= nil, "known crafted Насыщенное Око Зула IS offered for AH sale in earn mode")
check(byId[DRAGON_CUT] == nil, "soulbound Рельефное око дракона is NOT offered for AH sale")
check(byId[BOUGHT_CUT] == nil, "unknown bought Ясный багровый рубин useful for warrior is NOT offered")

-- 2. At the AH in earn mode, sell/post comes BEFORE buying raw Око Зула.
AuctionFrame = { IsShown = function() return true end }
local ownQueries = 0
function GetOwnerAuctionItems() ownQueries = ownQueries + 1 end
VP.Refresh()
check(VP.decision and (VP.decision.click == "sellscan" or VP.decision.click == "post"),
  "AH earn decision posts Насыщенное Око Зула before buying raw gems, got: " .. tostring(VP.decision and VP.decision.click) .. " / " .. tostring(VP.decision and VP.decision.label))
check(VP.decision and VP.decision.sell and VP.decision.sell.id == ZUL_CUT,
  "AH sell target is Насыщенное Око Зула")

-- 3. Even if Насыщенное Око Зула cannot be posted right now (e.g. deposit too high / illiquid),
--    E.Decide must NOT buy more raw Око Зула while unposted Насыщенное Око Зула is in bags.
MOCK.money = 100 -- 1 silver: cannot afford deposit, cannot post
local plan2 = VP.Planner.Build("jc")
local ed = E.Decide(plan2)
check(not (ed and (ed.click == "search" or ed.click == "buy") and ed.buy and ed.buy.id == ZUL_RAW),
  "E.Decide does not buy raw Око Зула while unposted Насыщенное Око Зула is in bags")
MOCK.money = 20000000

-- 4. VP.Refresh does NOT spam GetOwnerAuctionItems() on every refresh (prevents AUCTION_OWNED_LIST_UPDATE loop).
ownQueries = 0
VP.Refresh()
VP.Refresh()
VP.Refresh()
check(ownQueries == 0, "VP.Refresh does not call GetOwnerAuctionItems repeatedly: " .. tostring(ownQueries))

-- E.RequestOwnAuctions is throttled within the same AH visit.
E._ownReqVisit = nil; E._ownReqAt = nil
E.RequestOwnAuctions()
E.RequestOwnAuctions()
E.RequestOwnAuctions()
check(ownQueries == 1, "E.RequestOwnAuctions throttles GetOwnerAuctionItems to 1 call: " .. tostring(ownQueries))

-- 5. Auction.Poll does NOT call VP.RequestUpdate on idle waiting ticks; CACHE_SECONDS >= 180.
check((A.CACHE_SECONDS or 0) >= 180, "A.CACHE_SECONDS >= 180: " .. tostring(A.CACHE_SECONDS))
local origReq = VP.RequestUpdate
local reqCalls = 0
VP.RequestUpdate = function() reqCalls = reqCalls + 1 end
A.waiting = true
local origGetTime = GetTime
function GetTime() return 100 end
A.queryAt = GetTime()
A.rejectedBatch = nil
A.queued = nil
A.sell = nil
A.posting = nil
A.Poll()
A.Poll()
check(reqCalls == 0, "Auction.Poll does not call VP.RequestUpdate on idle wait ticks: " .. tostring(reqCalls))
VP.RequestUpdate = origReq
A.waiting = false
GetTime = origGetTime

-- 6. AllAHStacks is cached within a single VP.Refresh() pass (no redundant GetItemGem storms).
getItemGemCalls = 0
VP.refreshing = true
local p3 = VP.Planner.Build("jc")
S.AllAHStacks(p3)
local afterFirst = getItemGemCalls
S.AllAHStacks(p3)
S.AllAHStacks(p3)
VP.refreshing = false
check(getItemGemCalls == afterFirst, "S.AllAHStacks cached within single VP.Refresh pass: " .. tostring(afterFirst) .. " vs " .. tostring(getItemGemCalls))

print(string.format("ah_lag_sell136: %d checks, %d failed", checks, fails))
if fails > 0 then os.exit(1) end
