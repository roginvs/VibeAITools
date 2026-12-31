dofile("tests/mock.lua")
local count, fails = 0, 0
local function check(cond, msg) count = count + 1; if not cond then fails = fails + 1; print("FAIL " .. msg) end end

-- skill 82: gloom step. Bags: products from earlier steps, intermediates, raw mats, unrelated items
MOCK.skills = { { name = "Ювелирное дело", rank = 82, max = 150 } }
MOCK.prices = {
  [25439] = 50, [20823] = 100, [20816] = 10, [20817] = 20, [2841] = 5, [1210] = 5,
  [20963] = 30, [21752] = 30, [31079] = 100, [36923] = 100, [42225] = 1000, [42154] = 1000,
  [20970] = 100, [50070] = 100000, [39919] = 200, [23111] = 150,
}
MOCK.bags = { [0] = {
  { id = 25439, count = 4 },   -- Кольцо с тигровым глазом: product, sellable
  { id = 20816, count = 40 },  -- wire: intermediate
  { id = 20817, count = 50 },  -- bronze setting: intermediate still needed
  { id = 2841, count = 14 },   -- bronze bar: reagent
  { id = 1210, count = 3 },    -- shadowgem: reagent needed now
  { id = 20963, count = 2 },   -- filigree
  { id = 21752, count = 2 },   -- thorium setting
  { id = 31079, count = 1 },   -- mercurial adamantite
  { id = 36923, count = 2 },   -- chalcedony
  { id = 42225, count = 3 },   -- dragon's eye
  { id = 42154, count = 3 },   -- precise dragon's eye
  { id = 20970, count = 1 },   -- design
  { id = 50070, count = 1 },   -- weapon outside plan
  { id = 20823, count = 2, locked = 1 }, -- gloom band locked
  { id = 39919, count = 1 },   -- cut chalcedony: product, sellable
} }
MOCK.load()
local VP = VibeProf
local plan = VP.Planner.Build("jc")
local list, items, value, stacks = VP.Sell.BuildList(plan)
local ids = {}
for _, e in ipairs(list) do ids[e.id] = e end
check(ids[25439] and ids[25439].count == 4, "tigerseye bands are sellable")
check(ids[39919] ~= nil, "cut chalcedony product is sellable")
for _, id in ipairs({ 20816, 20817, 2841, 1210, 20963, 21752, 31079, 36923, 42225, 42154, 20970, 50070, 20823 }) do
  check(ids[id] == nil, "protected or outside plan not selected: " .. id)
end
check(items == 5, "sellable item count 5 (got " .. tostring(items) .. ")")

-- Intermediates are protected even when no remaining step needs them (e.g. skill 375)
MOCK.skills = { { name = "Ювелирное дело", rank = 375, max = 450 } }
plan = VP.Planner.Build("jc")
list = VP.Sell.BuildList(plan)
ids = {}
for _, e in ipairs(list) do ids[e.id] = e end
check(ids[20816] == nil and ids[20817] == nil and ids[20963] == nil, "intermediates protected at 375")
check(ids[25439] ~= nil, "products still sellable at 375")

-- Products without vendor price are not sold
MOCK.prices[25439] = 0
list = VP.Sell.BuildList(plan)
ids = {}
for _, e in ipairs(list) do ids[e.id] = e end
check(ids[25439] == nil, "no vendor price -> not sold")
MOCK.prices[25439] = 50

-- Selling only with merchant open, from click, max 12 stacks
plan = VP.Planner.Build("jc")
VP.Sell.Sell(plan)
check(#MOCK.sold == 0, "no sale when merchant closed")
MerchantFrame = MOCK.newRegion("frame", "MerchantFrame")
MOCK.bags[1] = {}
for i = 1, 15 do MOCK.bags[1][i] = { id = 25439, count = 1 } end
plan = VP.Planner.Build("jc")
local _, _, _, st = VP.Sell.BuildList(plan)
check(st == 17, "17 sellable stacks (got " .. tostring(st) .. ")")
VP.Sell.Sell(plan)
check(#MOCK.sold == 12, "at most 12 stacks per click (got " .. #MOCK.sold .. ")")
for _, s in ipairs(MOCK.sold) do check(s.id ~= 36923 and s.id ~= 42225 and s.id ~= 42154 and s.id ~= 20970 and s.id ~= 50070, "protected items are not sold: " .. tostring(s.id)) end
plan = VP.Planner.Build("jc")
VP.Sell.Sell(plan)
check(#MOCK.sold > 12, "second click sells the rest (got " .. #MOCK.sold .. ")")

-- Decision label at merchant
MOCK.bags[0] = { { id = 25439, count = 3 } }
MOCK.bags[1] = {}
VP.Refresh()
check(VP.decision.click == "sell" and VP.decision.label:find("ЛКМ: продать 3 вещи", 1, true) ~= nil, "merchant label: " .. tostring(VP.decision.label))
MerchantFrame:Hide()
VP.Refresh()
check(VP.decision.click ~= "sell", "no sell click when merchant closed")

-- Slash: only full command
check(SLASH_VIBEPROF1 == "/vibeprof" and SLASH_VIBEPROF2 == nil, "only /vibeprof")

print(string.format("%d checks, %d failures", count, fails))
if fails > 0 then os.exit(1) end
