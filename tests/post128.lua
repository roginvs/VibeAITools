-- VibeProf 0.12.8: post after a sale scan before daily purchases; partial deposits.
dofile("tests/mock.lua")
local checks = 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then print("FAIL: " .. tostring(msg)) end
end
for _, name in ipairs({ "AuctionFrame", "MerchantFrame", "MailFrame", "TradeSkillFrame" }) do
  _G[name] = MOCK.newRegion("frame", name)
  _G[name]:Hide()
end
MOCK.skills = { { name = "Ювелирное дело", rank = 450, max = 450 } }
MOCK.bags = { [0] = { slots = 20 } }
MOCK.itemNames = {
  [36934] = "Око Зула",
  [36929] = "Огромный цитрин", [36920] = "Солнечный хрусталь", [42105] = "Брошь железных дворфов",
}
MOCK.load()
local VP = VibeProf
local E, UI = VP.Earn, VP.UI
local db = VP.InitDB()
db.auction48h = false -- this scenario uses 24h deposits
local cut
for _, c in ipairs(VP.EarnCuts) do if c.name == "Насыщенное Око Зула" then cut = c end end
MOCK.itemNames[cut.item] = cut.name
local K = "WoW Circle 3.3.5a x1_Alliance"
AUCTIONATOR_PRICE_DATABASE = { [K] = {
  ["Око Зула"] = 1000000, [cut.name] = 3000000,
  ["Огромный цитрин"] = 500000, ["Солнечный хрусталь"] = 500000,
  ["Багровый рубин"] = 1000000,
} }
GetItemInfo = function(id)
  if type(id) == "string" then id = tonumber(id:match("item:(%d+)")) or id end
  local n = MOCK.itemNames[id] or ("item" .. tostring(id))
  return n, nil, 2, 70, 0, "Самоцветы", "Самоцветы", 20, "", nil, 1000
end
local emblems = { [47241] = 328 }
GetItemCount = function(id)
  local n = emblems[id] or 0
  for _, b in pairs(MOCK.bags) do
    for _, it in pairs(b) do if type(it) == "table" and it.id == id then n = n + it.count end end
  end
  return n
end
local SELL = 41163
MOCK.itemNames[SELL] = "Титановый слиток"
AUCTIONATOR_PRICE_DATABASE[K]["Титановый слиток"] = 2000000
local gemInfo = GetItemInfo
GetItemInfo = function(id)
  local raw = id
  if type(id) == "string" then id = tonumber(id:match("item:(%d+)")) or id end
  if id == SELL then
    return MOCK.itemNames[SELL], nil, 1, 70, 0, "Хозяйственные товары", "Хозяйственные товары", 20, "", nil, 1000
  end
  return gemInfo(raw)
end
db.recipes = { jc = { [cut.spell] = true } }
db.emblemOn = true
db.sellFirst = true
db.earnBatch = 1; db.earnMax = 1
UI.Init()
VP.Modes.Set("earn")

local daily = false
IsQuestFlaggedCompleted = function() return true end
GetNumQuestLogEntries = function() return daily and 1 or 0 end
GetQuestLogTitle = function()
  if daily then return "Заказ от торговой компании: брошь Беспощадного солнца", 80, nil, nil, false, false, nil, 1, 12960 end
end

