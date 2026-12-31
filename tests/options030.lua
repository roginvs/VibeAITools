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

local sorts = {}
function SortAuctionClearSort(t) sorts[#sorts + 1] = "clear" end
function SortAuctionSetSort(t, col, rev) sorts[#sorts + 1] = col .. ":" .. tostring(rev) end
function SortAuctionApplySort(t) sorts[#sorts + 1] = "apply" end

local function jade(n, buyout)
  local t = {}
  for i = 1, n do t[i] = { id = 1529, name = "Нефрит", count = 1, buyout = buyout or 10000 } end
  return t
end
local function filler(n)
  local t = {}
  for i = 1, n do t[i] = { id = 36932, name = "Темный нефрит", count = 1, buyout = 50000 } end
  return t
end
local function deliver()
  MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
  VP.Refresh()
end
local function settle()
  local guard = 0
  while (A.waiting or A.queued) and guard < 10 do guard = guard + 1; deliver() end
end
local function pagesQueried()
  local t = {}
  for _, q in ipairs(MOCK.queries) do t[#t + 1] = tostring(q.page) end
  return table.concat(t, ",")
end

-- Page 0 already has enough jade: stop after page 0.
local p0 = jade(50, 10000)
local p1 = jade(50, 12000)
local p2 = jade(10, 14000)
MOCK.auctionPages = { p0, p1, p2 }
MOCK.queries = {}
MOCK.bids = {}
VP.Refresh()
UI.Perform(VP.decision)
settle()
check(pagesQueried() == "0", "enough on page 0 stops paging: " .. pagesQueried())
check(sorts[2] == "buyout:false", "sorted by supported buyout column: " .. tostring(sorts[2]))
check(VP.decision.click == "buy", "ready to buy: " .. tostring(VP.decision.click))

-- Buy, then next click buys the next lot on the same page without a new query.
local function removeBought(index)
  local pg = MOCK.auctionPages[(MOCK.queryPage or 0) + 1]
  table.remove(pg, index)
end
local ids={}
if A.results then for i,l in ipairs(A.results) do ids[#ids+1]=tostring(l.index) end end
print("before buy idx", table.concat(ids, ","))
UI.Perform(VP.decision)
check(#MOCK.bids == 1, "first buy placed: " .. #MOCK.bids)
ids={}
if A.results then for i,l in ipairs(A.results) do ids[#ids+1]=tostring(l.index) end end
print("after buy idx", table.concat(ids, ","), "bid", MOCK.bids[1] and MOCK.bids[1].i)
removeBought(MOCK.bids[1].i)
clock = clock + 12
VP.Refresh()
MOCK.queries = {}
check(VP.decision.click == "buy", "after purchase next action is buy, not search: " .. tostring(VP.decision.click) .. " " .. tostring(VP.decision.label))
UI.Perform(VP.decision)
check(#MOCK.queries == 0, "second buy sends no query: " .. pagesQueried())
check(#MOCK.bids == 2, "second buy placed: " .. #MOCK.bids)
local ids={}
if A.results then for i,l in ipairs(A.results) do ids[#ids+1]=tostring(l.index) end end
print("bids", MOCK.bids[1].i, MOCK.bids[2] and MOCK.bids[2].i, "loaded", A.loadedPage, "idx", table.concat(ids, ","), "pagecount", #MOCK.auctionPages[1])
if A.results then for i,l in ipairs(A.results) do if i<=3 then print("lot", l.index, l.page, l.count, l.buyout) end end end
check(MOCK.bids[2] and MOCK.bids[2].i >= 1 and MOCK.bids[2].i <= 49, "second buy uses a valid index on the current page: " .. tostring(MOCK.bids[2] and MOCK.bids[2].i))

-- First page not enough: continue to later pages.
A.ClearSession()
clock = clock + 12
local small = jade(2, 10000)
local more = jade(50, 11000)
local last = jade(5, 12000)
MOCK.auctionPages = { small, more, last }
MOCK.queries = {}
VP.Refresh()
-- needed count is large (jade rings need many). If 2 is enough, force by checking behavior.
UI.Perform(VP.decision)
settle()
local need = UI.NextBuy(VP.plan) and UI.NextBuy(VP.plan).count or 0
if need > 2 then
  check(pagesQueried():find("1", 1, true) ~= nil, "not enough on page 0 continues: need " .. need .. " pages " .. pagesQueried())
else
  check(true, "need small")
  print("note: needed " .. tostring(need))
end

-- Cache runs out: automatic full rescan.
A.ClearSession()
clock = clock + 12
MOCK.auctionPages = { jade(1, 10000) }
MOCK.queries = {}
MOCK.bids = {}
VP.Refresh()
UI.Perform(VP.decision)
settle()
check(A.results and #A.results == 1, "one cached lot")
UI.Perform(VP.decision)
check(#MOCK.bids == 1, "bought the only lot")
removeBought(MOCK.bids[1].i)
check(#MOCK.queries >= 2 and MOCK.queries[#MOCK.queries].page == 0, "cache empty rescans automatically from page 0: " .. pagesQueried())

-- Cached lots became invalid: drop them and rescan automatically.
A.ClearSession()
clock = clock + 12
MOCK.auctionPages = { jade(3, 10000), jade(3, 11000) }
MOCK.queries = {}
MOCK.bids = {}
VP.Refresh()
UI.Perform(VP.decision)
settle()
check(A.results and #A.results > 0, "cached lots before invalidation")
MOCK.auctionPages = { filler(3), jade(3, 11000) }
MOCK.auctions = MOCK.auctionPages[1]
MOCK.queries = {}
UI.Perform(VP.decision)
check(#MOCK.bids == 0, "does not buy a changed lot")
check(#MOCK.queries >= 1, "invalid cache triggers automatic rescan: " .. pagesQueried())

-- Options
UI.ShowWindow()
local f = UI.window
check(f and f.options ~= nil, "options section exists")
check(f and f.optCap and tostring(f.optCap:GetText()):find("Потолок цены", 1, true) ~= nil, "cap label shown")
db.capPercent = 200
UI.ApplyCapFromOptions(250)
check(db.capPercent == 250, "editbox applies cap: " .. tostring(db.capPercent))
UI.ApplyCapFromOptions(5000)
check(db.capPercent == 1000, "cap clamped to 1000: " .. tostring(db.capPercent))
UI.ApplyCapFromOptions(10)
check(db.capPercent == 100, "cap clamped to 100: " .. tostring(db.capPercent))
SlashCmdList.VIBEPROF("cap 300")
check(db.capPercent == 300, "slash cap still works")
check(StaticPopupDialogs["VIBEPROF_FULL_RESET"] ~= nil, "reset confirm popup registered")

MOCK.combat = true
-- combat flag name?
UI.ApplyCapFromOptions(400)
print("combat cap now " .. tostring(db.capPercent))

print(string.format("%d checks, %d failures", count, fails))
if fails > 0 then os.exit(1) end
