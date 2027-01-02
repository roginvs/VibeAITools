dofile("tests/mock.lua")
local count, fails = 0, 0
local function check(cond, msg)
  count = count + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end

local clock = 100
GetTime = function() return clock end
local cursor, calls = nil, 0
local KIT, COPPER, TIN, WIRE, FOOD, SWORD = 20815, 2840, 2841, 20816, 99991, 99992
local STACKS = { [KIT]=1, [COPPER]=20, [TIN]=20, [WIRE]=20, [FOOD]=20, [SWORD]=1 }
function GetItemInfo(id)
  local itemType = id == SWORD and "Оружие" or "Хозяйственные товары"
  return "item " .. tostring(id), nil, nil, nil, nil, itemType, "", STACKS[id] or 1
end
function GetCursorInfo()
  if cursor then return "item", cursor.id end
end
function CursorHasItem() return cursor ~= nil end

local delayed = false
function PickupContainerItem(bag, slot)
  calls = calls + 1
  local b = MOCK.bags[bag]
  local it = b[slot] or nil
  if not cursor then
    if it then cursor = it; b[slot] = false end
    return
  end
  if not it then
    b[slot] = cursor
    cursor = nil
  elseif it.id == cursor.id then
    local max = STACKS[it.id] or 1
    local n = math.min(cursor.count, max - it.count)
    it.count = it.count + n
    cursor.count = cursor.count - n
    if cursor.count == 0 then cursor = nil end
  else
    b[slot] = cursor
    cursor = it
  end
  if delayed and b[slot] then b[slot].locked = 1 end
  MOCK.fire("BAG_UPDATE", bag)
end
function SplitContainerItem(bag, slot, n)
  calls = calls + 1
  assert(not cursor)
  local it = MOCK.bags[bag][slot]
  assert(it and it.count > n)
  it.count = it.count - n
  cursor = { id = it.id, count = n }
end

local function I(id, n) return { id = id, count = n or 1 } end
local function bag(slots, items)
  local b = { slots = slots }
  for i, v in pairs(items or {}) do b[i] = v end
  return b
end

MOCK.skills = { { name = "Ювелирное дело", rank = 150, max = 225 } }
MOCK.bags = { [0] = bag(4) }
MOCK.load()
local VP = VibeProf
local B, UI = VP.Bags, VP.UI

local function tick(dt)
  dt = dt or 0.2
  clock = clock + dt
  B.frame._scripts.OnUpdate(B.frame, dt)
end
local function run(n)
  for _ = 1, n or 30 do tick() end
end
local function layout(bags)
  B.SetEnabled(false)
  MOCK.combat = false
  MOCK.instance = false
  cursor = nil
  MOCK.bags = bags
  calls = 0
  clock = clock + 10
  B.Tick()
  B.SetEnabled(true)
end
local function totals()
  local t = {}
  for _, b in pairs(MOCK.bags) do
    for _, it in pairs(type(b) == "table" and b or {}) do
      if type(it) == "table" and it.id then t[it.id] = (t[it.id] or 0) + it.count end
    end
  end
  if cursor then t[cursor.id] = (t[cursor.id] or 0) + cursor.count end
  return t
end

check(B.Enabled(), "automatic sorting enabled by default")

