-- VibeProf 0.12.1:
-- 1. Ench tab at AH posting surplus does not crash in Planner.lua:239 (chooseByCost #step.options).
-- 2. Defensive guard in Planner.ChooseOption for steps without options.
-- 3. Enchant-scroll and cooking earn buys return RemainingNeed > 0 and respect the AH price cap.
-- 4. Bag sorting for Enchanting rod bag (solo, evict, prof-bag safe, dual JC+Ench without ping-pong).
dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
local function has(s, sub) return type(s) == "string" and s:find(sub, 1, true) ~= nil end

local clock = 7000
function GetTime() return clock end
for _, name in ipairs({ "AuctionFrame", "MerchantFrame", "MailFrame" }) do
  _G[name] = MOCK.newRegion("frame", name); _G[name]:Hide()
end
MOCK.skills = { { name = "Наложение чар", rank = 14, max = 75 } }
MOCK.bags = { [0] = { slots = 16,
  { id = 6218, count = 1 },
  { id = 34052, count = 1 },
} }
MOCK.prices = { [34052] = 5000, [38682] = 15, [10940] = 100 }
MOCK.money = 50000000
MOCK.load()

local VP = VibeProf
local A, UI, P, B = VP.Auction, VP.UI, VP.Planner, VP.Bags
local db = VP.InitDB()
db.tab = "ench"; db.workMode = "ench"; db.sellAH = true; db.sellFirst = true; db.autoBags = false
AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = {
  ["Осколок грез"] = 190000,
  ["Свиток чар для наручей - здоровье"] = 500000,
  ["Странная пыль"] = 100,
  ["Материал для свитка брони"] = 100,
  ["Сырое мясо медведя"] = 200,
  ["Жареное мясо медведя"] = 100000,
} }
AuctionFrame:Show()
function GetContainerNumFreeSlots(bag) if bag == 0 then return 10, 0 end return 0, 0 end
function CanSendAuctionQuery() return true end
local cursor, slot = nil, nil
local started = 0
StartAuction = function() started = started + 1 end
function PickupContainerItem(b, s) cursor = { b, s } end
function ClickAuctionSellItemButton() if cursor then slot = cursor; cursor = nil else slot = nil end end
function GetAuctionSellItemInfo()
  if not slot then return end
  local it = MOCK.bags[slot[1]][slot[2]]
  if not it then return end
  return "x", "tex", it.count, 2, 1, 100, 100, 1, 1
end
function ClearCursor() cursor = nil end
function CursorHasItem() return cursor ~= nil end

-- 1. Repro Булкодевка at AH on ench tab: sellscan -> post Осколок грез x1 without Planner.lua:239 error.
VP.Refresh()
local d = VP.decision
check(d and d.click == "sellscan" and d.sell and d.sell.id == 34052,
  "ench tab at AH offers sellscan for dream shard: " .. tostring(d and d.click) .. " / " .. tostring(d and d.label))
UI.Perform(d)
MOCK.auctions = {}
MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
VP.Refresh()
d = VP.decision
check(d and d.click == "post" and d.sell and d.sell.id == 34052,
  "after sellscan offers post for dream shard: " .. tostring(d and d.click))
local ok, err = pcall(UI.Perform, d)
check(ok, "posting on ench tab does not crash: " .. tostring(err))
check(started == 1, "dream shard post started, got " .. tostring(started))

-- 2. Direct Planner.Build("ench") and defensive ChooseOption on step without options.
local okB, ep = pcall(P.Build, "ench")
check(okB and ep and ep.enchMode == true, "Planner.Build('ench') routes to Enchant.Build")
local okC, opt, _, reason = pcall(P.ChooseOption, VP.professions.jc, { id = "bad", from = 1, to = 10 }, 1, {})
check(okC and opt == nil and reason == "no_options", "ChooseOption safely skips step without options")

-- 3. Enchant-scroll earn and cooking earn buys: RemainingNeed > 0 and AH price cap enforced.
A.posting = nil
db.tab = "earn"; db.workMode = "earn"; db.capPercent = 200
MOCK.skills = { { name = "Наложение чар", rank = 450, max = 450 }, { name = "Кулинария", rank = 300, max = 300 } }
db.scrollKnown = { [7418] = true }
MOCK.bags = { [0] = { slots = 16, { id = 6218, count = 1 }, { id = 10940, count = 5 } } }
function GetItemCount(id)
  if id == 10940 then return 5 end
  if id == 6218 then return 1 end
  return 0
end
VP.Refresh()
local needVellum = A.RemainingNeed(VP.professions.jc, 38682)
check(needVellum == 10, "scroll earn missing vellum has RemainingNeed == 10, got " .. tostring(needVellum))

