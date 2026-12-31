-- VibeProf 0.10.7: never move items out of profession bags; eviction is opt-in (default off); log & hint moves
dofile("tests/mock.lua")
local count, fails = 0, 0
local function check(cond, msg)
  count = count + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
local function has(s, sub) return type(s) == "string" and s:find(sub, 1, true) ~= nil end

local clock = 500
GetTime = function() return clock end
local cursor, calls = nil, 0
local KIT, COPPER, GEM, STONE = 20815, 2840, 36926, 3486 -- 3486 = Тяжелый шлифовальный камень
local NAMES = {
  [KIT] = "Набор ювелира",
  [COPPER] = "Медный слиток",
  [GEM] = "Сумрачный кристалл",
  [STONE] = "Тяжелый шлифовальный камень",
}
local STACKS = { [KIT] = 1, [COPPER] = 20, [GEM] = 20, [STONE] = 20 }
local BAG_TYPES = { [0] = 0, [1] = 0, [2] = 512 } -- bag 2 = Gem profession bag

function GetItemInfo(id)
  return NAMES[id] or ("item " .. tostring(id)), nil, 1, nil, nil, "Хозяйственные товары", "Металл и камень", STACKS[id] or 1
end
function GetContainerNumFreeSlots(bag)
  local b = MOCK.bags[bag]
  if not b then return 0, BAG_TYPES[bag] or 0 end
  local free = 0
  for i = 1, (b.slots or 0) do
    if not b[i] then free = free + 1 end
  end
  return free, BAG_TYPES[bag] or 0
end
function GetCursorInfo() if cursor then return "item", cursor.id end end
function CursorHasItem() return cursor ~= nil end
function PickupContainerItem(bag, slot)
  calls = calls + 1
  local b = MOCK.bags[bag]
  local it = b[slot] or nil
  if not cursor then
    if it then cursor = it; b[slot] = false end
    return
  end
  if not it then
    b[slot] = cursor; cursor = nil
  elseif it.id == cursor.id then
    local n = math.min(cursor.count, (STACKS[it.id] or 1) - it.count)
    it.count = it.count + n; cursor.count = cursor.count - n
    if cursor.count == 0 then cursor = nil end
  else
    b[slot] = cursor; cursor = it
  end
  MOCK.fire("BAG_UPDATE", bag)
end

local function I(id, n) return { id = id, count = n or 1 } end
local function bag(slots, items)
  local b = { slots = slots }
  for i, v in pairs(items or {}) do b[i] = v end
  return b
end

MOCK.skills = { { name = "Ювелирное дело", rank = 375, max = 450 } }
MOCK.bags = { [0] = bag(4) }
MOCK.load()
local VP = VibeProf
local B, UI = VP.Bags, VP.UI
local db = VP.InitDB()

local hints = {}
local origHint = UI.ShowHint
UI.ShowHint = function(t)
  hints[#hints + 1] = tostring(t or "")
  return origHint(t)
end

local function tick(dt)
  dt = dt or 0.2
  clock = clock + dt
  B.frame._scripts.OnUpdate(B.frame, dt)
end
local function run(n) for _ = 1, n or 20 do tick() end end

-- 1. Default: autoBagsEvict is OFF. A grinding stone in a full JC kit bag is NOT evicted.
check(not B.EvictEnabled(), "autoBagsEvict is off by default")
BAG_TYPES = { [0] = 0, [1] = 0, [2] = 512 }
MOCK.bags = {
  [0] = bag(4, { I(COPPER, 5) }),
  [1] = bag(2, { I(KIT), I(STONE, 10) }),
  [2] = bag(4),
}
calls = 0; clock = clock + 10
B.SetEnabled(true)
local plan, info = B.Plan()
check(#plan == 0, "does not evict шлифовальный камень from full kit bag by default: moves=" .. #plan)
check(not (info and info.full), "does not falsely warn 'Сумки полны' when normal bag has free slots")
run()
check(calls == 0, "no PickupContainerItem calls when kit bag has unrelated stone and evict is off")
check(MOCK.bags[1][2] and MOCK.bags[1][2].id == STONE, "шлифовальный камень stays in bag 1")

-- 2. Never pull items OUT of a profession bag (bagType ~= 0), even when kit bag has free slots.
MOCK.bags = {
  [0] = bag(4),
  [1] = bag(4, { I(KIT) }),
  [2] = bag(4, { I(GEM, 5), I(STONE, 3) }), -- bag 2 is a Gem profession bag (512)
}
calls = 0; clock = clock + 10
plan = B.Plan()
check(#plan == 0, "never pulls gems or stones out of a profession bag (bagType=512): moves=" .. #plan)
run()
check(calls == 0 and MOCK.bags[2][1] and MOCK.bags[2][1].id == GEM, "profession bag contents untouched")

-- 3. Even with evict enabled, never evict items out of a profession bag.
B.SetEvict(true)
BAG_TYPES = { [0] = 0, [1] = 512, [2] = 0 }
MOCK.bags = {
  [0] = bag(4, { I(GEM, 5) }),
  [1] = bag(2, { I(KIT), I(STONE, 4) }), -- bag 1 has bagType=512
  [2] = bag(4),
}
calls = 0; clock = clock + 10
plan = B.Plan()
check(#plan == 0, "even with evict enabled, never evicts out of a profession bag: moves=" .. #plan)
B.SetEvict(false)

-- 4. Normal move logs to db.debug and shows a Russian hint explaining what and why.
BAG_TYPES = { [0] = 0, [1] = 0, [2] = 512 }
MOCK.bags = {
  [0] = bag(4, { I(COPPER, 5) }),
  [1] = bag(4, { I(KIT) }),
  [2] = bag(4),
}
db.debug = {}
hints = {}
calls = 0; clock = clock + 10
B.Start(true)
run()
check(calls == 2 and MOCK.bags[1][2] and MOCK.bags[1][2].id == COPPER, "normal bag -> kit bag move still works")
local logged = false
for _, line in ipairs(db.debug or {}) do
  if has(line, "сумки (move)") and has(line, "Медный слиток") then logged = true end
end
check(logged, "bag move is logged to debug log")
check(#hints >= 1 and has(hints[#hints], "Перекладываю") and has(hints[#hints], "Медный слиток"),
  "bag move shows Russian hint: " .. tostring(hints[#hints]))

-- 5. Right-click options window exposes the opt-in evict toggle (no slash commands).
UI.CreateWindow()
check(UI.window and UI.window.bagEvictToggle ~= nil, "bagEvictToggle exists in options window")
if UI.window and UI.window.bagEvictToggle then
  local onClick = UI.window.bagEvictToggle._scripts and UI.window.bagEvictToggle._scripts.OnClick
  if onClick then
    onClick(UI.window.bagEvictToggle)
    check(B.EvictEnabled(), "clicking bagEvictToggle enables eviction")
    onClick(UI.window.bagEvictToggle)
    check(not B.EvictEnabled(), "clicking bagEvictToggle again disables eviction")
  end
end

print(string.format("v107: %d checks, %d failed", count, fails))
if fails > 0 then os.exit(1) end
