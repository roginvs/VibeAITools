-- VibeProf 0.12.14: illiquid item prompt in every mode; owned raw gems in earn mode.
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
MOCK.skills = { { name = "Ювелирное дело", rank = 450, max = 450 }, { name = "Наложение чар", rank = 450, max = 450 } }
MOCK.bags = { [0] = { slots = 20 } }
MOCK.load()
local VP = VibeProf
local E, UI, SR, A = VP.Earn, VP.UI, VP.SellRules, VP.Auction
local db = VP.InitDB()
local clock = 100
GetTime = function() return clock end
local now = 1800000000
time = function() return now end
GetRealmName = function() return "WoW Circle 3.3.5a x1" end
IsQuestFlaggedCompleted = function() return true end

local K = "WoW Circle 3.3.5a x1_Alliance"
AUCTIONATOR_PRICE_DATABASE = { [K] = {} }
local prices = AUCTIONATOR_PRICE_DATABASE[K]
local vendor = {}
local function named(id, name, price, vp)
  MOCK.itemNames[id] = name
  prices[name] = price
  vendor[id] = vp or 1000
end
GetItemInfo = function(id)
  if type(id) == "string" then id = tonumber(id:match("item:(%d+)")) or id end
  local class = "Хозяйственные товары"
  if type(id) == "number" and E.IsRawGem(id) then class = "Самоцветы" end
  return MOCK.itemNames[id] or ("item" .. tostring(id)), nil, 2, 70, 0, class, class, 20, "", nil, vendor[id] or 1000
end
GetItemCount = function() return 0 end

local jc = VP.professions.jc
local products = {}
local needed = {}
for _, r in pairs(jc.recipes) do
  for _, rg in ipairs(r.reagents or {}) do needed[rg[1]] = true end
