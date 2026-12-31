dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end

local BAR, KIT = 3860, 20815
local clock = 1000
function GetTime() return clock end
function time() return 1798700000 + math.floor(clock - 1000) end

AuctionFrame = MOCK.newRegion("frame", "AuctionFrame"); AuctionFrame:Hide()
MerchantFrame = MOCK.newRegion("frame", "MerchantFrame"); MerchantFrame:Hide()
MailFrame = MOCK.newRegion("frame", "MailFrame"); MailFrame:Hide()
TradeSkillFrame = MOCK.newRegion("frame", "TradeSkillFrame"); TradeSkillFrame:Hide()
MOCK.skills = { { name = "Ювелирное дело", rank = 150, max = 225 } }
MOCK.bags = { [0] = { slots = 4 } }
MOCK.prices = { [BAR] = 100 }
MOCK.load()
local VP = VibeProf
local S, A, UI = VP.Sell, VP.Auction, VP.UI
VP.db.autoBags = false

local cursor, pending = nil, {}
local splits, sales, posts = 0, {}, {}
local hardware = false
local delayed = false
local failDrop = false
local families = {}

function GetItemInfo(id)
  local names = { [BAR] = "Мифриловый слиток", [KIT] = "Набор ювелира" }
  local price = MOCK.prices[id] or 0
  return names[id], nil, nil, nil, nil, "Хозяйственные товары", "Металл и камень", 20, nil, nil, price
end
function GetContainerNumFreeSlots(bag)
  local b = MOCK.bags[bag]
  if not b then return 0, 0 end
  local n = 0
  for i = 1, b.slots or #b do if not b[i] then n = n + 1 end end
  return n, families[bag] or 0
end
function CursorHasItem() if cursor then return 1 end return nil end
function GetCursorInfo() if cursor then return "item", cursor.id end end
function ClearCursor() error("must not clear cursor unexpectedly") end

local function total(id)
  local n = 0
  for bag = 0, 4 do
    local b = MOCK.bags[bag] or {}
    for i = 1, b.slots or #b do
      if b[i] and b[i].id == id then n = n + b[i].count end
    end
  end
  return n
end

function SplitContainerItem(bag, slot, n)
  assert(not cursor, "cursor busy")
  local it = MOCK.bags[bag][slot]
  assert(it and not it.locked and n > 0 and n < it.count, "invalid split")
  splits = splits + 1
  it.locked = 1
  cursor = { id = it.id, count = n, bag = bag, slot = slot }
end

