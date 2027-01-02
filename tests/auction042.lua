dofile("tests/mock.lua")
local count, fails = 0, 0
local function check(cond, msg)
  count = count + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end

local clock = 5000
function GetTime() return clock end
StaticPopupDialogs = {}
local popups = {}
function StaticPopup_Show(which) popups[#popups + 1] = which end

MOCK.skills = { { name = "Ювелирное дело", rank = 120, max = 150 } }
MOCK.bags = { [0] = { { id = 20817, count = 40 }, { id = 3575, count = 80 } } }
MOCK.load()
local VP = VibeProf
local A = VP.Auction
local UI = VP.UI
local db = VP.InitDB()
db.recipes.jc = { [36524] = true, [25278] = true, [25255] = true }
db.recipesScanned = db.recipesScanned or {}
db.recipesScanned.jc = true
AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = { ["Нефрит"] = 20000 } }
AuctionFrame = MOCK.newRegion("frame", "AuctionFrame")
AuctionFrame:Show()

local M = VP.Mail
MOCK.money = 78000000
ERR_AUCTION_WON_S = "Вы выиграли торги. Куплен предмет: %s."
db.capPercent = 550

local function has(s, sub) return type(s) == "string" and s:find(sub, 1, true) ~= nil end
local function lots(id, n, price, count)
  local t = {}
  local name = VP.Planner.ItemName(VP.plan.prof, id)
  for i = 1, n do t[i] = { id = id, name = name, count = count or 1, buyout = (price or 10000) * (count or 1) } end
  return t
end
local function reset()
  A.ClearSession()
  clock = clock + 12
  MOCK.queries, MOCK.bids = {}, {}
  MOCK.canQuery = true
  VP.Refresh()
end

-- Asynchronous client: the previous list stays on screen until the server responds.
local serverPending = false
local query = QueryAuctionItems
function QueryAuctionItems(...)
  local old, oldTotal = MOCK.auctions, MOCK.auctionTotal
  query(...)
  MOCK.serverLots, MOCK.serverTotal = MOCK.auctions, MOCK.auctionTotal
  MOCK.auctions, MOCK.auctionTotal = old, oldTotal
  serverPending = true
end
local function respond()
  MOCK.auctions, MOCK.auctionTotal = MOCK.serverLots, MOCK.serverTotal
  serverPending = false
  MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
  VP.Refresh()
end
function SortAuctionClearSort(t) MOCK.fire("AUCTION_ITEM_LIST_UPDATE") end
function SortAuctionSetSort(t, col, rev)
  check(col == "buyout", "supported sort column: " .. tostring(col))
  MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
end
function SortAuctionApplySort(t) MOCK.fire("AUCTION_ITEM_LIST_UPDATE") end

