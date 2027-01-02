-- VibeAITools 0.13.8: enchanting leveling buys full route-segment mats at once
-- (color-threshold crafts, multi-step until trainer/recipe boundary, minus bags/bank/mail/transit,
-- capped by gold, vellum when using scrolls, bulk non-rod crafts).
dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
local function has(s, sub) return type(s) == "string" and s:find(sub, 1, true) ~= nil end

MOCK.skills = { { name = "Наложение чар", rank = 14, max = 75 } }
MOCK.bags = { [0] = { slots = 16, { id = 6218, count = 1 } } }
MOCK.money = 50000000 -- 5000g
MOCK.load()
local VP = VibeProf
local EN = VP.Enchant
local A = VP.Auction
local db = VP.InitDB()
db.earnBatch = 20 -- explicit legacy leveling fixture, independent of the earn default
db.workMode = "ench"
db.tab = "ench"
db.enchBuyGreensOff = true -- isolate mat buying from green-DE scan

-- Equip wrists so own-gear mode is active for bracer enchants.
local eq = { [9] = { id = 37113, ench = 0, name = "Демонические тканые поручи", equipLoc = "INVTYPE_WRIST" } }
function GetInventoryItemLink(unit, slot)
  local it = eq[slot]
  if not it then return nil end
  return "|cff1eff00|Hitem:" .. it.id .. ":" .. (it.ench or 0) .. ":0:0:0:0:0:0:80|h[" .. it.name .. "]|h|r"
end
local baseGetItemInfo = GetItemInfo
function GetItemInfo(x)
  for _, it in pairs(eq) do
    if type(x) == "string" and x:find("item:" .. it.id .. ":", 1, true) then
      return it.name, x, 2, 20, 1, "Доспехи", "Ткань", 1, it.equipLoc, "tex", 0
    end
  end
  return baseGetItemInfo(x)
end
local bagCounts = {}
function GetItemCount(id) return bagCounts[id] or 0 end

-- 1. Color-threshold crafts: 14->70 (56 @ 1.0) + 70->75 (10 @ 0.5) = 66 crafts, capped at maxRank=75.
VP.Refresh()
local p = VP.plan
local d = VP.decision
check(p.crafts == 66, "14->75 crafts across orange+yellow == 66, got " .. tostring(p.crafts))
check(p.segmentTo == 75, "segment stops at maxRank=75, got " .. tostring(p.segmentTo))
check(p.need[10940] == 66, "need Strange Dust == 66, got " .. tostring(p.need[10940]))
check(p.need[38682] == nil, "no vellum needed when own gear fits")
check(d.click == "window" and has(d.label, "Странная пыль x66"), "away from AH asks for x66, not x1: " .. tostring(d.label))

-- 2. Subtract bags + bank + mail + transit.
bagCounts[10940] = 5
MOCK.bags[0][2] = { id = 10940, count = 5 }
db.bank = { updatedAt = time(), items = { [10940] = 10 } }
db.mail = { [10940] = 15 }
VP.Mail.AddRecord(10940, 6)
VP.Refresh()
p = VP.plan
check(p.need[10940] == 30, "need subtracts bags(5)+bank(10)+mail(15)+transit(6) -> 30, got " .. tostring(p.need[10940]))

-- 3. At the AH, even with 5 dust in bags, buys the full remaining pack (30) instead of enchanting 1 by 1.
AuctionFrame = MOCK.newRegion("frame", "AuctionFrame")
AuctionFrame:Show()
VP.Refresh()
d = VP.decision
check(d.click == "search" and d.buy and d.buy.id == 10940 and d.buy.count == 30,
  "at AH with 5 in bags still buys remaining 30: click=" .. tostring(d.click) .. " count=" .. tostring(d.buy and d.buy.count))
check(A.RemainingNeed(p.prof, 10940) == 30, "A.RemainingNeed == 30")

-- mailPending reduces A.RemainingNeed immediately before win chat line arrives.
db.mailPending = { { id = 10940, count = 20, at = time() } }
check(A.RemainingNeed(p.prof, 10940) == 10, "A.RemainingNeed subtracts mailPending(20) -> 10, got " .. tostring(A.RemainingNeed(p.prof, 10940)))
db.mailPending = {}

-- Away from AH with 5 dust in bags: enchants own gear in a row.
AuctionFrame:Hide()
VP.Refresh()
d = VP.decision
check(d.click == "enchown", "away from AH with 5 dust in bags allows enchown, got " .. tostring(d.click))

-- Reset bank/mail/transit/bags for next tests.
bagCounts = {}
MOCK.bags = { [0] = { slots = 16, { id = 6218, count = 1 } } }
db.bank = nil
db.mail = {}
db.mailBuys = {}

