dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end

local VP
local function desc()
  local d = VP and VP.decision
  return d and (tostring(d.click) .. " / " .. tostring(d.label)) or "nil"
end

local PENDANT, RING, CHEAP = 21764, 20961, 25439
local clock = 1000
function GetTime() return clock end
function time() return 1798700000 + math.floor(clock - 1000) end
for _, name in ipairs({ "AuctionFrame", "MerchantFrame", "MailFrame" }) do
  _G[name] = MOCK.newRegion("frame", name); _G[name]:Hide()
end
TradeSkillFrame = MOCK.newRegion("frame", "TradeSkillFrame"); TradeSkillFrame:Show()
MOCK.skills = { { name = "Ювелирное дело", rank = 204, max = 225 } }
MOCK.bags = { [0] = { slots = 40 } }
MOCK.prices = { [PENDANT] = 6420, [RING] = 800, [CHEAP] = 40 }
MOCK.itemNames[PENDANT] = "Рубиновая подвеска огня"
MOCK.load()
VP = VibeProf
local A, UI = VP.Auction, VP.UI
VP.db.autoBags = false
VP.db.sellAH = true
VP.db.recipes.jc = {}
for _, spell in ipairs({ 25620, 25621, 25615, 25287, 32179 }) do VP.db.recipes.jc[spell] = true end
MOCK.trade = { { spell = 25620, name = "Чеканное кольцо из истинного серебра", colour = "optimal", avail = 2 } }

local pendantName = VP.Planner.ItemName(VP.professions.jc, PENDANT)
local ringName = VP.Planner.ItemName(VP.professions.jc, RING)
AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = { [pendantName] = 40000, [ringName] = 50000 } }

function GetContainerNumFreeSlots(bag) if bag == 0 then return 10, 0 end return 0, 0 end
function CanSendAuctionQuery() return true end
QueryAuctionItems = function() end

local cursor, slot, pending
local lots, calls = {}, {}
local mode = "multi"
function PickupContainerItem(b, s) cursor = { b, s } end
function ClickAuctionSellItemButton()
  if cursor then slot = cursor; cursor = nil else slot = nil end
end
function GetAuctionSellItemInfo()
  if not slot then return end
  local it = MOCK.bags[slot[1]][slot[2]]
  -- Some clients report only the item placed in the sell slot.
  return VP.Planner.ItemName(VP.professions.jc, it.id), "tex", it.count, 2, 1, 100, 100, 1, 1
end
function ClearCursor() cursor = nil end
function CursorHasItem() return cursor ~= nil end

