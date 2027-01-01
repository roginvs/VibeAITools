-- VibeProf 0.12.17: epic gems post as single lots (max 5), failed posts back off; refresh never re-enters.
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
MOCK.skills = { { name = "Ювелирное дело", rank = 444, max = 450 } }
MOCK.load()
local VP = VibeProf
local A = VP.Auction
VP.InitDB()
local clock = 100
GetTime = function() return clock end
GetRealmName = function() return "WoW Circle 3.3.5a x1" end
MOCK.itemNames[36928] = "Страхолит"
GetItemInfo = function(id)
  if type(id) == "string" then id = tonumber(id:match("item:(%d+)")) or id end
  return MOCK.itemNames[id] or ("item" .. tostring(id)), nil, 4, 80, 0, "Самоцветы", "Фиолетовые", 20, "", nil, 1000
end
local cursor, auctionSlot
function PickupContainerItem(b, s) cursor = { b, s } end
function ClickAuctionSellItemButton()
  if cursor then auctionSlot = cursor; cursor = nil else auctionSlot = nil end
end
function GetAuctionSellItemInfo()
  if not auctionSlot then return end
  local it = MOCK.bags[auctionSlot[1]][auctionSlot[2]]
  if it then return MOCK.itemNames[it.id], "tex", it.count, 4, 1, 100, 100, 20, 80 end
end
function ClearCursor() cursor = nil end
function CursorHasItem() return cursor ~= nil end
local depositPer = 5000
CalculateAuctionDeposit = function(_, n) return (n or 1) * depositPer end
local posts = {}
local succeed = false
StartAuction = function(bid, buyout, duration, size, num)
  posts[#posts + 1] = { size = size, num = num }
  if succeed and auctionSlot then MOCK.bags[auctionSlot[1]][auctionSlot[2]] = false end
  auctionSlot = nil
end
AuctionFrame:Show()
MOCK.money = 800000
MOCK.bags = { [0] = { slots = 20, [1] = { id = 36928, count = 17 } } }
A.sell = { id = 36928, scanned = true, lowestUnit = 2697500, scannedAt = time() }
local st = { id = 36928, bag = 0, slot = 1, count = 17, sell = 17, name = "Страхолит", rawEarn = true, vendor = 1000 }
local ok, msg = A.PostOne(VP.professions.jc, st)
check(#posts == 1 and posts[1].size == 1, "dreadstone posted as singles: " .. tostring(posts[1] and posts[1].size) .. " " .. tostring(msg))
check(posts[1] and posts[1].num <= 5 and posts[1].num >= 1, "at most 5 lots: " .. tostring(posts[1] and posts[1].num))

-- Failed post (nothing removed): backoff blocks immediate retry.
A.posting = { id = 36928, name = "Страхолит", stackSize = 1, stacks = 5, at = clock - 5, before = 17, expected = 5, removed = 0, progressAt = clock - 5 }
A.CheckPosting()
check(A.PostBlocked(36928) ~= nil, "failed post backs off")
local before = #posts
ok, msg = A.PostOne(VP.professions.jc, st)
check(#posts == before and type(msg) == "string" and msg:find("Не выставилось", 1, true), "retry blocked with explanation: " .. tostring(msg))
clock = clock + 61
check(A.PostBlocked(36928) == nil, "backoff expires")

-- Deposit limits number of lots.
MOCK.money = 12000
before = #posts
A.PostOne(VP.professions.jc, st)
local p = posts[#posts]
check(#posts == before + 1 and p.num * p.size * depositPer <= 12000, "lots limited by deposit: " .. tostring(p and p.num))

-- Observed lot sizes: most common wins.
A.lotSizes = { [36928] = { [2] = 5, [1] = 2 } }
local size = A.PreferredLotSize(36928, 20)
check(size == 10, "observed stacks allow larger lot: " .. tostring(size))
A.lotSizes = { [36928] = { [2] = 2, [1] = 5 } }
size = A.PreferredLotSize(36928, 20)
check(size == 1, "mostly single buyers keep singles: " .. tostring(size))

-- Refresh re-entry guard.
local depth, maxDepth = 0, 0
local orig = VP.RefreshBody
VP.RefreshBody = function(...)
  depth = depth + 1
  maxDepth = math.max(maxDepth, depth)
  if depth < 3 then VP.Refresh() end
  depth = depth - 1
  return orig(...)
end
VP.Refresh()
check(maxDepth == 1, "refresh does not re-enter: " .. maxDepth)
print("post1217: " .. checks .. " checks")
