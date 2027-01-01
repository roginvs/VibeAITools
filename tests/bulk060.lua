dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
local function has(s, part) return type(s) == "string" and s:find(part, 1, true) ~= nil end

local popup
StaticPopupDialogs = {}
function StaticPopup_Show(which, text)
  popup = { which = which, text = text }
  return popup
end

MOCK.skills = { { name = "Ювелирное дело", rank = 150, max = 225 } }
MOCK.bags = { [0] = { { id = 3860, count = 20 } } }
MOCK.money = 100000000
MOCK.load()
local VP = VibeProf
local P = VP.Planner
local db = VP.InitDB()
db.bulk = { on = true, target = 225 }
local plan = P.Build("jc")
local b = P.BulkPlan(plan)
check(b.target == 225, "bulk target 225")
check(b.buy[3860] == 150, "mithril to 225 minus 20 bags: " .. tostring(b.buy[3860]))
check((b.gross[3860] or 0) == 170, "gross mithril 170: " .. tostring(b.gross[3860]))

db.bulk.target = 180
b = P.BulkPlan(plan)
check(b.buy[3860] == 60, "mithril to 180 minus bags: " .. tostring(b.buy[3860]))

-- bank and transit
db.bank = { updatedAt = time(), items = { [3860] = 30 } }
VP.Mail.AddRecord(3860, 10)
plan = P.Build("jc")
b = P.BulkPlan(plan)
check(b.buy[3860] == 20, "bank and transit subtracted: " .. tostring(b.buy[3860]))
db.bank = nil
db.mailBuys = {}

-- recipe option
db.bulk.target = 225
db.choices = { jc = { truesilver = "citrine" } }
plan = P.Build("jc")
b = P.BulkPlan(plan)
check((b.gross[3860] or 0) == 130, "citrine option uses 130 mithril: " .. tostring(b.gross[3860]))
db.choices = {}

-- default milestone
db.bulk = { on = true }
MOCK.skills[1].rank = 150
plan = P.Build("jc")
check(P.BulkTarget(plan.prof, 150) == 225, "next milestone after 150 is 225: " .. P.BulkTarget(plan.prof, 150))
check(P.BulkTarget(plan.prof, 320) == 350, "next milestone after 320 is 350")
check(P.BulkTarget(plan.prof, 360) == 375, "next milestone after 360 is 375")

-- confirm popup
db.bulk = { on = true, target = 180 }
MOCK.bags = { [0] = {} }
AuctionFrame = MOCK.newRegion("frame", "AuctionFrame")
AuctionFrame:Show()
AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = { ["Мифриловый слиток"] = 160000 } }
VP.Refresh()
check(VP.UI.BulkShopping(VP.plan), "bulk shopping active")
local consumed = VP.Auction.BulkNeedsConfirm(VP.plan)
check(consumed and popup and popup.which == "VIBEPROF_BULK_CONFIRM", "first bulk click asks confirmation")
check(popup and has(popup.text, "Мифриловый слиток") and has(popup.text, "Оценка по Аукционатору"), "popup lists items and estimate: " .. tostring(popup and popup.text))
check(not VP.Auction.BulkAuthorized(VP.plan), "not authorized before confirm")
StaticPopupDialogs["VIBEPROF_BULK_CONFIRM"].OnAccept()
check(VP.Auction.BulkAuthorized(VP.plan), "confirm authorizes bulk purchase")
local budget = db.bulk.budget
local total = VP.Auction.BulkEstimate(VP.plan)
check(budget == math.floor(total * 1.15), "budget is estimate plus 15%")

-- sell decision
MOCK.prices = { [3860] = 100, [25439] = 50, [42225] = 1000, [36923] = 100, [20970] = 100 }
AUCTIONATOR_PRICE_DATABASE["WoW Circle 3.3.5a x1_Alliance"]["Мифриловый слиток"] = 160000
AUCTIONATOR_PRICE_DATABASE["WoW Circle 3.3.5a x1_Alliance"]["Кольцо с тигровым глазом"] = 100
plan = P.Build("jc")
local where = VP.Sell.Where(plan.prof, 3860, 39, 100)
check(where == "ah", "surplus mithril goes to auction: " .. tostring(where))
where = VP.Sell.Where(plan.prof, 25439, 1, 50)
check(where == "vendor", "cheap product stays with vendor: " .. tostring(where))

MOCK.skills[1].rank = 375
MOCK.skills[1].max = 450
MOCK.bags = { [0] = {
  { id = 3860, count = 39 },
  { id = 42225, count = 2 },
  { id = 36923, count = 2 },
  { id = 20970, count = 1 },
  { id = 25439, count = 3 },
} }
db.bulk = { on = false }
plan = P.Build("jc")
local ah, vendor = VP.Sell.Surplus(plan)
local seen = {}
for _, st in ipairs(ah) do seen[st.id] = "ah" end
for _, st in ipairs(vendor) do seen[st.id] = seen[st.id] or st.where end
check(seen[42225] == nil, "Dragon's Eye protected")
check(seen[36923] == nil, "Chalcedony protected")
check(seen[20970] == nil, "design protected")
check(seen[3860] == "ah", "extra mithril listed for auction: " .. tostring(seen[3860]))

-- posting one stack
local posted = {}
function PickupContainerItem(bag, slot) MOCK.cursor = { bag = bag, slot = slot } end
function ClickAuctionSellItemButton()
  if MOCK.cursor then
    local it = MOCK.bags[MOCK.cursor.bag][MOCK.cursor.slot]
    MOCK.sellSlot = { name = "x", count = it.count, bag = MOCK.cursor.bag, slot = MOCK.cursor.slot }
    MOCK.cursor = nil
  elseif MOCK.sellSlot then
    MOCK.sellSlot = nil
  end
end
function GetAuctionSellItemInfo()
  if MOCK.sellSlot then return MOCK.sellSlot.name, "tex", MOCK.sellSlot.count end
end
function StartAuction(bid, buyout, duration, stack, stacks)
  posted[#posted + 1] = { bid = bid, buyout = buyout, duration = duration, stack = stack, stacks = stacks }
  local sl = MOCK.sellSlot
  if sl then MOCK.bags[sl.bag][sl.slot] = false end
  MOCK.sellSlot = nil
end
function CursorHasItem() return MOCK.cursor ~= nil end
function ClearCursor() MOCK.cursor = nil end
function CalculateAuctionDeposit() return 100 end

AuctionFrame:Show()
local st = ah[1]
check(st ~= nil, "have auction stack")
if st then
  VP.Auction.sell = { id = st.id, scanned = true, lowestUnit = 150000 }
  local ok, msg = VP.Auction.PostOne(plan.prof, st)
  check(ok, "post one stack: " .. tostring(msg))
  check(#posted == 1, "one click posts one stack: " .. #posted)
  check(posted[1] and posted[1].duration == 3, "duration 48h by default")
  check(posted[1] and posted[1].stack == math.min(20, st.count), "stack of 20 for trade goods (0.12.17)")
  local floor = math.ceil(100 * 1.2)
  check(posted[1] and posted[1].buyout / st.count >= floor, "not below vendor x1.2")
end

-- window sections exist
VP.UI.ShowWindow()
local f = VP.UI.window
check(f and f.bulkMode ~= nil, "mode button exists")
check(f and f.sellToggle ~= nil, "sell toggle exists")
check(f and f.optDebug ~= nil and f.optHelp ~= nil, "service buttons exist")
check(f and f.headSkill ~= nil, "header exists")

print(string.format("%d checks, %d failures", checks, fails))
if fails > 0 then os.exit(1) end