local function apply(n, size, id, first)
  local remaining = n * size
  local order = { first }
  for i = 1, 40 do if i ~= first then order[#order + 1] = i end end
  for _, i in ipairs(order) do
    local it = MOCK.bags[0][i]
    if remaining > 0 and it and it.id == id then
      local take = math.min(it.count, remaining)
      it.count = it.count - take
      remaining = remaining - take
      if it.count == 0 then MOCK.bags[0][i] = false end
    end
    if MOCK.bags[0][i] then MOCK.bags[0][i].locked = nil end
  end
  for _ = 1, n do lots[#lots + 1] = id end
end

function StartAuction(bid, buyout, duration, size, n)
  local first = slot[2]
  local id = MOCK.bags[0][first].id
  calls[#calls + 1] = { id = id, size = size, n = n }
  slot = nil
  if mode == "unreliable" or mode == "delayed" then
    local actual = n
    if mode == "unreliable" then actual = 1 end
    for i = 1, 40 do
      local it = MOCK.bags[0][i]
      if it and it.id == id then it.locked = 1 end
    end
    pending = function() apply(actual, size, id, first) end
  else
    apply(n, size, id, first)
  end
end

local function reset(materials, extra, newMode)
  AuctionFrame:Hide(); MOCK.fire("AUCTION_HOUSE_CLOSED")
  clock = clock + 20
  cursor, slot, pending = nil, nil, nil
  lots, calls = {}, {}
  mode = newMode or "multi"
  VP.Sell.removing = {}
  A.sellCache = nil
  MOCK.bags = { [0] = { slots = 40 } }
  for i = 1, 7 do MOCK.bags[0][i] = { id = PENDANT, count = 1 } end
  if extra then
    MOCK.bags[0][8] = { id = RING, count = 1 }
    MOCK.bags[0][9] = { id = RING, count = 1 }
    MOCK.bags[0][10] = { id = CHEAP, count = 1 }
  end
  if materials then
    MOCK.bags[0][11] = { id = 6037, count = 20 }
    MOCK.bags[0][12] = { id = 20963, count = 40 }
  end
  AuctionFrame:Show(); MOCK.fire("AUCTION_HOUSE_SHOW")
  VP.Refresh()
end

local function count(id)
  local n = 0
  for _, x in ipairs(lots) do if x == id then n = n + 1 end end
  return n
end

local function run(label, materials, extra)
  local expected = 7 + (extra and 2 or 0)
  local finished = false
  for _ = 1, 80 do
    local d = VP.decision
    if #lots >= expected then finished = true; break end
    if d.click == "sellscan" then
      check(d.sell and d.sell.id ~= CHEAP, label .. ": vendor item is not scanned for auction")
      UI.Perform(d)
      MOCK.auctions = {}
      MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
    elseif d.click == "post" then
      check(d.sell and d.sell.id ~= CHEAP, label .. ": vendor item is not posted")
      UI.Perform(d)
    elseif d.click == "wait" then
      if pending then
        pending(); pending = nil
        MOCK.fire("BAG_UPDATE", 0)
        MOCK.fire("ITEM_LOCK_CHANGED")
      end
      clock = clock + 1
      A.Poll()
    else
      check(false, label .. ": switched away before posting all lots (" .. #lots .. "/" .. expected .. "): " .. desc())
      break
    end
    clock = clock + 0.1
    VP.Refresh()
  end
  VP.Refresh()
  check(finished, label .. ": all lots posted, got " .. #lots)
  check(count(PENDANT) == 7, label .. ": seven pendant lots, got " .. count(PENDANT))
  if extra then
    check(count(RING) == 2, label .. ": second item type posted")
    local ordered = true
    for i = 2, #lots do if lots[i] ~= lots[i - 1] then
      for j = i + 1, #lots do if lots[j] == lots[1] then ordered = false end end
    end end
    check(ordered, label .. ": identical items posted together")
  end
  local d = VP.decision
  if materials then
    check(d.click == "craft", label .. ": craft after all posts: " .. desc())
  else
    check(d.click == "search" or d.click == "buy", label .. ": buy after all posts: " .. desc())
  end
end

-- Confirm the leveling fixture actually offers crafting when the auction house is closed.
reset(true)
AuctionFrame:Hide(); MOCK.fire("AUCTION_HOUSE_CLOSED"); VP.Refresh()
check(VP.decision.click == "craft", "fixture offers crafting away from AH: " .. desc())

reset(true, false, "multi")
run("multi", true, false)
check(#calls == 1 and calls[1].size == 1 and calls[1].n == 7,
  "seven pendants are sent as seven stacks in one request: " .. tostring(calls[1] and calls[1].n))

reset(false, true, "multi")
run("multi with buying", false, true)
check(#calls == 2, "two item types need two requests, got " .. #calls)

reset(true, true, "unreliable")
run("unreliable multi", true, true)
check(#calls == 9, "unreliable client gets one click per remaining lot, calls=" .. #calls)

reset(false, false, "delayed")
run("delayed", false, false)

-- A buy query already in progress must not hide posting.
reset(false, false, "multi")
A.waiting = true; A.itemID = 6037; A.itemName = "Истинное серебро"; A.queryAt = clock
VP.Refresh()
check(VP.decision.click == "wait", "wait for in-flight query instead of buying: " .. desc())
A.waiting = false
A.queued = true; A.queuedPage = 0
VP.Refresh()
check(VP.decision.click == "sellscan", "queued buy query does not override posting: " .. desc())

-- Learning and designing also wait until posting is done.
for _, c in ipairs({ "learn", "design", "craft", "search", "buy", "window" }) do
  local d = UI.SellDecision({ click = c }, VP.plan)
  check(d.click == "sellscan" or d.click == "post", "posting precedes " .. c .. ": " .. tostring(d.click))
end
MOCK.bags[0] = { slots = 40 }
VP.Refresh()
local d = UI.SellDecision({ click = "craft" }, VP.plan)
check(UI.NextBuy(VP.plan) == nil or d.click == "search" or d.click == "buy",
  "buying precedes crafting at AH: " .. tostring(d.click))

print(string.format("%d checks, %d failures", checks, fails))
if fails > 0 then os.exit(1) end