-- 4. Multi-step segment until next unknown recipe / trainer boundary.
MOCK.skills = { { name = "Наложение чар", rank = 75, max = 150 } }
-- 7457 (90-100, 3 dust/craft) not known yet -> stops at 90 (75->90 yellow = 30 crafts = 30 dust).
db.recipes = { ench = {} }
VP.Refresh()
check(VP.plan.segmentTo == 90 and VP.plan.need[10940] == 30,
  "unknown 7457 stops segment at 90 (30 dust), got to=" .. tostring(VP.plan.segmentTo) .. " need=" .. tostring(VP.plan.need[10940]))

-- Now 7457 is known (7795 rod at 100-101 still unknown) -> spans 75->100: 30 + 10*3 = 60 dust.
db.recipes = { ench = { [7457] = true } }
VP.Refresh()
check(VP.plan.segmentTo == 100 and VP.plan.need[10940] == 75,
  "known 7457 extends segment to 100; 0.13.12: orange 7457 from 75 = 25 crafts x3 = 75 dust, got to=" .. tostring(VP.plan.segmentTo) .. " need=" .. tostring(VP.plan.need[10940]))

-- 5. Gold cap: 60 dust at 2g each = 120g, player only has 30g -> capped to 15 dust.
MOCK.skills = { { name = "Наложение чар", rank = 14, max = 75 } }
MOCK.money = 300000 -- 30g
VP.Prices.ByID = function(prof, id)
  if id == 10940 then return 20000 end -- 2g
  if id == 38682 then return 10000 end -- 1g
  return nil
end
VP.Refresh()
check(VP.plan.need[10940] == 15 and VP.plan.goldCapped == true,
  "gold cap 30g @ 2g/dust -> 15 dust, got " .. tostring(VP.plan.need[10940]))

-- 6. Vellum included when route uses scrolls (own gear disabled).
MOCK.money = 50000000
db.enchOwnGear = false
VP.Refresh()
check(VP.plan.need[10940] == 20 and VP.plan.need[38682] == 20,
  "scroll route needs dust x20 and vellum x20, got dust=" .. tostring(VP.plan.need[10940]) .. " vellum=" .. tostring(VP.plan.need[38682]))

-- At AH when dust is already owned, buys full vellum pack (66), and does NOT scan greens for vellum.
db.enchBuyGreensOff = false
bagCounts[10940] = 20
MOCK.bags[0][2] = { id = 10940, count = 20 }
AuctionFrame:Show()
VP.Refresh()
d = VP.decision
check(d.click == "search" and d.buy and d.buy.id == 38682 and d.buy.count == 20,
  "at AH buys vellum x20 directly without green scan: click=" .. tostring(d.click) .. " id=" .. tostring(d.buy and d.buy.id) .. " count=" .. tostring(d.buy and d.buy.count))
AuctionFrame:Hide()
db.enchOwnGear = true
db.enchBuyGreensOff = true

db.enchScrollBatch = nil
-- 7. Non-rod craft step queues all crafts allowed by bags (not hardcoded 1).
MOCK.skills = { { name = "Наложение чар", rank = 101, max = 150 } }
db.recipes = { ench = { [14807] = true } }
bagCounts = { [4470] = 9, [10939] = 9 }
MOCK.bags = { [0] = { slots = 16, { id = 6339, count = 1 }, { id = 4470, count = 9 }, { id = 10939, count = 9 } } }
TradeSkillFrame = MOCK.newRegion("frame", "TradeSkillFrame")
TradeSkillFrame:Show()
GetTradeSkillLine = function() return "Наложение чар", 101, 150 end
VP.Refresh()
d = VP.decision
check(d.click == "enchcraft" and d.count == 9,
  "non-rod craft 101-110 queues 9 crafts, got click=" .. tostring(d.click) .. " count=" .. tostring(d.count))

-- With only 4 sets of reagents in bags, queues 4.
bagCounts = { [4470] = 4, [10939] = 9 }
MOCK.bags[0][2] = { id = 4470, count = 4 }
VP.Refresh()
d = VP.decision
check(d.click == "enchcraft" and d.count == 4,
  "non-rod craft limited by bags queues 4, got count=" .. tostring(d.count))

-- Rod craft step (1-2) still queues 1.
MOCK.skills = { { name = "Наложение чар", rank = 1, max = 75 } }
bagCounts = { [6217] = 2, [10940] = 5, [10938] = 5 }
MOCK.bags = { [0] = { slots = 16, { id = 6217, count = 2 }, { id = 10940, count = 5 }, { id = 10938, count = 5 } } }
VP.Refresh()
d = VP.decision
check(d.click == "enchcraft" and d.count == 1,
  "rod craft queues 1, got count=" .. tostring(d.count))

print(string.format("ench_bulk138: %d checks, %d failed", checks, fails))
if fails > 0 then os.exit(1) end