-- Mixed bags: merge first, preserve unrelated items.
layout({
  [0] = bag(5, { I(COPPER, 3), I(FOOD, 2), I(TIN, 4) }),
  [1] = bag(5, { I(KIT), I(COPPER, 10) }),
})
local plan = B.Plan()
check(#plan == 2, "mixed layout needs two moves: " .. #plan)
check(plan[1] and plan[1].kind == "merge" and plan[1].id == COPPER and plan[1].toBag == 1 and plan[1].toSlot == 2,
  "first move merges into partial stack")
check(plan[2] and plan[2].kind == "move" and plan[2].id == TIN and plan[2].toBag == 1, "second move uses free slot")
check(calls == 0, "planning does not touch inventory")

-- Postal or manual mail collection changes bags directly.
MOCK.fire("BAG_UPDATE", 0)
tick(0.2)
check(calls == 0, "wait for external inventory changes to settle")
tick(0.6)
check(calls == 2, "one move uses pickup and drop: " .. calls)
B.Tick()
check(calls == 2, "throttle prevents immediate second move")
run()
check(MOCK.bags[1][2].count == 13, "copper merged")
check(not MOCK.bags[0][1] and not MOCK.bags[0][3], "profession items left backpack")
check(MOCK.bags[0][2] and MOCK.bags[0][2].id == FOOD, "unrelated item stays")
check(cursor == nil, "cursor empty after sorting")

-- A source larger than the remaining stack space is split before using a free slot.
layout({
  [0] = bag(3, { I(WIRE, 8) }),
  [1] = bag(3, { I(KIT), I(WIRE, 15) }),
})
plan = B.Plan()
check(#plan == 2 and plan[1].kind == "split" and plan[1].amount == 5 and plan[2].kind == "move",
  "fill partial stack, then move remainder")
run()
check(MOCK.bags[1][2].count == 20 and MOCK.bags[1][3] and MOCK.bags[1][3].count == 3, "split stacking executed")
check(totals()[WIRE] == 23 and cursor == nil, "stacking preserves item count")

-- Full kit bag: by default, move unrelated non-equipment out before equipment.
check(B.EvictEnabled(), "eviction enabled by default")
layout({
  [0] = bag(3, { I(COPPER, 5) }),
  [1] = bag(3, { I(KIT), I(SWORD), I(FOOD, 1) }),
})
plan = B.Plan()
check(plan[1] and plan[1].kind == "evict" and plan[1].id == FOOD, "evict unrelated non-equipment first")
run()
check(MOCK.bags[1][2].id == SWORD, "equipment preserved when another item can move")
check(MOCK.bags[1][3].id == COPPER, "profession item moved into freed slot")
local evicted = false
for i = 1, 3 do
  if MOCK.bags[0][i] and MOCK.bags[0][i].id == FOOD then evicted = true end
end
check(evicted, "evicted item stored elsewhere")

-- Everything full.
layout({
  [0] = bag(1, { I(COPPER, 5) }),
  [1] = bag(2, { I(KIT), I(FOOD, 1) }),
})
local info
plan, info = B.Plan()
check(#plan == 0 and info.full, "no moves when all bags are full")
run()
check(calls == 0 and B.full, "full bags leave items and set warning")
VP.Refresh()
UI.RenderLauncherTooltip(true)
check(UI.launcherTooltip.fullText:find("Сумки полны", 1, true) ~= nil, "existing full-bag warning shown")

-- No kit: do nothing.
layout({ [0] = bag(3, { I(COPPER, 5) }), [1] = bag(3) })
plan, info = B.Plan()
check(#plan == 0 and info.reason == "no kit", "no kit means no moves")
run()
check(calls == 0, "no movement without kit")

-- Combat.
layout({ [0] = bag(3, { I(COPPER, 5) }), [1] = bag(3, { I(KIT) }) })
MOCK.combat = true
run(5)
check(calls == 0, "no moves in combat")
MOCK.combat = false
MOCK.instance = true
local oldInstance = IsInInstance
IsInInstance = function() return true, "party" end
run(5)
check(calls == 0, "no moves in instances")
IsInInstance = oldInstance
MOCK.instance = false

cursor = I(FOOD, 1)
run(5)
check(calls == 0 and cursor and cursor.id == FOOD, "never touch an item held by the player")
cursor = nil

local oldMail = VP.Mail.OpenAllRunning
VP.Mail.OpenAllRunning = function() return true end
run(5)
check(calls == 0, "pause while collecting mail")
VP.Mail.OpenAllRunning = oldMail

GetAuctionSellItemInfo = function() return "listed item", "tex", 1 end
run(5)
check(calls == 0, "pause while auction sell slot is occupied")
GetAuctionSellItemInfo = nil

MOCK.bags[0][1].locked = 1
run(5)
check(calls == 0, "wait for locked items")
MOCK.bags[0][1].locked = nil
MOCK.fire("ITEM_LOCK_CHANGED")

delayed = true
for _ = 1, 10 do
  tick(0.7)
  if calls > 0 then break end
end
check(calls == 2, "move resumes when safe: " .. calls)
run(5)
check(calls == 2, "no duplicate move while locked")
for _, b in pairs(MOCK.bags) do
  for _, it in pairs(b) do if type(it) == "table" then it.locked = nil end end
end
delayed = false
run()
check(MOCK.bags[1][2] and MOCK.bags[1][2].id == COPPER, "move completed after unlock")

-- Specialized bag: do not place non-gems into it.
layout({ [0] = bag(3, { I(COPPER, 5) }), [1] = bag(3, { I(KIT) }) })
GetContainerNumFreeSlots = function(b)
  if b == 1 then return 2, 512 end
  return 2, 0
end
plan = B.Plan()
check(#plan == 0, "bars cannot enter a gem bag")
GetContainerNumFreeSlots = nil

-- Launcher: idle state organizes and still shows where to go.
layout({ [0] = bag(3, { I(COPPER, 5) }), [1] = bag(3, { I(KIT) }) })
VP.Refresh()
check(VP.decision.click == "window" and VP.decision.organize, "idle launcher offers organizing: " .. tostring(VP.decision.click))
local instruction = UI.Instruction(VP.decision, VP.plan)
check(instruction:find("Главное: Открой аукцион. Я куплю item 3860 x80 (аукцион)", 1, true) ~= nil and instruction:find("Можно заодно: я разложу ювелирку в сумку с набором", 1, true) ~= nil,
  "instruction keeps travel message: " .. instruction)
UI.Perform(VP.decision)
check(MOCK.bags[1][2] and MOCK.bags[1][2].id == COPPER, "idle launcher click organizes")
check(UI.hint and tostring(UI.hint.text and (UI.hint.text._text or UI.hint.text)):find("Главное: Открой аукцион. Я куплю item 3860 x80 (аукцион)", 1, true) ~= nil,
  "click still shows where-to-go message")
run()

-- Real actions keep priority.
AuctionFrame = MOCK.newRegion("frame", "AuctionFrame")
AuctionFrame:Show()
layout({ [0] = bag(3, { I(COPPER, 5) }), [1] = bag(3, { I(KIT) }) })
VP.Refresh()
check((VP.decision.click == "search" or VP.decision.click == "buy") and not VP.decision.organize,
  "auction action keeps priority: " .. tostring(VP.decision.click))
for _, c in ipairs({ "buy", "craft", "learn", "sell", "mail", "post", "design" }) do
  check(not B.CanOrganizeOnClick({ click = c }), "does not replace " .. c)
end
check(not B.CanOrganizeOnClick({ click = "window", openJC = true }), "does not replace opening profession window")
AuctionFrame:Hide()

-- Window controls.
UI.ShowWindow()
local w = UI.window
check(w.bagToggle and w.bagNow, "options contain bag controls")
w.bagToggle._scripts.OnClick(w.bagToggle)
check(not B.Enabled(), "toggle disables automatic sorting")
MOCK.fire("BAG_UPDATE", 0)
run()
check(MOCK.bags[0][1] and MOCK.bags[0][1].id == COPPER, "disabled sorting leaves items")
VP.Refresh()
check(not VP.decision.organize, "disabled sorting does not change launcher")
w.bagNow._scripts.OnClick(w.bagNow)
run()
check(MOCK.bags[1][2] and MOCK.bags[1][2].id == COPPER, "manual window button organizes")
w.bagToggle._scripts.OnClick(w.bagToggle)
check(B.Enabled(), "toggle enables automatic sorting again")

-- Watchdog recovers when no inventory event was received.
layout({ [0] = bag(3), [1] = bag(3, { I(KIT) }) })
run()
check(not B.frame:IsShown(), "sorter becomes idle")
MOCK.bags[0][1] = I(TIN, 2)
clock = clock + 2
B.watchdog._scripts.OnUpdate(B.watchdog, 2)
run()
check(MOCK.bags[1][2] and MOCK.bags[1][2].id == TIN, "watchdog automatically sorts without a click or event")

print(string.format("%d checks, %d failures", count, fails))
if fails > 0 then os.exit(1) end