-- Sorting events and unrelated delayed events must not consume the old list.
reset()
MOCK.auctions = { { id = 3577, name = "Золотой слиток", count = 1, buyout = 10000 } }
MOCK.auctionTotal = 1284
MOCK.auctionPages = { lots(1529, 50, 10000), lots(1529, 10, 10000) }
UI.Perform(VP.decision)
check(#MOCK.queries == 1, "query sent")
check(A.waiting and not A.resultsReady, "sorting event before query is ignored")
VP.Refresh()
MOCK.fire("AUCTION_ITEM_LIST_UPDATE") -- delayed update of the unrelated old list
VP.Refresh()
check(A.waiting and (A.pagesSeen or 0) == 0, "unrelated delayed list is ignored")
check(#MOCK.queries == 1, "stale list does not advance to another page: " .. #MOCK.queries)
respond()
check(VP.decision.click == "buy" and A.results and #A.results == 50, "actual response is used: " .. tostring(VP.decision.label))
check(#MOCK.queries == 1, "enough affordable lots stop after first page")

-- Lots far above the market of the same scan stay above the cap.
-- The market reference is the quantity-weighted 25th percentile, so a page of
-- similar expensive lots is the market itself and is buyable.
reset()
local expensive = lots(1529, 50, 140000)
for i = 1, 20 do expensive[i].buyout = 20000; expensive[i].count = 2 end
expensive[7].buyout = 20000
MOCK.auctionPages = { expensive, lots(1529, 50, 150000), lots(1529, 10, 160000) }
MOCK.auctions = {}
MOCK.auctionTotal = 0
UI.Perform(VP.decision)
respond()
check(not A.waiting and not A.queued, "scan finishes")
check(A.results and #A.results == 20, "market-priced lots stay buyable: " .. tostring(A.results and #A.results))
check((A.scanInfo and A.scanInfo.expensive or 0) == 30, "lots far above the market are skipped: " .. tostring(A.scanInfo and A.scanInfo.expensive))
check(#MOCK.bids == 0, "search itself buys nothing")
check(VP.decision.click == "buy", "cheapest market lot is offered: " .. tostring(VP.decision.click))

-- A later page that is only far above the market is reported, with raise-cap button.
reset()
db.capPercent = 200
local onlyDear = lots(1529, 50, 400000)
MOCK.auctionPages = {
  lots(36932, 50, 10000, 1),
  onlyDear,
}
for _, l in ipairs(MOCK.auctionPages[1]) do l.name = "Темный нефрит" end
-- Seed the market with normal lots from a previous page of the same item by
-- putting normal lots on the similar-item page? Similar items are ignored.
-- Use one exact normal lot plus many expensive ones on the second page.
onlyDear[1] = { id = 1529, name = "Нефрит", count = 20, buyout = 20000 * 20 }
MOCK.auctions, MOCK.auctionTotal = {}, 0
UI.Perform(VP.decision)
respond()
check(#MOCK.queries == 2 and MOCK.queries[2].page == 1, "similar items do not count as exact item")
respond()
check(A.results and #A.results >= 1 and A.results[1].unit == 20000, "normal lot from later page is buyable: " .. tostring(A.results and A.results[1] and A.results[1].unit))
check((A.scanInfo and A.scanInfo.expensive or 0) > 0, "far lots on later page stay over cap")
db.capPercent = 550


-- Some affordable lots: keep scanning for the remaining needed count.
reset()
local mixed = lots(1529, 50, 140000)
for i = 1, 20 do mixed[i].buyout = 20000 end
mixed[1] = { id = 1529, name = "нефрит", count = 2, buyout = 20000 }
MOCK.auctionPages = { mixed, lots(1529, 50, 11000) }
MOCK.auctions, MOCK.auctionTotal = {}, 0
UI.Perform(VP.decision)
respond()
check(#MOCK.queries == 2, "insufficient affordable lots continue to next page")
respond()
if A.waiting then respond() end
check(A.results and #A.results > 0 and A.results[1].unit == 10000, "affordable lots from first page retained")

-- Empty result remains a valid empty result.
reset()
MOCK.auctionPages = { {} }
MOCK.auctions, MOCK.auctionTotal = {}, 0
UI.Perform(VP.decision)
respond()
check(not A.waiting and A.scanInfo and #A.results == 0 and not A.scanInfo.over, "empty search result accepted")

-- Buy every material for the step in stacks, confirming with the actual ruRU message.
reset()
function QueryAuctionItems(...) return query(...) end

local function goodsLeft()
  local out = 0
  for _, n in pairs(VP.plan.buyNow or {}) do out = out + n end
  return out
end
local purchased = {}
local staleDecision
for turn = 1, 60 do
  VP.Refresh()
  local b = UI.NextBuy(VP.plan)
  if not b then break end
  local name = VP.Planner.ItemName(VP.plan.prof, b.id)
  AUCTIONATOR_PRICE_DATABASE["WoW Circle 3.3.5a x1_Alliance"][name] = 20000
  if A.itemID ~= b.id or not A.results or #A.results == 0 then
    local q1 = math.min(3, b.count)
    local rest = b.count - q1
    -- First page contains only part when possible; otherwise one covering stack.
    if b.id == 1529 and rest > 0 then
      MOCK.auctionPages = { lots(b.id, 1, 10000, q1) }
    else
      MOCK.auctionPages = { lots(b.id, 1, 10000, b.count + 2), lots(b.id, 1, 11000, 1) }
    end
    A.ClearSession()
    UI.Perform(VP.decision)
    MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
    VP.Refresh()
  end
  check(VP.decision.click == "buy", "ready to buy " .. name .. ": " .. tostring(VP.decision.label))
  if VP.decision.click ~= "buy" then break end
  local lot = A.results[1]
  staleDecision = { click = "buy", buy = { id = b.id, count = b.count } }
  MOCK.queries = {}
  local before = #MOCK.bids
  UI.Perform(VP.decision)
  check(#MOCK.bids == before + 1, "purchase placed for " .. name)
  if #MOCK.bids == before then break end
  purchased[b.id] = (purchased[b.id] or 0) + lot.count

  if lot.count >= b.count then
    check(#MOCK.queries == 0, "buying enough " .. name .. " sends no query: " .. #MOCK.queries)
    check(not A.waiting and not A.queued, "buying enough leaves no pending scan")
  else
    check(#MOCK.queries == 1, "partial purchase exhausting cache rescans for remaining " .. name .. ": " .. #MOCK.queries)
  end

  MOCK.money = MOCK.money - lot.buyout
  MOCK.fire("CHAT_MSG_SYSTEM", "Вы выиграли торги. Куплен предмет: " .. name .. ".")
  -- The same purchase also changes money; must not be counted twice.
  MOCK.fire("PLAYER_MONEY")
  clock = clock + 1
  VP.Refresh()
  check((M.TransitPending()[b.id] or 0) == purchased[b.id],
    "whole stacks recorded once in transit for " .. name .. ": " .. tostring(M.TransitPending()[b.id]))
  if lot.count < b.count then
    A.ClearSession()
  end
end

VP.Refresh()
check(goodsLeft() == 0 and UI.NextBuy(VP.plan) == nil, "nothing left to buy")
check(VP.decision.click == "window", "completed purchases do not offer search or buy: " .. tostring(VP.decision.click))
check(UI.LauncherText(VP.decision, VP.plan) == "Открой почтовый ящик — я заберу покупки",
  "launcher says go to mail: " .. tostring(UI.LauncherText(VP.decision, VP.plan)))
check(has(UI.Instruction(VP.decision, VP.plan), "Главное: дождись доставки; на почте я заберу") and has(UI.Instruction(VP.decision, VP.plan), "(почта)"), "main instruction says go to mail")

MOCK.queries = {}
UI.Perform(VP.decision)
UI.Perform(staleDecision)
UI.Perform({ click = "search", buy = staleDecision.buy })
VP.Refresh()
A.Poll()
check(#MOCK.queries == 0, "repeated and stale clicks do not scan when nothing is needed")

-- A direct zero-need purchase must not restart scanning either.
A.itemID = staleDecision.buy.id
A.results = {}
A.Buy(VP.plan.prof, 0)
check(#MOCK.queries == 0, "zero needed count does not scan")

-- Outstanding queued scan is cancelled once the plan has nothing to buy.
A.Search(VP.plan.prof, staleDecision.buy.id)
A.QueuePage(1)
MOCK.queries = {}
VP.Refresh()
A.Poll()
check(not A.waiting and not A.queued and #MOCK.queries == 0, "queued scan cancelled when nothing is needed")

AuctionFrame:Hide()
VP.Refresh()
check(has(UI.LauncherText(VP.decision, VP.plan), "почт"), "away from auction still points to mail: " .. tostring(VP.decision.label))

print(string.format("%d checks, %d failures", count, fails))
if fails > 0 then os.exit(1) end
