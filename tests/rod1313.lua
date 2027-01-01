-- VibeAITools 0.13.14: the highest-tier runed rod defines the enchanting bag, like the JC kit.
-- Lower rods follow it; key items are never moved by the sorter. enchcraft click does not pass the recipe colour to math.min.
dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end

MOCK.skills = { { name = "Наложение чар", rank = 95, max = 150 } }
MOCK.bags = { [0] = { slots = 16 } }
MOCK.load()
local VP = VibeProf
local B, EN = VP.Bags, VP.Enchant
local db = VP.InitDB()
db.tab = "ench"; db.workMode = "ench"; db.autoBags = true; db.autoBagsEvict = true
local bagTypes = { [0] = 0, [1] = 0, [2] = 0, [3] = 0 }
function GetContainerNumFreeSlots(bag)
  local b = MOCK.bags[bag]
  if not b then return 0, bagTypes[bag] or 0 end
  local free = 0
  for i = 1, (b.slots or 4) do if not b[i] then free = free + 1 end end
  return free, bagTypes[bag] or 0
end

local function where(id)
  local r = {}
  for bag = 0, 3 do
    local b = MOCK.bags[bag]
    for i = 1, (b and b.slots or 0) do
      if b[i] and b[i].id == id then r[#r + 1] = bag end
    end
  end
  return table.concat(r, ",")
end

-- Lower rods are earlier in the scan than the highest rod.
MOCK.bags = {
  [0] = { slots = 6, { id = 6218, count = 1 }, { id = 10940, count = 5 } },
  [1] = { slots = 6, { id = 11144, count = 1 } },
  [2] = { slots = 6, { id = 6339, count = 1 } },
  [3] = { slots = 6 },
}
db.enchKeyBag = 0 -- leftover from 0.13.13 must be ignored
local moves = B.Plan()
local ids = {}
local bad = false
for _, m in ipairs(moves) do
  ids[m.id] = true
  if m.id == 6339 or m.toBag ~= 2 then bad = true end
end
check(not bad and #moves == 3 and ids[6218] and ids[10940] and ids[11144],
  "lower and unruned rods and dust follow the highest rod into bag 2, got " .. #moves)

-- User moves the highest rod to the backpack: everything follows.
MOCK.bags = {
  [0] = { slots = 6, { id = 6339, count = 1 } },
  [1] = { slots = 6 },
  [2] = { slots = 6, { id = 6218, count = 1 }, { id = 10940, count = 5 } },
  [3] = { slots = 6, { id = 38682, count = 2 } },
}
moves = B.Plan()
bad = false
for _, m in ipairs(moves) do if m.id == 6339 or m.toBag ~= 0 then bad = true end end
check(not bad and #moves == 3, "lower rod, dust and vellum follow moved highest rod to backpack, got " .. #moves)

-- Ranking is by tier, not by item id; each higher rod takes over.
local tiers = { 6218, 6339, 11130, 11145, 16207, 22461, 22462, 22463, 44451, 44452 }
for i = 1, #tiers - 1 do
  MOCK.bags = {
    [0] = { slots = 6, { id = tiers[i], count = 1 } },
    [1] = { slots = 6, { id = tiers[i + 1], count = 1 } },
    [2] = { slots = 4 },
    [3] = { slots = 4 },
  }
  local m = B.NextMove()
  check(m and m.id == tiers[i] and m.fromBag == 0 and m.toBag == 1,
    "rod " .. tiers[i] .. " follows higher rod " .. tiers[i + 1])
end

-- Full shared JC + enchanting bag: evict junk, never the key items.
MOCK.bags = {
  [0] = { slots = 4, { id = 10940, count = 5 } },
  [1] = { slots = 3, { id = 20815, count = 1 }, { id = 6339, count = 1 }, { id = 99999, count = 1 } },
  [2] = { slots = 4 },
  [3] = { slots = 4 },
}
moves = B.Plan()
check(#moves == 2 and moves[1].kind == "evict" and moves[1].id == 99999
  and moves[2].id == 10940 and moves[2].toBag == 1, "shared full bag evicts junk and keeps both key items")
MOCK.bags[1] = { slots = 2, { id = 20815, count = 1 }, { id = 6339, count = 1 } }
moves = B.Plan()
check(#moves == 0, "shared full bag never evicts key items, got " .. #moves)

-- JC kit: its current bag defines the JC bag, and the sorter never moves it.
db.tab = "jc"; db.workMode = "jc"
MOCK.skills = { { name = "Ювелирное дело", rank = 150, max = 225 } }
MOCK.bags = {
  [0] = { slots = 6, { id = 2840, count = 5 } },
  [1] = { slots = 6 },
  [2] = { slots = 6, { id = 6218, count = 1 }, { id = 10940, count = 2 } },
  [3] = { slots = 6, { id = 20815, count = 1 } },
}
db.jcKeyBag = 0
local m = B.NextMove()
check(m and m.id == 2840 and m.toBag == 3, "JC items follow the kit into bag 3")
MOCK.bags[3][1] = nil
MOCK.bags[1][1] = { id = 20815, count = 1 }
moves = B.Plan()
check(#moves == 1 and moves[1].id == 2840 and moves[1].toBag == 1, "JC items follow moved kit; kit stays put")

-- enchcraft: FindSpell returns index, colour, avail.
db.tab = "ench"; db.workMode = "ench"
MOCK.tradeLine = "Наложение чар"
MOCK.trade = { { spell = 7795, name = "Рунический серебряный жезл", colour = "optimal", avail = 1 } }
TradeSkillFrame = MOCK.newRegion("frame", "TradeSkillFrame")
TradeSkillFrame:Show()
MOCK.crafts = {}
local ok, res = pcall(EN.Perform, { click = "enchcraft", spell = 7795, count = 1 })
check(ok, "enchcraft does not error: " .. tostring(res))
check(MOCK.crafts[1] and MOCK.crafts[1].n == 1, "enchcraft crafts 1")

print(string.format("rod1313: %d checks, %d failed", checks, fails))
if fails > 0 then os.exit(1) end
