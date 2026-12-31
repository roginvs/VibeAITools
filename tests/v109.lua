-- VibeProf 0.10.9: fix Sell.lua:681 sellPrice nil crash in AllAHStacks; sellFirst default/migration & hint order
dofile("tests/mock.lua")
local count, fails = 0, 0
local function check(cond, msg)
  count = count + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
local function has(s, sub) return type(s) == "string" and s:find(sub, 1, true) ~= nil end

local clock = 6000
function GetTime() return clock end

-- Reproduce Булкобаба's state: JC 375, needs Титановый слиток (41163), also has unreserved enchanting dust (34054) in bags.
MOCK.skills = { { name = "Ювелирное дело", rank = 375, max = 450 } }
MOCK.bags = { [0] = { { id = 34054, count = 5 } } } -- Абсолютная пыль
MOCK.prices = { [34054] = 0 }
MOCK.money = 50000000
MOCK.load()
local VP = VibeProf
local A, UI, S = VP.Auction, VP.UI, VP.Sell
local db = VP.InitDB()
db.workMode = "level"
db.sellAH = true
db.recipes.jc = { [53859] = true }
db.recipesScanned = { jc = true }
AUCTIONATOR_PRICE_DATABASE = {
  ["WoW Circle 3.3.5a x1_Alliance"] = {
    ["Абсолютная пыль"] = 30000,
    ["Сумрачный кристалл"] = 50000,
  },
}
AuctionFrame = MOCK.newRegion("frame", "AuctionFrame")
AuctionFrame:Show()

-- 1. sellFirst is ON by default and one-time migration sets it to true for existing SVs.
check(S.SellFirst(), "sellFirst is ON by default")
check(db.sellFirstDefault109 == true, "sellFirstDefault109 flag set")
do
  db.sellFirst = false
  db.sellFirstDefault109 = nil
  local m = VP.InitDB()
  check(m.sellFirst == true and m.sellFirstDefault109 == true, "migration restores sellFirst=true once")
  m.sellFirst = false
  check(VP.InitDB().sellFirst == false, "migration runs only once; user turning it off is respected")
  m.sellFirst = true
end

-- 2. AllAHStacks must NOT crash with nil sellPrice when enchanting mats are in bags!
local stacks = S.AllAHStacks(VP.Planner.Build("jc"))
check(#stacks >= 1 and stacks[1].id == 34054, "AllAHStacks returns enchanting dust without crashing: " .. tostring(#stacks))

-- 3. At the AH with sellFirst ON: VP.Refresh() and UI.Perform() succeed (no silent error!),
-- main hint puts selling first, and clicking starts a sell scan.
db.lastError = nil
VP.Refresh()
check(db.lastError == nil, "VP.Refresh has no error: " .. tostring(db.lastError))
check(VP.decision and VP.decision.click == "sellscan", "with sellFirst ON and surplus in bags, AH click is sellscan: " .. tostring(VP.decision and VP.decision.click))
local inst = UI.Instruction(VP.decision, VP.plan)
check(has(inst, "Главное:") and has(inst, "Абсолютная пыль"), "main hint puts selling surplus first: " .. tostring(inst))

MOCK.queries = {}
local hints = {}
local origHint = UI.ShowHint
UI.ShowHint = function(t) hints[#hints + 1] = tostring(t or ""); return origHint(t) end
UI.Perform(VP.decision)
check(#MOCK.queries == 1, "clicking at AH sends sellscan query (not a silent no-op): " .. tostring(#MOCK.queries))
check(#hints >= 1, "clicking at AH shows a Russian hint")

-- 4. Turning sellFirst OFF switches AH priority back to buying profession mats first.
db.sellFirst = false
A.ClearSession()
VP.Refresh()
check(VP.decision and VP.decision.click == "search", "with sellFirst OFF, AH click buys profession mats first: " .. tostring(VP.decision and VP.decision.click))

-- 5. Right-click options window exposes sellFirstToggle clearly.
UI.CreateWindow()
check(UI.window and UI.window.sellFirstToggle ~= nil, "sellFirstToggle exists in options window")

print(string.format("v109: %d checks, %d failed", count, fails))
if fails > 0 then os.exit(1) end
