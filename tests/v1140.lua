-- VibeProf 0.11.4: earn mode on a holy paladin without professions. Dream shards were offered,
-- then posting said "Предмет в сумке изменился" forever, because the post check treated the
-- missing jewelcrafting leftover as "the JC route still needs it".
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
MOCK.skills = {}
MOCK.bags = { [0] = { slots = 40,
  { id = 34053, count = 2 },
  { id = 34052, count = 42 },
  { id = 34054, count = 10 },
} }
MOCK.prices = { [34052] = 5000, [34053] = 1000, [34054] = 100 }
MOCK.money = 50000000
MOCK.load()
local VP = VibeProf
local A, UI, S = VP.Auction, VP.UI, VP.Sell
local db = VP.InitDB()
db.tab = "earn"; db.workMode = "earn"; db.sellAH = true; db.autoBags = false
AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = { ["Осколок грез"] = 190000, ["Маленький осколок грез"] = 70000, ["Абсолютная пыль"] = 30000 } }
AuctionFrame:Show()
function GetContainerNumFreeSlots(bag) if bag == 0 then return 10, 0 end return 0, 0 end
function CanSendAuctionQuery() return true end
function UnitClass() return "Паладин", "PALADIN" end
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
local hints = {}
local origHint = UI.ShowHint
UI.ShowHint = function(t) hints[#hints + 1] = tostring(t or ""); return origHint(t) end

local function changed()
  return tostring(hints[#hints] or ""):find("изменился", 1, true) ~= nil
end

local function step()
  local d = VP.decision
  if d and d.click == "sellscan" then
    UI.Perform(d)
    MOCK.auctions = {}
    MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
    VP.Refresh()
    d = VP.decision
  end
  return d
end

local function finishPost(posted)
  -- Simulate the auction taking the item out of the bag.
  if slot then
    MOCK.bags[slot[1]][slot[2]] = false
    slot = nil
  end
  A.posting = nil
  if A.postBatch then A.BatchTick() end
  A.postBatch = nil
  VP.Refresh()
end

VP.Refresh()
local posts = 0
for i = 1, 8 do
  local d = step()
  if not d or d.click ~= "post" then break end
  local before = started
  UI.Perform(d)
  check(not changed(), "post " .. i .. " is not rejected as changed: " .. tostring(hints[#hints]))
  if started > before then
    posts = posts + 1
    finishPost()
  else
    break
  end
end
check(posts >= 2, "several earn stacks posted, got " .. posts)

-- Put dream shards back, offer them, then move the stack to another slot before the click.
MOCK.bags[0][5] = { id = 34052, count = 42 }
A.sell = nil
A.sellCache = nil
VP.Refresh()
local d = step()
check(d and d.click == "post" and d.sell and d.sell.id == 34052, "dream shards offered again: " .. tostring(d and d.label))
if d and d.sell then
  local stale = d
  local from = d.sell.slot
  MOCK.bags[0][8] = MOCK.bags[0][from]
  MOCK.bags[0][from] = false
  local before = started
  UI.Perform(stale)
  check(not changed(), "moved stack is found again by item id: " .. tostring(hints[#hints]))
  check(started > before, "moved stack is posted")
  finishPost()
end

-- Split: the offered stack count no longer exists. Next click must not repeat "changed".
MOCK.bags[0][6] = { id = 34052, count = 20 }
MOCK.bags[0][7] = { id = 34052, count = 22 }
A.sell = nil
A.sellCache = nil
VP.Refresh()
d = step()
if d and d.click == "post" and d.sell then
  local stale = { id = d.sell.id, bag = d.sell.bag, slot = d.sell.slot, count = 42, sell = 42, name = d.sell.name, enchanting = true }
  local beforeSplit = started
  UI.Perform({ click = "post", sell = stale })
  check(not changed(), "split stack does not show the repeating changed message: " .. tostring(hints[#hints]))
  local postedByStale = started > beforeSplit
  if postedByStale then
    local placed = slot and MOCK.bags[slot[1]][slot[2]]
    check(placed and placed.count > 0 and placed.count <= 22, "split stack is posted, got " .. tostring(placed and placed.count))
    finishPost()
  end
  VP.Refresh()
  local nd = step()
  check(postedByStale or (nd and nd.click == "post"), "after split the rebuilt offer posts a remaining stack: " .. tostring(nd and nd.label))
  if nd and nd.click == "post" then
    local before = started
    UI.Perform(nd)
    check(started > before and not changed(), "remaining split stack posts: " .. tostring(hints[#hints]))
  end
else
  check(false, "split setup did not offer dream shards: " .. tostring(d and d.label))
end

-- A character with jewelcrafting still keeps dream shards the route needs (0.10.10).
check(S.JCRouteNeeds ~= nil, "JCRouteNeeds helper exists")

print(string.format("v1140: %d checks, %d failed", checks, fails))
if fails > 0 then os.exit(1) end
