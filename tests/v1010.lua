-- VibeProf 0.10.10: sellFirst offered enchanting mats the JC route still needs; posting them failed forever
-- with "Предмет в сумке изменился". Also unneeded enchanting mats could not be posted outside earn mode.
dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
local clock = 6000
function GetTime() return clock end
for _, name in ipairs({ "AuctionFrame", "MerchantFrame", "MailFrame" }) do
  _G[name] = MOCK.newRegion("frame", name); _G[name]:Hide()
end
MOCK.skills = { { name = "Ювелирное дело", rank = 424, max = 450 } }
MOCK.bags = { [0] = { slots = 40, { id = 34052, count = 15 } } }
MOCK.prices = { [34052] = 5000, [34054] = 100 }
MOCK.money = 50000000
MOCK.load()
local VP = VibeProf
local A, UI, S = VP.Auction, VP.UI, VP.Sell
local db = VP.InitDB()
db.workMode = "level"; db.sellAH = true; db.autoBags = false
db.recipesScanned = { jc = true }
db.recipes.jc = {}
for spell in pairs(VP.professions.jc.recipes) do db.recipes.jc[spell] = true end
db.choices = { jc = { nr420 = "r56197" } }
AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = { ["Осколок грез"] = 190000, ["Абсолютная пыль"] = 30000 } }
AuctionFrame:Show()
function GetContainerNumFreeSlots(bag) if bag == 0 then return 10, 0 end return 0, 0 end
function CanSendAuctionQuery() return true end
local cursor, slot = nil, nil
local started = 0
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
StartAuction = function() started = started + 1 end
local hints = {}
local origHint = UI.ShowHint
UI.ShowHint = function(t) hints[#hints + 1] = tostring(t or ""); return origHint(t) end

local function scanIfNeeded()
  if VP.decision and VP.decision.click == "sellscan" then
    UI.Perform(VP.decision)
    MOCK.auctions = {}
    MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
    VP.Refresh()
  end
end

-- 1. Dream shards still needed by the chosen route "Перстень грез" are not offered for sale.
local plan = VP.Planner.Build("jc")
check((tonumber(plan.leftover and plan.leftover[34052]) or 0) == 0, "route needs the dream shards")
local all = S.AllAHStacks(plan)
local offered = false
for _, s in ipairs(all) do if s.id == 34052 then offered = true end end
check(not offered, "needed dream shards are not in AllAHStacks")
VP.Refresh()
check(not (VP.decision and VP.decision.click == "post"), "decision is not post for needed dream shards: " .. tostring(VP.decision and VP.decision.label))

-- 2. If a stale post decision still points at them, posting explains/refuses but the next decision moves on.
local stale = { id = 34052, bag = 0, slot = 1, count = 15, sell = 15, name = "Осколок грез", enchanting = true }
local ok, msg = A.PostOne(VP.professions.jc, stale)
check(not ok and started == 0, "stale post of needed dream shards does not post: " .. tostring(msg))
VP.Refresh()
check(VP.decision and VP.decision.click ~= "post", "after refusal the decision is no longer post: " .. tostring(VP.decision and VP.decision.label))

-- 3. Unneeded enchanting dust is posted in leveling mode with sellFirst on.
A.posting = nil
slot = nil
MOCK.bags = { [0] = { slots = 40, { id = 34054, count = 5 } } }
db.choices = {}
A.sell = nil
A.sellCache = nil
VP.Refresh()
scanIfNeeded()
check(VP.decision and VP.decision.click == "post", "dust is offered for posting: " .. tostring(VP.decision and VP.decision.click) .. " / " .. tostring(VP.decision and VP.decision.label))
if VP.decision and VP.decision.click == "post" then
  UI.Perform(VP.decision)
  check(started == 1, "dust post starts the auction, hint: " .. tostring(hints[#hints]))
  check(not tostring(hints[#hints]):find("изменился", 1, true), "dust post hint is not the changed-bag message")
end

-- 4. Dream shards that the route does not need are still posted.
A.posting = nil
A.postBatch = nil
slot = nil
started = 0
MOCK.bags = { [0] = { slots = 40, { id = 34052, count = 15 } } }
A.sell = nil
A.sellCache = nil
VP.Refresh()
scanIfNeeded()
check(VP.decision and VP.decision.click == "post", "surplus dream shards offered: " .. tostring(VP.decision and VP.decision.label))
if VP.decision and VP.decision.click == "post" then
  UI.Perform(VP.decision)
  check(started == 1, "surplus dream shards posted, hint: " .. tostring(hints[#hints]))
end

print(string.format("v1010: %d checks, %d failed", checks, fails))
if fails > 0 then os.exit(1) end