function PickupContainerItem(bag, slot)
  local b = MOCK.bags[bag]
  local it = b[slot] or nil
  if not cursor then
    if it then cursor = { id = it.id, count = it.count, bag = bag, slot = slot, whole = true }; it.locked = 1 end
    return
  end
  if cursor.whole then return end
  assert(not it, "split must go into an empty slot")
  if failDrop then return end
  local c = cursor
  cursor = nil
  local src = MOCK.bags[c.bag][c.slot]
  if delayed then
    b[slot] = { id = c.id, count = c.count, locked = 1 }
    -- Server has not yet reduced the source count.
    pending[#pending + 1] = function()
      src.count = src.count - c.count
      src.locked = nil
      b[slot].locked = nil
    end
  else
    src.count = src.count - c.count
    b[slot] = { id = c.id, count = c.count, locked = 1 }
    pending[#pending + 1] = function()
      src.locked = nil
      b[slot].locked = nil
    end
  end
  MOCK.fire("BAG_UPDATE", bag)
end

local sellSlot
function ClickAuctionSellItemButton()
  if cursor then
    local it = MOCK.bags[cursor.bag][cursor.slot]
    sellSlot = { id = it.id, count = it.count, bag = cursor.bag, slot = cursor.slot }
    cursor = nil
  elseif sellSlot then
    local it = MOCK.bags[sellSlot.bag][sellSlot.slot]
    if it then it.locked = nil end
    sellSlot = nil
  end
end
function GetAuctionSellItemInfo()
  if sellSlot then return "Мифриловый слиток", "tex", sellSlot.count, 1, 1, 100, 100, 20, total(sellSlot.id) end
end
function CalculateAuctionDeposit() return 10 end

local function removeLater(bag, slot, count)
  local it = MOCK.bags[bag][slot]
  it.locked = 1
  pending[#pending + 1] = function()
    -- Remove the requested count, taking additional amounts from other stacks if needed.
    local remaining = count
    local first = MOCK.bags[bag][slot]
    if first then
      local n = math.min(first.count, remaining)
      first.count = first.count - n
      remaining = remaining - n
      first.locked = nil
      if first.count == 0 then MOCK.bags[bag][slot] = false end
    end
    assert(remaining == 0, "test sale spans multiple stacks")
  end
end

function UseContainerItem(bag, slot)
  assert(hardware, "vendor sale requires a hardware click")
  assert(VP.Sell.IsOpen(), "merchant closed")
  local it = MOCK.bags[bag][slot]
  assert(it and not it.locked, "sold a locked or empty slot")
  sales[#sales + 1] = { id = it.id, count = it.count }
  removeLater(bag, slot, it.count)
end
function StartAuction(bid, buyout, duration, stack, stacks)
  assert(hardware, "auction posting requires a hardware click")
  assert(sellSlot, "no auction item")
  posts[#posts + 1] = { bid = bid, buyout = buyout, count = stack * stacks }
  local sl = sellSlot
  sellSlot = nil
  removeLater(sl.bag, sl.slot, stack * stacks)
end

local function tick(dt)
  clock = clock + (dt or 0.1)
  local f = S.splitFrame
  if f and f._scripts.OnUpdate and f:IsShown() then f._scripts.OnUpdate(f, dt or 0.1) end
end
local function settle()
  local list = pending
  pending = {}
  for _, fn in ipairs(list) do fn() end
  MOCK.fire("ITEM_LOCK_CHANGED")
  tick()
  VP.Refresh()
end
local function click()
  hardware = true
  local btn = UI.button
  btn._scripts.PreClick(btn, "LeftButton")
  btn._scripts.PostClick(btn, "LeftButton")
  hardware = false
end

local function reset(where, opts)
  opts = opts or {}
  pending, cursor, sellSlot = {}, nil, nil
  splits, sales, posts = 0, {}, {}
  delayed, failDrop = opts.delayed or false, false
  families = opts.families or {}
  clock = clock + 20
  MOCK.combat = false
  S.splitting, S.prepared, S.removing = nil, nil, {}
  A.ClearSession()
  A.sellCache = nil
  local name = "Мифриловый слиток"
  AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = { [name] = where == "ah" and 100000 or 100 } }
  VP.db.sellAH = true
  VP.db.bank = { items = { [BAR] = opts.bank or 165 }, updatedAt = time() }
  VP.db.bulk = { on = false }
  MerchantFrame:Hide(); AuctionFrame:Hide()
  MOCK.bags = opts.bags or { [0] = { slots = 4, [1] = { id = BAR, count = 10 } } }
  if where == "ah" then AuctionFrame:Show() else MerchantFrame:Show() end
  VP.Refresh()
end

-- Vendor: split exactly the surplus, wait for locks, then sell on a later click.
reset("vendor")
local plan = VP.plan
check(plan.leftover[BAR] == 5, "five mithril are surplus")
check(VP.decision.click == "sell", "vendor offers split: " .. tostring(VP.decision.label))
click()
check(splits == 1 and #sales == 0, "first vendor click only splits")
check(MOCK.bags[0][1].count == 5 and MOCK.bags[0][2] and MOCK.bags[0][2].count == 5, "split leaves five and separates five")
for _ = 1, 5 do click(); tick() end
check(splits == 1 and #sales == 0, "spam clicks while locked do nothing")
check(VP.decision.click == "wait", "waiting for unlock")
check(VP.Bags.Blocked() ~= nil, "sorting paused during split")
settle()
check(#sales == 0, "unlocking never sells automatically")
click()
check(#sales == 1 and sales[1].count == 5, "next click sells only separated surplus: " .. tostring(#sales))
for _ = 1, 5 do click(); tick() end
check(#sales == 1 and splits == 1, "spam clicks before delayed vendor removal do not sell more")
settle()
for _ = 1, 3 do click() end
check(total(BAR) == 5 and #sales == 1 and splits == 1, "needed vendor materials remain")

-- Auction: same split approach; posting only on the following hardware click.
reset("ah", { delayed = true })
check(VP.decision.click == "sellscan", "AH first scans price: " .. tostring(VP.decision.click))
A.sell = { id = BAR, name = "Мифриловый слиток", scanned = true, lowestUnit = 100000 }
A.sellCache = { [BAR] = { lowestUnit = 100000, at = time() } }
VP.Refresh()
check(VP.decision.click == "post" and VP.decision.sell.partial, "AH offers partial split: " .. tostring(VP.decision.label))
click()
check(splits == 1 and #posts == 0, "first AH click only splits")
for _ = 1, 4 do tick(); click() end
check(splits == 1 and #posts == 0, "AH waits for delayed split")
settle()
check(#posts == 0, "no automatic auction posting")
check(VP.decision.click == "post" and VP.decision.sell.count == 5, "AH shows separated stack: " .. tostring(VP.decision.label))
local expected = A.SellPrice(VP.plan.prof, { id = BAR, count = 5, vendor = 100 })
click()
check(#posts == 1 and posts[1].count == 5, "AH posts only five")
check(posts[1] and posts[1].buyout == expected, "AH price is for separated stack")
for _ = 1, 4 do click(); tick() end
check(#posts == 1 and splits == 1, "spam clicks before delayed auction removal do not post more")
settle()
click()
check(total(BAR) == 5 and #posts == 1, "needed auction materials remain")

-- Full bags: clear message and no movement.
for _, where in ipairs({ "vendor", "ah" }) do
  reset(where, { bags = {
    [0] = { slots = 2, [1] = { id = BAR, count = 10 }, [2] = { id = 90000, count = 1 } },
    [1] = { slots = 2 }, -- incompatible specialty bag
  }, families = { [1] = 1 } })
  local label = tostring(VP.decision.label)
  check(label:find("1 свободная ячейка", 1, true) ~= nil, where .. " reports missing free slot: " .. label)
  if where == "ah" then
    A.sell = { id = BAR, scanned = true, lowestUnit = 100000 }
  end
  click()
  check(splits == 0 and #sales == 0 and #posts == 0 and total(BAR) == 10, where .. " does not split or sell without space")
end

-- Compatible specialty bag can receive the split.
reset("vendor", { bags = {
 [0] = { slots = 1, [1] = { id = BAR, count = 10 } },
 [1] = { slots = 2 },
}, families = { [1] = 1024 } })
click()
check(splits == 1 and MOCK.bags[1][1] and MOCK.bags[1][1].count == 5, "split uses compatible mining bag")
settle()

-- An existing whole stack equal to the surplus is sold without splitting.
reset("vendor", { bank = 158, bags = { [0] = { slots = 6,
 [1] = { id = BAR, count = 12 }, [2] = { id = BAR, count = 5 } } } })
VP.db.bank.items[BAR] = 158
-- 17 in bags + 158 = 175: surplus 5
click()
check(splits == 0 and #sales == 1 and sales[1].count == 5, "existing exact whole surplus stack is sold without splitting")
settle()
check(total(BAR) == 12, "whole stack sale preserves needed count")

-- Multiple whole and one partial stack.
reset("vendor", { bank = 125, bags = { [0] = { slots = 6,
 [1] = { id = BAR, count = 20 }, [2] = { id = BAR, count = 18 }, [3] = { id = BAR, count = 12 } } } })
-- bags 50 + bank 125 = 175; surplus 5
click()
check(splits == 1 and #sales == 0, "only partial surplus is split")
settle(); click(); settle()
check(total(BAR) == 45, "multiple stacks preserve needed count")

reset("vendor", { bank = 145, bags = { [0] = { slots = 6,
 [1] = { id = BAR, count = 20 }, [2] = { id = BAR, count = 20 }, [3] = { id = BAR, count = 18 } } } })
-- bags 58 + 145 = 203; surplus 33
local surplus = VP.plan.leftover[BAR]
click()
check(#sales > 0 and splits == 0, "whole surplus stacks are sold before splitting")
settle()
for _ = 1, 8 do click(); settle() end
check(total(BAR) == 58 - surplus, "all surplus sold and needed amount preserved: total=" .. total(BAR))

-- Stale plan must not sell items that are now needed.
reset("vendor", { bags = { [0] = { slots = 4, [1] = { id = BAR, count = 5 } } }, bank = 170 })
local stale = VP.plan
VP.db.bank.items[BAR] = 165
hardware = true
S.Sell(stale)
hardware = false
check(#sales == 0 and splits == 0 and total(BAR) == 5, "stale vendor plan cannot sell needed items")

reset("ah", { bags = { [0] = { slots = 4, [1] = { id = BAR, count = 5 } } }, bank = 170 })
local ah = S.Surplus(VP.plan)
VP.db.bank.items[BAR] = 165
hardware = true
local ok = A.PostOne(VP.plan.prof, ah[1])
hardware = false
check(not ok and #posts == 0 and sellSlot == nil, "stale auction decision cannot post needed items")

-- Existing cursor item is not touched.
reset("vendor")
cursor = { id = 90000, count = 1 }
click()
check(splits == 0 and cursor and cursor.id == 90000, "foreign cursor item preserved")
cursor = nil

-- Timeout and window closing clear busy state.
reset("vendor")
click()
clock = clock + 4
tick()
check(not S.splitting, "split wait expires instead of sticking")
reset("vendor")
click()
MerchantFrame:Hide()
MOCK.fire("MERCHANT_CLOSED")
check(not S.splitting, "closing merchant clears split wait")

-- Subset selection uses exact combinations.
local c = S.WholeStacks({ {count=6}, {count=5}, {count=4} }, 9)
check(not c[1] and c[2] and c[3], "finds combination of whole stacks without splitting")

print(checks .. " checks, " .. fails .. " failures")
if fails > 0 then os.exit(1) end