local function setBags(sellable)
  MOCK.bags = { [0] = { slots = 20 } }
  if sellable then MOCK.bags[0][1] = { id = SELL, count = 1 } end
  if daily then MOCK.bags[0][#MOCK.bags[0] + 1] = { id = 42105, count = 1 } end
end
local function refresh()
  VP.Auction.StopScan()
  VP.Auction.itemID = nil
  VP.Refresh()
  return VP.decision or {}
end
local function desc(d) return tostring(d.click) .. " / " .. tostring(d.label) end
local function contains(s, sub) return type(s) == "string" and s:find(sub, 1, true) ~= nil end
local function emblemHint(d, vendor)
  local h = d and d.optionalEmblem and d.optionalEmblem.label
  return h and contains(h, vendor) and not contains(d.label, vendor)
    and contains(UI.Instruction(d, VP.plan), h)
end

AuctionFrame:Show()

local A = VP.Auction
daily = true
db.emblemOn = false
MOCK.itemNames[SELL] = "Настой чистого колдунства"
AUCTIONATOR_PRICE_DATABASE[K]["Настой чистого колдунства"] = 17600
local baseInfo = GetItemInfo
GetItemInfo = function(id)
  local raw = id
  if type(id) == "string" then id = tonumber(id:match("item:(%d+)")) or id end
  if id == SELL then
    return MOCK.itemNames[SELL], nil, 1, 80, 0, "Хозяйственные товары", "Хозяйственные товары", 20, "", nil, 2500
  end
  return baseInfo(raw)
end

local cursor, auctionSlot
local posts = {}
function PickupContainerItem(b, s) cursor = { b, s } end
function ClickAuctionSellItemButton()
  if cursor then auctionSlot = cursor; cursor = nil else auctionSlot = nil end
end
function GetAuctionSellItemInfo()
  if not auctionSlot then return end
  local it = MOCK.bags[auctionSlot[1]][auctionSlot[2]]
  if it then return MOCK.itemNames[it.id], "tex", it.count, 2, 1, 100, 100, 20, 80 end
end
function ClearCursor() cursor = nil end
function CursorHasItem() return cursor ~= nil end
function CalculateAuctionDeposit(_, n) return n * 250 end
function StartAuction(bid, buyout, duration, size, num)
  posts[#posts + 1] = { size = size, num = num, total = size * num }
  MOCK.money = MOCK.money - size * num * 250
  local remaining = size * num
  for i = 1, 5 do
    local it = MOCK.bags[0][i]
    if it and it.id == SELL and remaining > 0 then
      local take = math.min(it.count, remaining)
      it.count = it.count - take
      remaining = remaining - take
      if it.count == 0 then MOCK.bags[0][i] = false end
    end
  end
  auctionSlot = nil
end

local function reset(money)
  AuctionFrame:Hide(); MOCK.fire("AUCTION_HOUSE_CLOSED")
  MOCK.bags = { [0] = { slots = 20 } }
  for i = 1, 4 do MOCK.bags[0][i] = { id = SELL, count = 20 } end
  MOCK.bags[0][6] = { id = 42105, count = 1 }
  A.posting = nil
  A.sell = nil
  A.sellCache = {}
  A.removing = nil
  VP.Sell.removing = {}
  cursor, auctionSlot = nil, nil
  posts = {}
  MOCK.money = money
  AuctionFrame:Show(); MOCK.fire("AUCTION_HOUSE_SHOW")
end
local function now()
  VP.Refresh()
  return VP.decision or {}
end
local function scan()
  local d = now()
  check(d.click == "sellscan", "starts with sale scan: " .. desc(d))
  UI.Perform(d)
  A.sell = A.sell or { id = SELL }
  A.sell.waiting, A.sell.queued, A.sell.scanned = false, false, true
  A.sell.lowestUnit = 10000
  A.sell.scannedAt = time()
  A.sellCache = A.sellCache or {}
  A.sellCache[SELL] = { lowestUnit = 10000, at = time() }
  return now()
end

-- Enough gold: the scanned sale is posted before the daily purchase.
reset(1500000)
local d = scan()
check(d.click == "post" and d.sell and d.sell.id == SELL, "post after scan before daily buy: " .. desc(d))

local purchase = VP.Daily.Decide(VP.plan)
UI.Perform(purchase)
check(VP.decision and VP.decision.click == "post", "stale daily click returns to posting: " .. desc(VP.decision or {}))

-- A daily purchase cannot consume the deposit reserved for the pending sale.
local deposit = VP.Sell.Deposit(SELL, 80, 2500)
MOCK.money = 38900 + deposit - 1
check(A.DailyDepositBlock(36929, 38900, VP.plan) ~= nil, "daily buy must leave gold for deposit")
MOCK.money = 38900 + deposit
check(A.DailyDepositBlock(36929, 38900, VP.plan) == nil, "daily buy allowed when deposit remains")

VP.Mail.HasPending = function() return true end
MOCK.money = 1500000
d = now()
check(d.click == "post", "post remains first during pending purchase: " .. desc(d))
VP.Mail.HasPending = function() return false end

d = now()
UI.Perform(d)
local function postedTotal()
  local n = 0
  for _, p in ipairs(posts) do n = n + p.total end
  return n
end
check(#posts == 4 and postedTotal() == 80, "next click posts all: " .. desc(d))

-- Not enough for the whole deposit: post as many as possible.
reset(1500000)
scan()
MOCK.money = 45 * 250
d = now()
check(d.click == "post" and contains(d.label, "x45"), "offers affordable quantity: " .. desc(d))
UI.Perform(d)
check(postedTotal() == 45, "posts 45 units: " .. tostring(postedTotal()))
check(MOCK.money >= 0, "deposit does not exceed gold")

-- Only enough for one unit.
reset(1500000)
scan()
MOCK.money = 250
d = now()
check(d.click == "post", "one unit is still posted: " .. desc(d))
UI.Perform(d)
check(#posts == 1 and posts[1].total == 1, "posts one unit")

-- Not even one unit.
reset(1500000)
d = scan()
MOCK.money = 249
local st = d.sell
local ok, msg = A.PostOne(VP.plan.prof, st)
check(not ok and contains(msg, "даже за") and #posts == 0, "zero affordable units: " .. tostring(msg))
d = now()
check(d.click ~= "post" and contains(d.label, "даже за"), "fallback explains missing deposit: " .. desc(d))

print("post128: " .. checks .. " checks")
