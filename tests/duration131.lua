-- VibeAITools 0.13.1: default 48h auctions, optional 24h, deposits and reposting.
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
local depositDurations = {}
CalculateAuctionDeposit = function(duration, n)
  depositDurations[#depositDurations + 1] = duration
  return (n or 1) * depositPer * (duration == 3 and 2 or 1)
end
local posts = {}
local succeed = false
StartAuction = function(bid, buyout, duration, size, num)
  posts[#posts + 1] = { size = size, num = num, duration = duration }
  if succeed and auctionSlot then MOCK.bags[auctionSlot[1]][auctionSlot[2]] = false end
  auctionSlot = nil
end
AuctionFrame:Show()
local UI = VP.UI
local db = VP.InitDB()
MOCK.bags = { [0] = { slots = 20, [1] = { id = 36928, count = 17 } } }
A.sell = { id = 36928, scanned = true, lowestUnit = 2697500, scannedAt = time() }
local st = { id = 36928, bag = 0, slot = 1, count = 17, sell = 17, name = "Страхолит", rawEarn = true, vendor = 1000 }

db.auction48h = nil -- existing saved data from 0.13.0
db = VP.InitDB()
check(db.auction48h == true and VP.AuctionDuration() == 3, "48h is default for existing saved data")
UI.ShowWindow()
UI.SelectTab("general")
local f = UI.window
local toggle = f.auction48hToggle
check(toggle and toggle.isCheck and toggle:IsShown(), "duration checkbox is visible on general tab")
if not toggle then error("missing duration checkbox") end
check(toggle:GetText() == "Выставлять на 48 часов" and toggle:GetChecked(), "checkbox label and default state")

local function post(expected, lots)
  clock = clock + 120
  A.posting = nil
  VP.plan = nil
  A.postFails = {}
  depositDurations = {}
  MOCK.money = 30000
  local n = #posts
  local ok, msg = A.PostOne(VP.professions.jc, st)
  local p = posts[#posts]
  check(#posts == n + 1 and p.duration == expected, "post duration " .. expected .. ": " .. tostring(msg))
  check(#posts == n + 1 and p.size * p.num == lots, "affordable lots for duration " .. expected .. ": expected " .. lots .. ", got " .. tostring(p and p.size * p.num))
  check(#depositDurations > 0, "deposit calculated")
  for _, d in ipairs(depositDurations) do check(d == expected, "deposit uses duration " .. expected) end
end
post(3, 3)
check(type(A.status) == "string" and A.status:find("48 ч", 1, true) ~= nil, "status shows 48h")
check(VP.Sell.Deposit(36928, 5, 1000) == 1000, "estimated 48h deposit")

toggle:Click()
check(db.auction48h == false and not toggle:GetChecked(), "checkbox switches to 24h")
UI.SelectTab("jc")
check(not toggle:IsShown(), "checkbox hidden on another tab")
UI.SelectTab("general")
check(VP.InitDB().auction48h == false, "24h choice persists")
VP.ValidateDB(db)
check(db.auction48h == false, "validation preserves disabled option")
post(2, 5)
check(VP.Sell.Deposit(36928, 5, 1000) == 500, "estimated 24h deposit")

local function repost(expected)
  A.posting = nil
  VP.plan = nil
  MOCK.bags[0][1] = { id = 36928, count = 1 }
  VP.Repost.pending = { id = 36928, name = "Страхолит", count = 1, newUnit = 2697500 }
  local n = #posts
  local msg = VP.Repost.PlacePending()
  check(#posts == n + 1 and posts[#posts].duration == expected, "repost duration " .. expected .. ": " .. tostring(msg))
end
repost(2)
toggle:Click()
check(db.auction48h == true and toggle:GetChecked(), "checkbox switches back to 48h")
repost(3)

-- Failure explanation uses the duration of the actual posting.
A.posting = { duration = 3, id = 36928, name = "Страхолит", stackSize = 1, stacks = 5, at = clock - 5, before = 1, expected = 5, removed = 0, progressAt = clock - 5 }
db.auction48h = false
depositDurations = {}
A.CheckPosting()
check(#depositDurations > 0 and depositDurations[1] == 3, "failure message uses original posting duration")
print("duration131: " .. checks .. " checks")
