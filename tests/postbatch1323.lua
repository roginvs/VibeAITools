-- VibeAITools 0.13.23: sequential AH postings per launcher click and fallback.
dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(c, m) checks = checks + 1; if not c then fails = fails + 1; print("FAIL " .. m) end end
for _, name in ipairs({ "AuctionFrame", "MerchantFrame", "MailFrame" }) do
  _G[name] = MOCK.newRegion("frame", name); _G[name]:Hide()
end
MOCK.skills = { { name = "Ювелирное дело", rank = 450, max = 450 } }
MOCK.load()
local VP = VibeProf
local A, S, E = VP.Auction, VP.Sell, VP.Earn
local db = VP.InitDB()
local clock = 100
function GetTime() return clock end
local ID = 36928
MOCK.money = 100000000
function GetItemInfo(id)
  if type(id) == "string" then id = tonumber(id:match("item:(%d+)")) or id end
  return "Страхолит", nil, 4, 200, 80, "Самоцветы", "Фиолетовые", 20, "", nil, 1000
end
local cursor, selling
function CursorHasItem() return cursor ~= nil end
function ClearCursor() cursor = nil end
function SplitContainerItem(b, s, n)
  local it = MOCK.bags[b][s]
  assert(it and n < it.count, "invalid split")
  it.count = it.count - n
  cursor = { split = true, id = it.id, count = n }
end
function PickupContainerItem(b, s)
  if cursor and cursor.split then
    assert(not MOCK.bags[b][s], "destination must be empty")
    MOCK.bags[b][s] = { id = cursor.id, count = cursor.count }
    cursor = nil
  else
    cursor = { b = b, s = s }
  end
end
function ClickAuctionSellItemButton()
  if cursor and cursor.b then selling = cursor; cursor = nil else selling = nil end
end
function GetAuctionSellItemInfo()
  if not selling then return end
  local it = MOCK.bags[selling.b][selling.s]
  if it then return "Страхолит", "tex", it.count, 4, 1, 100, 100, 20, 80 end
end
function CalculateAuctionDeposit() return 10 end

local posts, mode = {}, "async"
local function confirm()
  if selling then
    local it = MOCK.bags[selling.b][selling.s]
    local p = posts[#posts]
    it.count = it.count - p.size * p.num
    if it.count <= 0 then MOCK.bags[selling.b][selling.s] = false end
    selling = nil
  end
  MOCK.fire("CHAT_MSG_SYSTEM", "Аукцион создан")
end
function StartAuction(bid, buyout, duration, size, num)
  posts[#posts + 1] = { size = size, num = num, buyout = buyout }
  if mode == "blocked" and #posts == 2 then
    MOCK.fire("ADDON_ACTION_BLOCKED", "VibeAITools", "StartAuction()")
  elseif mode == "sync" then
    confirm()
  end
end

local function stacks()
  local out = {}
  for s = 1, 20 do
    local it = MOCK.bags[0][s]
    if it then out[#out + 1] = { id = it.id, bag = 0, slot = s, count = it.count, sell = it.count, name = "Страхолит", rawEarn = true } end
  end
  return out
end
S.Surplus = function() return stacks(), {} end
S.AllAHStacks = function() return stacks() end
S.FreshPlan = function(plan) return plan end
VP.Modes.Set("earn")
local function reset(n)
AuctionFrame:Show()
  A.postBatch, A.posting, A.postFails, A.batchFallback = nil, nil, {}, nil
  cursor, selling, posts = nil, nil, {}
  MOCK.bags = { [0] = { slots = 20 } }
  for i = 1, n do MOCK.bags[0][i] = { id = ID, count = 1 } end
  VP.plan = { prof = VP.professions.jc, bags = {}, bank = {}, mail = {}, transit = {} }
  A.sell = { id = ID, scanned = true, lowestUnit = 2697500, scannedAt = time() }
  E.posted = {}
end
E.LiquidityActive = function() return 0 end

check(A.Option("ahPostPerClick") == 10 and A.Option("ahMaxLot") == 10, "default options are 10")
reset(12)
local ok, msg = A.PostBatch(VP.professions.jc, stacks()[1])
check(ok and #posts == 1, "first auction sent: " .. tostring(msg))
for i = 1, 10 do
  if A.postBatch then confirm() end
end
check(#posts == 10 and not A.postBatch, "one click posts 10 auctions, got " .. #posts)

reset(1)
MOCK.bags[0][1].count = 12
db.ahPostPerClick = 3
A.lotSizes = { [ID] = { [2] = 5, [4] = 2, [20] = 1 } }
check(A.PreferredLotSize(ID, 20) == 10, "observed stacks allow larger lot up to maximum, got " .. A.PreferredLotSize(ID, 20))
db.ahMaxLot = 4
check(A.PreferredLotSize(ID, 20) == 4, "maximum lot option respected")
mode = "sync"
A.PostBatch(VP.professions.jc, stacks()[1])
check(#posts == 3, "configured 3 lots posted, got " .. #posts)
check(posts[1] and posts[1].size == 4 and posts[1].num == 1 and posts[2] and posts[2].size == 4, "stack split into individual lots")

reset(6)
db.ahPostPerClick = 10
A.lotSizes = nil
mode = "async"
A.PostBatch(VP.professions.jc, stacks()[1])
clock = clock + 3
A.BatchTick()
check(A.batchFallback and not A.postBatch and #posts == 1, "timeout falls back")
A.posting, selling, A.postFails = nil, nil, {}
A.PostBatch(VP.professions.jc, stacks()[1])
check(#posts == 2 and posts[2].num == 1 and A.postBatch and A.postBatch.max == 1, "after fallback one auction per click")
confirm()
check(#posts == 2 and not A.postBatch, "fallback click stops after one confirmed auction")

reset(6)
mode = "blocked"
A.PostBatch(VP.professions.jc, stacks()[1])
confirm()
check(A.batchFallback and not A.postBatch and #posts == 2, "blocked action falls back")
local logged = false
for _, l in ipairs(db.debug or {}) do if l:find("post batch fallback", 1, true) then logged = true end end
check(logged, "fallback logged")

-- Stock cap controls future production, not sale of existing bag items.
for _, c in ipairs(VP.EarnCuts or {}) do
  if c.item then ID = c.item; break end
end
reset(6)
mode = "sync"
E.posted = { [ID] = 2 }
E.EffectiveMax = function() return 4 end
A.PostBatch(VP.professions.jc, stacks()[1])
check(#posts == 6, "all 6 owned gems sell despite stock cap 4, got " .. #posts)
reset(6)
mode = "sync"
E.posted = { [ID] = 30 }
A.PostBatch(VP.professions.jc, stacks()[1])
check(#posts == 6, "already at/above cap still posts all owned gems, got " .. #posts)

print(string.format("postbatch1323: %d checks, %d failed", checks, fails))
if fails > 0 then os.exit(1) end
