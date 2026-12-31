-- VibeProf 0.10.5: prevent endless AH search loop when item is absent or over price cap
dofile("tests/mock.lua")
local count, fails = 0, 0
local function check(cond, msg)
  count = count + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
local function has(s, sub) return type(s) == "string" and s:find(sub, 1, true) ~= nil end

local clock = 8000
function GetTime() return clock end

-- 1. Reproduce exact bug from Булкобаба log:
-- JC 375 (nr375, pickCheapest = true), 3x Сумрачный кристалл (36926) in transit,
-- AH search for "Сумрачный кристалл" returns cut gems (39934) across 2 pages, 0 raw 36926.
MOCK.skills = { { name = "Ювелирное дело", rank = 375, max = 450 } }
MOCK.bags = { [0] = {} }
MOCK.money = 50000000
MOCK.load()
local VP = VibeProf
local A = VP.Auction
local UI = VP.UI
local db = VP.InitDB()
db.workMode = "level"
db.sellFirst = false
db.recipes.jc = { [53859] = true, [53831] = true, [53872] = true, [53894] = true, [53852] = true, [53934] = true }
db.recipesScanned = { jc = true }
db.mailBuys = {
  { id = 36926, count = 1, state = "transit", at = os.time(), key = "k1" },
  { id = 36926, count = 1, state = "transit", at = os.time(), key = "k2" },
  { id = 36926, count = 1, state = "transit", at = os.time(), key = "k3" },
}
AUCTIONATOR_PRICE_DATABASE = {
  ["WoW Circle 3.3.5a x1_Alliance"] = {
    ["Сумрачный кристалл"] = 50000,
    ["Кровавый камень"] = 60000,
    ["Огромный цитрин"] = 70000,
    ["Темный нефрит"] = 80000,
    ["Солнечный хрусталь"] = 90000,
    ["Халцедон"] = 100000,
  },
}
AuctionFrame = MOCK.newRegion("frame", "AuctionFrame")
AuctionFrame:Show()

local shownHints = {}
local origShowHint = UI.ShowHint
UI.ShowHint = function(text)
  shownHints[#shownHints + 1] = tostring(text or "")
  return origShowHint(text)
end

VP.Refresh()
local b1 = UI.NextBuy(VP.plan)
check(b1 and b1.id == 36926, "initially picks 36926 (owned in transit): " .. tostring(b1 and b1.id))
check(VP.decision.click == "search", "initial click is search")

-- Simulate 2 pages of cut Shadow Crystals (39934), 0 raw 36926
local page1, page2 = {}, {}
for i = 1, 50 do page1[i] = { id = 39934, name = "Царственный сумрачный кристалл", count = 1, buyout = 100000 } end
for i = 1, 12 do page2[i] = { id = 39934, name = "Изменчивый сумрачный кристалл", count = 1, buyout = 110000 } end
MOCK.auctionPages = { page1, page2 }
MOCK.queries = {}
shownHints = {}

UI.Perform(VP.decision)
MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
VP.Refresh()
MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
VP.Refresh()

check(A.IsUnavailable(36926), "36926 marked unavailable after 0 matching lots")
check(#shownHints >= 1 and has(shownHints[#shownHints], "Сумрачный кристалл") and has(shownHints[#shownHints], "На аукционе нет"),
  "ShowHint explains why 36926 was not bought: " .. tostring(shownHints[#shownHints]))

local b2 = UI.NextBuy(VP.plan)
check(b2 and b2.id == 36917, "automatically switches to next cheapest available gem (36917 Кровавый камень): " .. tostring(b2 and b2.id))
check(VP.decision.click == "search" and has(VP.decision.label, "Кровавый камень"),
  "launcher moves on to Кровавый камень: " .. tostring(VP.decision.label))

-- 2. When ALL options are unavailable: click becomes 'unavailable', spam-clicking does NOT re-search.
for _, gem in ipairs({ 36917, 36929, 36932, 36920, 36923 }) do
  A.unavailable[gem] = { reason = "empty", status = "На аукционе нет предмета: gem " .. gem }
end
VP.Refresh()
check(VP.decision.click == "unavailable", "when all options unavailable, click is 'unavailable': " .. tostring(VP.decision.click))
MOCK.queries = {}
shownHints = {}
UI.Perform(VP.decision)
UI.Perform(VP.decision)
check(#MOCK.queries == 0, "clicking unavailable does not restart AH search loop: queries=" .. tostring(#MOCK.queries))
check(#shownHints >= 2 and has(shownHints[1], "На аукционе нет"), "each click explains why in Russian: " .. tostring(shownHints[1]))

-- 3. Over-cap unavailable clears when capPercent is raised via VP.SetCap.
A.ClearSession()
db.capPercent = 200
db.mailBuys = {}
local origScanMarket = A.ScanMarket
A.ScanMarket = function() return nil end
VP.Refresh()
MOCK.auctionPages = { { { id = 36926, name = "Сумрачный кристалл", count = 1, buyout = 250000 } } }
clock = clock + 12
MOCK.queries = {}
shownHints = {}
UI.Perform(VP.decision)
MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
VP.Refresh()
check(A.IsUnavailable(36926) and A.UnavailableInfo(36926).reason == "overCap", "over-cap marks 36926 unavailable with reason overCap")
check(#shownHints >= 1 and has(shownHints[#shownHints], "дороже потолка"), "ShowHint explains over-cap: " .. tostring(shownHints[#shownHints]))
VP.SetCap(600)
check(not A.IsUnavailable(36926), "raising capPercent clears overCap unavailable state")
A.ScanMarket = origScanMarket

-- 4. Closing and reopening AH clears unavailable state.
A.unavailable[36926] = { reason = "empty", status = "На аукционе нет предмета: Сумрачный кристалл" }
MOCK.fire("AUCTION_HOUSE_CLOSED")
check(not A.IsUnavailable(36926), "AUCTION_HOUSE_CLOSED clears unavailable")

print(string.format("v105: %d checks, %d failed", count, fails))
if fails > 0 then os.exit(1) end
