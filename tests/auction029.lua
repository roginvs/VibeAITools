dofile("tests/mock.lua")
local count, fails = 0, 0
local function check(cond, msg)
  count = count + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
local function has(s, sub) return type(s) == "string" and s:find(sub, 1, true) ~= nil end

local clock = 1000
function GetTime() return clock end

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
VP.db = db
AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = { ["Нефрит"] = 20000 } }

AuctionFrame = MOCK.newRegion("frame", "AuctionFrame")
AuctionFrame:Show()

local function filler(n, id, name)
  local t = {}
  for i = 1, n do t[i] = { id = id, name = name, count = 1, buyout = 50000 } end
  return t
end

-- Multi-page mixed result: Jade is on page 2 (index 1 of third page? page index 2 means third? pages are 0,1,2.
-- Put jade on page index 1, which is page 2.
local page0 = filler(50, 36932, "Темный нефрит")
local page1 = filler(49, 30420, "Тяжелое нефритовое кольцо")
page1[50] = { id = 1529, name = "Нефрит", count = 5, buyout = 40000 }
local page2 = filler(10, 36932, "Темный нефрит")
MOCK.auctionPages = { page0, page1, page2 }
MOCK.queries = {}
MOCK.canQuery = true
VP.Refresh()
check(UI.NextBuy(VP.plan) and UI.NextBuy(VP.plan).id == 1529, "next buy is Нефрит: " .. tostring(UI.NextBuy(VP.plan) and UI.NextBuy(VP.plan).id))
UI.Perform(VP.decision)
check(#MOCK.queries >= 1, "query sent")
local q = MOCK.queries[1]
check(q and q.page == 0, "first query uses page 0, got " .. tostring(q and q.page))
check(q and q.usable == nil, "isUsable is nil, got " .. tostring(q and q.usable))
check(q and q.name == "Нефрит", "query name Нефрит")

local function deliver()
  MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
  VP.Refresh()
end

local seenPages = {}
for _, qq in ipairs(MOCK.queries) do seenPages[qq.page] = true end
deliver() -- page 0
check(A.waiting or A.queued, "continues to next page")
deliver() -- page 1 with jade
-- may load buy page if best is not on last scanned page
local guard = 0
while (A.waiting or A.queued) and guard < 8 do
  guard = guard + 1
  deliver()
end
check(A.results and #A.results > 0, "jade lots found across pages: " .. tostring(A.results and #A.results) .. " status " .. tostring(A.status))
check(A.results and A.results[1] and A.results[1].itemID == 1529, "result is item 1529")
check(not has(A.status or "", "выкупн"), "no bad wording")
check(VP.decision.click == "buy", "ready to buy jade: " .. tostring(VP.decision.click) .. " " .. tostring(VP.decision.label))
local pages = {}
for _, qq in ipairs(MOCK.queries) do pages[tostring(qq.page)] = true end
check(pages["1"] and pages["2"], "scanned later pages: " .. table.concat((function() local t={} for k in pairs(pages) do t[#t+1]=k end return t end)(), ","))
UI.Perform(VP.decision)
check(#MOCK.bids == 1 and MOCK.bids[1].bid == 40000, "buys the jade lot from page 2: " .. tostring(MOCK.bids[1] and MOCK.bids[1].bid))

-- Throttle queues and auto sends
A.ClearSession()
MOCK.queries = {}
MOCK.canQuery = false
VP.Refresh()
clock = clock + 12
VP.Refresh()
UI.Perform(VP.decision)
check(A.queued == true, "throttled click queues query")
check(#MOCK.queries == 0, "throttled click does not query yet")
MOCK.canQuery = true
A.Poll()
check(#MOCK.queries == 1 and MOCK.queries[1].page == 0, "queued query fires when throttle ends")
check(A.waiting == true, "query is waiting for list")

-- Lost list update retries, then next click recovers
clock = clock + 6
A.Poll()
check(#MOCK.queries >= 2, "lost update retries automatically: " .. tostring(#MOCK.queries))
A.retries = 2
A.waiting = true
A.queryAt = clock
clock = clock + 6
A.CheckTimeout()
check(not A.waiting, "after retries waiting ends")
MOCK.queries = {}
UI.Perform(VP.decision)
check(#MOCK.queries >= 1, "next click starts a new search")

-- Empty result wording after full scan
A.ClearSession()
MOCK.auctionPages = { filler(3, 36932, "Темный нефрит") }
MOCK.canQuery = true
VP.Refresh()
UI.Perform(VP.decision)
deliver()
check(has(A.status or "", "с ценой выкупа"), "empty wording mentions buyout price: " .. tostring(A.status))
check(has(A.status or "", "просмотрено"), "empty wording mentions pages: " .. tostring(A.status))
check(not has(A.status or "", "выкупн"), "no выкупных wording")

-- Debug buffer
VP.Debug.Add("test line")
check(type(VP.db.debug) == "table" and #VP.db.debug > 0, "debug buffer stored")
SlashCmdList.VIBEPROF("debug")

print(string.format("%d checks, %d failures", count, fails))
if fails > 0 then os.exit(1) end