-- Cap for vellum (38682): Auctionator price 100, capPercent 200 -> cap = 200.
MOCK.auctions = {
  { id = 38682, name = "Материал для свитка брони", count = 1, buyout = 500, owner = "Other" },
  { id = 38682, name = "Материал для свитка брони", count = 1, buyout = 150, owner = "Other" },
}
local lots, info = A.Scan(VP.professions.jc, 38682, 1)
check(#lots == 1 and lots[1].buyout == 150 and info.expensive == 1,
  "scroll earn AH scan skips over-cap vellum and keeps under-cap lot: lots=" .. #lots .. " exp=" .. tostring(info.expensive))

-- Tighter cap (100% of 100 = 100): 150c lot is now also over-cap (with 100c market floor).
db.capPercent = 100
MOCK.auctions = {
  { id = 38682, name = "Материал для свитка брони", count = 1, buyout = 100, owner = "Other" },
  { id = 38682, name = "Материал для свитка брони", count = 1, buyout = 150, owner = "Other" },
}
lots, info = A.Scan(VP.professions.jc, 38682, 1)
check(#lots == 1 and lots[1].buyout == 100 and info.expensive == 1, "scroll earn respects lowered capPercent")
db.capPercent = 200

-- Cooking earn buy: disable scroll earn so cooking is active; test RemainingNeed and cap.
VP.ScrollEarn.SetEnabled(false)
db.cookRecipes = {
  { name = "Жареное мясо медведя", item = 99901, made = 1, reagents = { { id = 99902, count = 2, name = "Сырое мясо медведя" } } },
}
local baseInfo = GetItemInfo
GetItemInfo = function(x)
  if x == 99901 then return "Жареное мясо медведя", nil, 1, 1, 1, "Расходуемые", "Еда и напитки", 20, "", "tex", 5 end
  if x == 99902 then return "Сырое мясо медведя", nil, 1, 1, 1, "Хозяйственные товары", "Мясо", 20, "", "tex", 5 end
  if x == 38679 then return "Свиток чар для наручей - здоровье", nil, 1, 1, 1, "Расходуемые", "Свитки", 1, "", "tex", 0 end
  return baseInfo(x)
end
VP.Refresh()
local needMeat = A.RemainingNeed(VP.professions.jc, 99902)
check(needMeat == 20, "cooking earn missing reagent has RemainingNeed == 20, got " .. tostring(needMeat))
MOCK.auctions = {
  { id = 99902, name = "Сырое мясо медведя", count = 1, buyout = 900, owner = "Other" },
  { id = 99902, name = "Сырое мясо медведя", count = 1, buyout = 350, owner = "Other" },
}
lots, info = A.Scan(VP.professions.jc, 99902, 2)
check(#lots == 1 and lots[1].buyout == 350 and info.expensive == 1,
  "cooking earn AH scan enforces cap (200% of 200 = 400): lots=" .. #lots .. " exp=" .. tostring(info.expensive))

-- 4. Bag sorting for Enchanting (rod bag).
db.autoBags = true
db.autoBagsEvict = true
local bagTypes = { [0] = 0, [1] = 0, [2] = 0, [3] = 512 }
function GetContainerNumFreeSlots(bag)
  local b = MOCK.bags[bag]
  if not b then return 0, bagTypes[bag] or 0 end
  local free = 0
  for i = 1, (b.slots or 4) do if not b[i] then free = free + 1 end end
  return free, bagTypes[bag] or 0
end

-- Solo enchanting rod in bag 1: dust, vellum, scroll in bag 0 move to bag 1; prof bag 3 untouched.
MOCK.bags = {
  [0] = { slots = 6, { id = 10940, count = 5 }, { id = 38682, count = 2 }, { id = 38679, count = 1 } },
  [1] = { slots = 6, { id = 6218, count = 1 } },
  [2] = { slots = 4 },
  [3] = { slots = 4, { id = 10940, count = 3 } },
}
local moves = B.Plan()
check(#moves == 3, "ench bag pulls dust, vellum and scroll from bag 0 into rod bag 1, got " .. #moves)
for _, m in ipairs(moves) do
  check(m.toBag == 1 and m.fromBag == 0, "move goes 0 -> 1, not touching prof bag 3")
end

-- Eviction when ench rod bag 1 is full: junk (99999) evicted to bag 0, dust moves to bag 1.
MOCK.bags = {
  [0] = { slots = 4, { id = 10940, count = 5 } },
  [1] = { slots = 2, { id = 6218, count = 1 }, { id = 99999, count = 1 } },
  [2] = { slots = 0 },
  [3] = { slots = 4 },
}
moves = B.Plan()
check(#moves == 2 and moves[1].kind == "evict" and moves[1].id == 99999 and moves[1].toBag == 0
  and moves[2].kind == "move" and moves[2].id == 10940 and moves[2].toBag == 1,
  "full ench rod bag evicts junk to normal bag 0 (not prof bag 3) then moves dust in")

-- Dual JC kit (bag 1) + Ench rod (bag 2): JC item goes to bag 1, Ench item goes to bag 2, no ping-pong.
MOCK.bags = {
  [0] = { slots = 6, { id = 10940, count = 4 }, { id = 20816, count = 2 } },
  [1] = { slots = 6, { id = 20815, count = 1 } },
  [2] = { slots = 6, { id = 44452, count = 1 } },
  [3] = { slots = 4 },
}
moves = B.Plan()
check(#moves == 2, "dual JC+Ench bags finish in exactly 2 moves (no ping-pong), got " .. #moves)
local toJC, toEnch = false, false
for _, m in ipairs(moves) do
  if m.id == 20816 and m.toBag == 1 then toJC = true end
  if m.id == 10940 and m.toBag == 2 then toEnch = true end
end
check(toJC and toEnch, "JC item -> bag 1, Ench item -> bag 2")

-- Both JC kit and Ench rod in the same bag 1: both items move into bag 1, neither evicted.
MOCK.bags = {
  [0] = { slots = 6, { id = 10940, count = 4 }, { id = 20816, count = 2 } },
  [1] = { slots = 6, { id = 20815, count = 1 }, { id = 44452, count = 1 } },
  [2] = { slots = 4 },
  [3] = { slots = 4 },
}
moves = B.Plan()
check(#moves == 2 and moves[1].toBag == 1 and moves[2].toBag == 1, "shared bag pulls both JC and Ench items with no eviction")

print(string.format("v1210: %d checks, %d failed", checks, fails))
if fails > 0 then os.exit(1) end
