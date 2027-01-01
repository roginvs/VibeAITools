dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end

local G = 10000
local BAR = 3860
local clock = 2000
function GetTime() return clock end
function time() return 1798700000 + math.floor(clock - 2000) end
function UnitName(unit) if unit == "player" then return "Булкобаба" end end

StaticPopupDialogs = {}
function StaticPopup_Show(which, text) return { which = which, text = text } end
function StaticPopup_Hide() end

AuctionFrame = MOCK.newRegion("frame", "AuctionFrame")
AuctionFrame:Hide()
MailFrame = MOCK.newRegion("frame", "MailFrame")
MailFrame:Hide()
TradeSkillFrame = MOCK.newRegion("frame", "TradeSkillFrame")
TradeSkillFrame:Hide()
MerchantFrame = MOCK.newRegion("frame", "MerchantFrame")
MerchantFrame:Hide()

MOCK.skills = { { name = "Ювелирное дело", rank = 150, max = 225 } }
MOCK.bags = { [0] = {} }
MOCK.prices = { [BAR] = 500, [20961] = 800 }
AUCTIONATOR_PRICE_DATABASE = {
  ["WoW Circle 3.3.5a x1_Alliance"] = {
    ["Мифриловый слиток"] = 100000,
    ["Цитриновое кольцо быстрого исцеления"] = 50000,
    ["Аквамарин"] = 20000,
  },
}
MOCK.load()
local VP = VibeProf
local A, UI, M = VP.Auction, VP.UI, VP.Mail
local prof = VP.professions.jc

-- 1. Data_JC integrity: every recipe item, reagent and design has a ruRU name in prof.items
local missingNames = 0
for _, r in pairs(prof.recipes) do
  if r.item and not prof.items[r.item] then missingNames = missingNames + 1 end
  if r.design and not prof.items[r.design] then missingNames = missingNames + 1 end
  for _, rg in ipairs(r.reagents) do
    if not prof.items[rg[1]] then missingNames = missingNames + 1 end
  end
end
check(missingNames == 0, "all Data_JC items have ruRU names in prof.items (missing=" .. missingNames .. ")")

-- 2. VP.Money handles negative copper
check(VP.Money(-12345) == "-1з 23с", "VP.Money negative: " .. tostring(VP.Money(-12345)))

-- 3. A.Scan skips player's own lots
AuctionFrame:Show()
MOCK.fire("AUCTION_HOUSE_SHOW")
local origInfo = GetAuctionItemInfo
function GetAuctionItemInfo(_, i)
  local a = MOCK.auctions[i]
  if a then return a.name, "tex", a.count, 1, 1, 1, 1, 1, a.buyout, 0, nil, a.owner end
