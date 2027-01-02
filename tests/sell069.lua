dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end

local now = 1798715360
function time() return now end
function GetTime() return 5000 end
for _, name in ipairs({ "AuctionFrame", "MerchantFrame", "MailFrame", "TradeSkillFrame" }) do
  _G[name] = MOCK.newRegion("frame", name)
  _G[name]:Hide()
end
MOCK.skills = { { name = "Ювелирное дело", rank = 274, max = 300 } }
MOCK.bags = { [0] = { slots = 20 } }
for i = 1, 10 do MOCK.bags[0][i] = { id = 21764, count = 1 } end
MOCK.bags[0][11] = { id = 12799, count = 20 }
MOCK.bags[0][12] = { id = 21752, count = 20 }
MOCK.prices = { [21764] = 6420, [12359] = 100, [12800] = 100 }
MOCK.itemNames[21764] = "Рубиновая подвеска огня"
local quality = { [21764] = 2 }
local baseInfo = GetItemInfo
function GetItemInfo(id)
  local name, _, _, _, _, itemType, subType, stack, _, _, price = baseInfo(id)
  return name, nil, quality[id], nil, nil, itemType, subType, stack, nil, nil, price
end
MOCK.load()
local VP = VibeProf
VP.db.auction48h = false -- this scenario uses 24h deposits
VP.db.sellAH = true
VP.db.recipes = { jc = { [26902] = true, [26883] = true, [36526] = true, [26880] = true } }
VP.db.mailBuys = {}
for i = 1, 5 do VP.db.mailBuys[#VP.db.mailBuys + 1] = { id = 12359, count = 1, at = now, state = "transit", key = "t" .. i } end
for i = 1, 23 do VP.db.mailBuys[#VP.db.mailBuys + 1] = { id = 12800, count = 1, at = now, state = "transit", key = "d" .. i } end
VP.db.mail = { [12359] = 5, [12800] = 23 }
VP.db.mailScannedAt = now
AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = { ["Рубиновая подвеска огня"] = 18600 } }
AuctionFrame:Show()
MOCK.fire("AUCTION_HOUSE_SHOW")

-- Stale live scan must not hide auction-destined pendants.
VP.Auction.sell = { id = 21764, scanned = true, lowestUnit = 10000, scannedAt = now - 600 }
VP.Auction.sellCache = { [21764] = { lowestUnit = 10000, at = now - 600 } }
VP.Refresh()
check(VP.decision.click == "sellscan" or VP.decision.click == "post",
  "stale vendor scan does not skip pendants: " .. tostring(VP.decision.click) .. " " .. tostring(VP.decision.label))
local hint = VP.UI.Instruction(VP.decision, VP.plan)
check(hint:find("Рубиновая подвеска огня", 1, true) ~= nil, "hint names pendants to post: " .. tostring(hint))

-- Fresh low scan makes pendants vendor-destined. Auction cannot sell them, so say to go to the vendor.
VP.Auction.sell = { id = 21764, scanned = true, lowestUnit = 10000, scannedAt = now }
VP.Auction.sellCache = { [21764] = { lowestUnit = 10000, at = now } }
VP.Refresh()
local ah, vendor = VP.Sell.Surplus(VP.plan)
check(#ah == 0 and #vendor >= 10, "fresh low scan sends pendants to vendor: ah=" .. #ah .. " vendor=" .. #vendor)
hint = VP.UI.Instruction(VP.decision, VP.plan)
print("vendor hint: " .. tostring(hint))
check(hint:find("На аукционе всё. Теперь: Главное: ", 1, true) ~= nil and hint:find("Можно заодно: я продам торговцу Рубиновая подвеска огня x10", 1, true) ~= nil,
  "vendor pendants are named before leaving the auction: " .. tostring(hint))
check(hint:find("Хватит: здесь всё сделано", 1, true) == nil, "does not claim everything is done while vendor items remain: " .. tostring(hint))
check(hint:find("почт", 1, true) ~= nil or hint:find("доставк", 1, true) ~= nil, "mail remains the next place: " .. tostring(hint))

-- No price data: green crafted item with an Auctionator price goes to the auction.
VP.Auction.sell = nil
VP.Auction.sellCache = nil
quality[21764] = 2
AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = { ["Рубиновая подвеска огня"] = 18600 } }
local where = VP.Sell.Where(VP.plan.prof, 21764, 10, 6420, nil)
check(where == "ah", "green pendant with Auctionator price goes to auction: " .. tostring(where))

-- No Auctionator price: vendor.
AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = {} }
where = VP.Sell.Where(VP.plan.prof, 21764, 10, 6420, nil)
check(where == "vendor", "no price data goes to vendor: " .. tostring(where))

-- A zero live price is missing price data.
quality[21764] = 2
AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = { ["Рубиновая подвеска огня"] = 18600 } }
where = VP.Sell.Where(VP.plan.prof, 21764, 10, 6420, 0)
check(where == "ah", "green pendant with zero scan and Auctionator price goes to auction: " .. tostring(where))
quality[21764] = 1
where = VP.Sell.Where(VP.plan.prof, 21764, 10, 6420, 0)
check(where == "vendor", "white item with zero scan stays vendor: " .. tostring(where))

print(string.format("%d checks, %d failures", checks, fails))
if fails > 0 then os.exit(1) end
