-- VibeProf 0.12.4: earning mode with insufficient gold, sellable surplus and emblems.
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
MOCK.fire("AUCTION_HOUSE_SHOW")

for _, withDaily in ipairs({ false, true }) do
  daily = withDaily
  local tag = withDaily and "daily: " or "earn: "
  VP.SellRules.SetKeep(SELL, false)
  db.emblemOn = true
  setBags(true)

  MOCK.money = 1000
  local d = refresh()
  check(d.click == "sellscan" or d.click == "post", tag .. "insufficient gold sells first: " .. desc(d))
  check(d.sell and d.sell.id == SELL, tag .. "sells surplus cut: " .. desc(d))
  check(contains(d.label, "не хватает золота: нужно ") and contains(d.label, ", есть ") and contains(d.label, " — сначала продаю "),
    tag .. "explains missing gold: " .. desc(d))
  check(contains(UI.Instruction(d, VP.plan), "не хватает золота"), tag .. "displayed instruction explains missing gold")

  -- Covered price but not the future auction deposit.
  local price = withDaily and 1000000 or E.BuyPrice(VP.professions.jc, cut.gem)
  MOCK.money = price
  d = refresh()
  if not withDaily then
    check(d.noGold and (d.click == "sellscan" or d.click == "post"), tag .. "deposit is included in required gold: " .. desc(d))
  end

  MOCK.money = 10000000
  d = refresh()
  check(d.click == "sellscan" or d.click == "post", tag .. "selling has priority even with enough gold: " .. desc(d))
  check(not d.noGold, tag .. "no false gold warning: " .. desc(d))

  -- Kept item must not be sold.
  VP.SellRules.SetKeep(SELL, true)
  MOCK.money = 1000
  d = refresh()
  check(d.click ~= "post" and d.click ~= "sellscan" and d.click ~= "sell" and d.click ~= "earnvendor",
    tag .. "respected keep mark: " .. desc(d))
  check(emblemHint(d, "Усури Златоблям"), tag .. "no sellable items -> emblems: " .. desc(d))

  VP.SellRules.SetKeep(SELL, false)
  setBags(false)
  MOCK.money = 1000
  d = refresh()
  check(d.click ~= "buy" and d.click ~= "search", tag .. "no unaffordable purchase: " .. desc(d))
  check(emblemHint(d, "Усури Златоблям") and contains(d.label, "не хватает золота"),
    tag .. "emblems away from vendor: " .. desc(d))

  db.emblemOn = false
  d = refresh()
  check(d.click ~= "buy" and d.click ~= "search" and d.noGold, tag .. "no sale and no emblems still blocks purchase: " .. desc(d))
  check(not d.optionalEmblem and not contains(d.label, "Усури Златоблям"), tag .. "disabled emblems not suggested: " .. desc(d))

  MOCK.money = 10000000
  d = refresh()
  check(d.click == "search" or d.click == "buy", tag .. "affordable purchase offered: " .. desc(d))

  -- Stale click after spending the gold.
  MOCK.money = 0
  local searched = false
  local oldSearch = VP.Auction.Search
  VP.Auction.Search = function() searched = true end
  UI.Perform(d)
  VP.Auction.Search = oldSearch
  check(not searched and not (VP.decision and (VP.decision.click == "buy" or VP.decision.click == "search")),
    tag .. "stale purchase click is blocked: " .. desc(VP.decision or {}))
end


daily = true
MOCK.money = 1000
db.emblemOn = true
AuctionFrame:Hide()
MOCK.fire("AUCTION_HOUSE_CLOSED")
setBags(true)
local d = refresh()
check(contains(d.label, "Иди к аукционеру: выставить") and d.noGold, "away from AH: go sell first: " .. desc(d))
-- Away from the auction house.
setBags(false)
d = refresh()
check(contains(UI.Instruction(d, VP.plan), "Можно заодно: Есть 328 Эмблема триумфа — можно обменять у Усури Златоблям"), "away from AH: go to emblem vendor: " .. desc(d))

daily = false
setBags(false)
MOCK.money = 0
d = refresh()
check(d.click ~= "buy" and d.click ~= "search" and emblemHint(d, "Усури Златоблям"), "zero gold -> emblems: " .. desc(d))

-- Not enough for the auction deposit: suggest selling one surplus item to a vendor.
daily = true
setBags(true)
AuctionFrame:Show()
MOCK.fire("AUCTION_HOUSE_SHOW")
MOCK.money = 0
d = refresh()
check(d.noGold and d.click == "window" and contains(d.label, "торговцу"), "zero gold and no deposit -> vendor: " .. desc(d))

-- Heroism emblems lead to the gem vendor.
setBags(false)
emblems = { [40752] = 40 }
AuctionFrame:Hide()
MOCK.fire("AUCTION_HOUSE_CLOSED")
d = refresh()
check(emblemHint(d, "Чародейка Ивренна"), "heroism emblems -> gem vendor: " .. desc(d))

-- Earn-only emblem fallback when nothing else remains.
daily = false
setBags(false)
emblems = { [47241] = 328 }
db.earnStrategies = { cuts = false, prospect = false }
MOCK.money = 10000000
d = refresh()
check(emblemHint(d, "Усури Златоблям"), "emblem hint with enough gold and no other work: " .. desc(d))

check(#UI.EarnRules == 3 and UI.EarnRules[1].name == "sell" and UI.EarnRules[2].name == "emblems"
  and UI.EarnRules[3].name == "buy", "ordered earning rules")

-- At the exchange vendor, exchanging emblems becomes the main action.
MerchantFrame:Show()
MOCK.fire("MERCHANT_SHOW")
VP.Sell.IsOpen = function() return true end
GetMerchantNumItems = function() return 1 end
GetMerchantItemLink = function() return "|Hitem:45624|h[Эмблема завоевания]|h" end
GetMerchantItemInfo = function() return "Эмблема завоевания", "tex", 0, 1, -1, true, true, true end
GetMerchantItemCostInfo = function() return 1 end
GetMerchantItemCostItem = function() return "tex", 1, "|Hitem:47241|h[Эмблема триумфа]|h", nil end
d = refresh()
check(d.click == "emblemexchange" and not d.optionalEmblem, "at emblem vendor exchange is main action: " .. desc(d))
VP.Sell.IsOpen = function() return false end
MerchantFrame:Hide()

print("earn124: " .. checks .. " checks")
