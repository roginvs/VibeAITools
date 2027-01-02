dofile("tests/mock.lua")
local count, fails = 0, 0
local function check(cond, msg)
  count = count + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end

MOCK.skills = { { name = "Ювелирное дело", rank = 204, max = 225 } }
MOCK.prices = {
  [20960] = 500,   -- truesilver ring product
  [20961] = 800,   -- citrine ring product
  [25439] = 40,    -- tigerseye ring
  [3864] = 2000,
  [6037] = 1000,
}
MOCK.bags = { [0] = {} }
MOCK.load()
local VP = VibeProf
local UI = VP.UI

function GetContainerNumFreeSlots(bag) if bag ~= 0 then return 0, 0 end return MOCK.free or 10, 0 end
MerchantFrame = MOCK.newRegion("frame", "MerchantFrame")
MerchantFrame:Hide()
TradeSkillFrame = MOCK.newRegion("frame", "TradeSkillFrame")
TradeSkillFrame:Hide()
AuctionFrame = MOCK.newRegion("frame", "AuctionFrame")
AuctionFrame:Hide()

local function known()
  VP.db.recipes.jc = VP.db.recipes.jc or {}
  for _, spell in ipairs({ 25620, 25621, 25615, 25287, 32179 }) do VP.db.recipes.jc[spell] = true end
end
known()

-- Vendor-destined product at an open merchant is sold before crafting.
MOCK.free = 2
MOCK.bags = { [0] = {
  { id = 25439, count = 3 },
  { id = 90001, count = 20 }, { id = 90002, count = 20 },
  
} }
MerchantFrame:Show()
TradeSkillFrame:Show()
MOCK.trade = { { spell = 25620, name = "Чеканное кольцо из истинного серебра", colour = "optimal", avail = 2 } }
VP.db.sellAH = false
VP.Refresh()
check(VP.decision.click == "sell", "merchant sells vendor products before craft: " .. tostring(VP.decision.click) .. " " .. tostring(VP.decision.label))
check(not VP.decision.openJC, "merchant sell does not open jewelcrafting")

-- AH-destined products are not vendored while 2 free slots remain.
VP.db.sellAH = true
AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = { ["Кольцо с тигровым глазом"] = 500000 } }
VP.Refresh()
local ah = VP.Sell.Surplus(VP.plan)
local ahHas = false
for _, st in ipairs(ah) do if st.id == 25439 then ahHas = true end end
check(ahHas, "tigerseye rings are AH-destined with a high auction price")
check(VP.decision.click ~= "sell", "AH-destined items are not vendored with 2 free slots: " .. tostring(VP.decision.click) .. " " .. tostring(VP.decision.label))
check(VP.decision.click ~= "craft" and not VP.decision.openJC, "low free slots do not offer crafting: " .. tostring(VP.decision.click) .. " " .. tostring(VP.decision.label))
check(VP.decision.space == true, "low space is reported")
check(tostring(VP.decision.label):find("аукцион", 1, true) ~= nil, "hint mentions auction sale: " .. tostring(VP.decision.label))

-- Critically full: do not vendor AH-destined surplus. Say to list it on the auction.
MOCK.free = 0
MOCK.bags = { [0] = {
  { id = 25439, count = 2 },
  { id = 20961, count = 1 },
  { id = 90001, count = 20 }, { id = 90002, count = 20 },
} }
MOCK.prices[25439] = 40
MOCK.prices[20961] = 900
AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = {
  ["Кольцо с тигровым глазом"] = 500000,
  ["Цитриновое кольцо быстрого исцеления"] = 800000,
} }
VP.Refresh()
check(VP.decision.click ~= "sell", "0 free slots does not vendor AH surplus: " .. tostring(VP.decision.click) .. " " .. tostring(VP.decision.label))
check(VP.decision.click ~= "craft" and not VP.decision.openJC, "0 free slots does not craft: " .. tostring(VP.decision.click))
check(tostring(VP.decision.label):find("Сумки полны: открой аукцион - я выставлю", 1, true) ~= nil,
  "full bags name the auction items: " .. tostring(VP.decision.label))
MOCK.sold = {}
if VP.decision.click == "sell" then UI.Perform(VP.decision) end
check(#MOCK.sold == 0, "AH-destined items stay unsold at the merchant")

MOCK.free = 1
VP.Refresh()
check(VP.decision.click ~= "sell", "1 free slot does not vendor AH surplus: " .. tostring(VP.decision.click) .. " " .. tostring(VP.decision.label))
check(tostring(VP.decision.label):find("аукцион", 1, true) ~= nil, "1 free slot points to the auction: " .. tostring(VP.decision.label))

-- Nothing sellable and bags full: do not craft.
MOCK.free = 0
MOCK.bags = { [0] = { { id = 90001, count = 20 }, { id = 90002, count = 20 },  { id = 20815, count = 1 } } }
VP.Refresh()
check(VP.decision.click ~= "craft" and not VP.decision.openJC, "full bags never offer crafting: " .. tostring(VP.decision.click) .. " " .. tostring(VP.decision.label))
check(tostring(VP.decision.label):find("нечего продавать автоматически", 1, true) ~= nil
  or tostring(VP.decision.label):find("Мало места", 1, true) ~= nil
  or tostring(VP.decision.label):find("Сумки полны", 1, true) ~= nil,
  "full bags explain what to do: " .. tostring(VP.decision.label))

-- Merchant closed, low space, vendor products: go to vendor, do not craft.
MerchantFrame:Hide()
TradeSkillFrame:Show()
MOCK.free = 2
MOCK.bags = { [0] = { { id = 25439, count = 3 }, { id = 90001, count = 20 }, { id = 90002, count = 40 } } }
VP.db.sellAH = false
VP.Refresh()
check(VP.decision.click ~= "craft" and not VP.decision.openJC, "away from merchant low space does not craft: " .. tostring(VP.decision.click) .. " " .. tostring(VP.decision.label))
check(tostring(VP.decision.label):find("торговц", 1, true) ~= nil, "hint says go to a vendor: " .. tostring(VP.decision.label))

-- Enough space: crafting remains possible when merchant is closed.
MOCK.free = 8
MOCK.bags[0][2] = { id = 6037, count = 20 }
MOCK.bags[0][3] = { id = 20963, count = 40 }
VP.Refresh()
check(VP.decision.click == "craft" or VP.decision.openJC or tostring(VP.decision.label):find("сделать", 1, true) ~= nil,
  "with free slots crafting is still offered: " .. tostring(VP.decision.click) .. " " .. tostring(VP.decision.label))

print(string.format("%d checks, %d failures", count, fails))
if fails > 0 then os.exit(1) end
