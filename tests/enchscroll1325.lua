-- VibeAITools 0.13.25: weapon scrolls are bought, crafted and posted in batches.
dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(c, m) checks = checks + 1; if not c then fails = fails + 1; print("FAIL " .. m) end end
for _, name in ipairs({ "AuctionFrame", "MerchantFrame", "MailFrame" }) do
  _G[name] = MOCK.newRegion("frame", name); _G[name]:Hide()
end
MOCK.skills = { { name = "Наложение чар", rank = 110, max = 150 } }
MOCK.bags = { [0] = { slots = 16 } }
MOCK.money = 100000000
MOCK.load()
local VP = VibeProf
local EN = VP.Enchant
VP.Modes.Set("ench")
local db = VP.InitDB()
db.enchDEOff = true
db.enchBuyGreensOff = true
db.enchOwnGear = false
db.earnBatch = 5
db.recipes = db.recipes or {}
db.recipes.ench = { [7745] = true }
db.scrollKnown = { [7745] = true }
db.enchColours = { [7745] = { c = "orange", s = 110 } }
MOCK.bags[0][1] = { id = 6339, count = 1 }

local free = 10
function GetContainerNumFreeSlots(bag) if bag == 0 then return free, 0 end return 0, 0 end
local base = GetItemInfo
function GetItemInfo(id)
  if type(id) == "string" then id = tonumber((id:match("item:(%d+)"))) or id end
  if id == 38772 then return "Свиток чар для двуручного оружия - импульс I", nil, 1, 1, 1, "Расходуемые", "Расходуемые", 1, "", nil, 100 end
  return base(id)
end
local prices = { [10940] = 2300, [10978] = 1000, [39349] = 10000 }
VP.Prices.ByID = function(_, id) return prices[id] end
VP.Auction.Reference = function(_, id) return prices[id] end

local function refresh()
  VP.Refresh()
  return VP.plan, VP.decision or {}
end
local function desc(d) return tostring(d.click) .. " / " .. tostring(d.label) end

AuctionFrame:Show()
local p, d = refresh()
check(p.spell == 7745, "fallback weapon enchant selected: " .. tostring(p.spell))
check(p.need[10940] == 20 and p.need[10978] == 5 and p.need[39349] == 5,
  "buy whole capped batch: dust=" .. tostring(p.need[10940]) .. " shards=" .. tostring(p.need[10978]) .. " vellum=" .. tostring(p.need[39349]))

-- Gold limits the whole set, including vellum.
MOCK.money = 3 * (4 * 2300 + 1000 + 10000)
p, d = refresh()
check(p.crafts == 3 and p.need[39349] == 3 and p.need[10940] == 12,
  "gold caps batch to 3, got " .. tostring(p.crafts))

-- Restore money and buy everything into transit.
db.enchScrollBatch = nil
MOCK.money = 100000000
p, d = refresh()
VP.Mail.AddRecord(10940, 20)
p, d = refresh()
check(d.click == "search" or d.click == "buy", "stay at AH to buy remaining batch: " .. desc(d))
AuctionFrame:Hide()
p, d = refresh()
check(not tostring(d.label):find("почт", 1, true), "do not go to mailbox before all purchases: " .. desc(d))

VP.Mail.AddRecord(10978, 5)
VP.Mail.AddRecord(39349, 5)
p, d = refresh()
check(tostring(d.label):find("почт", 1, true) ~= nil, "collect mail after buying the whole batch: " .. desc(d))

db.mailBuys = {}
db.mail = {}
db.mailMeta = {}
MOCK.bags[0] = { slots = 16, { id = 6339, count = 1 }, { id = 10940, count = 20 },
  { id = 10978, count = 5 }, { id = 39349, count = 5 } }

local function craft(i)
  local b = MOCK.bags[0]
  b[2].count = b[2].count - 4
  b[3].count = b[3].count - 1
  b[4].count = b[4].count - 1
  b[4 + i] = { id = 38772, count = 1 }
  MOCK.skills[1].rank = MOCK.skills[1].rank + 1
end

for i = 1, 4 do
  craft(i)
  AuctionFrame:Show()
  p, d = refresh()
  check(d.click == "enchenchant", "craft " .. i .. ": continue crafting at AH, got " .. desc(d))
  check(next(p.need or {}) == nil, "craft " .. i .. ": do not rebuy consumed batch materials")
  AuctionFrame:Hide()
  p, d = refresh()
  check(d.click == "enchenchant", "craft " .. i .. ": continue crafting away from AH, got " .. desc(d))
end

AuctionFrame:Show()
free = 0
p, d = refresh()
check(d.click == "sellscan" or d.click == "post", "full bags allow posting early: " .. desc(d))
free = 10

craft(5)
for i = 2, 4 do MOCK.bags[0][i] = false end
p, d = refresh()
check(d.click == "sellscan" or d.click == "post", "post after the whole batch: " .. desc(d))

local A = VP.Auction
local cursor, selling, posts = nil, nil, {}
function PickupContainerItem(b, s) cursor = { b, s } end
function ClickAuctionSellItemButton()
  if cursor then selling = cursor; cursor = nil else selling = nil end
end
function GetAuctionSellItemInfo()
  if not selling then return end
  local it = MOCK.bags[selling[1]][selling[2]]
  if it then return GetItemInfo(it.id), "tex", it.count, 1, 1, 100, 100, 1, 5 end
end
function ClearCursor() cursor = nil end
function CursorHasItem() return cursor ~= nil end
function CalculateAuctionDeposit() return 10 end
function StartAuction(bid, buyout, duration, size, num)
  posts[#posts + 1] = { size = size, num = num }
  MOCK.bags[selling[1]][selling[2]] = false
  selling = nil
end
A.sell = { id = 38772, scanned = true, lowestUnit = 50000, scannedAt = time() }
p, d = refresh()
check(d.click == "post", "scanned scrolls offered for posting: " .. desc(d))
if d.click == "post" then VP.UI.Perform(d) end
check(#posts == 5, "one click posts all five scrolls, got " .. #posts)

print(string.format("enchscroll1325: %d checks, %d failed", checks, fails))
if fails > 0 then os.exit(1) end