end
MOCK.auctions = {
  { id = BAR, name = "Мифриловый слиток", count = 1, buyout = 10000, owner = "Булкобаба" },
  { id = BAR, name = "Мифриловый слиток", count = 1, buyout = 50000, owner = "Другойигрок" },
}
local lots = A.Scan(prof, BAR, 5)
check(#lots == 1 and lots[1].buyout == 50000, "A.Scan skips own lots: count=" .. #lots)

-- 4. A.Search ignores click while A.resultsReady is true (between AUCTION_ITEM_LIST_UPDATE and VP.Refresh)
MOCK.queries = {}
A.Search(prof, BAR)
local q1 = #MOCK.queries
MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
check(A.resultsReady == true and not A.waiting, "resultsReady set after AUCTION_ITEM_LIST_UPDATE")
A.Search(prof, BAR)
check(#MOCK.queries == q1 and A.resultsReady == true, "click during resultsReady does not restart scan from page 0")

-- 5. UI_ERROR_MESSAGE fails pending bid immediately so SettlePending does NOT mark it in transit
M.DiscardPending()
VP.db.mailBuys = {}
M.BeginPurchase(BAR, { name = "Мифриловый слиток", count = 10, buyout = 50000, index = 1 })
check(M.HasPending(), "bid is pending")
MOCK.fire("UI_ERROR_MESSAGE", "Предмет не найден.")
check(not M.HasPending(), "UI_ERROR_MESSAGE fails pending bid immediately")
clock = clock + 15
M.SettlePending()
check((M.TransitPending()[BAR] or 0) == 0, "failed bid is not recorded in transit")

-- 6. A.PostOne caps to surplus (never posts items still needed by the route) and passes 2 args to CalculateAuctionDeposit
MOCK.skills = { { name = "Ювелирное дело", rank = 350, max = 375 } }
MOCK.bags = {
  [0] = {
    { id = BAR, count = 20 }, -- surplus (route at 350 doesn't need mithril, except we simulate totalCount=60)
  },
}
VP.Refresh()
local ah = VP.Sell.Surplus(VP.plan)
local st = ah[1]
check(st ~= nil and st.id == BAR, "mithril stack is AH surplus at 350")
local posted, depositArgs = {}, nil
MOCK.sellSlot = nil
function PickupContainerItem(bag, slot) MOCK.cursor = { bag = bag, slot = slot } end
function ClickAuctionSellItemButton()
  if MOCK.cursor then
    local it = MOCK.bags[MOCK.cursor.bag][MOCK.cursor.slot]
    MOCK.sellSlot = { name = "Мифриловый слиток", count = it.count, bag = MOCK.cursor.bag, slot = MOCK.cursor.slot }
    MOCK.cursor = nil
  else
    MOCK.sellSlot = nil
  end
end
function GetAuctionSellItemInfo()
  -- Client reports totalCount=60 across bags, stackCount=20, but only 20 are surplus!
  if MOCK.sellSlot then return MOCK.sellSlot.name, "tex", MOCK.sellSlot.count, 1, 1, 500, 25, 20, 60 end
end
function CalculateAuctionDeposit(dur, total, extra)
  depositArgs = { dur = dur, total = total, extra = extra }
  return 100
end
function StartAuction(bid, buyout, dur, stack, stacks)
  posted[#posted + 1] = { bid = bid, buyout = buyout, dur = dur, stack = stack, stacks = stacks }
  MOCK.sellSlot = nil
end
function CursorHasItem() return MOCK.cursor ~= nil end
function ClearCursor() MOCK.cursor = nil end

A.sell = { id = BAR, name = "Мифриловый слиток", scanned = true, lowestUnit = 100000 }
local ok, msg = A.PostOne(prof, st)
check(ok, "PostOne succeeds: " .. tostring(msg))
check(#posted == 1 and posted[1].stack == 20 and posted[1].stacks == 1,
  "PostOne caps to surplus (20), not totalCount (60): stack=" .. tostring(posted[1] and posted[1].stack) .. " stacks=" .. tostring(posted[1] and posted[1].stacks))
check(depositArgs and depositArgs.dur == 3 and depositArgs.total == 20 and depositArgs.extra == nil,
  "CalculateAuctionDeposit called with 3.3.5a 2-arg signature")

-- 7. A.PostOne checks A.posting BEFORE touching the sell slot, and VP.Bags blocks during A.posting
A.posting = { id = BAR, stacks = 5, at = clock }
check(VP.Bags.Blocked() == "auction", "VP.Bags pauses during A.posting: " .. tostring(VP.Bags.Blocked()))
local ok2 = A.PostOne(prof, st)
check(not ok2 and MOCK.sellSlot == nil, "PostOne while A.posting leaves sell slot untouched")

-- 8. A.ClearSession clears A.sell and A.posting on AUCTION_HOUSE_CLOSED
A.sell = { id = BAR, waiting = true, at = clock }
MOCK.fire("AUCTION_HOUSE_CLOSED")
check(A.sell == nil and A.posting == nil, "AUCTION_HOUSE_CLOSED clears A.sell and A.posting")

-- 9. Interleaved post executes even while buy query is throttled/queued
AuctionFrame:Show()
MOCK.fire("AUCTION_HOUSE_SHOW")
A.queued = true
A.itemID = 7909
A.itemName = "Аквамарин"
A.sell = { id = BAR, name = "Мифриловый слиток", scanned = true, lowestUnit = 100000 }
clock = clock + 4 -- the mocked auction above intentionally leaves the item in bags
local beforePost = #posted
UI.Perform({ click = "post", sell = st })
check(#posted == beforePost + 1, "interleaved post is not blocked by buy throttle")
A.queued = nil

-- 10. A.SellScan does not clobber buy session A.itemID / A.itemName
A.itemID = 7909
A.itemName = "Аквамарин"
A.sellCache = nil
MOCK.canQuery = true
A.SellScan(prof, BAR)
check(A.itemID == 7909 and A.itemName == "Аквамарин", "SellScan preserves buy session itemID/itemName")
check(A.sell and A.sell.id == BAR and A.sell.name == "Мифриловый слиток", "SellScan stores id/name on A.sell")

-- 11. staleSearch allows bulk-mode future-step purchases
AuctionFrame:Show()
MOCK.skills = { { name = "Ювелирное дело", rank = 150, max = 225 } }
MOCK.bags = { [0] = { { id = BAR, count = 200 } } }
VP.db.bulk = { on = true, target = 225, auth = true, authTarget = 225, budget = 99999999, spent = 0 }
VP.Refresh()
local bulkBuy = UI.NextBuy(VP.plan)
check(bulkBuy ~= nil and (VP.plan.buyNow[bulkBuy.id] or 0) == 0, "bulk mode picks a future-step item")
if bulkBuy then
  MOCK.queries = {}
  A.ClearSession()
  UI.Perform({ click = "search", buy = bulkBuy })
  check(#MOCK.queries == 1, "staleSearch does not block bulk-mode future-step search: queries=" .. #MOCK.queries)
end
VP.db.bulk = { on = false }
AuctionFrame:Hide()

-- 12. Multi-craft stays busy while UnitCastingInfo("player") is active even after 1st UNIT_SPELLCAST_SUCCEEDED
MOCK.casting = "Цитриновое кольцо быстрого исцеления"
function UnitCastingInfo(u) if u == "player" then return MOCK.casting end end
UI.craftBusyUntil = clock + 40
UI.craftBusyName = "Цитриновое кольцо быстрого исцеления x10"
MOCK.fire("UNIT_SPELLCAST_SUCCEEDED", "player")
check(UI.BusyStatus({ click = "craft" }) ~= nil, "multi-craft stays busy after 1st item finishes while still casting")
MOCK.casting = nil
MOCK.fire("UNIT_SPELLCAST_STOP", "player")
check(UI.BusyStatus({ click = "craft" }) == nil, "craft busy clears when cast stops")

-- 13. PreClick + synchronous TRADE_SKILL_SHOW + PostClick handles both open and already-open JC window
local btn = UI.button
local attrs = {}
btn.SetAttribute = function(self, k, v) attrs[k] = v end
btn.GetAttribute = function(self, k) return attrs[k] end
MOCK.skills = { { name = "Ювелирное дело", rank = 1, max = 75 } }
MOCK.bags = { [0] = { { id = 2840, count = 120 } } }
VP.db.recipes.jc = { [25255] = true }
TradeSkillFrame:Hide()
VP.Refresh()
check(btn.secureOpen == true and attrs.type1 == "spell", "closed JC sets secureOpen")
-- Simulate real client click: PreClick -> secure spell opens TradeSkillFrame synchronously -> PostClick
btn._scripts.PreClick(btn, "LeftButton")
TradeSkillFrame:Show()
MOCK.trade = { { spell = 25255, name = "Тонкая медная проволока", colour = "optimal", avail = 10 } }
local craftsBefore = #MOCK.crafts
btn._scripts.PostClick(btn, "LeftButton")
check(#MOCK.crafts == craftsBefore, "opening click shows hint instead of double-acting")
-- Next click while JC is already open: PreClick refreshes and clears secureOpen, PostClick crafts
btn._scripts.PreClick(btn, "LeftButton")
check(btn.secureOpen == false and attrs.type1 == nil, "PreClick clears stale secureOpen when JC is already open")
btn._scripts.PostClick(btn, "LeftButton")
check(#MOCK.crafts == craftsBefore + 1, "second click crafts immediately: " .. #MOCK.crafts)

print(checks .. " checks, " .. fails .. " failures")
if fails > 0 then os.exit(1) end