end
for id in pairs(VP.Sell.Products(jc)) do
  if not needed[id] and not E.IsCutItem(id) and not E.IsRawGem(id) and not VP.Sell.Protected(jc)[id] then
    products[#products + 1] = id
  end
end
table.sort(products)
local X, Y
for _, id in ipairs(products) do
  for spell, r in pairs(jc.recipes) do
    if r.item == id then
      db.recipes = db.recipes or {}
      db.recipes.jc = db.recipes.jc or {}
      db.recipes.jc[spell] = true
    end
  end
end
local SCROLL = 52740
named(SCROLL, "Свиток чар для нагрудника - все характеристики VI", 2000000, 1000)
local DS
for _, c in ipairs(VP.EarnCuts) do if c.gem == 36928 then DS = c; break end end
named(36928, "Страхолит", 2000000, 40000)
named(DS.item, DS.name, 3000000, 40000)

UI.Init()
db.sellFirst = true
if VP.Daily and db.daily then db.daily = false end

local function refresh()
  A.StopScan()
  A.posting = nil
  A.itemID = nil
  VP.Refresh()
  return VP.decision or {}
end
local function desc(d) return tostring(d and d.click) .. " / " .. tostring(d and d.label) end
local function contains(s, sub) return type(s) == "string" and s:find(sub, 1, true) ~= nil end

-- Find two leveling products that the leveling mode actually offers.
UI.SelectTab("jc")
local candidates = {}
for i = 1, math.min(#products, 60) do
  local id = products[i]
  named(id, "Изделие " .. id, 2000000, 1000)
end
MOCK.bags[0] = { slots = 20 }
for i = 1, math.min(#products, 20) do MOCK.bags[0][i] = { id = products[i], count = 1 } end
refresh()
local offered = VP.Sell.AllAHStacks(VP.plan)
for _, st in ipairs(offered) do
  if not X then X = st.id elseif not Y and st.id ~= X then Y = st.id end
end
check(X and Y, "two leveling products available")
if not X or not Y then os.exit(0) end
local XN, YN = MOCK.itemNames[X], MOCK.itemNames[Y]

local posts = {}
local cursor, auctionSlot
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
function CalculateAuctionDeposit() return 0 end
function StartAuction(bid, buyout, duration, size, num)
  local it = auctionSlot and MOCK.bags[auctionSlot[1]][auctionSlot[2]]
  posts[#posts + 1] = it and it.id or 0
  if auctionSlot then MOCK.bags[auctionSlot[1]][auctionSlot[2]] = false end
  auctionSlot = nil
end

local inbox = {}
GetInboxNumItems = function() return #inbox, #inbox end
GetInboxHeaderInfo = function(i)
  local m = inbox[i]
  if not m then return end
  return nil, nil, "Аукционный дом", m.subject, m.money or 0, 0, m.days or 30
end
GetInboxItem = function(i) local m = inbox[i]; if m and m.item then return m.name, "t", 1 end end
GetInboxItemLink = function(i) local m = inbox[i]; if m and m.item then return "|Hitem:" .. m.item .. ":0|h[x]|h" end end
GetInboxInvoiceInfo = function(i) local m = inbox[i]; if m and m.sold then return "seller", m.name end end

local mailDay = 29
local function expired(id)
  mailDay = mailDay - 0.1
  inbox[#inbox + 1] = { subject = "Аукцион не состоялся: " .. MOCK.itemNames[id], item = id, name = MOCK.itemNames[id], days = mailDay }
  E.LiquidityMailScan()
end
local function sold(id)
  mailDay = mailDay - 0.1
  inbox[#inbox + 1] = { subject = "Аукцион состоялся: " .. MOCK.itemNames[id], sold = true, name = MOCK.itemNames[id], money = 100, days = mailDay }
  E.LiquidityMailScan()
end
local function failed(id)
  local st = E.IlliquidStates()[id]
  return st and st.failed or 0
end
local function reset()
  E.LiquidityDB().illiquid = {}
  E.LiquidityDB().items = {}
  MOCK.sold = {}
  posts = {}
  A.sell = nil
  A.sellCache = {}
  A.pendingPost = nil
  VP.Sell.removing = {}
  clock = clock + 10
end
local function setAH(on)
  MerchantFrame:Hide()
  if on then AuctionFrame:Show() else AuctionFrame:Hide() end
end
local function bag(list)
  MOCK.bags = { [0] = { slots = 20 } }
  for i, id in ipairs(list) do
    if type(id) == "table" then MOCK.bags[0][i] = id else MOCK.bags[0][i] = { id = id, count = 1 } end
  end
end

-- Counting: three expirations, a sale resets, cancellation does not count.
reset()
E.TrackPosted(X)
expired(X); expired(X)
E.LiquidityMailScan()
check(failed(X) == 2, "two expired mails counted once, got " .. failed(X))
inbox[#inbox + 1] = { subject = "Аукцион отменен: " .. XN, item = X, name = XN, days = 10 }
E.LiquidityMailScan()
check(failed(X) == 2, "cancelled auction is not an expired one")
sold(X)
check(failed(X) == 0, "sale resets expired count")
E.AddLiquidityEvent(X, "e", 2)
check(not SR.IlliquidBlock(X), "no question after two returns")
E.AddLiquidityEvent(X, "e", 1)
check(SR.IlliquidBlock(X) == "ask", "question after three returns")

local modes = {
  { mode = "jc", item = X, other = Y },
  { mode = "ench", item = SCROLL, other = Y },
  { mode = "earn", item = 36928, other = X },
}
for _, m in ipairs(modes) do
  reset()
  UI.SelectTab(m.mode)
  setAH(true)
  local item = m.item
  bag({ item, m.other })
  if m.mode == "earn" then db.recipes.jc[DS.spell] = nil end
  if m.mode == "earn" then
    -- The other item is a raw gem sold uncut below; use a cut of another gem instead.
    bag({ item, X })
  end
  E.TrackPosted(item)
  expired(item); expired(item); expired(item)
  check(SR.IlliquidBlock(item) == "ask", m.mode .. ": three mail returns make the item illiquid")

  local d = refresh()
  check(UI.illiquid and UI.illiquid:IsShown(), m.mode .. ": prompt shown; decision " .. desc(d))
  check(UI.illiquid and contains(UI.illiquid.text:GetText(), MOCK.itemNames[item] .. " неликвиден: 3 раза вернулся с аукциона, не продался"),
    m.mode .. ": prompt text " .. tostring(UI.illiquid and UI.illiquid.text:GetText()))
  check(d.sell and d.sell.id ~= item or (not d.sell), m.mode .. ": pending item is not the main action: " .. desc(d))
  if m.mode ~= "earn" then
    check(d.sell and d.sell.id == Y, m.mode .. ": continues with another item: " .. desc(d))
  end
  local ok = A.PostOne(VP.plan.prof, { id = item, bag = 0, slot = 1, count = 1, sell = 1, name = MOCK.itemNames[item] })
  check(not ok and #posts == 0, m.mode .. ": direct posting blocked while pending")

  -- Retry gives three more attempts.
  clock = clock + 1
  UI.illiquid.retry:GetScript("OnClick")(UI.illiquid.retry)
  check(not SR.IlliquidBlock(item) and failed(item) == 0, m.mode .. ": retry resets counter")
  check(not UI.illiquid:IsShown(), m.mode .. ": prompt hidden after answer")
  E.AddLiquidityEvent(item, "e", 2)
  check(not SR.IlliquidBlock(item), m.mode .. ": two more returns still allowed")
  E.AddLiquidityEvent(item, "e", 1)
  d = refresh()
  check(UI.illiquid:IsShown(), m.mode .. ": asks again after three more returns")

  -- Vendor choice.
  clock = clock + 1
  check(UI.illiquid.other:GetText() == "Продать торговцу", m.mode .. ": vendor button")
  UI.illiquid.other:GetScript("OnClick")(UI.illiquid.other)
  check(SR.IlliquidBlock(item) == "vendor", m.mode .. ": vendor decision saved")
  check(VibeAIToolsAccountDB.liquidity["WoW Circle 3.3.5a x1"].illiquid[item].decision == "vendor", m.mode .. ": saved per realm in account DB")

  setAH(false)
  MerchantFrame:Show()
  d = refresh()
  local found = false
  for _, e in ipairs(VP.Sell.VendorList(VP.plan)) do if e.id == item then found = true end end
  check(found, m.mode .. ": item is in vendor list; decision " .. desc(d))
  check(d.click == "sell", m.mode .. ": merchant action sells: " .. desc(d))
  VP.Sell.Sell(VP.plan)
  local soldIt = false
  for _, s in ipairs(MOCK.sold) do if s.id == item then soldIt = true end end
  check(soldIt, m.mode .. ": vendor sale executed")
  MerchantFrame:Hide()

  -- Undo from the options window.
  UI.ShowWindow()
  UI.SelectTab("general")
  UI.RefreshOptions()
  local row = UI.window.illiquidRows and UI.window.illiquidRows[1]
  check(row and row:IsShown() and contains(row:GetText(), MOCK.itemNames[item]), m.mode .. ": undo row shown")
  if row then row:GetScript("OnClick")(row) end
  check(not SR.IlliquidBlock(item), m.mode .. ": undo removes vendor decision")
  check(not row or not row:IsShown(), m.mode .. ": undo row hidden")
end

-- No vendor price: keep instead.
reset()
UI.SelectTab("jc")
setAH(true)
bag({ X })
vendor[X] = 0
E.AddLiquidityEvent(X, "e", 3)
refresh()
check(UI.illiquid:IsShown() and UI.illiquid.other:GetText() == "Не выставлять", "no vendor price replaces vendor button")
clock = clock + 1
UI.illiquid.other:GetScript("OnClick")(UI.illiquid.other)
check(SR.IlliquidBlock(X) == "hold", "hold decision saved")
local inVendor = false
for _, e in ipairs(VP.Sell.VendorList(VP.plan)) do if e.id == X then inVendor = true end end
check(not inVendor, "held item not sold to vendor")

-- Realms are independent.
GetRealmName = function() return "Other realm" end
check(not SR.IlliquidBlock(X), "decision does not leak to another realm")
GetRealmName = function() return "WoW Circle 3.3.5a x1" end
SR.DecideIlliquid(X, "undo")
vendor[X] = 1000

-- Explicit keep still wins over the vendor category.
E.AddLiquidityEvent(X, "e", 3)
SR.DecideIlliquid(X, "vendor")
SR.SetKeep(X, true)
inVendor = false
for _, e in ipairs(VP.Sell.VendorList(VP.plan)) do if e.id == X then inVendor = true end end
check(not inVendor, "keep mark prevents vendor sale")
SR.SetKeep(X, false)

-- Raw gems bought for emblems.
reset()
UI.SelectTab("earn")
setAH(true)
db.recipes.jc = {}
bag({ { id = 36928, count = 4 } })
MOCK.money = 740000
local d = refresh()
check(d.sell and d.sell.id == 36928 and (d.click == "sellscan" or d.click == "post"), "unknown cut: raw emblem gems offered on AH: " .. desc(d))
check(not contains(d.label, "продавать нечего"), "does not say there is nothing to sell")

A.sellCache = { [36928] = { lowestUnit = 2000000, at = now } }
A.sell = { id = 36928, scanned = true, lowestUnit = 2000000, scannedAt = now }
d = refresh()
check(d.click == "post" and d.sell and d.sell.id == 36928, "raw gem posted after scan: " .. desc(d))
if d.click == "post" then
  UI.Perform(d)
  check(#posts == 1 and posts[1] == 36928, "raw gem actually posted")
end

-- Outside the auction house: go there.
reset()
bag({ { id = 36928, count = 4 } })
setAH(false)
d = refresh()
check(contains(d.label, "аукционеру") and contains(d.label, "Страхолит"), "outside AH: go sell raw gems: " .. desc(d))

-- Known profitable cut wins over raw sale.
setAH(true)
db.recipes.jc = { [DS.spell] = true }
d = refresh()
check(d.earnRow and d.earnRow.cut.item == DS.item, "known better cut is chosen: " .. desc(d))
local rawOffered = false
for _, st in ipairs(VP.Sell.AllAHStacks(VP.plan)) do if st.id == 36928 then rawOffered = true end end
check(not rawOffered, "gem reserved for cutting is not sold raw")

-- Illiquid cut: sell raw instead.
E.AddLiquidityEvent(DS.item, "e", 2)
d = refresh()
check(d.sell and d.sell.id == 36928, "illiquid cut: post raw gem: " .. desc(d))

-- Raw gem more expensive than the cut.
E.LiquidityDB().items = {}
E.LiquidityDB().illiquid = {}
prices["Страхолит"] = 4000000
d = refresh()
check(d.sell and d.sell.id == 36928, "higher raw price: post raw: " .. desc(d))

-- Keep mark is respected.
SR.SetKeep(36928, true)
d = refresh()
check(not (d.sell and d.sell.id == 36928) and not d.rawCut, "kept raw gem stays: " .. desc(d))
SR.SetKeep(36928, false)
prices["Страхолит"] = 2000000

-- Emblem purchase diagnostics.
setAH(false)
MerchantFrame:Show()
db.emblemOn = true
local heroism = 120
GetItemCount = function(id) if id == 40752 then return heroism end return 0 end
GetMerchantNumItems = function() return 1 end
GetMerchantItemLink = function() return "|Hitem:36928:0|h[Страхолит]|h" end
local avail = -1
GetMerchantItemInfo = function() return "Страхолит", "tex", 0, 1, avail, 1, 1, 1 end
GetMerchantItemCostInfo = function() return 1 end
GetMerchantItemCostItem = function() return "tex", 10, "|Hitem:40752:0|h[Эмблема героизма]|h" end
local buys = 0
BuyMerchantItem = function() buys = buys + 1 end
refresh()
local gem = VP.Emblem.GemHere(jc)
check(gem ~= nil, "emblem gem found at vendor")
local ed = { click = "emblemgem", emblem = gem }
local msg = VP.Emblem.Perform(ed)
check(buys == 1, "emblem purchase sent: " .. tostring(msg))
clock = clock + 3
msg = VP.Emblem.Perform(ed)
check(buys == 2 and contains(msg, "Прошлая покупка не прошла"), "unconfirmed previous purchase reported: " .. tostring(msg))
heroism = 110
MOCK.fire("BAG_UPDATE", 0)
avail = 0
clock = clock + 3
msg = VP.Emblem.Perform(ed)
check(buys == 2 and contains(msg, "закончился"), "sold out merchant item not bought: " .. tostring(msg))
print("checks: " .. checks)
